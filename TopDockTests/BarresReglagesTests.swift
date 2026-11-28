import XCTest
@testable import TopDock

/// Réglages des Préférences branchés dans les barres.
@MainActor
final class BarresReglagesTests: XCTestCase {
    private func monter() -> Montage {
        let montage = Montage()
        addTeardownBlock { @MainActor in montage.barres.masquer() }
        return montage
    }

    private func changer(_ mt: Montage, _ modifier: (inout Reglages) -> Void) {
        var reglages = mt.barres.reglages
        modifier(&reglages)
        mt.barres.reglages = reglages
    }

    func testOrdreDesLogos_recentOuParApp() {
        let mt = monter()
        // Index : la plus récente d'abord. « App 2 » avant « App 1 » en récence.
        mt.index.fenetresParBureau[1] = [
            Fenetre(id: 1, pid: 2, bundle: "b"),
            Fenetre(id: 2, pid: 1, bundle: "a"),
            Fenetre(id: 3, pid: 2, bundle: "b"),
            Fenetre(id: 4, pid: 1, bundle: "a"),
        ]
        mt.barres.rafraichir()
        XCTAssertEqual(mt.barres.barres["A"]?.contenus[0].fenetres.map(\.id), [1, 2, 3, 4])

        changer(mt) { $0.ordreLogos = .parApp }
        XCTAssertEqual(
            mt.barres.barres["A"]?.contenus[0].fenetres.map(\.id),
            [2, 4, 1, 3],
            "regroupés par app, apps dans l'ordre alphabétique, la plus récente d'abord dans chaque app"
        )
        changer(mt) { $0.ordreLogos = .parAppInverse }
        XCTAssertEqual(mt.barres.barres["A"]?.contenus[0].fenetres.map(\.id), [1, 3, 2, 4], "de Z à A")
        changer(mt) { $0.ordreLogos = .ouvertureRecente }
        XCTAssertEqual(
            mt.barres.barres["A"]?.contenus[0].fenetres.map(\.id),
            [4, 3, 2, 1],
            "la dernière ouverte d'abord (macOS numérote les fenêtres dans l'ordre de création)"
        )
        changer(mt) { $0.ordreLogos = .ouvertureAncienne }
        XCTAssertEqual(mt.barres.barres["A"]?.contenus[0].fenetres.map(\.id), [1, 2, 3, 4])
    }

    func testOpacitesDesLogos() throws {
        let mt = monter()
        mt.index.fenetresParBureau[1] = [Fenetre(id: 1, pid: 1, bundle: "a")]
        mt.index.fenetresParBureau[2] = [Fenetre(id: 2, pid: 2, bundle: "b")]
        mt.barres.rafraichir()
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        XCTAssertEqual(vue.calques(du: 1)?.opaciteLogos, Float(Couleurs.logoActif))
        XCTAssertEqual(vue.calques(du: 2)?.opaciteLogos, Float(Couleurs.logoAutre))

        changer(mt) {
            $0.opaciteLogoActif = 1
            $0.opaciteLogoAutre = 0.3
        }
        XCTAssertEqual(vue.calques(du: 1)?.opaciteLogos, 1)
        XCTAssertEqual(vue.calques(du: 2)?.opaciteLogos, Float(CGFloat(0.3)))
    }

    func testFondFlou_toujoursJamaisOuEnCasDeChevauchement() throws {
        let mt = monter()
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        XCTAssertTrue(vue.fondVisible)
        changer(mt) { $0.fondFlou = .jamais }
        XCTAssertFalse(vue.fondVisible)
        changer(mt) { $0.fondFlou = .chevauchement }
        XCTAssertFalse(vue.fondVisible, "la barre laisse sa marge avec les menus et les icônes")

        // L'extension fait passer la barre devant les icônes : le fond flou apparaît.
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 800, debutIcones: 800)
        mt.index.fenetresParBureau[1] = (0 ..< 20).map { Fenetre(id: CGWindowID(100 + $0), pid: 1, bundle: "a") }
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        XCTAssertFalse(vue.fondVisible)
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 0)
        XCTAssertTrue(vue.fondVisible)
        mt.barres.finirGlissement("A")
        XCTAssertTrue(vue.fondVisible)
    }

    func testBureauCourantSeul_unePastilleAvecSonVraiNumero() {
        let mt = monter()
        mt.espaces.ecrans = [Fabrique.bureaux("A", [1, 2, 3], actif: 2), Fabrique.bureaux("B", [7, 8], actif: 7)]
        mt.barres.rafraichir()
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.count, 3)
        changer(mt) { $0.bureauCourantSeul = true }
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.map(\.bureau), [2])
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.map(\.numero), [2], "numéro du bureau, pas 1")
        XCTAssertEqual(mt.barres.barres["B"]?.contenus.map(\.bureau), [7])
        changer(mt) { $0.bureauCourantSeul = false }
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.count, 3)
    }

    func testEcranMasque_pasDeBarre() {
        let mt = monter()
        XCTAssertNotNil(mt.barres.barres["B"])
        changer(mt) { $0.ecransMasques = ["B"] }
        XCTAssertNil(mt.barres.barres["B"])
        XCTAssertEqual(mt.barres.barres["A"]?.visible, true)
        changer(mt) { $0.ecransMasques = [] }
        XCTAssertEqual(mt.barres.barres["B"]?.visible, true)
    }
}
