import XCTest
@testable import TopDock

/// Le « + » pendant le survol de l'étagère et des pastilles d'un autre écran, qui ne sont pas des bureaux de la
/// rangée. La souris sortie des pastilles mais encore dans la fenêtre de la barre (sous la bande, à côté de la
/// pastille descendue par la loupe), le « + » s'efface et la sortie est vérifiée toutes les 100 ms ; revenue sur
/// l'une d'elles, cette vérification s'arrête et le « + » revient, comme sur la pastille d'un bureau. Sinon elle
/// continuait tant que la souris restait sur l'étagère, et effaçait le « + » chaque fois que la souris passait sur
/// la partie descendue de l'étagère, sous la bande : il disparaissait et réapparaissait sans raison visible.
@MainActor
final class PlusSurLEtagereTests: XCTestCase {
    private let source = AppsOuvertesFactices()
    private let donnees = DonneesApps()
    private let gestion = GestionBureauxFactice()

    /// Deux écrans, B à gauche de A ; sur A, quatre bureaux et une étagère ; les pastilles de B se révèlent au
    /// survol, qui ne change pas de bureau (« clic seulement »). Posé avec « Réduire les animations » (rien ne glisse)
    /// ; les animations sont rendues ensuite
    /// (`animer`), pour que la fenêtre garde son cadre quand la loupe se referme, comme sans ce réglage.
    private func monter() -> (Montage, AttenteFactice) {
        let attente = AttenteFactice()
        let mt = Montage(
            autresEcrans: [Fabrique.ecran("A", x: 0, largeur: 2560), Fabrique.ecran("B", x: -1920)],
            bureaux: [Fabrique.bureaux("A", [1, 5, 6, 7], actif: 1), Fabrique.bureaux("B", [38, 9], actif: 9)],
            attente: attente,
            gestionBureaux: gestion,
            apps: donnees,
            appsOuvertes: source
        )
        gestion.espaces = mt.espaces
        mt.apparence.animationsReduites = true
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 2560, finMenus: 489, debutIcones: 840)
        mt.index.fenetresParBureau = [
            1: (10 ..< 13).map { Fenetre(id: CGWindowID($0), pid: pid_t($0), bundle: "app.\($0)") },
            6: [Fenetre(id: 20, pid: 10, bundle: "app.10")],
            38: [Fenetre(id: 30, pid: 11, bundle: "app.11")],
            9: [Fenetre(id: 31, pid: 12, bundle: "app.12")],
        ]
        source.apps = (10 ..< 13).map { AppOuverte(bundle: "app.\($0)", pid: pid_t($0)) }
            + (40 ..< 46).map { AppOuverte(bundle: "etagere.\($0)", pid: pid_t($0)) }
        var reglages = mt.barres.reglages
        reglages.appsSansFenetre = .ouvertes
        reglages.porteeBureaux = .unifie
        reglages.autresEcransAuSurvol = true
        // Le survol ne change pas de bureau : la pastille d'un autre écran ne le visite pas.
        reglages.survol = .clicSeulement
        mt.barres.reglages = reglages
        mt.barres.operationsBureaux.signaler = { XCTFail("échec signalé : \($0.texte)") }
        mt.barres.operationsBureaux.annoncer = { _ in }
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return (mt, attente)
    }

    private func vue(_ mt: Montage) throws -> BarreVue {
        try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
    }

    /// La souris à `x` (écran), `y` points sous le haut de la fenêtre de la barre de A, montrée à sa vue.
    private func poser(_ mt: Montage, x: CGFloat, y: CGFloat) throws {
        let fenetre = try XCTUnwrap(mt.barres.barres["A"]?.panel.frame)
        mt.ecrans.souris = CGPoint(x: x, y: fenetre.maxY - y)
        try vue(mt).suivre(point: NSPoint(x: x - fenetre.minX, y: y))
    }

    /// Milieu (écran) de la zone de survol de la pastille de A qui vérifie `critere`, telle que la vue la voit.
    private func milieu(_ mt: Montage, _ critere: (ContenuPastille) -> Bool) throws -> (index: Int, x: CGFloat) {
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let index = try XCTUnwrap(barre.contenus.firstIndex(where: critere))
        let zone = try XCTUnwrap(barre.panel.vue.zonesVisees[safe: index])
        return (index, barre.panel.frame.minX + (zone.lowerBound + zone.upperBound) / 2)
    }

    /// Survol commencé sur l'étagère, jusqu'à l'apparition du « + » ; puis les animations rendues.
    private func survolerLEtagere(_ mt: Montage, _ attente: AttenteFactice) async throws {
        let bande = try vue(mt).hauteurBarre / 2
        try poser(mt, x: milieu(mt) { $0.etagere }.x, y: bande)
        await attente.avancer(OutilsBureaux.delaiAjoutParDefaut)
        mt.barres.finirGlissement("A")
        // Barre étendue : l'étagère a pu glisser, la souris est reposée sur elle.
        try poser(mt, x: milieu(mt) { $0.etagere }.x, y: bande)
        let vue = try vue(mt)
        XCTAssertNotNil(mt.barres.survol, "survol commencé sur l'étagère")
        XCTAssertTrue(vue.boutonAjout.visible, "le « + » est apparu")
        XCTAssertFalse(vue.boutonAjout.estompe)
        mt.apparence.animationsReduites = false
        vue.ressorts.animationsReduites = false
    }

    /// La souris descend de la pastille `index` (à `x`) jusqu'à la quitter, encore dans la fenêtre de la barre :
    /// le « + » s'efface, la sortie est vérifiée.
    private func sortirParDessous(_ mt: Montage, x: CGFloat, index: Int) throws {
        let vue = try vue(mt)
        XCTAssertEqual(vue.survolee, index, "la souris part de la pastille")
        let fenetre = try XCTUnwrap(mt.barres.barres["A"]?.panel.frame)
        var y = vue.hauteurBarre / 2
        while vue.pastille(a: NSPoint(x: x - fenetre.minX, y: y)) == index, y < fenetre.height - 2 {
            y += 1
        }
        XCTAssertNil(vue.pastille(a: NSPoint(x: x - fenetre.minX, y: y)), "sous la pastille, sur aucune autre")
        try poser(mt, x: x, y: y)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertTrue(BarresController.contient(barre.panel.frame, mt.ecrans.souris), "encore dans la fenêtre")
        XCTAssertNil(vue.survolee)
        XCTAssertNotNil(mt.barres.survol, "le survol continue")
        XCTAssertNotNil(mt.barres.verificationSortie, "la sortie est vérifiée")
        XCTAssertTrue(vue.boutonAjout.estompe, "le « + » s'efface hors de la barre")
    }

    /// Revenue sur la pastille `index` : la vérification s'arrête et le « + » revient aussitôt ; puis la souris
    /// sur sa partie descendue, sous la bande, plus longtemps qu'une vérification : le « + » reste.
    private func revenir(_ mt: Montage, x: CGFloat, index: Int) async throws {
        let vue = try vue(mt)
        try poser(mt, x: x, y: vue.hauteurBarre / 2)
        XCTAssertEqual(vue.survolee, index, "de retour sur la pastille")
        XCTAssertNil(mt.barres.verificationSortie, "plus de sortie à vérifier")
        XCTAssertFalse(vue.boutonAjout.estompe, "le « + » revient aussitôt")
        XCTAssertEqual(vue.boutonAjout.fond.opacity, 1)

        try poser(mt, x: x, y: vue.hauteurBarre + 2)
        XCTAssertEqual(vue.survolee, index, "sa partie descendue, sous la bande, est encore sur elle")
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertFalse(BarresController.contient(barre.cadre, mt.ecrans.souris), "hors de la bande de la barre")
        // Plus qu'une vérification de la sortie (100 ms), en temps réel.
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertNotNil(mt.barres.survol)
        XCTAssertFalse(vue.boutonAjout.estompe, "le « + » ne s'efface pas tant que la souris est sur l'étagère")
        XCTAssertEqual(vue.boutonAjout.fond.opacity, 1)
    }

    func testRetourSurLEtagere_lePlusRevientEtNeClignotePlus() async throws {
        let (mt, attente) = monter()
        try await survolerLEtagere(mt, attente)
        let etagere = try milieu(mt) { $0.etagere }
        try sortirParDessous(mt, x: etagere.x, index: etagere.index)
        try await revenir(mt, x: etagere.x, index: etagere.index)
    }

    func testRetourSurLaPastilleDUnAutreEcran_lePlusRevient() async throws {
        let (mt, attente) = monter()
        try await survolerLEtagere(mt, attente)
        let bande = try vue(mt).hauteurBarre / 2
        try poser(mt, x: milieu(mt) { $0.ecranAutre == "B" }.x, y: bande)
        mt.barres.finirGlissement("A")
        // La loupe suit la souris : reposée au milieu de la pastille, telle que la barre est maintenant.
        let pastille = try milieu(mt) { $0.ecranAutre == "B" }
        try poser(mt, x: pastille.x, y: bande)
        try sortirParDessous(mt, x: pastille.x, index: pastille.index)
        try await revenir(mt, x: pastille.x, index: pastille.index)
    }
}
