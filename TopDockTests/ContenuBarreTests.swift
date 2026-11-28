import XCTest
@testable import TopDock

/// Contenu de la barre : bureaux montrés (dont les autres révélés au survol), icônes du bureau courant
/// seulement, bouton « + » optionnel.
@MainActor
final class ContenuBarreTests: XCTestCase {
    private let parametres = ParametresMiseEnPage.standard

    private func monter(attente: AttenteFactice? = nil, gestion: GestionBureauxFactice? = nil) -> Montage {
        let montage = Montage(
            bureaux: [Fabrique.bureaux("A", [1, 2, 3], actif: 2), Fabrique.bureaux("B", [7, 8], actif: 7)],
            attente: attente,
            gestionBureaux: gestion
        )
        gestion?.espaces = montage.espaces
        montage.barres.operationsBureaux.signaler = { XCTFail("échec signalé : \($0.texte)") }
        montage.barres.operationsBureaux.annoncer = { _ in }
        montage.index.fenetresParBureau[1] = [Fenetre(id: 10, pid: 1, bundle: "a")]
        montage.index.fenetresParBureau[2] = [
            Fenetre(id: 20, pid: 2, bundle: "b"),
            Fenetre(id: 21, pid: 3, bundle: "c"),
        ]
        montage.index.fenetresParBureau[3] = [Fenetre(id: 30, pid: 4, bundle: "d")]
        montage.barres.rafraichir()
        addTeardownBlock { @MainActor in montage.barres.masquer() }
        return montage
    }

    private func changer(_ mt: Montage, _ modifier: (inout Reglages) -> Void) {
        var reglages = mt.barres.reglages
        modifier(&reglages)
        mt.barres.reglages = reglages
    }

    // MARK: Disposition pure

    func testReveler_laPastilleCouranteGardeSaPlaceEtSesLogos() throws {
        let place = PlaceBarre(largeurEcran: 2560, finMenus: 400, debutIcones: 600)
        let seule = try XCTUnwrap(parametres.disposer(logos: [2], place: place))
        let revelee = try XCTUnwrap(parametres.reveler(seule, logos: [1, 2, 0], rang: 1, largeurEcran: 2560))
        XCTAssertEqual(revelee.pastilles.count, 3)
        XCTAssertEqual(revelee.x + revelee.pastilles[1].x, seule.x + seule.pastilles[0].x, "même bord gauche")
        XCTAssertEqual(revelee.pastilles[1].largeur, seule.pastilles[0].largeur)
        XCTAssertEqual(revelee.pastilles[1].logos, seule.pastilles[0].logos, "logos immobiles sous la souris")
        XCTAssertEqual(revelee.pastilles[0].largeur, parametres.largeurPourLogos(1))
        XCTAssertEqual(revelee.pastilles[2].largeur, parametres.largeurPourLogos(0))
        XCTAssertNil(revelee.boutonAjout)
    }

    func testReveler_sansPlaceDUnCote_rien() throws {
        let place = PlaceBarre(largeurEcran: 300, finMenus: 0, debutIcones: 0)
        let seule = try XCTUnwrap(parametres.disposer(logos: [1], place: place))
        XCTAssertNil(parametres.reveler(seule, logos: Array(repeating: 1, count: 12), rang: 6, largeurEcran: 300))
        XCTAssertNil(parametres.reveler(seule, logos: [1], rang: 0, largeurEcran: 300), "rien à révéler")
    }

    // MARK: Barres

    func testIconesDuBureauCourantSeulement_lesAutresPastillesSansLogos() {
        let mt = monter()
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.map(\.fenetres.count), [1, 2, 1])
        changer(mt) { $0.iconesDe = .bureauCourant }
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.map(\.fenetres.count), [0, 2, 0])
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.map(\.numero), [1, 2, 3], "toutes les pastilles")
    }

    func testCourantPuisTousAuSurvol_revelesSansBougerLaPastilleCourante() throws {
        let mt = monter()
        changer(mt) { $0.bureauxMontres = .courantPuisTousAuSurvol }
        let seule = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(seule.contenus.map(\.bureau), [2], "hors survol : le bureau courant seul")
        let disposition = try XCTUnwrap(seule.disposition)
        let bordAvant = seule.cadre.minX + disposition.pastilles[0].x
        let logosAvant = disposition.pastilles[0].logos.positions

        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 0)
        let revelee = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(revelee.contenus.map(\.bureau), [1, 2, 3])
        let etendue = try XCTUnwrap(revelee.disposition)
        XCTAssertEqual(revelee.cadre.minX + etendue.pastilles[1].x, bordAvant, "pastille courante immobile")
        XCTAssertEqual(etendue.pastilles[1].logos.positions, logosAvant, "icônes immobiles sous la souris")
        XCTAssertEqual(mt.demandes.last, 2, "toujours sur le bureau courant")

        mt.sourisAilleurs()
        mt.barres.quitterPastille()
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.map(\.bureau), [2], "repliée à la sortie")
    }

    func testClicSeulement_toutSeReveleSansChangerDeBureau() throws {
        let mt = monter()
        changer(mt) {
            $0.bureauxMontres = .courantPuisTousAuSurvol
            $0.survol = .clicSeulement
        }
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.map(\.bureau), [2])

        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 0)
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.map(\.bureau), [1, 2, 3], "les autres bureaux au survol")
        XCTAssertTrue(mt.demandes.isEmpty, "on reste sur le bureau affiché")

        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertTrue(mt.demandes.isEmpty, "même en passant sur une autre pastille")
        XCTAssertEqual(mt.barres.survol?.vu, 2)

        mt.sourisAilleurs()
        mt.barres.quitterPastille()
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.map(\.bureau), [2], "repliée à la sortie")
    }

    func testClicSeulement_sortieSansRetourAuBureauDeDepart() throws {
        let mt = monter()
        changer(mt) { $0.survol = .clicSeulement }
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 0)

        // Bureau changé au clavier, souris sur la barre.
        mt.espaces.ecrans = [Fabrique.bureaux("A", [1, 2, 3], actif: 3), Fabrique.bureaux("B", [7, 8], actif: 7)]
        mt.barres.rafraichir()
        XCTAssertEqual(mt.barres.survol?.origine, 3, "le bureau affiché est suivi")

        mt.sourisAilleurs()
        mt.barres.quitterPastille()
        XCTAssertTrue(mt.demandes.isEmpty, "macOS n'est pas renvoyé sur le bureau de départ")
    }

    func testClicSeulement_logosCoupesEnEntierAuSurvol() throws {
        let mt = monter()
        changer(mt) { $0.survol = .clicSeulement }
        mt.index.fenetresParBureau[1] = (0 ..< 40).map { Fenetre(id: 100 + $0, pid: 1, bundle: "a") }
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 800, debutIcones: 800)
        mt.barres.rafraichir(force: true)
        let repos = try XCTUnwrap(mt.barres.barres["A"]?.disposition)
        XCTAssertGreaterThan(repos.pastilles[0].logos.reste, 0, "des logos sont coupés au repos")

        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 0)
        let etendue = try XCTUnwrap(mt.barres.barres["A"]?.disposition)
        XCTAssertGreaterThan(etendue.pastilles[0].largeur, repos.pastilles[0].largeur)
    }

    func testBoutonAjoutCoupe_pasDeBoutonAuSurvol() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente: attente, gestion: GestionBureauxFactice())
        changer(mt) { $0.boutonAjout = false }
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 0)
        await attente.avancer(.milliseconds(300))
        XCTAssertNil(mt.barres.barres["A"]?.disposition?.boutonAjout)
        XCTAssertFalse(try XCTUnwrap(mt.barres.barres["A"]).panel.vue.boutonAjout.visible)
    }

    func testMigration_bureauCourantSeulDUneVersionPrecedente() throws {
        let ancien = try JSONDecoder().decode(Reglages.self, from: Data(#"{"bureauCourantSeul":true}"#.utf8))
        XCTAssertEqual(ancien.bureauxMontres, .courant)
        let nouveau = try JSONDecoder().decode(
            Reglages.self,
            from: Data(#"{"bureauCourantSeul":true,"bureauxMontres":"courantPuisTousAuSurvol"}"#.utf8)
        )
        XCTAssertEqual(nouveau.bureauxMontres, .courantPuisTousAuSurvol, "la nouvelle clé l'emporte")
        let vide = try JSONDecoder().decode(Reglages.self, from: Data("{}".utf8))
        XCTAssertEqual(vide.bureauxMontres, .tous)
        XCTAssertTrue(vide.boutonAjout)
        XCTAssertEqual(vide.iconesDe, .tousLesBureaux)
    }

    // MARK: Icônes seules

    func testIconesSeules_uneRangeeSansNumeroAvecLesFenetresDeTousLesBureaux() {
        let mt = monter()
        changer(mt) { $0.contenu = .iconesSeules }
        let contenus = mt.barres.barres["A"]?.contenus ?? []
        XCTAssertEqual(contenus.count, 1, "une seule rangée")
        XCTAssertEqual(contenus.first?.numero, 0, "sans numéro")
        XCTAssertEqual(contenus.first?.bureau, 2, "rattachée au bureau affiché")
        XCTAssertEqual(contenus.first?.fenetres.map(\.id), [20, 21, 10, 30], "le bureau affiché d'abord")
        changer(mt) { $0.iconesDe = .bureauCourant }
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.first?.fenetres.map(\.id), [20, 21])
        XCTAssertTrue(mt.barres.reglages.logosAffiches)
        XCTAssertFalse(mt.barres.reglages.bureauxAffiches)
    }

    func testIconesSeules_clicSurUneFenetreDUnAutreBureau_yVa() {
        let mt = monter()
        changer(mt) { $0.contenu = .iconesSeules }
        mt.barres.cliquerLogo(identifiant: "A", index: 0, fenetre: 30)
        XCTAssertEqual(mt.demandes.last, 3, "le bureau de la fenêtre")
    }

    func testSansNumero_logosPresDuBord() {
        var sans = parametres
        sans.sansNumero = true
        XCTAssertEqual(sans.largeurPourLogos(2), parametres.largeurPourLogos(2) - 18)
        XCTAssertEqual(sans.disposerLogos(1, largeurPastille: 100).positions.first.map { $0 >= 6 }, true)
        var reglages = Reglages.standard
        reglages.contenu = .iconesSeules
        XCTAssertTrue(reglages.parametres.sansNumero)
    }

    func testInterrupteursDuContenu() {
        var reglages = Reglages.standard
        reglages.logosAffiches = false
        XCTAssertEqual(reglages.contenu, .bureauxSeuls)
        reglages.bureauxAffiches = false
        XCTAssertEqual(reglages.contenu, .iconesSeules, "couper les bureaux montre les icônes")
        reglages.bureauxAffiches = true
        XCTAssertEqual(reglages.contenu, .bureauxEtIcones)
        let ancien = try? JSONDecoder().decode(Reglages.self, from: Data(#"{"logosAffiches":false}"#.utf8))
        XCTAssertEqual(ancien?.contenu, .bureauxSeuls, "réglage d'un ancien format")
    }
}
