import XCTest
@testable import TopDock

/// Rail de la miniature à la fenêtre en taille réelle (enveloppe convexe). Logique pure.
final class SansClicGeometrieTests: XCTestCase {
    private let miniature = CGRect(x: 100, y: 900, width: 100, height: 60)
    private let fenetre = CGRect(x: 0, y: 100, width: 800, height: 500)

    func testVersLaFenetre() {
        XCTAssertTrue(SansClic.versLaFenetre(CGPoint(x: 150, y: 850), miniature: miniature, fenetre: fenetre))
        XCTAssertTrue(SansClic.versLaFenetre(CGPoint(x: 400, y: 300), miniature: miniature, fenetre: fenetre))
        XCTAssertTrue(
            SansClic.versLaFenetre(CGPoint(x: 205, y: 905), miniature: miniature, fenetre: fenetre),
            "un coin de la miniature, dans la marge"
        )
        XCTAssertFalse(SansClic.versLaFenetre(CGPoint(x: 1500, y: 850), miniature: miniature, fenetre: fenetre))
        XCTAssertFalse(
            SansClic.versLaFenetre(CGPoint(x: 150, y: 1000), miniature: miniature, fenetre: fenetre),
            "à l'opposé de la fenêtre"
        )
    }

    func testEnveloppe_sansLesPointsInterieurs() {
        let carre = [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)]
        XCTAssertEqual(SansClic.enveloppe(carre + [CGPoint(x: 0.5, y: 0.5)]).count, 4)
        XCTAssertTrue(SansClic.dansEnveloppe(CGPoint(x: 1, y: 0.5), carre), "le bord compte")
        XCTAssertFalse(SansClic.dansEnveloppe(CGPoint(x: 1.1, y: 0.5), carre))
    }
}

/// Mode sans clic : une pause sur une miniature retient sa fenêtre ; quitter les aperçus la met au premier
/// plan, sauf vers la barre ; avec la condition de mouvement, seulement vers la fenêtre.
@MainActor
final class SansClicTests: XCTestCase {
    private var clics: [CGWindowID] = []

    private func monter(mouvement: Bool = false) throws -> MontageApercus {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.regler {
            $0.modeSansClic = true
            $0.dureeSansClic = 0.2
            $0.sansClicMouvement = mouvement
        }
        try mt.survolerLogo(10)
        mt.quitterLogo()
        mt.apercus?.clic = { [weak self] fenetre, _, _ in self?.clics.append(fenetre.id) }
        return mt
    }

    /// Souris posée sur la première miniature jusqu'à ce que sa fenêtre soit retenue.
    private func retenirLaPremiere(_ mt: MontageApercus) throws -> CGWindowID {
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        let cellule = try XCTUnwrap(vue.disposition?.cellules.first)
        vue.entrer(point: CGPoint(x: cellule.midX, y: cellule.midY))
        XCTAssertNil(vue.miniatureArmee, "pas avant la pause")
        mt.attendre(self, "fenêtre retenue") { vue.miniatureArmee == 0 }
        return try XCTUnwrap(apercus.fenetres.first?.id)
    }

    func testPause_puisSortie_laFenetreRetenuePasseAuPremierPlan() throws {
        let mt = try monter()
        let id = try retenirLaPremiere(mt)
        let panneau = try XCTUnwrap(mt.apercus?.panel.corps)
        mt.ecrans.souris = CGPoint(x: panneau.midX, y: panneau.minY - 20)
        mt.apercus?.panel.vue.sortir()
        XCTAssertEqual(clics, [id])
        XCTAssertEqual(mt.apercus?.ouvert, false)
    }

    func testSortieVersLaBarre_rien() throws {
        let mt = try monter()
        _ = try retenirLaPremiere(mt)
        let panneau = try XCTUnwrap(mt.apercus?.panel.corps)
        mt.ecrans.souris = CGPoint(x: panneau.midX, y: panneau.maxY + 2)
        mt.apercus?.panel.vue.sortir()
        XCTAssertTrue(clics.isEmpty)
        XCTAssertEqual(mt.apercus?.ouvert, true, "fermeture habituelle, après la grâce")
    }

    func testSansPause_rien() throws {
        let mt = try monter()
        let vue = try XCTUnwrap(mt.apercus?.panel.vue)
        let cellule = try XCTUnwrap(vue.disposition?.cellules.first)
        vue.entrer(point: CGPoint(x: cellule.midX, y: cellule.midY))
        let panneau = try XCTUnwrap(mt.apercus?.panel.corps)
        mt.ecrans.souris = CGPoint(x: panneau.midX, y: panneau.minY - 20)
        vue.sortir()
        XCTAssertTrue(clics.isEmpty)
    }

    func testMouvement_seuleUneSortieVersLaFenetreCompte() throws {
        let mt = try monter(mouvement: true)
        let id = try retenirLaPremiere(mt)
        let apercus = try XCTUnwrap(mt.apercus)
        let panneau = apercus.panel.corps
        let cadreHaut = try XCTUnwrap(apercus.cadres[id])
        let fenetre = Apercus.cadreAppKit(cadreHaut, ecran: mt.ecranA)
        let cellule = try XCTUnwrap(apercus.panel.vue.disposition?.cellules.first)
        let miniature = apercus.panel.vue.cadreEcran(cellule)
        // Juste sous le panneau, sur la droite qui va de la miniature à la fenêtre.
        let y = panneau.minY - 4
        let avance = (miniature.midY - y) / (miniature.midY - fenetre.midY)
        let versLaFenetre = CGPoint(x: miniature.midX + (fenetre.midX - miniature.midX) * avance, y: y)
        mt.ecrans.souris = CGPoint(x: fenetre.maxX + 600, y: y)
        apercus.panel.vue.sortir()
        XCTAssertTrue(clics.isEmpty, "à l'écart de la fenêtre")

        // De retour sur le panneau : la fenêtre reste retenue.
        apercus.panel.vue.entrer(point: CGPoint(x: cellule.midX, y: cellule.midY))
        XCTAssertEqual(apercus.panel.vue.miniatureArmee, 0)
        mt.ecrans.souris = versLaFenetre
        apercus.panel.vue.sortir()
        XCTAssertEqual(clics, [id])
    }
}
