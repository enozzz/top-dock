import XCTest
@testable import TopDock

/// Clic du milieu par défaut : il ferme, comme sur un onglet. Une fenêtre par clic (celle que montre une icône
/// réunie, ou la miniature visée), un bureau seulement s'il n'a aucune icône.
@MainActor
final class ClicMilieuTests: BancGeste {
    private var bips = 0

    private func monterBureaux() -> (Montage, GestionBureauxFactice) {
        let gestion = GestionBureauxFactice()
        let mt = monter(gestion: gestion)
        gestion.espaces = mt.espaces
        mt.barres.operationsBureaux.signaler = { XCTFail("échec signalé : \($0.texte)") }
        mt.barres.operationsBureaux.annoncer = { _ in }
        mt.barres.geste.bip = { [unowned self] in bips += 1 }
        return (mt, gestion)
    }

    func testLogoDuBureauAffiche_fermeSaFenetreSurPlace() throws {
        let mt = monter()
        try mt.barres.cliquerMilieu(en: logo(mt, "A", f12, bureau: 1))
        XCTAssertEqual(mt.actions.fermees.map(\.id), [12])
        XCTAssertTrue(rangement.demandes.isEmpty, "sans changer de bureau")
        XCTAssertTrue(mt.demandes.isEmpty)
    }

    func testLogoDUnAutreBureau_fermeSurCeBureauPuisRevient() async throws {
        let mt = monter()
        try mt.barres.cliquerMilieu(en: logo(mt, "A", f20, bureau: 2))
        await finRangement(mt)
        XCTAssertEqual(rangement.demandes, [.fermer([f20], bureau: 2, ecran: "A", retour: 1)])
        XCTAssertTrue(mt.actions.fermees.isEmpty, "macOS ne la voit pas d'ici : rien de fermé à l'aveugle")
    }

    func testIconeReunie_fermeSeulementLaFenetreQuElleMontre() throws {
        let mt = monter()
        var reglages = mt.barres.reglages
        reglages.regrouperParApp = true
        mt.barres.reglages = reglages
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.first?.reunies[10]?.map(\.id), [10, 11])
        try mt.barres.cliquerMilieu(en: logo(mt, "A", f10, bureau: 1))
        XCTAssertEqual(mt.actions.fermees.map(\.id), [10], "une fenêtre par clic, comme un onglet")
    }

    /// La fenêtre montrée d'une icône réunie fermée, souris sur la barre : la suivante prend sa place, l'icône
    /// reste et rien ne glisse sous la souris (un second clic ferme une fenêtre de la même app).
    func testIconeReunie_laSuivantePrendLaPlace_sourisSurLaBarre() throws {
        let f13 = Fenetre(id: 13, pid: 4, bundle: "app.a")
        let mt = monter()
        mt.index.fenetresParBureau[1] = [f10, f11, f12, f13]
        var reglages = mt.barres.reglages
        reglages.regrouperParApp = true
        mt.barres.reglages = reglages
        mt.barres.rafraichir(force: true)
        let avant = try XCTUnwrap(mt.barres.barres["A"]?.contenus.first)
        XCTAssertEqual(avant.fenetres.map(\.id), [10, 12])
        try mt.sourisSurLaBarre("A")
        mt.index.fenetresParBureau[1] = [f11, f12, f13]
        mt.barres.rafraichir(deFond: true)
        let apres = try XCTUnwrap(mt.barres.barres["A"]?.contenus.first)
        XCTAssertEqual(apres.fenetres.map(\.id), [11, 12], "même rang, même nombre de logos")
        XCTAssertEqual(apres.reunies[11]?.map(\.id), [11, 13])
        XCTAssertNil(apres.reunies[10])
        mt.index.fenetresParBureau[1] = [f12, f13]
        mt.barres.rafraichir(deFond: true)
        let seule = try XCTUnwrap(mt.barres.barres["A"]?.contenus.first)
        XCTAssertEqual(seule.fenetres.map(\.id), [13, 12])
        XCTAssertTrue(seule.reunies.isEmpty, "seule, elle n'est plus réunie")
    }

    func testLogoDUnAutreEcran_fermeCommeSaMiniature() throws {
        let f70 = Fenetre(id: 70, pid: 7, bundle: "app.d")
        let mt = monter()
        mt.index.fenetresParBureau[7] = [f70]
        var reglages = mt.barres.reglages
        reglages.porteeBureaux = .unifie
        mt.barres.reglages = reglages
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(mt.barres.barres["A"]?.contenus[safe: 3]?.ecranAutre, "B")
        try mt.barres.cliquerMilieu(en: logo(mt, "A", f70, bureau: 7))
        XCTAssertEqual(mt.actions.fermees.map(\.id), [70], "affichée sur son écran : fermée sur place")
    }

    /// Fenêtre sur tous les bureaux (l'index la range sur chacun) : fermée sur le bureau affiché, où
    /// l'accessibilité la voit déjà, sans détour par le bureau de la pastille.
    func testFenetreSurTousLesBureaux_fermeeSurLeBureauAffiche() {
        let f40 = Fenetre(id: 40, pid: 8, bundle: "app.e")
        let mt = monter()
        mt.index.fenetresParBureau = [1: [f10, f11, f12, f40], 2: [f20, f40], 3: [f40]]
        mt.barres.rafraichir(force: true)
        mt.barres.fermerFenetres([f40], bureau: 2)
        XCTAssertEqual(mt.actions.fermees.map(\.id), [40])
        XCTAssertTrue(rangement.demandes.isEmpty, "sans changer de bureau")
    }

    func testReglageRien_rienNeSePasse() throws {
        let mt = monter()
        var reglages = mt.barres.reglages
        reglages.actionClicMilieuLogo = .rien
        reglages.actionClicMilieuPastille = .rien
        mt.barres.reglages = reglages
        try mt.barres.cliquerMilieu(en: logo(mt, "A", f12, bureau: 1))
        try mt.barres.cliquerMilieu(en: pastille(mt, "A", 2))
        XCTAssertTrue(mt.actions.fermees.isEmpty)
        XCTAssertFalse(mt.barres.operationEnCours)
    }

    func testPastilleSansIcone_bureauFerme() async throws {
        let (mt, gestion) = monterBureaux()
        try mt.barres.cliquerMilieu(en: pastille(mt, "A", 2))
        await attendreQue("bureau fermé") { !gestion.fermetures.isEmpty }
        XCTAssertEqual(gestion.fermetures, [.init(rang: 2, nombre: 3, ecran: "A")])
    }

    func testPastilleAvecDesIcones_rienNeSePasse() throws {
        let (mt, gestion) = monterBureaux()
        try mt.barres.cliquerMilieu(en: pastille(mt, "A", 0))
        try mt.barres.cliquerMilieu(en: pastille(mt, "A", 1))
        XCTAssertFalse(mt.barres.operationEnCours)
        XCTAssertTrue(gestion.fermetures.isEmpty)
        XCTAssertTrue(mt.demandes.isEmpty, "pas même un changement de bureau")
        XCTAssertEqual(bips, 0, "rien, sans un bruit")
    }

    func testPastilleAvecUneFenetreReduiteNonMontree_rienNeSePasse() throws {
        let (mt, gestion) = monterBureaux()
        var reglages = mt.barres.reglages
        reglages.fenetresReduites = false
        mt.barres.reglages = reglages
        mt.index.fenetresReduites = [3: [Fenetre(id: 30, pid: 7, bundle: "app.d")]]
        mt.barres.rafraichir(force: true)
        try mt.barres.cliquerMilieu(en: pastille(mt, "A", 2))
        XCTAssertFalse(mt.barres.operationEnCours)
        XCTAssertTrue(gestion.fermetures.isEmpty, "une fenêtre réduite y vit encore")
        XCTAssertEqual(bips, 1, "pastille sans icône mais bureau pas vide : le clic ne passe pas pour perdu")
    }

    func testPendantUneOperation_sonDAlerte() throws {
        let (mt, gestion) = monterBureaux()
        rangement.immediat = false
        lancerFermeture(mt)
        try mt.barres.cliquerMilieu(en: pastille(mt, "A", 2))
        XCTAssertTrue(gestion.fermetures.isEmpty)
        XCTAssertEqual(bips, 1)
        rangement.finir()
    }

    func testDernierBureauDeLEcran_rienNeSePasse() throws {
        let (mt, gestion) = monterBureaux()
        mt.espaces.ecrans = [Fabrique.bureaux("A", [3], actif: 3), Fabrique.bureaux("B", [7, 8], actif: 7)]
        mt.barres.rafraichir(force: true)
        try mt.barres.cliquerMilieu(en: pastille(mt, "A", 0))
        XCTAssertFalse(mt.barres.operationEnCours)
        XCTAssertTrue(gestion.fermetures.isEmpty)
        XCTAssertEqual(bips, 1)
    }

    /// Bouton gauche tenu sur un logo : un clic du milieu ne ferme rien sous le geste.
    func testPendantUnAppuiGauche_rien() throws {
        let mt = monter()
        let point = try logo(mt, "A", f12, bureau: 1)
        XCTAssertTrue(interception.simuler(.appui(.gauche), en: point))
        mt.barres.cliquerMilieu(en: point)
        XCTAssertTrue(mt.actions.fermees.isEmpty)
        _ = interception.simuler(.relache(.gauche), en: point)
        mt.barres.cliquerMilieu(en: point)
        XCTAssertEqual(mt.actions.fermees.map(\.id), [12])
    }
}

/// Clic du milieu sur une miniature des aperçus : l'action du logo, sur la fenêtre visée.
@MainActor
final class ClicMilieuApercusTests: XCTestCase {
    private let rangement = RangementFactice()

    private func monter() -> MontageApercus {
        let montage = MontageApercus(depot: DependancesDepot(rangement: rangement, echap: EchapFactice()))
        addTeardownBlock { @MainActor in montage.barres.masquer() }
        return montage
    }

    private func cliquerMilieu(_ mt: MontageApercus, rang: Int) throws {
        let cellule = try XCTUnwrap(mt.apercus?.panel.vue.disposition?.cellules[rang])
        mt.apercus?.panel.vue.cliquerMilieu(a: NSPoint(x: cellule.midX, y: cellule.midY))
    }

    func testMiniature_fermeCetteFenetre_etLesAperçusRestent() throws {
        let mt = monter()
        mt.regler { $0.momentFermeture = .aussitot }
        try mt.survolerLogo()
        mt.espaces.afficher(2, ecran: "A")
        let visee = try XCTUnwrap(mt.apercus?.elements[safe: 1]?.fenetre.id)
        try cliquerMilieu(mt, rang: 1)
        XCTAssertEqual(mt.actions.fermees.map(\.id), [visee])
        XCTAssertEqual(mt.apercus?.ouvert, true, "on peut en fermer une autre aussitôt")
        XCTAssertTrue(mt.actions.premierPlan.isEmpty)
    }

    /// Fenêtre d'un bureau pas encore affiché (« clic seulement », bureaux côte à côte) : les aperçus se ferment
    /// et la fermeture passe par son bureau, puis revient au bureau de départ.
    func testMiniatureDUnBureauNonAffiche_aperçusFermesPuisRangement() async throws {
        let mt = monter()
        mt.regler { $0.momentFermeture = .aussitot }
        try mt.survolerLogo()
        let visee = try XCTUnwrap(mt.apercus?.elements[safe: 1]?.fenetre)
        try cliquerMilieu(mt, rang: 1)
        XCTAssertEqual(mt.apercus?.ouvert, false, "rien ne s'y visite pendant que l'écran change de bureau")
        await attendreQue("rangement fini") { !mt.barres.operationEnCours }
        XCTAssertEqual(rangement.demandes, [.fermer([visee], bureau: 2, ecran: "A", retour: 1)])
        XCTAssertTrue(mt.actions.fermees.isEmpty)
    }

    func testReglagePremierPlan_vautUnClic() async throws {
        let mt = monter()
        mt.regler { $0.actionClicMilieuLogo = .premierPlan }
        try mt.survolerLogo()
        try cliquerMilieu(mt, rang: 1)
        XCTAssertEqual(mt.apercus?.ouvert, false)
        await attendreQue("premier plan") { mt.actions.premierPlan.map(\.id) == [11] }
        XCTAssertTrue(mt.actions.fermees.isEmpty)
    }
}
