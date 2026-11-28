import XCTest
@testable import TopDock

/// Sélection multiple, derniers cas limites : relâchement manqué, touches du
/// relâchement, bureaux réordonnés, « Fermer N bureaux » (deux écrans, échec, écran retiré),
/// glisser-déposer coupé, fenêtre fermée pendant le menu, annonce du bureau d'arrivée.
@MainActor
final class BarresSelectionSuitesTests: BancSelection {
    // MARK: - Clics

    func testCommandeAppui_relachementManque_niClicNiChangement() async throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f20, bureau: 2), .commande)
        interception.modificateurs = .commande
        XCTAssertTrue(try interception.simuler(.appui(.gauche), en: logo(mt, "A", f10, bureau: 1)))
        interception.modificateurs = []
        bouton = false
        await attente.avancer(EtatGeste.periodeFilet * 3)
        XCTAssertFalse(mt.barres.geste.decideur.attendRelachement, "appui oublié par le filet")
        XCTAssertEqual(choisies(mt), [20], "la sélection ne change pas")
        XCTAssertTrue(mt.demandes.isEmpty, "aucun clic")
    }

    func testAppuiSansCommande_relacheAvecCommande_clicSimple() throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f20, bureau: 2), .commande)
        let point = try pastille(mt, "A", 1)
        XCTAssertTrue(interception.simuler(.appui(.gauche), en: point))
        // Les touches comptent à l'appui : ⌘ tenu au relâchement n'y change rien.
        interception.modificateurs = .commande
        relacher(point)
        interception.modificateurs = []
        XCTAssertTrue(mt.barres.selection.contenu.estVide)
        XCTAssertEqual(mt.demandes, [2], "un clic simple")
    }

    func testGlisserDeposerCoupe_commandeEtMajusculeParCliquerBarre() throws {
        let mt = try monterSelection()
        var reglages = mt.barres.reglages
        reglages.glisserDeposer = false
        mt.barres.reglages = reglages
        interception.modificateurs = .commande
        XCTAssertTrue(try interception.simuler(.appui(.gauche), en: logo(mt, "A", f10, bureau: 1)))
        interception.modificateurs = .majuscule
        XCTAssertTrue(try interception.simuler(.appui(.gauche), en: logo(mt, "A", f12, bureau: 1)))
        interception.modificateurs = []
        XCTAssertEqual(Set(choisies(mt)), [10, 11, 12], "traité dès l'appui")
        XCTAssertTrue(mt.demandes.isEmpty)
    }

    // MARK: - Bureaux

    func testBureauxReordonnesPendantLaSelection_gardesParIdentifiant() throws {
        let mt = try monterSelection()
        try cliquer(pastille(mt, "A", 0), .commande)
        try cliquer(pastille(mt, "A", 2), .commande)
        mt.espaces.ecrans = [Fabrique.bureaux("A", [3, 1, 2], actif: 1), Fabrique.bureaux("B", [7, 8], actif: 7)]
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(mt.barres.selection.contenu.bureaux.map(\.id), [1, 3])
        mt.barres.viderSelection()
        XCTAssertEqual(
            mt.barres.barres["A"]?.contenus.map(\.bureau),
            [3, 1, 2],
            "disposition reprise dans le nouvel ordre"
        )
    }

    func testFermerNBureaux_surDeuxEcrans_ordreEtRefuge() async throws {
        let gestion = GestionBureauxFactice()
        let mt = try monterSelection(gestion: gestion)
        mt.espaces.afficher(8, ecran: "B")
        mt.barres.rafraichir(force: true)
        try cliquer(pastille(mt, "A", 1), .commande)
        try cliquer(pastille(mt, "A", 2), .commande)
        try mt.sourisSurLaBarre("B")
        try cliquer(pastille(mt, "B", 1), .commande)
        mt.barres.fermerBureauxSelection(mt.barres.selection.contenu.bureaux)
        await attendreQue("A fermés, B quitté") { mt.demandes == [7] }
        XCTAssertEqual(gestion.fermetures, [
            .init(rang: 2, nombre: 3, ecran: "A"),
            .init(rang: 1, nombre: 2, ecran: "A"),
        ], "A d'abord, de droite à gauche, sans bascule (le bureau 1 reste affiché)")
        mt.espaces.afficher(7, ecran: "B")
        await attente.avancer(.milliseconds(200))
        await finRangement(mt)
        XCTAssertEqual(gestion.fermetures.last, .init(rang: 1, nombre: 2, ecran: "B"))
        XCTAssertEqual(annonces.last, "3 bureaux fermés")
    }

    func testFermerNBureaux_premierEnEchec_laSuiteSArrete() async throws {
        let gestion = GestionBureauxFactice()
        let mt = try monterSelection(gestion: gestion)
        gestion.erreur = .pasDeChangement
        try cliquer(pastille(mt, "A", 1), .commande)
        try cliquer(pastille(mt, "A", 2), .commande)
        mt.barres.fermerBureauxSelection(mt.barres.selection.contenu.bureaux)
        await finRangement(mt)
        XCTAssertEqual(gestion.fermetures.count, 1, "un échec arrête la suite")
        XCTAssertFalse(mt.barres.operationsBureaux.occupe)
    }

    func testFermerNBureaux_ecranRetireEntreLeMenuEtLeChoix() throws {
        let gestion = GestionBureauxFactice()
        let mt = try monterSelection(gestion: gestion)
        try mt.sourisSurLaBarre("B")
        try cliquer(pastille(mt, "B", 1), .commande)
        let menu = try menu(mt, en: pastille(mt, "B", 1))
        let fermer = try element(menu, "Fermer 1 bureau")
        XCTAssertTrue(fermer.isEnabled)
        mt.espaces.ecrans = [Fabrique.bureaux("A", [1, 2, 3], actif: 1)]
        mt.barres.selection.menu.choisir(fermer)
        XCTAssertEqual(bulles.last, BarresController.ecranDebranche)
        XCTAssertTrue(gestion.fermetures.isEmpty)
        XCTAssertFalse(mt.barres.operationEnCours)
    }

    func testBureauDArrivee_nommeSeulementSiUnSeulBureau() {
        let fenetres: [UInt64: [CGWindowID]] = [1: [10], 2: [20], 3: []]
        let lire: (UInt64) -> [CGWindowID] = { fenetres[$0] ?? [] }
        XCTAssertEqual(BarresController.bureauDArrivee([10], parmi: [1, 2, 3], fenetresDu: lire), 1)
        XCTAssertNil(BarresController.bureauDArrivee([10, 20], parmi: [1, 2, 3], fenetresDu: lire), "deux bureaux")
        XCTAssertNil(BarresController.bureauDArrivee([99], parmi: [1, 2, 3], fenetresDu: lire), "rien retrouvé")
        XCTAssertNil(BarresController.bureauDArrivee([], parmi: [1, 2, 3], fenetresDu: lire))
    }

    // MARK: - Menu

    func testFenetreFermeeEntreLeMenuEtLeChoix_oubliee() async throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        try cliquer(logo(mt, "A", f20, bureau: 2), .commande)
        let menu = try menu(mt, en: logo(mt, "A", f10, bureau: 1))
        mt.index.fenetresParBureau[2] = []
        try mt.barres.selection.menu.choisir(element(menu, "Fermer 2 fenêtres"))
        await finRangement(mt)
        XCTAssertEqual(rangement.demandes, [.fermer([f10], bureau: 1, ecran: "A", retour: 1)])
    }
}

/// ⌘ + clic sur une miniature des aperçus : pas un clic de miniature (aucune fenêtre au premier plan).
@MainActor
final class SelectionApercusTests: XCTestCase {
    func testCommandeClicSurUneMiniature_nAfficheRien() async throws {
        let interception = InterceptionFactice()
        let mt = MontageApercus(interception: interception)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        try mt.survolerLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        await attendreQue("panneau dans les zones") { interception.zones.fenetres.contains(apercus.panel.windowNumber) }
        let zone = try XCTUnwrap(apercus.zoneClic?.cadre)
        let cellule = try XCTUnwrap(apercus.panel.vue.disposition?.cellules[1])
        let point = CGPoint(x: zone.minX + cellule.midX, y: zone.minY + cellule.midY)
        interception.modificateurs = .commande
        XCTAssertTrue(interception.simuler(.appui(.gauche), en: point, fenetre: apercus.panel.windowNumber))
        interception.modificateurs = []
        _ = interception.simuler(.relache(.gauche), en: point)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(mt.actions.premierPlan.isEmpty, "⌘ : la sélection, pas la miniature")
        XCTAssertTrue(mt.barres.selection.contenu.estVide)
    }
}
