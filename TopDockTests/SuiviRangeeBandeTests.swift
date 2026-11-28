import XCTest
@testable import TopDock

// MARK: - Suivi de la rangée : seulement dans la bande de la barre

@MainActor
extension ApercusFondBureauTests {
    /// Bureaux côte à côte, clic seulement : en allant du logo vers les aperçus en biais, la
    /// souris passait dans la pastille tenue, élargie par la loupe au-delà de sa place au repos, et la rangée
    /// filait sous elle jusqu'au dernier bureau. Sous la bande de la barre, la rangée ne suit plus la souris.
    func testSousLaBande_laRangeeNeSuitPlusLaSouris() throws {
        let mt = try monterCases()
        let apercus = try XCTUnwrap(mt.apercus)
        XCTAssertNotNil(apercus.rangee, "bureaux côte à côte")
        let panel = try XCTUnwrap(mt.barres.barres["A"]?.panel)
        let vue = panel.vue
        let pastille = try XCTUnwrap(vue.cadrePastille(bureau: 2))
        let bande = vue.hauteurBarre / 2
        bouger(panel, NSPoint(x: pastille.minX + 2, y: bande))
        let avant = apercus.origineVisee
        bouger(panel, NSPoint(x: pastille.maxX - 2, y: bande))
        XCTAssertNotEqual(apercus.origineVisee, avant, "dans la bande, la rangée suit la souris")
        let suivie = apercus.origineVisee
        // Plus bas, vers les aperçus, en biais : la rangée reste où elle va.
        for pas in 1 ... 10 {
            bouger(panel, NSPoint(x: pastille.maxX + CGFloat(pas) * 12, y: vue.hauteurBarre + CGFloat(pas) * 3))
        }
        XCTAssertEqual(apercus.origineVisee, suivie, "sous la bande, elle ne suit plus")
        // De retour dans la bande, elle suit de nouveau.
        bouger(panel, NSPoint(x: pastille.minX + 2, y: bande))
        XCTAssertNotEqual(apercus.origineVisee, suivie)
    }

    /// Un vrai mouvement de la souris dans la fenêtre de la barre (`point` : coordonnées de la vue).
    private func bouger(_ panel: BarrePanel, _ point: NSPoint) {
        let dansLaFenetre = panel.vue.convert(point, to: nil)
        guard let mouvement = NSEvent.mouseEvent(
            with: .mouseMoved, location: dansLaFenetre, modifierFlags: [], timestamp: 0,
            windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0
        ) else {
            return XCTFail("mouvement de la souris")
        }
        panel.sendEvent(mouvement)
    }
}
