import XCTest
@testable import TopDock

/// Aperçus et glissement d'une fenêtre sur les pastilles : aucun aperçu pendant le glissement, et
/// celui qui était ouvert se ferme quand le glissement arrive sur une barre.
@MainActor
final class ApercusGlissementTests: XCTestCase {
    private func monter(attente: AttenteFactice? = nil) -> MontageApercus {
        let montage = MontageApercus(attente: attente)
        montage.barres.glissementFenetre.boutonEnfonce = { true }
        addTeardownBlock { @MainActor in montage.barres.masquer() }
        return montage
    }

    /// Milieu de la pastille `index` de la barre A, en coordonnées du haut.
    private func pointPastille(_ mt: MontageApercus, _ index: Int) throws -> CGPoint {
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let zones = barre.panel.vue.zonesPastilles
        XCTAssertGreaterThan(zones.count, index)
        let origine = mt.barres.origineHaut(barre)
        return CGPoint(x: origine.x + zones[index].midX, y: origine.y + zones[index].midY)
    }

    func testApercuOuvert_fermeQuandLeGlissementCommence() throws {
        let mt = monter()
        try mt.survolerLogo()
        mt.attendre(self, "ouvert") { mt.apercus?.ouvert == true }
        try mt.barres.recevoir(glissement: .dedans(pointPastille(mt, 2)))
        mt.attendre(self, "fermé") { mt.apercus?.ouvert == false }
    }

    func testPendantLeGlissement_aucunApercuNeSOuvre() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente: attente)
        try mt.barres.recevoir(glissement: .dedans(pointPastille(mt, 1)))
        try mt.sourisSurLaBarre()
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: 10)
        // Délais pilotés : 0,2 s passent vraiment pour les aperçus, même sur un Mac chargé.
        await attente.avancer(.milliseconds(200))
        XCTAssertNotEqual(mt.apercus?.ouvert, true)
        XCTAssertNil(mt.apercus?.ouverts)
    }
}
