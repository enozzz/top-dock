import XCTest
@testable import TopDock

/// Section « Bureaux » du menu de l'icône : le chemin au clavier et pour VoiceOver (VO + M M).
@MainActor
final class MenuBureauxTests: XCTestCase {
    private let noms = ["A": "Écran intégré", "B": "DELL U2720Q"]

    private func element(_ elements: [NSMenuItem], _ titre: String, apres ecran: String? = nil) throws -> NSMenuItem {
        var liste = elements
        if let ecran, let debut = liste.firstIndex(where: { $0.title == ecran }) {
            liste = Array(liste[debut...])
        }
        return try XCTUnwrap(liste.first { $0.title == titre }, "« \(titre) »")
    }

    private func choisir(_ menu: NSMenu?, _ titre: String) throws {
        let element = try XCTUnwrap(menu?.items.first { $0.title == titre } as? ElementMenuBureaux, "« \(titre) »")
        XCTAssertTrue(element.isEnabled)
        element.choisir()
    }

    func testUnTitreParEcran_unElementParBureau() {
        let mt = montageAccessible(self)
        let elements = mt.barres.elementsMenuBureaux(noms: noms)
        XCTAssertEqual(elements.map(\.title), [
            "Écran intégré", "Bureau 1 — aucune fenêtre", "Bureau 2 — 3 fenêtres", "Bureau 3 — aucune fenêtre",
            "DELL U2720Q", "Bureau 1 — aucune fenêtre", "Bureau 2 — aucune fenêtre",
        ])
        XCTAssertTrue(elements[0].isSectionHeader)
        XCTAssertEqual(elements[1].state, .on)
        XCTAssertEqual(elements[2].state, .off)
    }

    func testUnSeulEcran_sectionBureaux() {
        let mt = montageAccessible(self)
        mt.ecrans.ecrans = [mt.ecranA]
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(
            mt.barres.elementsMenuBureaux(noms: noms).map(\.title),
            ["Bureaux", "Bureau 1 — aucune fenêtre", "Bureau 2 — 3 fenêtres", "Bureau 3 — aucune fenêtre"]
        )
    }

    func testSousMenu_allerAuBureauEtSesFenetres_parLesCheminsDuClic() async throws {
        let mt = montageAccessible(self)
        let deux = try element(mt.barres.elementsMenuBureaux(noms: noms), "Bureau 2 — 3 fenêtres")
        XCTAssertEqual(deux.submenu?.items.map(\.title), ["Aller au bureau 2", "App 1", "App 1", "App 2"])
        try choisir(deux.submenu, "Aller au bureau 2")
        XCTAssertEqual(mt.demandes, [2], "le chemin du clic sur la pastille")

        let deuxB = try element(
            mt.barres.elementsMenuBureaux(noms: noms),
            "Bureau 2 — aucune fenêtre",
            apres: "DELL U2720Q"
        )
        try choisir(deuxB.submenu, "Aller au bureau 2")
        XCTAssertEqual(mt.bascule.demandes.last?.0, 8)
        XCTAssertEqual(mt.bascule.demandes.last?.1, "B", "sur son écran")

        try choisir(deux.submenu, "App 2")
        await attendreQue("fenêtre au premier plan") { mt.actions.premierPlan.map(\.id) == [12] }
    }

    func testSousMenu_bureauRetrouveParSonIdentifiant() throws {
        let mt = montageAccessible(self)
        let trois = try element(mt.barres.elementsMenuBureaux(noms: noms), "Bureau 3 — aucune fenêtre")
        // Un bureau ajouté devant pendant que le menu est ouvert : les rangs changent.
        mt.espaces.ecrans = [Fabrique.bureaux("A", [9, 1, 2, 3], actif: 1), Fabrique.bureaux("B", [7, 8], actif: 7)]
        mt.barres.rafraichir(force: true)
        try choisir(trois.submenu, "Aller au bureau 3")
        XCTAssertEqual(mt.demandes, [3], "le bureau 3 (id 3), pas le troisième")
    }

    func testSousMenu_creerEtFermer_commeLeMenuDeLaPastille() async throws {
        let gestion = GestionBureauxFactice()
        let mt = montageAccessible(self, gestion: gestion)
        mt.barres.operationsBureaux.signaler = { XCTFail("échec signalé : \($0.texte)") }
        mt.barres.operationsBureaux.annoncer = { _ in }
        let deux = try element(mt.barres.elementsMenuBureaux(noms: noms), "Bureau 2 — 3 fenêtres")
        let titres = try XCTUnwrap(deux.submenu?.items.map(\.title))
        XCTAssertEqual(Array(titres.suffix(2)), ["Nouveau bureau à la fin", "Fermer le bureau 2"])
        let fermer = try XCTUnwrap(deux.submenu?.items.last)
        XCTAssertEqual(fermer.toolTip, "Ses 3 fenêtres iront sur le bureau 1")
        try choisir(deux.submenu, "Nouveau bureau à la fin")
        await attendreQue("bureau créé") { gestion.creations == ["A"] }

        gestion.autorise = false
        let sansAcces = try element(mt.barres.elementsMenuBureaux(noms: noms), "Bureau 2 — 3 fenêtres")
        XCTAssertEqual(sansAcces.submenu?.items.last?.isEnabled, false)
        XCTAssertEqual(sansAcces.submenu?.items.last?.toolTip, MenusContextuels.sansAccessibilite)
    }

    func testSousMenu_voieIndisponible_grisesAvecInfobulle() throws {
        let gestion = GestionBureauxFactice()
        gestion.voie = .indisponible
        let mt = montageAccessible(self, gestion: gestion)
        let deux = try element(mt.barres.elementsMenuBureaux(noms: noms), "Bureau 2 — 3 fenêtres")
        let elements = try XCTUnwrap(deux.submenu?.items.suffix(2))
        XCTAssertEqual(elements.map(\.title), ["Nouveau bureau à la fin", "Fermer le bureau 2"])
        XCTAssertEqual(elements.map(\.isEnabled), [false, false])
        XCTAssertEqual(elements.map(\.toolTip), Array(repeating: OffreBureaux.infobulleIndisponible, count: 2))
    }

    func testMenuDejaOuvert_puisIndisponible_niMissionControlNiBascule() throws {
        let gestion = GestionBureauxFactice()
        let mt = montageAccessible(self, gestion: gestion)
        var signalements: [Signalement] = []
        mt.barres.outilsBureaux.afficherSignalement = { signalements.append($0) }
        let deux = try element(mt.barres.elementsMenuBureaux(noms: noms), "Bureau 2 — 3 fenêtres")
        // Constat fait ailleurs pendant que ce menu, encore actif, était ouvert.
        gestion.voie = .indisponible
        let demandes = mt.demandes
        try choisir(deux.submenu, "Fermer le bureau 2")
        try choisir(deux.submenu, "Nouveau bureau à la fin")
        XCTAssertTrue(gestion.creations.isEmpty)
        XCTAssertTrue(gestion.fermetures.isEmpty)
        XCTAssertEqual(mt.demandes, demandes, "le bureau affiché ne change pas")
        XCTAssertTrue(mt.barres.outilsBureaux.bulle.visible || !signalements.isEmpty)
        XCTAssertEqual(mt.barres.outilsBureaux.bulle.titreBouton, "Ouvrir Mission Control")
        mt.barres.outilsBureaux.bulle.cliquerBouton()
        XCTAssertEqual(mt.actions.missionControl, 1)
    }

    func testSansGestionDesBureaux_niCreerNiFermer() throws {
        let mt = montageAccessible(self)
        let deux = try element(mt.barres.elementsMenuBureaux(noms: noms), "Bureau 2 — 3 fenêtres")
        XCTAssertFalse(deux.submenu?.items.contains { $0.title.hasPrefix("Fermer") } ?? true)
    }

    func testMenuDeLIconeOuvert_aucunClicDePastilleAvale() {
        let interception = InterceptionFactice()
        let mt = Montage(interception: interception)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.barres.publierZones()
        XCTAssertFalse(interception.zones.cadres.isEmpty, "zones des pastilles données")

        let controleur = MenuBarreController(ouvrirPreferences: {}, basculerPause: {})
        controleur.ouverture = { mt.barres.menuIconeOuvert($0) }
        controleur.menuWillOpen(controleur.menu)
        XCTAssertTrue(mt.barres.menuOuvert)
        XCTAssertTrue(interception.zones.cadres.isEmpty, "menu ouvert : aucun clic avalé")
        controleur.menuDidClose(controleur.menu)
        XCTAssertFalse(mt.barres.menuOuvert)
        XCTAssertFalse(interception.zones.cadres.isEmpty, "zones rendues à la fermeture")
    }

    func testMenuDeLIcone_sectionReconstruiteALOuverture() {
        let controleur = MenuBarreController(ouvrirPreferences: {}, basculerPause: {})
        var demandes = 0
        var titres = ["Bureau 1 — affiché"]
        controleur.elementsBureaux = {
            demandes += 1
            return [.sectionHeader(title: "Bureaux")] + titres.map { NSMenuItem(
                title: $0,
                action: nil,
                keyEquivalent: ""
            ) }
        }
        let menu = controleur.menu
        XCTAssertEqual(demandes, 0, "rien en continu")
        controleur.menuNeedsUpdate(menu)
        XCTAssertEqual(Array(menu.items.prefix(3).map(\.title)), ["Bureaux", "Bureau 1 — affiché", ""])
        XCTAssertTrue(menu.items[2].isSeparatorItem)
        XCTAssertEqual(menu.items[3].title, "Préférences…")

        titres = ["Bureau 1", "Bureau 2 — affiché"]
        controleur.menuNeedsUpdate(menu)
        XCTAssertEqual(demandes, 2)
        XCTAssertEqual(Array(menu.items.prefix(4).map(\.title)), ["Bureaux", "Bureau 1", "Bureau 2 — affiché", ""])
        XCTAssertEqual(menu.items.count(where: { $0.title == "Préférences…" }), 1, "l'ancienne section remplacée")
    }
}
