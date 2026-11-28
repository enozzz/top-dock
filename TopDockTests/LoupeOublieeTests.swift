import XCTest
@testable import TopDock

/// Loupe ouverte dont la vue ne voit jamais la sortie (aperçus posés sur la barre, bureau changé sous la
/// souris) : le filet la referme dès que la souris n'est plus sur la barre ni sur les aperçus.
extension LoupeSurLaBarreTests {
    func testSortieNonVue_leFiletRefermeLaLoupe() async throws {
        let mt = monter(logos: [1: 3])
        try await entrerDansLaLoupe(mt, ecran: "E0", bureau: 1)
        let barre = try XCTUnwrap(mt.barres.barres["E0"])
        XCTAssertTrue(barre.loupeOuverte, "fenêtre agrandie pour la loupe")
        XCTAssertFalse(mt.barres.loupeOuverteQuelquePart, "sans sortie ignorée, la loupe seule ne tient pas le filet")

        // Sortie ignorée par la vue (aperçus posés sur la barre), puis la souris part sans autre sortie.
        barre.panel.vue.sortieIgnoree = true
        XCTAssertTrue(mt.barres.filetUtile, "le filet guette la souris")
        mt.sourisAilleurs()
        mt.barres.verifierSouris()

        let vue = try XCTUnwrap(mt.barres.barres["E0"]?.panel.vue)
        XCTAssertFalse(vue.loupeActive, "les logos reviennent au repos")
        XCTAssertEqual(mt.barres.barres["E0"]?.loupeOuverte, false, "la fenêtre reprend sa taille")
        XCTAssertNil(vue.survolee)
        XCTAssertFalse(vue.sortieIgnoree)
        XCTAssertFalse(mt.barres.loupeOuverteQuelquePart, "plus rien à guetter")
    }

    func testMenuOuvert_laLoupeReste() async throws {
        let mt = monter(logos: [1: 3])
        try await entrerDansLaLoupe(mt, ecran: "E0", bureau: 1)
        mt.barres.menuOuvert = true
        mt.sourisAilleurs()
        mt.barres.fermerLoupesOubliees()
        XCTAssertEqual(mt.barres.barres["E0"]?.panel.vue.loupeActive, true)
        mt.barres.menuOuvert = false
    }

    func testSourisToujoursSurLaBarre_laLoupeReste() async throws {
        let mt = monter(logos: [1: 3])
        try await entrerDansLaLoupe(mt, ecran: "E0", bureau: 1)
        mt.barres.verifierSouris()
        XCTAssertEqual(mt.barres.barres["E0"]?.panel.vue.loupeActive, true)
    }

    func testLigneRangee_ditLaLoupeOuverte() async throws {
        let mt = monter(logos: [1: 3])
        try await entrerDansLaLoupe(mt, ecran: "E0", bureau: 1)
        let ligne = try XCTUnwrap(mt.barres.lignesRangee().first)
        XCTAssertTrue(ligne.hasPrefix("Rangée E0 : de "), ligne)
        XCTAssertTrue(ligne.hasSuffix(", loupe ouverte"), ligne)
    }
}

/// Fenêtre de la barre déplacée sans sa rangée (macOS à un changement d'écrans, ou la barre de menus suivie) :
/// la rangée paraissait coupée, ses premières pastilles hors de la fenêtre, jusqu'au survol suivant.
@MainActor
final class RangeeHorsFenetreTests: XCTestCase {
    private func ecranRangee(_ barre: BarresController.Barre) -> CGFloat {
        barre.panel.frame.minX + barre.panel.vue.rangee.frame.minX
    }

    func testFenetreDeplaceeParMacOS_laRangeeRevientAuProchainPlacement() throws {
        let mt = Montage()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let voulue = ecranRangee(barre)
        // macOS pousse la fenêtre de 300 pt, la rangée avec elle.
        var cadre = barre.panel.frame
        cadre.origin.x += 300
        barre.panel.setFrame(cadre, display: false)
        // Un placement suivant (loupe, fondu, glissement) remet la rangée à sa place à l'écran.
        mt.barres.placerFenetre(barre)
        let apres = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(ecranRangee(apres), voulue, accuracy: 0.5)
    }
}
