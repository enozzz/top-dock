import AppKit
import XCTest
@testable import TopDock

/// Moniteur de la souris des zones de la barre de menus, piloté à la main (coordonnées du haut).
final class SourisMasquageFactice: SourisMouvements {
    var rappel: (@MainActor (CGPoint) -> Void)?
    var boutonsEnfonces = false
    func demarrer(_ deplacee: @escaping @MainActor (CGPoint) -> Void) {
        rappel = deplacee
    }

    func arreter() {
        rappel = nil
    }
}

/// Temps simulés des essais, tirés des durées réglées de `MasquageAutomatique` : les essais suivent quand on les
/// ajuste.
enum TempsMasquage {
    static let glissement = Duration.milliseconds(Int((MasquageAutomatique.dureeGlissement * 1000).rounded()))
    /// Avant la fin de la pause au bord : rien n'a encore bougé.
    static let avantApparition = MasquageAutomatique.delaiApparition / 2
    /// À mi-chemin du glissement d'apparition.
    static let enApparition = MasquageAutomatique.delaiApparition + glissement / 2
    /// Arrivée, avec de la marge.
    static let apparue = MasquageAutomatique.delaiApparition + glissement + .milliseconds(100)
    /// Avant la fin de la pause après le départ de la souris.
    static let avantDisparition = MasquageAutomatique.delaiDisparition / 2
    /// À mi-chemin du glissement de disparition.
    static let enDisparition = MasquageAutomatique.delaiDisparition + glissement / 2
    /// Cachée, avec de la marge.
    static let cachee = MasquageAutomatique.delaiDisparition + glissement + .milliseconds(100)
}

/// Banc des essais du masquage automatique : écrans A (1920 × 1080 à l'abscisse 50000, menus jusqu'à 400 pt, icônes
/// sur 400 pt) et B, attentes et images de l'animation pilotées à la main (une image par 16 ms de temps simulé),
/// souris vue par le moniteur des zones.
@MainActor
final class BancMasquage {
    let attente = AttenteFactice()
    let souris = SourisMasquageFactice()
    let interception = InterceptionFactice()
    let glissements = GlissementsFactice()

    /// Barres créées le masquage allumé : elles naissent cachées.
    func monter(
        _ test: XCTestCase,
        performance: Bool = false,
        animationsReduites: Bool = false,
        voiceOver: Bool = false,
        ecrans: [Ecran]? = nil
    ) -> Montage {
        let mt = Montage(
            autresEcrans: ecrans,
            interception: interception,
            glissements: glissements,
            attente: attente,
            sourisZones: souris
        )
        test.addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.barres.masquer()
        brancher(mt, voiceOver: voiceOver)
        mt.apparence.animationsReduites = animationsReduites
        var reglages = mt.barres.reglages
        reglages.masquageAutomatique = true
        reglages.modePerformance = performance
        mt.barres.reglages = reglages
        mt.barres.afficher()
        return mt
    }

    /// VoiceOver, images et horloge du temps simulé, réglages retenus appliqués aussitôt.
    func brancher(_ mt: Montage, voiceOver: Bool = false) {
        mt.barres.voiceOverActif = { voiceOver }
        let attente = attente
        let debut = Date()
        mt.barres.horloge = {
            let (secondes, attosecondes) = attente.ecoule.components
            return debut.addingTimeInterval(Double(secondes) + Double(attosecondes) / 1e18)
        }
        mt.barres.imagesMasquage = { _, image in
            let tache = Task { @MainActor in
                var ecoule: TimeInterval = 0
                while true {
                    do {
                        try await attente.attendre(.milliseconds(16))
                    } catch {
                        return
                    }
                    ecoule += 0.016
                    guard image(ecoule) else { return }
                }
            }
            return { tache.cancel() }
        }
        mt.barres.retenirReglages = { [weak barres = mt.barres] changement in
            guard let barres else { return }
            var reglages = barres.reglages
            changement(&reglages)
            barres.reglages = reglages
        }
    }

    func barre(_ mt: Montage, _ identifiant: String = "A") throws -> BarresController.Barre {
        try XCTUnwrap(mt.barres.barres[identifiant])
    }

    /// La souris en `x` (abscisse globale), `y` points sous le bord haut de l'écran A, vue par le moniteur et par la
    /// lecture directe.
    func sourisAuBord(_ mt: Montage, x: CGFloat, y: CGFloat = 0) {
        mt.ecrans.souris = CGPoint(x: x, y: mt.ecranA.cadre.maxY - y)
        souris.rappel?(CGPoint(x: x, y: mt.ecranA.cadreHaut.minY + y))
    }

    func sourisAilleurs(_ mt: Montage) {
        mt.ecrans.souris = CGPoint(x: mt.ecranA.cadre.midX, y: mt.ecranA.cadre.midY)
        souris.rappel?(CGPoint(x: mt.ecranA.cadre.midX, y: mt.ecranA.cadreHaut.midY))
    }

    /// La barre de A apparaît sous la souris, au bord haut.
    func apparaitre(_ mt: Montage) async throws {
        try sourisAuBord(mt, x: barre(mt).cadreRepos.midX)
        await attente.avancer(TempsMasquage.apparue)
        XCTAssertEqual(mt.barres.phaseMasquage("A"), .affichee)
    }
}
