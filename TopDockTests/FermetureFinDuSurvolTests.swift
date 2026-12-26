import XCTest
@testable import TopDock

/// « À la fin du survol » : le clic du milieu dans la barre estompe ce qui se fermera, un autre clic l'annule, et tout
/// se ferme quand la souris quitte la barre et les aperçus.
@MainActor
final class FermetureFinDuSurvolTests: BancGeste {
    private var bips = 0
    private let gestion = GestionBureauxFactice()

    /// Souris sur la barre de A, survol du bureau affiché.
    private func survoler(_ reglage: (inout Reglages) -> Void = { _ in }) throws -> Montage {
        let mt = monter(gestion: gestion)
        var reglages = mt.barres.reglages
        reglage(&reglages)
        mt.barres.reglages = reglages
        mt.barres.rafraichir(force: true)
        gestion.espaces = mt.espaces
        mt.barres.operationsBureaux.signaler = { XCTFail("échec signalé : \($0.texte)") }
        mt.barres.operationsBureaux.annoncer = { _ in }
        mt.barres.geste.bip = { [unowned self] in bips += 1 }
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 0)
        return mt
    }

    /// La souris quitte la barre ; le filet passe.
    private func sortir(_ mt: Montage) {
        mt.ecrans.souris = CGPoint(x: -10000, y: -10000)
        mt.barres.sortir()
        mt.barres.verifierSouris()
    }

    private func calques(_ mt: Montage, _ index: Int) throws -> CalquesPastille {
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        return try XCTUnwrap(barre.panel.vue.calques(du: barre.contenus[index].bureau))
    }

    func testLogo_estompe_puisFermeALaSortie() throws {
        let mt = try survoler()
        try mt.barres.cliquerMilieu(en: logo(mt, "A", f12, bureau: 1))
        XCTAssertTrue(mt.actions.fermees.isEmpty, "rien ne se ferme sous la souris")
        XCTAssertEqual(try calques(mt, 0).opacite(de: 12), FermeturesEnAttente.opacite)
        XCTAssertEqual(try calques(mt, 0).opacite(de: 10), 1)
        XCTAssertEqual(mt.barres.ligneFermetures, "Fermetures en attente : fenêtres 12")
        mt.barres.verifierSouris()
        XCTAssertTrue(mt.actions.fermees.isEmpty, "la souris est toujours sur la barre")
        sortir(mt)
        XCTAssertEqual(mt.actions.fermees.map(\.id), [12])
        mt.barres.verifierSouris()
        XCTAssertEqual(mt.actions.fermees.map(\.id), [12], "une seule fois")
    }

    func testSecondClicDuMilieu_annule() throws {
        let mt = try survoler()
        try mt.barres.cliquerMilieu(en: logo(mt, "A", f12, bureau: 1))
        try mt.barres.cliquerMilieu(en: logo(mt, "A", f12, bureau: 1))
        XCTAssertEqual(try calques(mt, 0).opacite(de: 12), 1)
        sortir(mt)
        XCTAssertTrue(mt.actions.fermees.isEmpty)
    }

    func testClicGauche_annule_sansRienFaireDAutre() throws {
        let mt = try survoler()
        let point = try logo(mt, "A", f12, bureau: 1)
        mt.barres.cliquerMilieu(en: point)
        _ = interception.simuler(.appui(.gauche), en: point)
        _ = interception.simuler(.relache(.gauche), en: point)
        XCTAssertTrue(mt.barres.fermetures.annulables.isEmpty)
        XCTAssertNotNil(mt.barres.survol, "le survol continue")
        XCTAssertTrue(mt.actions.premierPlan.isEmpty)
        _ = interception.simuler(.appui(.gauche), en: point)
        _ = interception.simuler(.relache(.gauche), en: point)
        XCTAssertNil(mt.barres.survol, "le clic suivant est un clic ordinaire")
    }

    func testIconeReunie_uneFenetreParClic_puisUnClicAnnule() throws {
        let mt = try survoler { $0.regrouperParApp = true }
        try mt.barres.cliquerMilieu(en: logo(mt, "A", f10, bureau: 1))
        XCTAssertEqual(mt.barres.fermetures.annulables, [10])
        XCTAssertEqual(try calques(mt, 0).opacite(de: 10), FermeturesEnAttente.opacitePartielle, "l'autre reste")
        try mt.barres.cliquerMilieu(en: logo(mt, "A", f10, bureau: 1))
        XCTAssertTrue(mt.barres.fermetures.annulables.isEmpty)
    }

    func testLogoDUnAutreBureau_fermeSurSonBureauALaSortie() async throws {
        let mt = try survoler()
        try mt.barres.cliquerMilieu(en: logo(mt, "A", f20, bureau: 2))
        try mt.barres.cliquerMilieu(en: logo(mt, "A", f12, bureau: 1))
        XCTAssertTrue(rangement.demandes.isEmpty)
        sortir(mt)
        await finRangement(mt)
        // Celle du bureau affiché d'abord, par la même opération : l'écran va le quitter.
        XCTAssertEqual(rangement.demandes, [
            .fermer([f12], bureau: 1, ecran: "A", retour: nil),
            .fermer([f20], bureau: 2, ecran: "A", retour: 1),
        ])
        XCTAssertTrue(mt.actions.fermees.isEmpty)
    }

    /// Le survol montre un autre bureau : sa fenêtre s'y ferme avant le retour, l'écran n'y revient pas ensuite.
    func testBureauPrevisualise_fermeAvantLeRetour() async throws {
        let mt = try survoler()
        mt.barres.entrer(identifiant: "A", index: 1)
        mt.espaces.afficher(2, ecran: "A")
        try mt.barres.cliquerMilieu(en: logo(mt, "A", f20, bureau: 2))
        let demandes = mt.demandes.count
        sortir(mt)
        XCTAssertNil(mt.barres.survol)
        XCTAssertEqual(mt.demandes.count, demandes, "l'opération ramène l'écran")
        await finRangement(mt)
        XCTAssertEqual(rangement.demandes, [.fermer([f20], bureau: 2, ecran: "A", retour: 1)])
        XCTAssertTrue(mt.actions.fermees.isEmpty)
    }

    func testPastilleVide_estompee_puisFermeeALaSortie() async throws {
        let mt = try survoler()
        try mt.barres.cliquerMilieu(en: pastille(mt, "A", 2))
        XCTAssertFalse(mt.barres.operationEnCours)
        XCTAssertEqual(try calques(mt, 2).fond.opacity, FermeturesEnAttente.opacite)
        XCTAssertEqual(try calques(mt, 1).fond.opacity, 1)
        sortir(mt)
        await attendreQue("bureau fermé") { !self.gestion.fermetures.isEmpty }
        XCTAssertEqual(gestion.fermetures, [.init(rang: 2, nombre: 3, ecran: "A")])
        await attendreQue("plus rien à suivre") { !mt.barres.fermetures.aSuivre }
    }

    func testPastilleVide_unClicGaucheAnnule_sansChangerDeBureau() throws {
        let mt = try survoler()
        let point = try pastille(mt, "A", 2)
        mt.barres.cliquerMilieu(en: point)
        let demandes = mt.demandes.count
        _ = interception.simuler(.appui(.gauche), en: point)
        _ = interception.simuler(.relache(.gauche), en: point)
        XCTAssertEqual(try calques(mt, 2).fond.opacity, 1)
        XCTAssertEqual(mt.demandes.count, demandes)
        sortir(mt)
        XCTAssertTrue(gestion.fermetures.isEmpty)
    }

    /// Toutes les icônes d'une pastille vont se fermer : elle peut se fermer aussi, ses fenêtres d'abord.
    func testPastilleDontToutSeFerme_seFermeApresSesFenetres() async throws {
        let mt = try survoler()
        try mt.barres.cliquerMilieu(en: pastille(mt, "A", 1))
        XCTAssertTrue(mt.barres.fermetures.bureaux.isEmpty, "une icône y vit encore")
        try mt.barres.cliquerMilieu(en: logo(mt, "A", f20, bureau: 2))
        try mt.barres.cliquerMilieu(en: pastille(mt, "A", 1))
        XCTAssertEqual(mt.barres.fermetures.bureauxEstompes, [2])
        XCTAssertEqual(try calques(mt, 1).opacite(de: 20), 1, "estompé avec sa pastille, pas deux fois")
        sortir(mt)
        await finRangement(mt)
        mt.barres.verifierSouris()
        XCTAssertTrue(gestion.fermetures.isEmpty, "sa fenêtre est encore là")
        mt.index.fenetresParBureau[2] = []
        mt.barres.verifierSouris()
        await attendreQue("bureau fermé") { !self.gestion.fermetures.isEmpty }
        XCTAssertEqual(gestion.fermetures, [.init(rang: 1, nombre: 3, ecran: "A")])
    }

    func testFenetreGardee_sonBureauAussi() throws {
        let mt = try survoler()
        try mt.barres.cliquerMilieu(en: logo(mt, "A", f20, bureau: 2))
        try mt.barres.cliquerMilieu(en: pastille(mt, "A", 1))
        try mt.barres.cliquerMilieu(en: logo(mt, "A", f20, bureau: 2))
        XCTAssertFalse(mt.barres.fermetures.aSuivre)
    }

    func testIlResteToujoursUnBureau() throws {
        let mt = try survoler()
        mt.index.fenetresParBureau = [1: [], 2: [], 3: []]
        mt.barres.rafraichir(force: true)
        try mt.barres.cliquerMilieu(en: pastille(mt, "A", 1))
        try mt.barres.cliquerMilieu(en: pastille(mt, "A", 2))
        XCTAssertEqual(bips, 0)
        try mt.barres.cliquerMilieu(en: pastille(mt, "A", 0))
        XCTAssertEqual(mt.barres.fermetures.bureauxEstompes, [2, 3])
        XCTAssertEqual(bips, 1)
    }

    /// Une fenêtre qui demande d'enregistrer ne part pas : son icône redevient pleine, et son bureau reste.
    func testFenetreQuiRefuse_redevientPleine() throws {
        let mt = try survoler()
        try mt.barres.cliquerMilieu(en: logo(mt, "A", f12, bureau: 1))
        sortir(mt)
        XCTAssertEqual(try calques(mt, 0).opacite(de: 12), FermeturesEnAttente.opacite, "en train de se fermer")
        horloge.date += FermeturesEnAttente.delaiDepart
        mt.barres.verifierSouris()
        XCTAssertEqual(try calques(mt, 0).opacite(de: 12), 1)
        XCTAssertFalse(mt.barres.fermetures.aSuivre)
        XCTAssertFalse(mt.barres.filetUtile, "plus rien ne tourne")
    }

    func testBarresCachees_rienNeSeFerme() throws {
        let mt = try survoler()
        try mt.barres.cliquerMilieu(en: logo(mt, "A", f12, bureau: 1))
        mt.barres.masquer()
        mt.barres.verifierSouris()
        XCTAssertTrue(mt.actions.fermees.isEmpty)
        XCTAssertFalse(mt.barres.fermetures.aSuivre)
    }

    /// Le clic qui finit le survol met une fenêtre devant : elle passe avant les fermetures.
    func testApresUnClic_lesFermeturesAttendent() throws {
        let mt = try survoler()
        try mt.barres.cliquerMilieu(en: logo(mt, "A", f12, bureau: 1))
        mt.barres.cliquer(identifiant: "A", index: 0)
        sortir(mt)
        XCTAssertTrue(mt.actions.fermees.isEmpty)
        horloge.date += FermeturesEnAttente.attenteApresClic
        mt.barres.verifierSouris()
        XCTAssertEqual(mt.actions.fermees.map(\.id), [12])
    }

    func testFenetreFermeeAutrement_plusAFermer() throws {
        let mt = try survoler()
        try mt.barres.cliquerMilieu(en: logo(mt, "A", f12, bureau: 1))
        mt.index.fenetresParBureau[1] = [f10, f11]
        mt.barres.rafraichir(deFond: true)
        XCTAssertFalse(mt.barres.fermetures.aSuivre)
        sortir(mt)
        XCTAssertTrue(mt.actions.fermees.isEmpty)
    }

    func testToutDeSuite_seFermeSousLaSouris() throws {
        let mt = try survoler { $0.momentFermeture = .aussitot }
        try mt.barres.cliquerMilieu(en: logo(mt, "A", f12, bureau: 1))
        XCTAssertEqual(mt.actions.fermees.map(\.id), [12])
        XCTAssertEqual(try calques(mt, 0).opacite(de: 12), 1, "aucune transparence")
        XCTAssertFalse(mt.barres.fermetures.aSuivre)
    }
}
