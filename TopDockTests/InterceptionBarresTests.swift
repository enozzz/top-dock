import XCTest
@testable import TopDock

/// Barres reliées à une interception factice : zones, clics avalés et chemins des clics.
@MainActor
final class InterceptionBarresTests: XCTestCase {
    private func monter() -> (Montage, InterceptionFactice) {
        let interception = InterceptionFactice()
        let montage = Montage(interception: interception)
        addTeardownBlock { @MainActor in montage.barres.masquer() }
        montage.barres.publierZones()
        return (montage, interception)
    }

    /// Zones des pastilles de l'écran A (les premières : écrans dans l'ordre de leur identifiant).
    private func zonesA(_ mt: Montage, _ interception: InterceptionFactice) -> [CGRect] {
        Array(interception.zones.cadres.prefix(mt.barres.barres["A"]?.contenus.count ?? 0))
    }

    private func evenement(_ panel: NSPanel, x: CGFloat, controle: Bool = false) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: NSPoint(x: x - panel.frame.minX, y: panel.frame.height - 12),
            modifierFlags: controle ? [.control] : [],
            timestamp: 0,
            windowNumber: panel.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        ))
    }

    func testZones_unePastilleChacuneSurTouteLaHauteurSansTrou() throws {
        let (mt, interception) = monter()
        XCTAssertEqual(interception.zones.cadres.count, 5, "trois pastilles sur A, deux sur B")
        let zones = zonesA(mt, interception)
        let panel = try XCTUnwrap(mt.barres.barres["A"]?.panel)
        for zone in zones {
            XCTAssertEqual(zone.minY, 0, "jusqu'au bord haut de l'écran")
            XCTAssertEqual(zone.height, 24)
        }
        for (gauche, droite) in zip(zones, zones.dropFirst()) {
            XCTAssertEqual(gauche.maxX, droite.minX, accuracy: 0.001)
        }
        XCTAssertEqual(try XCTUnwrap(zones.first).minX, panel.frame.minX, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(zones.last).maxX, panel.frame.maxX, accuracy: 0.001)
        let fenetres = Set(mt.barres.barres.values.map(\.panel.windowNumber))
        XCTAssertEqual(interception.zones.fenetres, fenetres, "les fenêtres des barres visibles")
    }

    func testZones_transmisesDesLAffichageSansDemande() async {
        let interception = InterceptionFactice()
        let montage = Montage(interception: interception)
        addTeardownBlock { @MainActor in montage.barres.masquer() }
        await attendreQue("zones publiées") { interception.zones.cadres.count >= 5 }
        XCTAssertEqual(interception.zones.cadres.count, 5)
    }

    func testZonesInchangees_pasRenvoyees() {
        let (mt, interception) = monter()
        let envois = interception.envois
        mt.barres.publierZones()
        mt.barres.rafraichir()
        mt.barres.publierZones()
        XCTAssertEqual(interception.envois, envois)
    }

    func testFenetreDeplacee_zonesTransmisesToutDeSuite() throws {
        let (mt, interception) = monter()
        var barre = try XCTUnwrap(mt.barres.barres["A"])
        barre.glissement = barre.cadre.insetBy(dx: -50, dy: 0)
        // Glissement commencé, barre pas encore rangée : la bande de la fenêtre compte sans attendre.
        mt.barres.placerFenetre(barre)
        let bande = interception.zones.cadres[0]
        XCTAssertEqual(bande.minY, 0)
        XCTAssertEqual(bande.minX, barre.panel.frame.minX, accuracy: 0.001)
        XCTAssertEqual(bande.width, barre.panel.frame.width, accuracy: 0.001)
    }

    func testClicAuMilieu_avaleEtValideLeBureau() {
        let (mt, interception) = monter()
        let zone = zonesA(mt, interception)[1]
        let point = CGPoint(x: zone.midX, y: zone.midY)
        XCTAssertTrue(interception.simuler(.appui(.gauche), en: point))
        XCTAssertTrue(interception.simuler(.relache(.gauche), en: point))
        XCTAssertEqual(mt.demandes, [2])
        XCTAssertEqual(mt.barres.retenus["A"]?.bureau, 2)
        XCTAssertTrue(mt.barres.ignorerJusquaSortie, "on reste sur le bureau cliqué")
    }

    func testClicAuBordHaut_avaleEtValideLeBureau() {
        let (mt, interception) = monter()
        let zone = zonesA(mt, interception)[2]
        let point = CGPoint(x: zone.midX, y: 0)
        XCTAssertTrue(interception.simuler(.appui(.gauche), en: point))
        XCTAssertTrue(interception.simuler(.relache(.gauche), en: point))
        XCTAssertEqual(mt.demandes, [3])
    }

    func testClicHorsDesPastilles_laissePasser() {
        let (mt, interception) = monter()
        let zone = zonesA(mt, interception)[0]
        XCTAssertFalse(interception.simuler(.appui(.gauche), en: CGPoint(x: zone.midX, y: 30)))
        XCTAssertFalse(interception.simuler(.relache(.gauche), en: CGPoint(x: zone.midX, y: 30)))
        // Au-delà de la zone du bord de la barre, qui se tire à la souris.
        XCTAssertFalse(interception.simuler(.appui(.gauche), en: CGPoint(x: zone.minX - 10, y: 5)))
        XCTAssertTrue(mt.demandes.isEmpty)
    }

    func testClicSurUneAutreFenetreAuDessus_laissePasser() {
        let (mt, interception) = monter()
        let zone = zonesA(mt, interception)[1]
        // Mission Control ou une capture d'écran couvre la barre.
        XCTAssertFalse(interception.simuler(.appui(.gauche), en: CGPoint(x: zone.midX, y: 0), fenetre: 999_999))
        XCTAssertTrue(mt.demandes.isEmpty)
        XCTAssertEqual(interception.dernierAppui?.avale, false)
        XCTAssertTrue(mt.barres.lignesDiagnostic().contains { $0.hasPrefix("Dernier appui sur une pastille : ") })
    }

    func testClicDroit_ouvreLeMenuSansInterceptionPendantLeMenu() throws {
        let (mt, interception) = monter()
        let zone = zonesA(mt, interception)[1]
        let panel = try XCTUnwrap(mt.barres.barres["A"]?.panel)
        var ouvert: NSEvent?
        var zonesPendantLeMenu: [CGRect]?
        mt.barres.ouvrirMenuContextuel = { _, evenement, _ in
            ouvert = evenement
            zonesPendantLeMenu = interception.zones.cadres
        }
        XCTAssertTrue(interception.simuler(.appui(.droit), en: CGPoint(x: zone.midX, y: 0)))
        let evenement = try XCTUnwrap(ouvert)
        XCTAssertEqual(evenement.type, .rightMouseDown)
        XCTAssertEqual(evenement.windowNumber, panel.windowNumber)
        XCTAssertEqual(evenement.locationInWindow.x, zone.midX - panel.frame.minX, accuracy: 0.001)
        XCTAssertEqual(evenement.locationInWindow.y, panel.frame.height, accuracy: 0.001, "bord haut de la fenêtre")
        XCTAssertEqual(zonesPendantLeMenu, [], "un clic sur une pastille ferme le menu, comme ailleurs")
        XCTAssertEqual(interception.zones.cadres.count, 5, "zones rendues à la fermeture du menu")
    }

    func testClicLaissePasseParLInterception_traiteParLaFenetre() throws {
        let (mt, interception) = monter()
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let zone = zonesA(mt, interception)[1]
        // Vérification trop stricte (fenêtre mal vue) : l'appui passe, et la fenêtre de la barre le reçoit.
        XCTAssertFalse(interception.simuler(.appui(.gauche), en: CGPoint(x: zone.midX, y: 12), fenetre: 999_999))
        try barre.panel.vue.mouseDown(with: evenement(barre.panel, x: zone.midX))
        XCTAssertEqual(mt.demandes, [2], "la fenêtre reste le filet")
    }

    func testCtrlClicSurLaFenetre_valeClicDroit() throws {
        let (mt, interception) = monter()
        interception.active = false
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        var menus = 0
        mt.barres.ouvrirMenuContextuel = { _, _, _ in menus += 1 }
        try barre.panel.vue.mouseDown(with: evenement(barre.panel, x: zonesA(mt, interception)[1].midX, controle: true))
        XCTAssertEqual(menus, 1)
        XCTAssertTrue(mt.demandes.isEmpty, "pas de changement de bureau")
    }

    func testBarresMasquees_aucuneZone() {
        let (mt, interception) = monter()
        mt.barres.masquer()
        XCTAssertTrue(interception.zones.cadres.isEmpty)
        XCTAssertFalse(interception.simuler(.appui(.gauche), en: CGPoint(x: 50100, y: 0)))
    }

    func testBarreCachee_sesZonesDisparaissent() {
        let (mt, interception) = monter()
        // Bureau plein écran sur A : sa barre se cache.
        mt.espaces.ecrans = [
            BureauxEcran(identifiant: "A", tous: [Bureau(id: 1, genre: .pleinEcran)], actif: 1),
            Fabrique.bureaux("B", [7, 8], actif: 7),
        ]
        mt.barres.rafraichir()
        mt.barres.publierZones()
        XCTAssertEqual(interception.zones.cadres.count, 2, "seules les pastilles de B restent")
    }

    func testDescriptionPastilles_uneLigneParPastille() {
        let (mt, interception) = monter()
        let lignes = mt.barres.descriptionPastilles()
        XCTAssertEqual(lignes.count, 5)
        let zone = interception.zones.cadres[0]
        XCTAssertEqual(
            lignes.first,
            String(format: "A 1 bureau 1 : x %.1f y 0.0 l %.1f h 24.0", zone.minX, zone.width)
        )
        XCTAssertEqual(mt.barres.lignesDiagnostic().first, "Pastille " + (lignes.first ?? ""))
    }
}
