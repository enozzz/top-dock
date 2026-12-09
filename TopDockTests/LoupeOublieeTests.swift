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

    /// Le menu tient la souris : la vue ne voit pas la sortie. Fermé d'un clic ailleurs (ou d'un choix dans le
    /// menu, sous la barre), la loupe se referme ; fermé souris sur la barre, elle reste.
    func testMenuFermeSourisAilleurs_laLoupeSeReferme() async throws {
        let mt = monter(logos: [1: 3])
        try await entrerDansLaLoupe(mt, ecran: "E0", bureau: 1)
        let barre = try XCTUnwrap(mt.barres.barres["E0"])
        let evenement = try XCTUnwrap(BarresController.evenementClicDroit(NSPoint(x: 20, y: 10), panel: barre.panel))
        mt.barres.ouvrirMenuContextuel = { [unowned mt] _, _, _ in mt.sourisAilleurs() }
        mt.barres.ouvrirMenu(identifiant: "E0", index: 0, fenetre: 100, evenement: evenement)
        XCTAssertEqual(mt.barres.barres["E0"]?.panel.vue.loupeActive, false, "les logos reviennent au repos")
        XCTAssertEqual(mt.barres.barres["E0"]?.loupeOuverte, false, "la fenêtre reprend sa taille")
    }

    /// Menu ouvert : la souris qui passe sur le menu (sous la barre, hors de la pastille) ou qui sort de la vue ne
    /// referme rien, la barre garde son état jusqu'à la fermeture du menu ; fermé souris ailleurs, elle se referme.
    func testMenuOuvert_laBarreGardeSonEtatJusquaSaFermeture() async throws {
        let mt = monter(logos: [1: 3])
        try await entrerDansLaLoupe(mt, ecran: "E0", bureau: 1)
        let barre = try XCTUnwrap(mt.barres.barres["E0"])
        let survolee = try XCTUnwrap(barre.panel.vue.survolee)
        let evenement = try XCTUnwrap(BarresController.evenementClicDroit(NSPoint(x: 20, y: 10), panel: barre.panel))
        var pendant: (loupe: Bool, survolee: Int?)?
        mt.barres.ouvrirMenuContextuel = { [unowned mt] _, _, vue in
            guard let vue = vue as? BarreVue else { return }
            vue.suivre(point: NSPoint(x: 1, y: vue.bounds.maxY - 1))
            if let sortie = NSEvent.enterExitEvent(
                with: .mouseExited, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                context: nil, eventNumber: 0, trackingNumber: 0, userData: nil
            ) {
                vue.mouseExited(with: sortie)
            }
            pendant = (vue.loupeActive, vue.survolee)
            mt.sourisAilleurs()
        }
        mt.barres.ouvrirMenu(identifiant: "E0", index: 0, fenetre: 100, evenement: evenement)
        XCTAssertEqual(pendant?.loupe, true, "la pastille reste descendue, ses logos agrandis")
        XCTAssertEqual(pendant?.survolee, survolee)
        XCTAssertEqual(mt.barres.barres["E0"]?.panel.vue.loupeActive, false, "menu fermé souris ailleurs")
        XCTAssertEqual(mt.barres.barres["E0"]?.panel.vue.geleeParMenu, false)
    }

    /// Comme l'étiquette du Dock, la bulle du titre s'efface à l'ouverture du menu et ne revient pas tant qu'il
    /// est ouvert, même la loupe réappliquée.
    func testMenuOuvert_laBulleSEfface() async throws {
        let mt = monter(logos: [1: 3])
        try await entrerDansLaLoupe(mt, ecran: "E0", bureau: 1)
        let barre = try XCTUnwrap(mt.barres.barres["E0"])
        XCTAssertEqual(barre.panel.vue.bulle.opacity, 1, "bulle du titre sous le logo")
        let evenement = try XCTUnwrap(BarresController.evenementClicDroit(NSPoint(x: 20, y: 10), panel: barre.panel))
        var opacites: [Float] = []
        var loupe: Bool?
        mt.barres.ouvrirMenuContextuel = { _, _, vue in
            guard let vue = vue as? BarreVue else { return }
            opacites.append(vue.bulle.opacity)
            vue.reappliquerLoupe()
            opacites.append(vue.bulle.opacity)
            loupe = vue.loupeActive
        }
        mt.barres.ouvrirMenu(identifiant: "E0", index: 0, fenetre: 100, evenement: evenement)
        XCTAssertEqual(opacites, [0, 0], "effacée dès l'ouverture, pas ramenée par la loupe réappliquée")
        XCTAssertEqual(loupe, true, "la loupe, elle, reste")
        // Menu fermé, souris restée sur le logo : le prochain mouvement la ramène.
        let vue = barre.panel.vue
        try vue.suivre(point: XCTUnwrap(vue.pointLoupe))
        XCTAssertEqual(vue.bulle.opacity, 1)
    }

    /// Le menu s'ouvre sous la pastille descendue, jamais sur la barre, l'icône au-dessus de son coin gauche,
    /// comme le menu du Dock retourné ; pas au point du clic.
    func testMenu_sOuvreSousLaPastilleAligneSurLIcone() async throws {
        let mt = monter(logos: [1: 3])
        try await entrerDansLaLoupe(mt, ecran: "E0", bureau: 1)
        let vue = try XCTUnwrap(mt.barres.barres["E0"]?.panel.vue)
        let logo = try XCTUnwrap(vue.cadreLogo(100, bureau: 1))
        let bas = try XCTUnwrap(vue.basPastille(bureau: 1))
        XCTAssertGreaterThan(bas, vue.hauteurBarre, "pastille descendue par la loupe")
        let barre = try XCTUnwrap(mt.barres.barres["E0"])
        let evenement = try XCTUnwrap(BarresController.evenementClicDroit(NSPoint(x: 20, y: 10), panel: barre.panel))
        var ancre: NSPoint?
        mt.barres.ouvrirMenuContextuel = { _, _, vue in ancre = (vue as? BarreVue)?.ancreMenu }
        mt.barres.ouvrirMenu(identifiant: "E0", index: 0, fenetre: 100, evenement: evenement)
        let point = try XCTUnwrap(ancre)
        XCTAssertEqual(point.x, logo.midX - BarresController.decalageMenu, accuracy: 0.5)
        XCTAssertEqual(point.y, bas + BarresController.ecartMenu, accuracy: 0.5)
        XCTAssertNil(vue.ancreMenu, "oubliée à la fermeture")

        // Menu d'une pastille (sans icône) : sous la barre, au point du clic.
        mt.barres.ouvrirMenu(identifiant: "E0", index: 1, fenetre: nil, evenement: evenement)
        let pastille = try XCTUnwrap(ancre)
        XCTAssertEqual(pastille.x, 20 - BarresController.decalageMenu, accuracy: 0.5)
        XCTAssertGreaterThanOrEqual(pastille.y, vue.hauteurBarre + BarresController.ecartMenu)
    }

    /// Clic droit sous la barre (une miniature des aperçus) : le menu s'ouvre au point du clic, sans ancre, pour
    /// qu'il ne remonte pas sous la souris, bouton encore appuyé, sur « Fermer la fenêtre ».
    func testMenuOuvertSousLaBarre_sOuvreAuPointDuClic() throws {
        let mt = monter(logos: [1: 3])
        let barre = try XCTUnwrap(mt.barres.barres["E0"])
        let vue = barre.panel.vue
        let point = NSPoint(x: 20, y: vue.hauteurBarre + 120)
        let evenement = try XCTUnwrap(BarresController.evenementClicDroit(point, panel: barre.panel))
        var ouvert = false
        var ancre: NSPoint?
        mt.barres.ouvrirMenuContextuel = { _, _, vue in
            ouvert = true
            ancre = (vue as? BarreVue)?.ancreMenu
        }
        mt.barres.ouvrirMenu(identifiant: "E0", index: 0, fenetre: 100, evenement: evenement)
        XCTAssertTrue(ouvert)
        XCTAssertNil(ancre)
    }

    /// Menu ouvert sans survol (juste après un clic) : un changement de fond ne redispose pas la barre sous le
    /// menu ; il est repris à sa fermeture. Une entrée qui attendait son délai ne part pas sous le menu.
    func testMenuOuvert_rienNeSeRedisposeNiNEntre() throws {
        let mt = monter(logos: [1: 3])
        let barre = try XCTUnwrap(mt.barres.barres["E0"])
        let evenement = try XCTUnwrap(BarresController.evenementClicDroit(NSPoint(x: 20, y: 10), panel: barre.panel))
        let entree = Task<Void, Never> {}
        mt.barres.entreeDifferee = entree
        var retenue: Bool?
        mt.barres.ouvrirMenuContextuel = { [unowned mt] _, _, _ in
            mt.sourisAilleurs()
            retenue = mt.barres.retenirSousLaSouris(force: false)
        }
        mt.barres.ouvrirMenu(identifiant: "E0", index: 0, fenetre: 100, evenement: evenement)
        XCTAssertTrue(entree.isCancelled)
        XCTAssertNil(mt.barres.entreeDifferee)
        XCTAssertEqual(retenue, true, "changement de fond retenu sous le menu")
        XCTAssertFalse(mt.barres.dispositionDifferee, "repris à la fermeture du menu")
    }

    /// Souris partie sur la barre d'un autre écran : pas de sortie du survol (la souris est sur une barre), la
    /// loupe de la première se referme quand même.
    func testMenuFermeSourisSurUneAutreBarre_laLoupeSeReferme() async throws {
        let mt = monter(logos: [1: 3], voisin: true)
        try await entrerDansLaLoupe(mt, ecran: "E0", bureau: 1)
        let barre = try XCTUnwrap(mt.barres.barres["E0"])
        let evenement = try XCTUnwrap(BarresController.evenementClicDroit(NSPoint(x: 20, y: 10), panel: barre.panel))
        mt.barres.ouvrirMenuContextuel = { [unowned mt] _, _, _ in try? mt.sourisSurLaBarre("E1") }
        mt.barres.ouvrirMenu(identifiant: "E0", index: 0, fenetre: 100, evenement: evenement)
        XCTAssertEqual(mt.barres.barres["E0"]?.panel.vue.loupeActive, false)
        XCTAssertEqual(mt.barres.barres["E0"]?.loupeOuverte, false)
    }

    func testMenuFermeSourisSurLaBarre_laLoupeReste() async throws {
        let mt = monter(logos: [1: 3])
        try await entrerDansLaLoupe(mt, ecran: "E0", bureau: 1)
        let barre = try XCTUnwrap(mt.barres.barres["E0"])
        let evenement = try XCTUnwrap(BarresController.evenementClicDroit(NSPoint(x: 20, y: 10), panel: barre.panel))
        mt.barres.ouvrirMenuContextuel = { _, _, _ in }
        mt.barres.ouvrirMenu(identifiant: "E0", index: 0, fenetre: 100, evenement: evenement)
        XCTAssertEqual(mt.barres.barres["E0"]?.panel.vue.loupeActive, true)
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
