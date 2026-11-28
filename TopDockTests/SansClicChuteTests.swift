import XCTest
@testable import TopDock

/// Sens de sortie d'une miniature (coordonnées d'AppKit, y vers le haut). Logique pure.
final class SansClicSortieTests: XCTestCase {
    private let cadre = CGRect(x: 100, y: 100, width: 100, height: 60)

    func testSortie_parBordEtParCoin() {
        XCTAssertEqual(SansClic.sortie(CGPoint(x: 150, y: 130), de: cadre), .dedans)
        XCTAssertEqual(SansClic.sortie(CGPoint(x: 150, y: 95), de: cadre), .bas)
        XCTAssertEqual(SansClic.sortie(CGPoint(x: 150, y: 165), de: cadre), .haut)
        XCTAssertEqual(SansClic.sortie(CGPoint(x: 95, y: 130), de: cadre), .cotes)
        XCTAssertEqual(SansClic.sortie(CGPoint(x: 205, y: 130), de: cadre), .cotes)
        XCTAssertEqual(SansClic.sortie(CGPoint(x: 202, y: 90), de: cadre), .bas, "coin : le bord le plus franchi")
        XCTAssertEqual(SansClic.sortie(CGPoint(x: 210, y: 163), de: cadre), .cotes, "coin : le bord le plus franchi")
    }
}

/// Mode sans clic : la miniature retenue quittée vers le bas garde sa sélection ; vers le haut ou par les
/// côtés, la sélection tombe après `SansClic.margeChute`, sauf retour sur elle avant.
@MainActor
final class SansClicChuteTests: XCTestCase {
    private var clics: [CGWindowID] = []
    private var journal: [String] = []

    private func monter() throws -> (MontageApercus, AttenteFactice) {
        let attente = AttenteFactice()
        let mt = MontageApercus(attente: attente)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.regler {
            $0.modeSansClic = true
            $0.dureeSansClic = 0.2
        }
        try mt.survolerLogo(10)
        mt.quitterLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        apercus.clic = { [weak self] fenetre, _, _ in self?.clics.append(fenetre.id) }
        apercus.journal = { [weak self] texte in self?.journal.append(texte) }
        return (mt, attente)
    }

    /// La souris va à `point` de la vue (position à l'écran comprise).
    private func aller(_ mt: MontageApercus, _ point: NSPoint) throws {
        let vue = try XCTUnwrap(mt.apercus?.panel.vue)
        mt.ecrans.souris = vue.cadreEcran(CGRect(origin: point, size: .zero)).origin
        vue.entrer(point: point)
    }

    private func cellules(_ mt: MontageApercus) throws -> [CGRect] {
        let cellules = try XCTUnwrap(mt.apercus?.panel.vue.disposition?.cellules)
        XCTAssertGreaterThanOrEqual(cellules.count, 2)
        return cellules
    }

    /// Pause sur la première miniature : sa fenêtre est retenue.
    private func retenirLaPremiere(_ mt: MontageApercus, _ attente: AttenteFactice) async throws -> CGRect {
        let premiere = try XCTUnwrap(cellules(mt).first)
        try aller(mt, NSPoint(x: premiere.midX, y: premiere.midY))
        await attente.avancer(.milliseconds(250))
        XCTAssertEqual(mt.apercus?.panel.vue.miniatureArmee, 0)
        return premiere
    }

    func testRetourAvantLaFinDeLaPause_elleRepart() async throws {
        let (mt, attente) = try monter()
        let apercus = try XCTUnwrap(mt.apercus)
        let premiere = try XCTUnwrap(cellules(mt).first)
        try aller(mt, NSPoint(x: premiere.midX, y: premiere.midY))
        await attente.avancer(.milliseconds(50))
        apercus.suivreSansClic(nil)
        await attente.avancer(.milliseconds(50))
        apercus.suivreSansClic(0)
        await attente.avancer(.milliseconds(250))
        XCTAssertEqual(apercus.retenue?.rang, 0)
    }

    func testFenetreFermeePendantLaPause_rienNEstRetenu() async throws {
        let (mt, attente) = try monter()
        let apercus = try XCTUnwrap(mt.apercus)
        let premiere = try XCTUnwrap(cellules(mt).first)
        try aller(mt, NSPoint(x: premiere.midX, y: premiere.midY))
        XCTAssertNotNil(apercus.enAttenteSansClic, "la pause a commencé")
        apercus.disparues = [apercus.elements[0].fenetre.id]
        await attente.avancer(.milliseconds(250))
        XCTAssertTrue(apercus.panel.isVisible, "le panneau reste ouvert")
        XCTAssertNil(apercus.retenue)
        XCTAssertNil(apercus.enAttenteSansClic)
    }

    func testSortieParLeBas_selectionGardee() async throws {
        let (mt, attente) = try monter()
        let premiere = try await retenirLaPremiere(mt, attente)
        // Vue retournée : le bas de la miniature est à `maxY`.
        try aller(mt, NSPoint(x: premiere.midX, y: premiere.maxY + 2))
        await attente.avancer(.milliseconds(400))
        XCTAssertEqual(mt.apercus?.panel.vue.miniatureArmee, 0)
        let panneau = try XCTUnwrap(mt.apercus?.panel.corps)
        mt.ecrans.souris = CGPoint(x: panneau.midX, y: panneau.minY - 20)
        mt.apercus?.panel.vue.sortir()
        XCTAssertEqual(clics, [10], "confirmation inchangée")
    }

    func testSortieParLeHaut_selectionTombeApresLaMarge() async throws {
        let (mt, attente) = try monter()
        let premiere = try await retenirLaPremiere(mt, attente)
        try aller(mt, NSPoint(x: premiere.midX, y: premiere.minY - 2))
        await attente.avancer(.milliseconds(100))
        XCTAssertEqual(mt.apercus?.panel.vue.miniatureArmee, 0, "pas avant la marge")
        await attente.avancer(.milliseconds(100))
        XCTAssertNil(mt.apercus?.panel.vue.miniatureArmee)
        XCTAssertTrue(journal.contains { $0.contains("tombée (sortie haut)") })
        // Vers la barre : rien ne passe au premier plan.
        let panneau = try XCTUnwrap(mt.apercus?.panel.corps)
        mt.ecrans.souris = CGPoint(x: panneau.midX, y: panneau.minY - 20)
        mt.apercus?.panel.vue.sortir()
        XCTAssertTrue(clics.isEmpty)
    }

    func testSortieParLeCote_puisRetourAvantLaMarge_selectionGardee() async throws {
        let (mt, attente) = try monter()
        let premiere = try await retenirLaPremiere(mt, attente)
        try aller(mt, NSPoint(x: premiere.maxX + 1, y: premiere.midY))
        await attente.avancer(.milliseconds(80))
        try aller(mt, NSPoint(x: premiere.midX, y: premiere.midY))
        await attente.avancer(.milliseconds(400))
        XCTAssertEqual(mt.apercus?.panel.vue.miniatureArmee, 0)
        XCTAssertFalse(journal.contains { $0.contains("tombée") })
    }

    func testSortieParLeCoteVersUneVoisine_sansPause_tombee_aucuneVoisineRetenue() async throws {
        let (mt, attente) = try monter()
        _ = try await retenirLaPremiere(mt, attente)
        let voisine = try cellules(mt)[1]
        try aller(mt, NSPoint(x: voisine.midX, y: voisine.midY))
        await attente.avancer(.milliseconds(160))
        XCTAssertNil(mt.apercus?.panel.vue.miniatureArmee, "tombée après la marge")
        // Elle repart avant la fin de la pause sur la voisine.
        try aller(mt, NSPoint(x: voisine.midX, y: voisine.minY - 2))
        await attente.avancer(.milliseconds(400))
        XCTAssertNil(mt.apercus?.panel.vue.miniatureArmee, "aucune voisine retenue")
        XCTAssertTrue(journal.contains { $0.contains("tombée (sortie cotes)") })
        XCTAssertTrue(clics.isEmpty)
    }
}
