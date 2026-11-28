import XCTest
@testable import TopDock

/// Clic tout en haut de la barre, souris collée au bord de l'écran : le bureau seul, jamais le logo dessous.
@MainActor
final class ClicBordHautTests: XCTestCase {
    private let attente = AttenteFactice()

    private func monter() -> Montage {
        let mt = Montage(attente: attente)
        mt.index.fenetresParBureau[1] = [Fenetre(id: 10, pid: 1, bundle: "a")]
        mt.index.fenetresParBureau[2] = [Fenetre(id: 20, pid: 2, bundle: "b")]
        mt.barres.rafraichir()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return mt
    }

    /// Abscisse du logo de `fenetre` dans la pastille `index` (coordonnées de la vue).
    private func abscisse(_ fenetre: CGWindowID, pastille index: Int, _ vue: BarreVue) throws -> CGFloat {
        let zone = try XCTUnwrap(vue.zonesPastilles[safe: index])
        let pas = stride(from: zone.minX, to: zone.maxX, by: 1)
        return try XCTUnwrap(pas.first { vue.fenetre(a: NSPoint(x: $0, y: 10), pastille: index) == fenetre })
    }

    func testBordHautDUnLogo_bureauSeulSansFenetreDevant() async throws {
        let mt = monter()
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        try vue.cliquer(a: NSPoint(x: abscisse(20, pastille: 1, vue), y: 0))
        XCTAssertEqual(mt.demandes, [2], "on va au bureau")
        XCTAssertNil(mt.barres.focusDiffere, "aucun focus donné ensuite")
        await attente.avancer(.milliseconds(500))
        XCTAssertTrue(mt.actions.premierPlan.isEmpty, "aucune fenêtre mise devant")
    }

    func testBordHautDUnLogoDuBureauCourant_visePasLeBureauParDefaut() async throws {
        let mt = monter()
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        try vue.cliquer(a: NSPoint(x: abscisse(10, pastille: 0, vue), y: 0))
        await attente.avancer(.milliseconds(200))
        XCTAssertEqual(mt.actions.premierPlan.map(\.id), [10], "sur le bureau courant, le logo garde son clic")
    }

    func testMargeCoupee_unAutreBureauRecoitLeClicOrdinaire() throws {
        let mt = monter()
        var reglages = mt.barres.reglages
        reglages.margeHautBureau = false
        mt.barres.reglages = reglages
        XCTAssertFalse(mt.barres.cliquerBordHaut(identifiant: "A", index: 1))
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        try vue.cliquer(a: NSPoint(x: abscisse(20, pastille: 1, vue), y: 0))
        XCTAssertEqual(mt.demandes, [2])
        XCTAssertNotNil(mt.barres.focusDiffere, "marge coupée : le clic ordinaire donne le focus au bureau")
    }

    func testMargeSurTousLesBureaux_leBureauCourantNeMetPasDevant() async throws {
        let mt = monter()
        var reglages = mt.barres.reglages
        reglages.margeHautSaufCourant = false
        mt.barres.reglages = reglages
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        try vue.cliquer(a: NSPoint(x: abscisse(10, pastille: 0, vue), y: 0))
        await attente.avancer(.milliseconds(500))
        XCTAssertTrue(mt.actions.premierPlan.isEmpty)
    }

    func testJusteSousLaBande_leLogoGardeSonClic() async throws {
        let mt = monter()
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        try vue.cliquer(a: NSPoint(x: abscisse(10, pastille: 0, vue), y: BarreVue.bandeBureauHaut))
        await attente.avancer(.milliseconds(200))
        XCTAssertEqual(mt.actions.premierPlan.map(\.id), [10])
    }

    func testFondDeLaPastilleSousLaBande_gardeSonFocus() throws {
        let mt = monter()
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let zone = vue.zonesPastilles[1]
        let libre = try XCTUnwrap(stride(from: zone.minX, to: zone.maxX, by: 1).first {
            let point = NSPoint(x: $0, y: 10)
            return vue.pastille(a: point) == 1 && vue.fenetre(a: point, pastille: 1) == nil
        })
        vue.cliquer(a: NSPoint(x: libre, y: 10))
        XCTAssertEqual(mt.demandes, [2])
        XCTAssertNotNil(mt.barres.focusDiffere, "le clic ordinaire donne le focus au bureau")
    }

    func testActionDeClicReglee_estRespectee() throws {
        let mt = monter()
        var reglages = mt.barres.reglages
        reglages.actionClicPastille = .rien
        mt.barres.reglages = reglages
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        try vue.cliquer(a: NSPoint(x: abscisse(20, pastille: 1, vue), y: 0))
        XCTAssertTrue(mt.demandes.isEmpty, "« Ne rien faire » vaut aussi en haut")
        XCTAssertTrue(mt.actions.premierPlan.isEmpty, "et le logo dessous n'est pas visé pour autant")
    }

    func testOptionClic_resteOrdinaire() async throws {
        let mt = monter()
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        mt.barres.geste.optionEvenement = true
        var reglages = mt.barres.reglages
        reglages.actionOptionClicLogo = .premierPlan
        mt.barres.reglages = reglages
        try vue.cliquer(a: NSPoint(x: abscisse(10, pastille: 0, vue), y: 0))
        await attente.avancer(.milliseconds(200))
        XCTAssertEqual(mt.actions.premierPlan.map(\.id), [10])
    }

    func testEcranAuDessus_leBordHautNEstPasUnBord() async throws {
        let mt = monter()
        var reglages = mt.barres.reglages
        reglages.margeHautSaufCourant = false
        mt.barres.reglages = reglages
        let dessus = Ecran(
            identifiant: "C",
            cadre: CGRect(x: 50000, y: 1080, width: 1920, height: 1080),
            cadreHaut: CGRect(x: 50000, y: -1080, width: 1920, height: 1080),
            hauteurBarreMenus: 24
        )
        mt.ecrans.ecrans.append(dessus)
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        try vue.cliquer(a: NSPoint(x: abscisse(10, pastille: 0, vue), y: 0))
        await attente.avancer(.milliseconds(200))
        XCTAssertEqual(mt.actions.premierPlan.map(\.id), [10], "la souris traverse ce bord : le logo reste visé")
    }

    func testEcranACote_neCompteQuePasAuDessus() {
        let ecran = Fabrique.ecran("A", x: 0)
        let dessus = Ecran(
            identifiant: "C",
            cadre: .zero,
            cadreHaut: CGRect(x: 1920, y: -1080, width: 1920, height: 1080),
            hauteurBarreMenus: 24
        )
        XCTAssertFalse(ecran.aUnEcranAuDessus(parmi: [ecran, Fabrique.ecran("B", x: 1920), dessus]))
    }

    func testPastilleDUnAutreEcran_sonBureauSansFenetreDevant() async throws {
        let mt = monter()
        mt.index.fenetresParBureau[7] = [Fenetre(id: 70, pid: 7, bundle: "d")]
        var reglages = mt.barres.reglages
        reglages.porteeBureaux = .unifie
        reglages.margeHautSaufCourant = false
        mt.barres.reglages = reglages
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let index = try XCTUnwrap(barre.contenus.firstIndex { $0.ecranAutre == "B" })
        try barre.panel.vue.cliquer(a: NSPoint(x: abscisse(70, pastille: index, barre.panel.vue), y: 0))
        await attente.avancer(.milliseconds(500))
        XCTAssertEqual(mt.bascule.demandes.last?.0, 7)
        XCTAssertEqual(mt.bascule.demandes.last?.1, "B")
        XCTAssertTrue(mt.actions.premierPlan.isEmpty)
    }

    func testEtagere_sesLogosRestentCliquables() throws {
        let donnees = DonneesApps()
        let source = AppsOuvertesFactices()
        let mt = Montage(apps: donnees, appsOuvertes: source)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.index.fenetresParBureau[1] = [Fenetre(id: 10, pid: 4, bundle: "app.a")]
        source.apps = [AppOuverte(bundle: "app.a", pid: 4), AppOuverte(bundle: "com.apple.mail", pid: 6)]
        var reglages = mt.barres.reglages
        reglages.appsSansFenetre = .ouvertesEtGardees
        mt.barres.reglages = reglages
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let index = try XCTUnwrap(barre.contenus.firstIndex(where: \.etagere))
        XCTAssertFalse(mt.barres.cliquerBordHaut(identifiant: "A", index: index))
    }

    func testCommandeClic_selectionneToujours() throws {
        let mt = monter()
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let origine = mt.barres.origineHaut(barre)
        let point = try CGPoint(x: origine.x + abscisse(20, pastille: 1, barre.panel.vue), y: origine.y)
        mt.barres.cliquerBarre(ClicIntercepte(bouton: .gauche, point: point, modificateurs: .commande))
        XCTAssertTrue(mt.barres.selectionActive)
        XCTAssertTrue(mt.demandes.isEmpty)
    }

    func testClicRendu_parLaBarre_auBordHaut() throws {
        let mt = monter()
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let origine = mt.barres.origineHaut(barre)
        let point = try CGPoint(x: origine.x + abscisse(20, pastille: 1, barre.panel.vue), y: origine.y)
        mt.barres.cliquerBarre(mt.barres.clicRetenu(point))
        XCTAssertEqual(mt.demandes, [2])
        XCTAssertNil(mt.barres.focusDiffere)
    }

    func testBordHautDUnLogo_seSaisitToujours() throws {
        let mt = monter()
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let origine = mt.barres.origineHaut(barre)
        let point = try CGPoint(x: origine.x + abscisse(10, pastille: 0, barre.panel.vue), y: origine.y)
        guard case let .logo(_, _, _, fenetre) = mt.barres.prise(en: point) else {
            return XCTFail("le glisser-déposer prend encore le logo")
        }
        XCTAssertEqual(fenetre.id, 10)
    }
}
