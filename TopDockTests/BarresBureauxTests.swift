import XCTest
@testable import TopDock

/// Menus des bureaux et « Nouvelle fenêtre » branchés sur les barres.
@MainActor
final class BarresBureauxTests: XCTestCase {
    private struct Banc {
        let mt: Montage
        let gestion: GestionBureauxFactice
        let attente: AttenteFactice
    }

    private func monter(menusApps: MenusAppsFactices? = nil) -> Banc {
        let gestion = GestionBureauxFactice()
        let attente = AttenteFactice()
        let montage = Montage(attente: attente, gestionBureaux: gestion, menusApps: menusApps)
        gestion.espaces = montage.espaces
        montage.barres.operationsBureaux.signaler = { XCTFail("échec signalé : \($0.texte)") }
        montage.barres.operationsBureaux.annoncer = { _ in }
        addTeardownBlock { @MainActor in montage.barres.masquer() }
        return Banc(mt: montage, gestion: gestion, attente: attente)
    }

    private func evenement() throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(
            with: .rightMouseDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        ))
    }

    /// Ouvre le menu de la pastille (ou du logo), attend la lecture des menus de l'app, et y choisit
    /// l'élément `titre` (après `pendant`, qui change ce qu'il faut pendant que le menu est ouvert).
    private func choisir(
        _ titre: String,
        _ mt: Montage,
        index: Int,
        fenetre: CGWindowID? = nil,
        pendant: () -> Void = {}
    ) async throws {
        var menuOuvert: NSMenu?
        mt.barres.ouvrirMenuContextuel = { menu, _, _ in menuOuvert = menu }
        try mt.barres.ouvrirMenu(identifiant: "A", index: index, fenetre: fenetre, evenement: evenement())
        await mt.barres.menus.lecture?.value
        pendant()
        let menu = try XCTUnwrap(menuOuvert)
        let element = try XCTUnwrap(menu.items.first { $0.title == titre && $0.isEnabled }, "« \(titre) » actif")
        mt.barres.menus.choisir(element)
    }

    func testNouveauBureau_depuisLaPastille() async throws {
        let banc = monter()
        let mt = banc.mt
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        try await choisir("Nouveau bureau à la fin", mt, index: 1)
        XCTAssertEqual(mt.demandes, [2, 1], "retour au bureau de départ avant Mission Control")
        await attendreQue("bureau créé") { mt.barres.barres["A"]?.contenus.map(\.numero) == [1, 2, 3, 4] }
        XCTAssertEqual(banc.gestion.creations, ["A"])
    }

    func testFermerLeBureauAffiche_onVaSurSonVoisinPuisOnLeFerme() async throws {
        let banc = monter()
        let mt = banc.mt
        try await choisir("Fermer le bureau 1", mt, index: 0)
        XCTAssertEqual(mt.demandes, [2], "voisin de droite du premier bureau")
        mt.espaces.afficher(2, ecran: "A")
        await attendreQue("bureau fermé") { mt.barres.barres["A"]?.contenus.map(\.bureau) == [2, 3] }
        XCTAssertEqual(banc.gestion.fermetures, [.init(rang: 0, nombre: 3, ecran: "A")])
    }

    func testFermer_contenusChangesPendantLeMenu_leBonBureauEstFerme() async throws {
        let banc = monter()
        let mt = banc.mt
        mt.espaces.afficher(2, ecran: "A")
        mt.barres.rafraichir(force: true)
        try await choisir("Fermer le bureau 3", mt, index: 2) {
            // Un bureau ajouté devant pendant que le menu est ouvert : les rangs changent.
            mt.espaces.ecrans = [Fabrique.bureaux("A", [9, 1, 2, 3], actif: 2), Fabrique.bureaux("B", [7, 8], actif: 7)]
            mt.barres.rafraichir(force: true)
        }
        await attendreQue("bureau fermé") { !banc.gestion.fermetures.isEmpty }
        XCTAssertEqual(banc.gestion.fermetures, [.init(rang: 3, nombre: 4, ecran: "A")], "le bureau 3 (id 3)")
    }

    func testFermerLeBureauVuAuSurvol_retourAuBureauDeDepart() async throws {
        let banc = monter()
        let mt = banc.mt
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 2)
        mt.espaces.afficher(3, ecran: "A")
        try await choisir("Fermer le bureau 3", mt, index: 2)
        XCTAssertEqual(mt.demandes, [3, 1])
        XCTAssertNil(mt.barres.survol)
        mt.espaces.afficher(1, ecran: "A")
        // Le focus est lu une fois l'écran revenu au bureau de départ (`BarresController+FocusOperation`).
        await banc.attente.avancer(.milliseconds(250))
        await attendreQue("bureau fermé") { banc.gestion.fermetures == [.init(rang: 2, nombre: 3, ecran: "A")] }
    }

    func testFermerLeBureauDeDepartDuSurvol_onVaSurSonVoisin() async throws {
        let banc = monter()
        let mt = banc.mt
        mt.espaces.afficher(2, ecran: "A")
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 2)
        try await choisir("Fermer le bureau 2", mt, index: 1)
        XCTAssertEqual(mt.demandes, [3, 1], "le bureau de départ (2) est évité : son voisin de gauche")
        mt.espaces.afficher(1, ecran: "A")
        await attendreQue("bureau fermé") { !banc.gestion.fermetures.isEmpty }
    }

    func testDernierBureau_fermerGrise() throws {
        let banc = monter()
        let mt = banc.mt
        mt.espaces.ecrans = [Fabrique.bureaux("A", [1], actif: 1), Fabrique.bureaux("B", [7, 8], actif: 7)]
        mt.barres.rafraichir(force: true)
        var actif: Bool?
        mt.barres.ouvrirMenuContextuel = { menu, _, _ in
            actif = menu.items.first { $0.title == "Fermer le bureau 1" }?.isEnabled
        }
        try mt.barres.ouvrirMenu(identifiant: "A", index: 0, fenetre: nil, evenement: evenement())
        XCTAssertEqual(actif, false)
    }

    func testNouvelleFenetre_surLeBureauAffiche() async throws {
        let menusApps = MenusAppsFactices()
        menusApps.menus = [2: [ElementMenuApp("Nouvelle fenêtre", touche: "N")]]
        let banc = monter(menusApps: menusApps)
        let mt = banc.mt
        let fenetre = Fenetre(id: 10, pid: 42, bundle: "app")
        mt.index.fenetresParBureau[1] = [fenetre]
        mt.barres.rafraichir(force: true)
        try await choisir("Nouvelle fenêtre", mt, index: 0, fenetre: 10)
        XCTAssertEqual(mt.actions.premierPlan, [fenetre], "la fenêtre du logo passe d'abord au premier plan")
        await banc.attente.avancer(.milliseconds(200))
        await attendreQue("élément activé") {
            menusApps.actives == [CheminMenu(menu: 2, elements: [0], titre: "Nouvelle fenêtre")]
        }
    }

    func testNouvelleFenetre_surUnAutreBureau_commandeNAuPidDuLogo() async throws {
        let menusApps = MenusAppsFactices()
        menusApps.menus = [2: [ElementMenuApp("Nouveau", touche: "N")]]
        let banc = monter(menusApps: menusApps)
        let mt = banc.mt
        let fenetre = Fenetre(id: 20, pid: 43, bundle: "app")
        mt.index.fenetresParBureau[3] = [fenetre]
        mt.barres.rafraichir(force: true)
        try await choisir("Nouveau", mt, index: 2, fenetre: 20)
        XCTAssertEqual(mt.demandes, [3])
        XCTAssertTrue(mt.actions.premierPlan.isEmpty, "on attend l'arrivée sur le bureau")
        mt.espaces.afficher(3, ecran: "A")
        await banc.attente.avancer(.milliseconds(250))
        await attendreQue("⌘N envoyé") { menusApps.commandesN == [43] }
        XCTAssertEqual(mt.actions.premierPlan, [fenetre])
    }

    func testNouvelleFenetre_bureauJamaisAffiche_rien() async throws {
        let menusApps = MenusAppsFactices()
        menusApps.menus = [2: [ElementMenuApp("Nouvelle fenêtre")]]
        let banc = monter(menusApps: menusApps)
        let mt = banc.mt
        mt.index.fenetresParBureau[3] = [Fenetre(id: 20, pid: 43, bundle: "app")]
        mt.barres.rafraichir(force: true)
        try await choisir("Nouvelle fenêtre", mt, index: 2, fenetre: 20)
        await banc.attente.avancer(.seconds(2))
        XCTAssertTrue(mt.actions.premierPlan.isEmpty)
        XCTAssertTrue(menusApps.actives.isEmpty, "pas de fenêtre ouverte sur le mauvais bureau")
    }

    func testNouvelleFenetre_appQuittee_rafraichitSansRienOuvrir() async throws {
        let menusApps = MenusAppsFactices()
        menusApps.menus = [2: [ElementMenuApp("Nouvelle fenêtre")]]
        let banc = monter(menusApps: menusApps)
        let mt = banc.mt
        mt.index.fenetresParBureau[1] = [Fenetre(id: 10, pid: 42, bundle: "app")]
        mt.barres.rafraichir(force: true)
        let lectures = mt.index.lectures
        try await choisir("Nouvelle fenêtre", mt, index: 0, fenetre: 10) {
            mt.actions.appsQuittees.insert(42)
        }
        XCTAssertTrue(mt.actions.premierPlan.isEmpty)
        XCTAssertGreaterThan(mt.index.lectures, lectures, "l'index est relu")
        await banc.attente.avancer(.milliseconds(300))
        XCTAssertTrue(menusApps.actives.isEmpty)
    }

    func testNouvelleFenetre_fenetrePartieDesPastilles_rien() async throws {
        let menusApps = MenusAppsFactices()
        menusApps.menus = [2: [ElementMenuApp("Nouvelle fenêtre")]]
        let banc = monter(menusApps: menusApps)
        let mt = banc.mt
        mt.index.fenetresParBureau[1] = [Fenetre(id: 10, pid: 42, bundle: "app")]
        mt.barres.rafraichir(force: true)
        try await choisir("Nouvelle fenêtre", mt, index: 0, fenetre: 10) {
            mt.index.fenetresParBureau[1] = []
            mt.barres.rafraichir(force: true)
        }
        XCTAssertTrue(mt.demandes.isEmpty)
        XCTAssertTrue(mt.actions.premierPlan.isEmpty)
    }
}
