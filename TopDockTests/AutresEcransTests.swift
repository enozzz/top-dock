import XCTest
@testable import TopDock

/// Multi-écran par fonction : bureaux unifiés, icônes seules unifiées, étagère sur l'écran principal.
@MainActor
final class AutresEcransTests: XCTestCase {
    private let parametres = ParametresMiseEnPage.standard

    func testAjouterPastilles_toutesPuisRetreciesPuisCellesDeLaFin() throws {
        let large = PlaceBarre(largeurEcran: 2560, finMenus: 400, debutIcones: 600)
        let base = try XCTUnwrap(parametres.disposer(logos: [2, 1], place: large))
        let (toutes, nombre) = parametres.ajouterPastilles(base, logos: [1, 3], place: large)
        XCTAssertEqual(nombre, 2)
        XCTAssertEqual(Array(toutes.pastilles.prefix(2)), base.pastilles, "celles de l'écran ne bougent pas")
        XCTAssertEqual(toutes.pastilles[3].largeur, parametres.largeurPourLogos(3))

        let juste = base.largeur + 2 * base.marge + parametres.ecartPastilles + parametres.largeurMinPastille + 2
        let etroite = PlaceBarre(largeurEcran: juste, finMenus: 0, debutIcones: 0)
        let base2 = try XCTUnwrap(parametres.disposer(logos: [2, 1], place: etroite))
        let (une, seule) = parametres.ajouterPastilles(base2, logos: [4, 4, 4], place: etroite)
        XCTAssertEqual(seule, 1, "les dernières ne tiennent pas")
        XCTAssertEqual(une.pastilles.count, 3)
        XCTAssertLessThanOrEqual(une.x + une.largeur, juste - base2.marge)
    }

    private func monter(_ modifier: (inout Reglages) -> Void, ecrans: [Ecran]? = nil) -> Montage {
        let mt = Montage(autresEcrans: ecrans)
        mt.index.fenetresParBureau = [
            1: [Fenetre(id: 10, pid: 4, bundle: "a")],
            7: [Fenetre(id: 70, pid: 7, bundle: "d")],
        ]
        var reglages = mt.barres.reglages
        modifier(&reglages)
        mt.barres.reglages = reglages
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return mt
    }

    func testBureauxUnifies_pastillesDeLAutreEcran_cliquables() throws {
        let mt = monter { $0.porteeBureaux = .unifie }
        let contenus = try XCTUnwrap(mt.barres.barres["A"]?.contenus)
        XCTAssertEqual(contenus.map(\.bureau), [1, 2, 3, 7, 8])
        XCTAssertEqual(contenus[3].ecranAutre, "B")
        XCTAssertEqual(contenus[3].libelle, "2·1")
        XCTAssertFalse(mt.barres.descriptionPastilles().contains { $0.hasPrefix("A ") && $0.contains("bureau 7") })
        mt.barres.cliquer(identifiant: "A", index: 3)
        XCTAssertEqual(mt.bascule.demandes.last?.0, 7)
        XCTAssertEqual(mt.bascule.demandes.last?.1, "B")
        var reglages = mt.barres.reglages
        XCTAssertTrue(reglages.importanceActive.contains(.ecransAutres))
        reglages.porteeBureaux = .parEcran
        mt.barres.reglages = reglages
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.map(\.bureau), [1, 2, 3])
    }

    /// Le séparateur des pastilles d'un autre écran suit le bord gauche de la première, poussée par la loupe :
    /// reposé avec les couleurs à sa place du repos, il passait sous la forme de la pastille et disparaissait.
    func testSeparateurDesAutresEcrans_suitLaPastillePousseeParLaLoupe() throws {
        let mt = monter {
            $0.porteeBureaux = .unifie
            $0.extensionAuSurvol = false
        }
        mt.barres.finirGlissement("A")
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        try mt.sourisSurLaBarre("A")
        let logo = try XCTUnwrap(vue.cadreReposLogo(10, bureau: 1))
        vue.suivre(point: CGPoint(x: logo.midX, y: 12))
        XCTAssertTrue(vue.loupeActive)
        let calques = try XCTUnwrap(vue.calques(du: 7))
        let decalage = try XCTUnwrap(calques.etendue?.decalage)
        XCTAssertGreaterThan(decalage, 0, "poussée par la loupe")
        mt.barres.colorer()
        let trait = try XCTUnwrap(calques.fond.sublayers?.first { $0.name == BarreVue.nomSeparateurEtagere })
        XCTAssertEqual(trait.frame.minX, decalage, accuracy: 0.01, "au bord gauche affiché de la pastille")
    }

    func testSurvolPastilleAutreEcran_montreLeBureauSurSonEcran_puisRevient() throws {
        let mt = monter { $0.porteeBureaux = .unifie }
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 4)
        XCTAssertEqual(mt.bascule.demandes.last?.0, 8)
        XCTAssertEqual(mt.bascule.demandes.last?.1, "B", "sur l'écran du bureau, pas celui de la souris")
        XCTAssertTrue(mt.barres.enVisite, "l'app où l'on écrit garde la frappe")
        mt.sourisAilleurs()
        mt.barres.sortir()
        XCTAssertEqual(mt.bascule.demandes.last?.0, 7, "retour au bureau de départ de cet écran")
        XCTAssertEqual(mt.bascule.demandes.last?.1, "B")
        XCTAssertNil(mt.barres.visiteAutreEcran)
    }

    func testSurvolPastilleAutreEcran_laPastilleDeLaBarreRameneSonEcran() throws {
        let mt = monter { $0.porteeBureaux = .unifie }
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        XCTAssertEqual(mt.bascule.demandes.last?.0, 2)
        mt.barres.entrer(identifiant: "A", index: 4)
        XCTAssertTrue(mt.bascule.demandes.contains { $0.0 == 1 && $0.1 == "A" }, "A reprend son bureau")
        XCTAssertEqual(mt.bascule.demandes.last?.0, 8)
        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertTrue(mt.bascule.demandes.contains { $0.0 == 7 && $0.1 == "B" }, "B reprend le sien")
        XCTAssertEqual(mt.bascule.demandes.last?.0, 3)
        XCTAssertNil(mt.barres.visiteAutreEcran)
    }

    func testSurvolPastilleAutreEcran_unClicYReste() throws {
        let mt = monter { $0.porteeBureaux = .unifie }
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 4)
        mt.barres.cliquer(identifiant: "A", index: 4)
        let demandes = mt.bascule.demandes.count
        mt.sourisAilleurs()
        mt.barres.sortir()
        XCTAssertEqual(mt.bascule.demandes.count, demandes, "pas de retour")
    }

    func testSurvolPastilleAutreEcran_clicSeulement_neChangeRien() throws {
        let mt = monter {
            $0.porteeBureaux = .unifie
            $0.survol = .clicSeulement
        }
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 4)
        XCTAssertFalse(mt.bascule.demandes.contains { $0.1 == "B" })
    }

    // MARK: Mêmes icônes que sur leur écran

    private func pastille(_ mt: Montage, _ bureau: UInt64, dans ecran: String) -> ContenuPastille? {
        mt.barres.barres[ecran]?.contenus.first { $0.bureau == bureau && !$0.etagere }
    }

    func testPastilleAutreEcran_montreAussiSesFenetresReduites() throws {
        let mt = monter { $0.porteeBureaux = .unifie }
        mt.index.fenetresReduites[7] = [Fenetre(id: 71, pid: 8, bundle: "e")]
        mt.barres.rafraichir(force: true)
        let surSonEcran = try XCTUnwrap(pastille(mt, 7, dans: "B"))
        let ailleurs = try XCTUnwrap(pastille(mt, 7, dans: "A"))
        XCTAssertEqual(surSonEcran.fenetres.map(\.id), [70, 71])
        XCTAssertEqual(ailleurs.fenetres.map(\.id), [70, 71])
        XCTAssertEqual(ailleurs.reduites, [71], "avec la marque d'une fenêtre réduite")
    }

    func testPastilleAutreEcran_iconesDuBureauCourantSeul() {
        let mt = monter {
            $0.porteeBureaux = .unifie
            $0.iconesDe = .bureauCourant
        }
        mt.index.fenetresParBureau[8] = [Fenetre(id: 80, pid: 8, bundle: "e")]
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(pastille(mt, 7, dans: "A")?.fenetres.map(\.id), [70], "le bureau affiché de son écran")
        XCTAssertEqual(pastille(mt, 8, dans: "A")?.fenetres.map(\.id), [])
    }

    /// « Rester ici » : une fenêtre réduite se rouvre sur son bureau, son écran ne change pas de bureau.
    func testLogoReduitDUnAutreEcran_resterIci() {
        let mt = monter {
            $0.porteeBureaux = .unifie
            $0.rouvrirReduite = .resterIci
        }
        mt.index.fenetresReduites[8] = [Fenetre(id: 80, pid: 8, bundle: "e")]
        mt.barres.rafraichir(force: true)
        mt.barres.cliquerLogo(identifiant: "A", index: 4, fenetre: 80)
        XCTAssertEqual(mt.actions.rouvertes, [80])
        XCTAssertFalse(mt.bascule.demandes.contains { $0.1 == "B" })
    }

    func testIconesSeulesUnifiees_lesFenetresDesAutresEcrans() {
        let mt = monter {
            $0.contenu = .iconesSeules
            $0.porteeIconesSeules = .unifie
        }
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.first?.fenetres.map(\.id), [10, 70])
        mt.barres.cliquerLogo(identifiant: "A", index: 0, fenetre: 70)
        XCTAssertTrue(mt.bascule.demandes.contains { $0.0 == 7 && $0.1 == "B" }, "son bureau, sur son écran")
    }

    func testEtagereUnifiee_surLEcranPrincipalSeul() {
        let source = AppsOuvertesFactices()
        source.apps = [AppOuverte(bundle: "com.mail", pid: 9)]
        let mt = Montage(
            autresEcrans: [Fabrique.ecran("A", x: 0), Fabrique.ecran("B", x: 1920)],
            appsOuvertes: source
        )
        var reglages = mt.barres.reglages
        reglages.appsSansFenetre = .ouvertes
        reglages.porteeEtagere = .unifie
        mt.barres.reglages = reglages
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.last?.etagere, true)
        XCTAssertNotEqual(mt.barres.barres["B"]?.contenus.last?.etagere, true)
    }
}
