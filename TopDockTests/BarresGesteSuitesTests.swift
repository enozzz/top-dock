import XCTest
@testable import TopDock

/// Filet du geste après Échap, et écran retiré pendant un geste avec une sélection.
@MainActor
final class BarresGesteSuitesTests: BancGeste {
    /// Échap annule le glissement, mais le relâchement est encore attendu : un relâchement manqué est
    /// constaté par le filet (sinon l'appui annulé restait en attente jusqu'au suivant).
    func testEchapPuisRelachementManque_leFiletOublieLAppui() async throws {
        let mt = monter()
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dx: 8)])
        echap.appuyer()
        XCTAssertTrue(mt.barres.geste.decideur.attendRelachement)
        XCTAssertNotNil(mt.barres.geste.filet, "le filet reste")
        bouton = false
        await attente.avancer(EtatGeste.periodeFilet * 3)
        XCTAssertFalse(mt.barres.geste.decideur.attendRelachement)
    }

    /// Clic droit sur un logo non sélectionné : la sélection est vidée ; le menu fermé sans choix, la
    /// barre reprend sa disposition (elle restait étendue et figée).
    func testMenuFermeSansChoix_apresSelectionVidee_laDispositionReprend() throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        interception.modificateurs = [.commande]
        let surA = try logo(mt, "A", f10, bureau: 1)
        _ = interception.simuler(.appui(.gauche), en: surA)
        relacher(surA)
        interception.modificateurs = []
        XCTAssertTrue(mt.barres.selectionActive)
        let f13 = Fenetre(id: 13, pid: 9, bundle: "app.e")
        mt.index.fenetresParBureau[2] = [f20, f13]
        mt.barres.ouvrirMenuContextuel = { _, _, _ in }
        XCTAssertTrue(try interception.simuler(.appui(.droit), en: logo(mt, "A", f20, bureau: 2)))
        XCTAssertFalse(mt.barres.selectionActive)
        XCTAssertEqual(mt.barres.barres["A"]?.contenus[1].fenetres, [f20, f13], "disposition reprise")
    }

    /// Sélection, souris partie (échéance de 8 s), puis retour sur un écart de la barre : l'échéance est
    /// annulée, comme au retour sur une pastille.
    func testRetourSurUnEcartDeLaBarre_echeanceAnnulee() throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        interception.modificateurs = [.commande]
        let surA = try logo(mt, "A", f10, bureau: 1)
        _ = interception.simuler(.appui(.gauche), en: surA)
        relacher(surA)
        interception.modificateurs = []
        mt.sourisAilleurs()
        mt.barres.verifierSortieSelection()
        XCTAssertNotNil(mt.barres.selection.echeance)
        try mt.sourisSurLaBarre("A")
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        vue.presence?()
        XCTAssertNil(mt.barres.selection.echeance)
        XCTAssertFalse(mt.barres.selection.dehors)
        // Puis la souris ressort par l'écart : l'échéance de 8 s repart.
        mt.sourisAilleurs()
        vue.sortie?()
        XCTAssertNotNil(mt.barres.selection.echeance, "échéance reprogrammée à la sortie")
        XCTAssertTrue(mt.barres.selection.dehors)
    }

    /// Une fermeture lancée abandonne les mises au premier plan en attente (clic juste avant).
    func testFermetureLancee_premiersPlansEnAttenteAbandonnes() {
        let mt = monter()
        let avant = mt.actions.jetonPremierPlan
        lancerFermeture(mt)
        XCTAssertGreaterThan(mt.actions.jetonPremierPlan, avant)
    }

    /// Chaque ouverture de menu est notée pour `--diagnostic` : pastille, fenêtre, sélectionnée.
    func testDiagnostic_ligneDuDernierMenu() throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        mt.barres.ouvrirMenuContextuel = { _, _, _ in }
        interception.modificateurs = [.commande]
        let surA = try logo(mt, "A", f10, bureau: 1)
        _ = interception.simuler(.appui(.gauche), en: surA)
        relacher(surA)
        interception.modificateurs = []
        XCTAssertTrue(try interception.simuler(.appui(.droit), en: logo(mt, "A", f10, bureau: 1)))
        XCTAssertTrue(mt.barres.lignesDiagnostic().contains("Menu : pastille 1, fenêtre 10, sélectionnée oui"))
        XCTAssertTrue(try interception.simuler(.appui(.droit), en: pastille(mt, "A", 1)))
        XCTAssertTrue(mt.barres.lignesDiagnostic().contains("Menu : pastille 2, fenêtre aucune, sélectionnée non"))
    }

    func testEcranRetirePendantUnGeste_laSelectionGardeSaSurveillance() throws {
        let mt = monter()
        let f70 = Fenetre(id: 70, pid: 7, bundle: "b")
        mt.index.fenetresParBureau[7] = [f70]
        mt.barres.rafraichir(force: true)
        interception.modificateurs = [.commande]
        let surA = try logo(mt, "A", f10, bureau: 1)
        _ = interception.simuler(.appui(.gauche), en: surA)
        relacher(surA)
        interception.modificateurs = []
        XCTAssertTrue(mt.barres.selectionActive)
        let depart = try logo(mt, "B", f70, bureau: 7)
        glisser([depart, vers(depart, dx: 8)])
        XCTAssertTrue(mt.barres.gesteEnCours)
        mt.ecrans.ecrans = [mt.ecranA]
        mt.barres.rafraichir()
        XCTAssertFalse(mt.barres.gesteEnCours)
        XCTAssertTrue(mt.barres.selectionActive)
        XCTAssertTrue(echap.active, "la sélection de l'écran A est encore surveillée")
    }
}
