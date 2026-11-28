import Darwin
import QuartzCore
import XCTest
@testable import TopDock

/// Coût d'un pas de la loupe selon le nombre de miniatures ouvertes sous la barre : la souris balaie un
/// logo par le vrai chemin d'un mouvement (vue de la barre, puis suivi des logos qui prévient les aperçus),
/// envoi des calques compris (`CATransaction.flush`). Chaque nombre de fenêtres est mesuré deux fois, aperçus
/// coupés puis ouverts, pour séparer ce que coûtent les logos de la barre de ce que coûtent les miniatures.
/// Temps processeur du fil principal, build Debug ; mesures affichées
/// (`Performance loupe et aperçus …`).
@MainActor
final class PerformanceApercusTests: XCTestCase {
    /// Temps processeur du fil courant, en millisecondes.
    private static func tempsProcesseur() -> Double {
        var temps = timespec()
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &temps)
        return Double(temps.tv_sec) * 1000 + Double(temps.tv_nsec) / 1e6
    }

    /// Bureau 2 de A : `nombre` fenêtres de « app », puis trois autres apps ; aperçus de « app » ouverts si
    /// `apercus`.
    private func monter(_ nombre: Int, apercus: Bool) async throws -> MontageApercus {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        let ids = (0 ..< nombre).map { CGWindowID(1000 + $0) }
        let autres = (0 ..< 3).map { CGWindowID(2000 + $0) }
        mt.index.fenetresParBureau[2] = ids.map { Fenetre(id: $0, pid: 1, bundle: "app") }
            + autres.enumerated().map { Fenetre(id: $1, pid: pid_t(40 + $0), bundle: "autre.\($0)") }
        mt.fenetres.descriptions = ids.map {
            Fabrique.description($0, pid: 1, cadre: CGRect(x: 50100, y: 100, width: 800, height: 500))
        } + autres.enumerated().map { Fabrique.description($1, pid: pid_t(40 + $0)) }
        // Miniature de 240 × 150 pt à la densité d'un écran Retina.
        let image = CaptureurFactice.image(largeur: 480, hauteur: 300)
        mt.captureur.images = Dictionary(uniqueKeysWithValues: (ids + autres).compactMap { id in
            image.map { (id, $0) }
        })
        if !apercus {
            mt.regler { $0.apercus = false }
        }
        mt.barres.rafraichir(force: true)
        try mt.survolerLogo(1000)
        guard apercus else { return mt }
        // Miniatures reçues (une capture à la fois).
        for _ in 0 ..< 100 where mt.captureur.appels.count < nombre {
            try await Task.sleep(for: .milliseconds(20))
        }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(mt.apercus?.ouverts?.fenetre.id, 1000, "aperçus ouverts")
        XCTAssertEqual(mt.apercus?.elements.count, nombre, "une miniature par fenêtre")
        return mt
    }

    /// Médiane et 99e centile d'un pas de la loupe, la souris allant et venant sur le logo de la fenêtre
    /// 1000 (les aperçus restent ceux de « app » : aucun changement d'app en attente).
    private func balayer(_ mt: MontageApercus) throws -> (mediane: Double, centile: Double) {
        let panel = try XCTUnwrap(mt.barres.barres["A"]?.panel)
        let vue = panel.vue
        let logo = try XCTUnwrap(vue.cadreReposLogo(1000, bureau: 2))
        var pas = 0
        let bouger = {
            pas += 1
            let point = CGPoint(x: logo.minX + 2 + CGFloat(pas % 30) * (logo.width - 4) / 30, y: logo.midY)
            vue.suivre(point: point)
            panel.suiviLogos.suivre(point: point, vue: vue)
            CATransaction.flush()
        }
        for _ in 0 ..< 5 {
            bouger()
        }
        let durees = (0 ..< 300).map { _ in
            let debut = Self.tempsProcesseur()
            bouger()
            return Self.tempsProcesseur() - debut
        }.sorted()
        XCTAssertTrue(vue.loupeActive)
        return (durees[durees.count / 2], durees[(durees.count - 1) * 99 / 100])
    }

    func testPasDeLaLoupe_selonLeNombreDeMiniatures() async throws {
        var lignes: [String] = []
        for nombre in [1, 4, 8, 12] {
            for apercus in [false, true] {
                let mt = try await monter(nombre, apercus: apercus)
                let mesure = try balayer(mt)
                let format = { (duree: Double) in String(format: "%.2f", duree) }
                lignes.append(
                    "\(nombre) fenêtres, aperçus \(apercus ? "ouverts" : "coupés") : médiane "
                        + "\(format(mesure.mediane)) ms, 99e centile \(format(mesure.centile)) ms"
                )
                XCTAssertLessThan(mesure.mediane, 2, lignes.last ?? "")
                XCTAssertLessThan(mesure.centile, 8, lignes.last ?? "")
                mt.barres.masquer()
            }
        }
        for ligne in lignes {
            print("Performance loupe et aperçus : \(ligne)")
        }
    }
}
