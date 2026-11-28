import XCTest
@testable import TopDock

/// Garde-fou du masquage : une barre affichée ne se cache pour manque de place qu'à la seconde mesure.
@MainActor
final class GardeMasquageTests: XCTestCase {
    private func monter() -> Montage {
        let montage = Montage()
        addTeardownBlock { @MainActor in montage.barres.masquer() }
        return montage
    }

    func testPlaceManquante_barreGardeeALaPremiereMesure_cacheeALaSeconde() throws {
        let mt = monter()
        let disposition = try XCTUnwrap(mt.barres.barres["A"]?.disposition)
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 950, debutIcones: 950)
        mt.barres.rafraichir()
        XCTAssertEqual(mt.barres.barres["A"]?.visible, true, "une mesure : la dernière bonne disposition reste")
        XCTAssertEqual(mt.barres.barres["A"]?.disposition, disposition)
        XCTAssertNotNil(mt.barres.gardeMasquage.confirmation, "seconde mesure demandée")
        mt.barres.rafraichir()
        XCTAssertEqual(mt.barres.barres["A"]?.visible, false, "deux mesures : cachée")
    }

    func testPlaceRevenue_entreLesDeuxMesures_rienACacher() {
        let mt = monter()
        let place = mt.miseEnPage.placeFixe
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 950, debutIcones: 950)
        mt.barres.rafraichir()
        mt.miseEnPage.placeFixe = place
        mt.barres.rafraichir()
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 950, debutIcones: 950)
        mt.barres.rafraichir()
        XCTAssertEqual(mt.barres.barres["A"]?.visible, true, "la sonde s'est trompée deux fois, pas de suite")
    }
}

/// Écart des fenêtres d'un bureau en miniature : les réglages passent tels quels aux aperçus.
final class EcartApercusTests: XCTestCase {
    func testEcart_reglagesTransmis() {
        var reglages = ReglagesApercus()
        XCTAssertTrue(reglages.superposition.decaler, "écartées par défaut")
        XCTAssertFalse(reglages.superposition.toujours, "au survol par défaut")
        XCTAssertEqual(reglages.superposition.regles, ReglesEcart(), "les quatre règles actives")
        reglages.momentEcart = .toujours
        reglages.occuperLaPlace = false
        XCTAssertTrue(reglages.superposition.toujours)
        XCTAssertFalse(reglages.superposition.regles.occuperLaPlace)
        XCTAssertTrue(reglages.superposition.ecartees(dedans: false), "toujours : même sans la souris")
        reglages.ecarter = false
        XCTAssertFalse(reglages.superposition.ecartees(dedans: true))
        reglages.garderPlace = false
        XCTAssertNil(reglages.superposition.maintien)
        XCTAssertFalse(reglages.superposition.regles.garderLaVisee)
    }
}
