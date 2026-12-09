import XCTest
@testable import TopDock

/// Actions groupées de la sélection : glisser (poubelle seule), menus, fermer des bureaux.
@MainActor
final class BarresSelectionActionsTests: BancSelection {
    // MARK: - Glisser-déposer

    /// Hors des cibles, rien (le logo ne sort pas de sa pastille) ; la sélection reste, et seule la
    /// poubelle lui est proposée.
    func testGlisserUnLogoSelectionne_horsDesCibles_rienEtLaSelectionReste() throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        try cliquer(logo(mt, "A", f20, bureau: 2), .commande)
        let depart = try logo(mt, "A", f10, bureau: 1)
        let arrivee = vers(depart, dy: 80)
        glisser([depart, vers(depart, dx: 5), arrivee])
        XCTAssertEqual(mt.barres.geste.fantome?.nombreMontre, 2, "×2 sur le fantôme")
        XCTAssertEqual(mt.barres.barres["A"]?.panel.vue.ciblesMontrees(bureau: 1), [.poubelle])
        XCTAssertEqual(mt.barres.geste.cible, .aucune)
        relacher(arrivee)
        XCTAssertTrue(rangement.demandes.isEmpty)
        XCTAssertFalse(mt.barres.operationEnCours)
        XCTAssertEqual(Set(choisies(mt)), [10, 20], "un objet revenu garde la sélection")
    }

    func testJeterUnLogoNonSelectionne_videLaSelectionEtNeConcerneQueLui() async throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f20, bureau: 2), .commande)
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dx: 5)])
        // Sur la poubelle, le curseur arrêté dessus : elle s'arme (voie rapide).
        let dessous = try cible(mt, .poubelle)
        _ = interception.simuler(.glisse, en: dessous)
        tenirSurLaCible(dessous)
        XCTAssertEqual(choisies(mt), [20], "vidée au vrai dépôt seulement")
        XCTAssertNil(mt.barres.geste.fantome?.nombreMontre)
        await attente.avancer(.milliseconds(800))
        relacher(dessous)
        XCTAssertTrue(mt.barres.selection.contenu.estVide)
        await finRangement(mt)
        XCTAssertEqual(rangement.demandes, [.fermer([f10], bureau: 1, ecran: "A", retour: 1)])
    }

    func testLogoNonSelectionneRevenu_laSelectionReste() throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f20, bureau: 2), .commande)
        let depart = try logo(mt, "A", f10, bureau: 1)
        let arrivee = vers(depart, dy: 80)
        glisser([depart, vers(depart, dx: 5), arrivee])
        relacher(arrivee)
        XCTAssertEqual(choisies(mt), [20])
        XCTAssertTrue(rangement.demandes.isEmpty)
    }

    func testCorbeille_fermeToutesLesFenetresSelectionnees_bureauAfficheDAbord() async throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f20, bureau: 2), .commande)
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        try cliquer(logo(mt, "A", f12, bureau: 1), .commande)
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dy: 6)])
        // Sur la poubelle, le curseur arrêté dessus : elle s'arme (voie rapide).
        let dessous = try cible(mt, .poubelle)
        _ = interception.simuler(.glisse, en: dessous)
        tenirSurLaCible(dessous)
        await attente.avancer(.milliseconds(800))
        XCTAssertEqual(mt.barres.geste.fantome?.texteEtiquette, "Relâcher pour fermer 3 fenêtres")
        relacher(dessous)
        await finRangement(mt)
        XCTAssertEqual(rangement.demandes, [
            .fermer([f10, f12], bureau: 1, ecran: "A", retour: nil),
            .fermer([f20], bureau: 2, ecran: "A", retour: 1),
        ], "le bureau affiché d'abord, retour après le dernier")
        XCTAssertEqual(annonces.last, "3 fenêtres fermées")
    }

    func testCorbeille_confirmationDemandee_onSArreteSurCeBureau() async throws {
        let mt = try monterSelection()
        rangement.bilan = BilanRangement(reussis: 0, total: 1, enAttente: 1)
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        try cliquer(logo(mt, "A", f20, bureau: 2), .commande)
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dy: 6)])
        // Sur la poubelle, le curseur arrêté dessus : elle s'arme (voie rapide).
        let dessous = try cible(mt, .poubelle)
        _ = interception.simuler(.glisse, en: dessous)
        tenirSurLaCible(dessous)
        await attente.avancer(.milliseconds(800))
        relacher(dessous)
        await finRangement(mt)
        XCTAssertEqual(rangement.demandes.count, 1, "la suite attend la réponse de l'app")
        XCTAssertEqual(bulles.last, "App 4 demande une confirmation")
    }

    func testSelectionSurDeuxEcrans_horsDesCibles_rienSansBulle() throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        try cliquer(logo(mt, "B", f70, bureau: 7), .commande)
        let depart = try logo(mt, "A", f10, bureau: 1)
        let arrivee = vers(depart, dy: 80)
        glisser([depart, vers(depart, dx: 5), arrivee])
        XCTAssertEqual(mt.barres.geste.cible, .aucune)
        XCTAssertNil(mt.barres.geste.fantome?.texteEtiquette)
        relacher(arrivee)
        XCTAssertTrue(rangement.demandes.isEmpty)
        XCTAssertTrue(bulles.isEmpty, "aucune bulle, aucun refus")
        XCTAssertEqual(Set(choisies(mt)), [10, 70], "la sélection reste")
    }

    func testSelectionSurDeuxEcrans_seFerme() async throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        try cliquer(logo(mt, "B", f70, bureau: 7), .commande)
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dy: 6)])
        // Sur la poubelle, le curseur arrêté dessus : elle s'arme (voie rapide).
        let dessous = try cible(mt, .poubelle)
        _ = interception.simuler(.glisse, en: dessous)
        tenirSurLaCible(dessous)
        await attente.avancer(.milliseconds(800))
        relacher(dessous)
        await finRangement(mt)
        XCTAssertEqual(rangement.demandes, [
            .fermer([f10], bureau: 1, ecran: "A", retour: 1),
            .fermer([f70], bureau: 7, ecran: "B", retour: 7),
        ])
    }

    // MARK: - Menus

    func testMenuDUnLogoSelectionne_actionsGroupees() throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        try cliquer(logo(mt, "A", f20, bureau: 2), .commande)
        let menu = try menu(mt, en: logo(mt, "A", f20, bureau: 2))
        XCTAssertEqual(
            menu.items.map(\.title),
            [
                "Fermer 2 fenêtres", "", "Tout désélectionner", "",
                "App 6", "Fermer la fenêtre", "Quitter App 6", "Masquer App 6", "", "Afficher la fenêtre",
                "", "Top Dock", "Activer le masquage",
            ],
            "les actions groupées, puis celles de l'élément cliqué sous son nom, et le masquage de Top Dock"
        )
        XCTAssertTrue(try element(menu, "App 6").isSectionHeader)
        XCTAssertEqual(try element(menu, "Tout désélectionner").keyEquivalent, "\u{1b}", "⎋ affiché")
        XCTAssertTrue(try element(menu, "Fermer 2 fenêtres").isEnabled)
    }

    func testMenu_fermerNFenetres() async throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        try cliquer(logo(mt, "A", f11, bureau: 1), .commande)
        let menu = try menu(mt, en: logo(mt, "A", f10, bureau: 1))
        try mt.barres.selection.menu.choisir(element(menu, "Fermer 2 fenêtres"))
        await finRangement(mt)
        XCTAssertEqual(rangement.demandes, [.fermer([f10, f11], bureau: 1, ecran: "A", retour: 1)])
        XCTAssertEqual(annonces.last, "2 fenêtres de App 4 fermées")
    }

    func testMenu_toutDeselectionner() throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        var surveilleDansLeMenu: Bool?
        var ouvert: NSMenu?
        mt.barres.ouvrirMenuContextuel = { [echap] menu, _, _ in
            ouvert = menu
            surveilleDansLeMenu = echap.active
        }
        XCTAssertTrue(try interception.simuler(.appui(.droit), en: logo(mt, "A", f10, bureau: 1)))
        XCTAssertEqual(surveilleDansLeMenu, false, "Échap ferme le menu : la surveillance le laisse passer")
        XCTAssertTrue(echap.active, "reprise à la fermeture du menu")
        let menu = try XCTUnwrap(ouvert)
        try mt.barres.selection.menu.choisir(element(menu, "Tout désélectionner"))
        XCTAssertTrue(mt.barres.selection.contenu.estVide)
        XCTAssertEqual(annonces.last, "Sélection vidée")
    }

    func testMenuDUnElementNonSelectionne_menuHabituelEtSelectionVidee() throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        let menu = try menu(mt, en: logo(mt, "A", f20, bureau: 2))
        XCTAssertEqual(menu.items.first?.title, "Fermer la fenêtre")
        XCTAssertTrue(menu.items.contains { $0.title == "Sélectionner" })
        XCTAssertTrue(mt.barres.selection.contenu.estVide)
    }

    func testFermerNBureaux_unApresLAutre() async throws {
        let gestion = GestionBureauxFactice()
        let mt = try monterSelection(gestion: gestion)
        try cliquer(pastille(mt, "A", 0), .commande)
        try cliquer(pastille(mt, "A", 1), .commande)
        let menu = try menu(mt, en: pastille(mt, "A", 1))
        XCTAssertEqual(
            Array(menu.items.map(\.title).prefix(5)),
            ["Fermer 2 bureaux", "", "Tout désélectionner", "", "Bureau 2"]
        )
        var unitaires: [String] = []
        mt.barres.operationsBureaux.annoncer = { unitaires.append($0) }
        let fermer = try element(menu, "Fermer 2 bureaux")
        XCTAssertTrue(fermer.isEnabled)
        mt.barres.selection.menu.choisir(fermer)
        await attendreQue("bureaux à fermer quittés") { mt.demandes == [3] }
        mt.espaces.afficher(3, ecran: "A")
        await attente.avancer(.milliseconds(200))
        await attendreQue("deux bureaux fermés") { gestion.fermetures.count == 2 }
        XCTAssertEqual(gestion.fermetures, [
            .init(rang: 1, nombre: 3, ecran: "A"),
            .init(rang: 0, nombre: 2, ecran: "A"),
        ], "de droite à gauche")
        await attendreQue("barre à jour") { mt.barres.barres["A"]?.contenus.map(\.bureau) == [3] }
        await finRangement(mt)
        XCTAssertTrue(unitaires.isEmpty, "pas d'annonce par bureau")
        XCTAssertEqual(annonces.last, "2 bureaux fermés", "une seule phrase")
    }

    func testFermerTousLesBureauxDUnEcran_refuse() throws {
        let gestion = GestionBureauxFactice()
        let mt = try monterSelection(gestion: gestion)
        try cliquer(pastille(mt, "B", 0), .commande)
        try cliquer(pastille(mt, "B", 1), .commande)
        let menu = try menu(mt, en: pastille(mt, "B", 0))
        let fermer = try element(menu, "Fermer 2 bureaux")
        XCTAssertFalse(fermer.isEnabled)
        XCTAssertEqual(fermer.toolTip, "Il faut garder au moins un bureau sur cet écran")
        mt.barres.fermerBureauxSelection([.init(id: 7, ecran: "B"), .init(id: 8, ecran: "B")])
        XCTAssertEqual(bulles.last, "Il faut garder au moins un bureau sur cet écran")
        XCTAssertTrue(gestion.fermetures.isEmpty)
    }
}
