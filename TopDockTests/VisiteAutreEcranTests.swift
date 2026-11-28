import XCTest
@testable import TopDock

/// Survol d'une pastille d'un autre écran, avec un aperçu en taille réelle sur son bureau.
@MainActor
final class VisiteAutreEcranTests: XCTestCase {
    func testSurvolPastilleAutreEcran_visiteDUnAperçu_sonEcranRevientAuDepart() throws {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.regler { $0.porteeBureaux = .unifie }
        mt.barres.rafraichir(force: true)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let index = try XCTUnwrap(barre.contenus.firstIndex { $0.bureau == 7 })
        try mt.sourisSurLaBarre()
        mt.barres.entrer(identifiant: "A", index: index)
        XCTAssertFalse(mt.barres.enVisite, "son bureau affiché : rien n'est visité")
        try XCTUnwrap(mt.barres.apercus).visiterBureau?(8, "B")
        XCTAssertEqual(mt.bascule.demandes.last?.0, 8)
        mt.sourisAilleurs()
        mt.barres.verifierSouris()
        XCTAssertEqual(mt.bascule.demandes.last?.0, 7, "retour au bureau de départ")
        XCTAssertEqual(mt.bascule.demandes.last?.1, "B")
    }
}
