import XCTest
@testable import TopDock

/// Banc de la sélection multiple : barres montées par l'interception, une fenêtre de plus sur l'écran B.
@MainActor
class BancSelection: BancGeste {
    let f70 = Fenetre(id: 70, pid: 7, bundle: "app.d")

    /// Barres montées, souris sur la barre A (la sélection ne se vide pas), une fenêtre sur le bureau 7.
    func monterSelection(gestion: GestionBureauxFactice? = nil) throws -> Montage {
        let mt = monter(gestion: gestion)
        gestion?.espaces = mt.espaces
        mt.barres.operationsBureaux.annoncer = { _ in }
        mt.index.fenetresParBureau[7] = [f70]
        mt.barres.rafraichir(force: true)
        try mt.sourisSurLaBarre("A")
        return mt
    }

    /// Appui et relâchement au même point, avec ces touches.
    func cliquer(_ point: CGPoint, _ modificateurs: ModificateursClic = []) {
        interception.modificateurs = modificateurs
        defer { interception.modificateurs = [] }
        XCTAssertTrue(interception.simuler(.appui(.gauche), en: point), "avalé")
        relacher(point)
    }

    func choisies(_ mt: Montage) -> [CGWindowID] {
        mt.barres.selection.contenu.fenetres.map(\.id)
    }

    func vue(_ mt: Montage, _ ecran: String = "A") throws -> BarreVue {
        try XCTUnwrap(mt.barres.barres[ecran]?.panel.vue)
    }

    /// Clic droit (intercepté) sur ce point : le menu ouvert.
    func menu(_ mt: Montage, en point: CGPoint) throws -> NSMenu {
        var ouvert: NSMenu?
        mt.barres.ouvrirMenuContextuel = { menu, _, _ in ouvert = menu }
        XCTAssertTrue(interception.simuler(.appui(.droit), en: point))
        return try XCTUnwrap(ouvert)
    }

    func element(_ menu: NSMenu, _ titre: String) throws -> NSMenuItem {
        try XCTUnwrap(menu.items.first { $0.title == titre }, "« \(titre) » dans \(menu.items.map(\.title))")
    }
}

/// Sélection multiple par l'interception : ⌘ et ⇧, vidage, survol sans bascule, disposition figée,
/// survie à un rafraîchissement.
@MainActor
final class BarresSelectionTests: BancSelection {
    // MARK: - ⌘ et ⇧

    func testCommandeClicSurUnLogo_selectionneSansBasculerNiFocus() async throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f20, bureau: 2), .commande)
        XCTAssertEqual(choisies(mt), [20])
        await attente.avancer(.milliseconds(500))
        XCTAssertTrue(mt.demandes.isEmpty, "aucune bascule")
        XCTAssertTrue(mt.actions.premierPlan.isEmpty, "aucune fenêtre au premier plan")
        XCTAssertEqual(annonces.last, "1 fenêtre sélectionnée")
        let vue = try vue(mt)
        XCTAssertNotNil(vue.repere(logo: 20, bureau: 2), "repère posé")
        XCTAssertNil(vue.repere(logo: 10, bureau: 1))
        XCTAssertEqual(vue.calques(du: 2)?.opaciteAffichee(de: 20), 1, "à pleine opacité sur un bureau non affiché")
        XCTAssertTrue(echap.active, "Échap surveillé")
    }

    func testCommandeClic_uneSecondeFois_retireEtVide() throws {
        let mt = try monterSelection()
        let point = try logo(mt, "A", f10, bureau: 1)
        cliquer(point, .commande)
        cliquer(point, .commande)
        XCTAssertTrue(mt.barres.selection.contenu.estVide)
        XCTAssertNil(try vue(mt).repere(logo: 10, bureau: 1), "repère retiré")
        XCTAssertEqual(
            try vue(mt).calques(du: 1)?.opaciteAffichee(de: 10),
            Float(mt.barres.reglages.opaciteLogoActif)
        )
        XCTAssertFalse(echap.active, "plus rien à surveiller")
    }

    func testMajusculeClic_etendSurLaPastille() throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        try cliquer(logo(mt, "A", f12, bureau: 1), .majuscule)
        XCTAssertEqual(Set(choisies(mt)), [10, 11, 12])
        XCTAssertEqual(annonces.last, "3 fenêtres sélectionnées")
    }

    func testCommandeClicSurDesPastilles_selectionneDesBureaux() throws {
        let mt = try monterSelection()
        try cliquer(pastille(mt, "A", 0), .commande)
        try cliquer(pastille(mt, "A", 2), .commande)
        XCTAssertEqual(mt.barres.selection.contenu.bureaux.map(\.id), [1, 3])
        XCTAssertTrue(mt.barres.lignesDiagnostic().contains("Sélection : bureaux 1, 3"), "lue mot à mot")
        XCTAssertTrue(mt.demandes.isEmpty)
        XCTAssertNotNil(try vue(mt).repere(bureau: 3))
        XCTAssertNil(try vue(mt).repere(bureau: 2))
        try cliquer(pastille(mt, "A", 1), .majuscule)
        XCTAssertEqual(mt.barres.selection.contenu.bureaux.map(\.id), [1, 3, 2], "de l'ancre (3) jusqu'au 2")
    }

    func testClicRecuParLaFenetre_avecCommande_selectionne() throws {
        let mt = try monterSelection()
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let cadre = try XCTUnwrap(barre.panel.vue.cadreLogo(20, bureau: 2))
        let evenement = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: NSPoint(x: cadre.midX, y: barre.panel.frame.height - cadre.midY),
            modifierFlags: .command,
            timestamp: 0,
            windowNumber: barre.panel.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        ))
        barre.panel.vue.mouseDown(with: evenement)
        XCTAssertEqual(choisies(mt), [20], "sans Accessibilité, la fenêtre de la barre reçoit le clic")
        XCTAssertTrue(mt.demandes.isEmpty)
    }

    func testCommandeClicHorsDUnElement_videLaSelectionEtResteUnClic() throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        XCTAssertFalse(mt.barres.selectionnerAuClic(CGPoint(x: -500, y: 5), modificateurs: .commande))
        XCTAssertTrue(mt.barres.selection.contenu.estVide, "comme un clic ailleurs")
    }

    // MARK: - Vidage

    func testClicSimple_videLaSelectionPuisClique() throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        try cliquer(pastille(mt, "A", 1))
        XCTAssertTrue(mt.barres.selection.contenu.estVide)
        XCTAssertEqual(mt.demandes, [2], "le clic suit son chemin")
    }

    func testEchap_videLaSelection() throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        echap.appuyer()
        XCTAssertTrue(mt.barres.selection.contenu.estVide)
        XCTAssertEqual(annonces.last, "Sélection vidée")
        XCTAssertFalse(echap.active, "Échap n'est plus avalé")
    }

    func testAppuiAilleurs_videLaSelection() throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        echap.appuiReel()
        XCTAssertTrue(mt.barres.selection.contenu.estVide)
    }

    func testSourisPartieDesBarres_barreAuRepos_videeApres8s() async throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        await attente.avancer(.seconds(20))
        XCTAssertEqual(choisies(mt), [10], "souris sur la barre : gardée, rien ne tourne")
        XCTAssertNil(mt.barres.selection.echeance)
        mt.sourisAilleurs()
        mt.barres.sortir()
        XCTAssertTrue(mt.barres.selection.dehors)
        XCTAssertFalse(mt.barres.selectionFigee, "la barre revient au repos")
        XCTAssertNotNil(try vue(mt).repere(logo: 10, bureau: 1), "les repères restent")
        await attente.avancer(.milliseconds(7900))
        XCTAssertEqual(choisies(mt), [10])
        await attente.avancer(.milliseconds(200))
        XCTAssertTrue(mt.barres.selection.contenu.estVide)
        XCTAssertNil(mt.barres.selection.echeance, "échéance remise à nil")
    }

    func testRetourSurLaBarre_annuleLEcheance() async throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        mt.sourisAilleurs()
        mt.barres.sortir()
        await attente.avancer(.seconds(5))
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        XCTAssertFalse(mt.barres.selection.dehors)
        XCTAssertNil(mt.barres.selection.echeance)
        await attente.avancer(.seconds(10))
        XCTAssertEqual(choisies(mt), [10])
    }

    func testSortieManquee_rattrapeeParLeFiletDuSurvol() async throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        XCTAssertNotNil(mt.barres.filetSurvol, "barre figée : le filet du survol tourne, comme pendant un survol")
        mt.sourisAilleurs()
        await attente.avancer(.milliseconds(300))
        XCTAssertTrue(mt.barres.selection.dehors)
        XCTAssertNil(mt.barres.filetSurvol, "barre au repos : plus de filet")
    }

    func testSortie_laDispositionReprend_etLExtensionSeRefaitALEntree() throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        XCTAssertTrue(mt.barres.selection.etendues.contains("A"))
        let f13 = Fenetre(id: 13, pid: 9, bundle: "app.e")
        mt.index.fenetresParBureau[2] = [f20, f13]
        mt.sourisAilleurs()
        mt.barres.sortir()
        XCTAssertEqual(mt.barres.barres["A"]?.contenus[1].fenetres, [f20, f13], "disposition reprise à la sortie")
        XCTAssertTrue(mt.barres.selection.etendues.isEmpty)
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 0)
        XCTAssertEqual(mt.barres.selection.etendues, ["A"], "étendue de nouveau à l'entrée")
    }

    func testMasquer_oublieLaSelection() throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        mt.barres.masquer()
        XCTAssertTrue(mt.barres.selection.contenu.estVide)
        XCTAssertNil(mt.barres.selection.echeance)
    }

    // MARK: - Survol et disposition

    func testPendantLaSelection_leSurvolNeBasculePas() throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        mt.barres.entrer(identifiant: "A", index: 1)
        XCTAssertTrue(mt.demandes.isEmpty, "on choisit sur plusieurs bureaux sans y aller")
        XCTAssertNil(mt.barres.survol)
        mt.barres.viderSelection()
        mt.barres.entrer(identifiant: "A", index: 1)
        XCTAssertEqual(mt.demandes, [2])
    }

    func testEntreeSurLAutreEcran_saBarreSEtendSansBasculer() throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        XCTAssertTrue(mt.barres.selection.etendues.contains("A"), "la barre du clic s'étend")
        try mt.sourisSurLaBarre("B")
        mt.barres.entrer(identifiant: "B", index: 1)
        XCTAssertTrue(mt.demandes.isEmpty)
        XCTAssertEqual(mt.barres.selection.etendues, ["A", "B"], "une fois par écran")
        mt.barres.viderSelection()
        XCTAssertTrue(mt.barres.selection.etendues.isEmpty, "rendue à sa disposition")
    }

    func testSelectionPendantUnSurvol_leBureauVisiteResteEtLaSortieRevient() throws {
        let mt = try monterSelection()
        mt.barres.entrer(identifiant: "A", index: 1)
        XCTAssertEqual(mt.demandes, [2])
        try cliquer(logo(mt, "A", f20, bureau: 2), .commande)
        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertEqual(mt.demandes, [2], "pas de bascule vers le 3")
        XCTAssertEqual(mt.barres.survol?.vu, 2)
        mt.sourisAilleurs()
        mt.barres.sortir()
        XCTAssertEqual(mt.demandes, [2, 1], "retour au bureau de départ")
        XCTAssertEqual(choisies(mt), [20], "la sélection reste le temps de passer à l'autre écran")
    }

    func testDispositionFigee_tantQuUneSelectionExiste() throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        let f13 = Fenetre(id: 13, pid: 9, bundle: "app.e")
        mt.index.fenetresParBureau[2] = [f20, f13]
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(mt.barres.barres["A"]?.contenus[1].fenetres, [f20], "figée")
        mt.barres.viderSelection()
        XCTAssertEqual(mt.barres.barres["A"]?.contenus[1].fenetres, [f20, f13], "reprise")
    }

    func testSurvitAuRafraichissement_parIdentifiant() throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        try cliquer(logo(mt, "A", f20, bureau: 2), .commande)
        try cliquer(logo(mt, "B", f70, bureau: 7), .commande)
        // La fenêtre 10 passe sur le bureau 3, la 20 est fermée.
        mt.index.fenetresParBureau = [1: [f11, f12], 2: [], 3: [f10], 7: [f70]]
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(mt.barres.selection.contenu.fenetres, [
            .init(id: 10, bureau: 3, ecran: "A"),
            .init(id: 70, bureau: 7, ecran: "B"),
        ])
        // Le bureau 7 disparaît : sa fenêtre aussi.
        mt.espaces.ecrans = [Fabrique.bureaux("A", [1, 2, 3], actif: 1), Fabrique.bureaux("B", [8], actif: 8)]
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(choisies(mt), [10])
    }

    func testBureauSupprime_retireDeLaSelection() throws {
        let mt = try monterSelection()
        try cliquer(pastille(mt, "A", 2), .commande)
        mt.espaces.ecrans = [Fabrique.bureaux("A", [1, 2], actif: 1), Fabrique.bureaux("B", [7, 8], actif: 7)]
        mt.barres.rafraichir(force: true)
        XCTAssertTrue(mt.barres.selection.contenu.estVide)
    }
}
