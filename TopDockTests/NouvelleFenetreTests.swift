import XCTest
@testable import TopDock

/// Choix de l'élément de menu « Nouvelle fenêtre » (ou de ⌘N) d'après les menus d'une app.
final class ChoixNouvelleFenetreTests: XCTestCase {
    private func choisir(_ menus: MenusAppsFactices) -> MoyenNouvelleFenetre? {
        ChoixNouvelleFenetre.choisir(dans: menus, pid: 42)
    }

    private func menu(_ titre: String, _ rang: Int, _ elements: [Int]) -> MoyenNouvelleFenetre {
        MoyenNouvelleFenetre(
            chemin: CheminMenu(menu: rang, elements: elements, titre: titre),
            genre: .menu,
            libelle: "Nouvelle fenêtre"
        )
    }

    func testTitreExact_dansFichier_barreLueUneFois() {
        let menus = MenusAppsFactices()
        menus.menus = [2: [
            ElementMenuApp("Nouvel onglet", touche: "T"),
            ElementMenuApp("Nouvelle fenêtre", touche: "N"),
            ElementMenuApp("Nouvelle fenêtre privée", touche: "P", modificateurs: 1),
        ]]
        XCTAssertEqual(choisir(menus), menu("Nouvelle fenêtre", 2, [1]))
        XCTAssertEqual(menus.lus, [2])
        XCTAssertEqual(menus.barresLues, 1)
    }

    func testTitreAnglaisAvecPointsDeSuspension() {
        let menus = MenusAppsFactices()
        menus.menus = [2: [ElementMenuApp("New Text File", touche: "N"), ElementMenuApp("New Window…")]]
        XCTAssertEqual(choisir(menus), menu("New Window…", 2, [1]))
    }

    func testPrefixe_nouvelleFenetreFinder() {
        let menus = MenusAppsFactices()
        menus.menus = [2: [ElementMenuApp("Nouvelle fenêtre Finder", touche: "N")]]
        XCTAssertEqual(choisir(menus), menu("Nouvelle fenêtre Finder", 2, [0]))
    }

    func testPriorite_unTitreConnuDansUnAutreMenuPasseAvantCommandeN() {
        let menus = MenusAppsFactices()
        menus.menus = [2: [ElementMenuApp("Nouveau", touche: "N")], 3: [ElementMenuApp("New Window")]]
        XCTAssertEqual(choisir(menus), menu("New Window", 3, [0]))
        XCTAssertEqual(menus.lus, [2, 1, 3])
    }

    func testFenetrePriveeExclue_puisCommandeNAvecSonVraiTitre() {
        let menus = MenusAppsFactices()
        menus.menus = [2: [ElementMenuApp("Nouvelle fenêtre privée", touche: "N")]]
        let moyen = choisir(menus)
        XCTAssertEqual(moyen?.genre, .commandeN)
        XCTAssertEqual(moyen?.libelle, "Nouvelle fenêtre privée")
    }

    func testCommandeN_libelleHonnete() {
        let menus = MenusAppsFactices()
        menus.menus = [2: [ElementMenuApp("Nouvelle note", touche: "N")]]
        let moyen = choisir(menus)
        XCTAssertEqual(moyen?.genre, .commandeN)
        XCTAssertEqual(moyen?.libelle, "Nouvelle note", "pas « Nouvelle fenêtre » pour une note")
        XCTAssertEqual(moyen?.chemin, CheminMenu(menu: 2, elements: [0], titre: "Nouvelle note"))
    }

    func testCommandeNAuTitreVide_ignoree() {
        let menus = MenusAppsFactices()
        menus.menus = [2: [ElementMenuApp("", touche: "N")]]
        XCTAssertNil(choisir(menus))
    }

    func testTitreVideAvantLeBon_ignore() {
        let menus = MenusAppsFactices()
        menus.menus = [2: [ElementMenuApp(""), ElementMenuApp("Nouvelle fenêtre")]]
        XCTAssertEqual(choisir(menus), menu("Nouvelle fenêtre", 2, [1]))
    }

    func testSousMenu_premierElementActif() {
        let menus = MenusAppsFactices()
        menus.menus = [2: [ElementMenuApp("Nouvelle fenêtre", sousMenu: true)]]
        menus.sousMenus = [[2, 0]: [
            ElementMenuApp("Profil grisé", actif: false),
            ElementMenuApp("Nouvelle fenêtre avec le profil – Basic", touche: "N"),
        ]]
        XCTAssertEqual(choisir(menus), menu("Nouvelle fenêtre avec le profil – Basic", 2, [0, 1]))
    }

    /// Xcode : « File › New › Window », sans « Nouvelle fenêtre » au premier niveau.
    func testFenetreDansLeSousMenuNouveau() {
        let menus = MenusAppsFactices()
        menus.menus = [2: [ElementMenuApp("New", sousMenu: true), ElementMenuApp("Open…", touche: "O")]]
        menus.sousMenus = [[2, 0]: [
            ElementMenuApp("File…", touche: "N"),
            ElementMenuApp("Window", touche: "T", modificateurs: 1),
        ]]
        XCTAssertEqual(choisir(menus), menu("Window", 2, [0, 1]))
    }

    func testFenetreGriseeDansNouveau_commandeNEnRepli() {
        let menus = MenusAppsFactices()
        menus.menus = [2: [ElementMenuApp("Nouveau", sousMenu: true), ElementMenuApp("Nouvelle note", touche: "N")]]
        menus.sousMenus = [[2, 0]: [ElementMenuApp("Fenêtre", actif: false)]]
        XCTAssertEqual(choisir(menus)?.genre, .commandeN)
    }

    func testElementGrise_grise() {
        let menus = MenusAppsFactices()
        menus.menus = [2: [ElementMenuApp("Nouvelle fenêtre", touche: "N", actif: false)]]
        XCTAssertNil(choisir(menus))
    }

    func testCommandeNGrisee_grise() {
        let menus = MenusAppsFactices()
        menus.menus = [2: [ElementMenuApp("Nouvel album", touche: "N", actif: false)]]
        XCTAssertNil(choisir(menus))
    }

    func testCommandeNAvecModificateur_neComptePas() {
        let menus = MenusAppsFactices()
        menus.menus = [2: [ElementMenuApp("Nouveau dossier", touche: "N", modificateurs: 1)]]
        XCTAssertNil(choisir(menus))
    }

    func testBarreIllisible_grise_jamaisDeCommandeNAlAveugle() {
        let menus = MenusAppsFactices()
        menus.menus = nil
        XCTAssertNil(choisir(menus))
    }

    func testSansAccessibilite_grise() {
        let menus = MenusAppsFactices()
        menus.autorise = false
        menus.menus = [2: [ElementMenuApp("Nouvelle fenêtre")]]
        XCTAssertNil(choisir(menus))
        XCTAssertEqual(menus.barresLues, 0)
    }

    func testOuvrir_titreVerifie() throws {
        let menus = MenusAppsFactices()
        menus.menus = [2: [ElementMenuApp("Nouvelle fenêtre")]]
        let moyen = try XCTUnwrap(choisir(menus))
        XCTAssertEqual(menus.ouvrir(moyen, pid: 42), moyen)
        XCTAssertEqual(menus.actives, [moyen.chemin])
    }

    func testOuvrir_menuChange_nouveauChoix() throws {
        let menus = MenusAppsFactices()
        menus.menus = [2: [ElementMenuApp("Nouvelle fenêtre")]]
        let moyen = try XCTUnwrap(choisir(menus))
        menus.menus = [2: [ElementMenuApp("Nouvel onglet"), ElementMenuApp("Nouvelle fenêtre")]]
        XCTAssertEqual(menus.ouvrir(moyen, pid: 42)?.chemin.elements, [1])
        XCTAssertEqual(menus.actives.map(\.elements), [[1]])
    }

    func testOuvrir_menuChangeSansCorrespondance_rien() throws {
        let menus = MenusAppsFactices()
        menus.menus = [2: [ElementMenuApp("Nouvelle fenêtre")]]
        let moyen = try XCTUnwrap(choisir(menus))
        menus.menus = [2: [ElementMenuApp("Nouveau", touche: "N")]]
        XCTAssertNil(menus.ouvrir(moyen, pid: 42))
        XCTAssertTrue(menus.actives.isEmpty)
        XCTAssertTrue(menus.commandesN.isEmpty)
    }

    func testOuvrir_commandeNAuPidDeLApp() throws {
        let menus = MenusAppsFactices()
        menus.menus = [2: [ElementMenuApp("Nouveau", touche: "N")]]
        let moyen = try XCTUnwrap(choisir(menus))
        menus.ouvrir(moyen, pid: 42)
        XCTAssertEqual(menus.commandesN, [42])
    }
}

/// Menus du clic droit : « Nouvelle fenêtre », « Nouveau bureau à la fin », « Fermer le bureau ».
@MainActor
final class MenusBureauxTests: XCTestCase {
    private let fenetre = Fenetre(id: 10, pid: 42, bundle: "com.exemple.app")

    private func titres(_ menu: NSMenu) -> [String] {
        menu.items.filter { !$0.isSeparatorItem }.map(\.title)
    }

    private func element(_ menu: NSMenu, _ titre: String) throws -> NSMenuItem {
        try XCTUnwrap(menu.items.first { $0.title == titre })
    }

    func testMenuDuLogo_nouvelleFenetreLueHorsDuFilPuisActive() async throws {
        let menusApps = MenusAppsFactices()
        menusApps.menus = [2: [ElementMenuApp("Nouvelle fenêtre", touche: "N")]]
        let menus = MenusContextuels(actions: ActionsFactices(), fenetres: FenetresFactices(), menusApps: menusApps)
        var demande: (fenetre: Fenetre, moyen: MoyenNouvelleFenetre)?
        menus.nouvelleFenetre = { demande = ($0, $1) }
        let menu = menus.menuLogo(index: 1, fenetre: fenetre)
        XCTAssertEqual(
            titres(menu),
            ["Afficher la fenêtre", "Nouvelle fenêtre", "Fermer la fenêtre", "Masquer App 42", "Quitter App 42"]
        )
        let nouvelle = try element(menu, "Nouvelle fenêtre")
        XCTAssertFalse(nouvelle.isEnabled, "grisé pendant la lecture")
        await menus.lecture?.value
        XCTAssertTrue(nouvelle.isEnabled)
        menus.choisir(nouvelle)
        XCTAssertEqual(demande?.fenetre, fenetre)
        XCTAssertEqual(demande?.moyen.chemin, CheminMenu(menu: 2, elements: [0], titre: "Nouvelle fenêtre"))
    }

    func testMenuDuLogo_vraiTitreQuandCeNestPasUneFenetre() async throws {
        let menusApps = MenusAppsFactices()
        menusApps.menus = [2: [ElementMenuApp("Nouvel événement", touche: "N")]]
        let menus = MenusContextuels(actions: ActionsFactices(), fenetres: FenetresFactices(), menusApps: menusApps)
        let menu = menus.menuLogo(index: 0, fenetre: fenetre)
        await menus.lecture?.value
        XCTAssertTrue(try element(menu, "Nouvel événement").isEnabled)
    }

    func testMenuDuLogo_cacheParAppPendant30Secondes() async {
        let menusApps = MenusAppsFactices()
        menusApps.menus = [2: [ElementMenuApp("Nouvelle fenêtre")]]
        let menus = MenusContextuels(actions: ActionsFactices(), fenetres: FenetresFactices(), menusApps: menusApps)
        var maintenant = Date(timeIntervalSinceReferenceDate: 0)
        menus.horloge = { maintenant }
        _ = menus.menuLogo(index: 0, fenetre: fenetre)
        await menus.lecture?.value
        let menu = menus.menuLogo(index: 0, fenetre: fenetre)
        XCTAssertEqual(menu.items.first { $0.title == "Nouvelle fenêtre" }?.isEnabled, true, "du cache, aussitôt")
        XCTAssertEqual(menusApps.barresLues, 1)
        maintenant += 31
        _ = menus.menuLogo(index: 0, fenetre: fenetre)
        await menus.lecture?.value
        XCTAssertEqual(menusApps.barresLues, 2)
    }

    func testMenuDuLogo_rienTrouve_redemandeApres3Secondes() async {
        let menusApps = MenusAppsFactices()
        menusApps.menus = nil
        let menus = MenusContextuels(actions: ActionsFactices(), fenetres: FenetresFactices(), menusApps: menusApps)
        var maintenant = Date(timeIntervalSinceReferenceDate: 0)
        menus.horloge = { maintenant }
        _ = menus.menuLogo(index: 0, fenetre: fenetre)
        await menus.lecture?.value
        maintenant += 2
        _ = menus.menuLogo(index: 0, fenetre: fenetre)
        await menus.lecture?.value
        XCTAssertEqual(menusApps.barresLues, 1)
        maintenant += 2
        _ = menus.menuLogo(index: 0, fenetre: fenetre)
        await menus.lecture?.value
        XCTAssertEqual(menusApps.barresLues, 2)
    }

    func testMenuDuLogo_nouvelleFenetreGriseeSansMoyen() async throws {
        let menusApps = MenusAppsFactices()
        menusApps.menus = [2: [ElementMenuApp("Ouvrir…", touche: "O")]]
        let menus = MenusContextuels(actions: ActionsFactices(), fenetres: FenetresFactices(), menusApps: menusApps)
        var demandes = 0
        menus.nouvelleFenetre = { _, _ in demandes += 1 }
        let menu = menus.menuLogo(index: 0, fenetre: fenetre)
        await menus.lecture?.value
        let nouvelle = try element(menu, "Nouvelle fenêtre")
        XCTAssertFalse(nouvelle.isEnabled)
        menus.choisir(nouvelle)
        XCTAssertEqual(demandes, 0)
    }

    func testMenuDuLogo_sansMenusDesApps_pasDeNouvelleFenetre() {
        let menus = MenusContextuels(actions: ActionsFactices(), fenetres: FenetresFactices())
        XCTAssertFalse(titres(menus.menuLogo(index: 0, fenetre: fenetre)).contains("Nouvelle fenêtre"))
    }

    func testMenuDeLaPastille_ordreEtFermerParIdentifiant() throws {
        let menus = MenusContextuels(actions: ActionsFactices(), fenetres: FenetresFactices())
        var crees = 0
        var fermes: [UInt64] = []
        menus.nouveauBureau = { crees += 1 }
        menus.fermerBureau = { fermes.append($0) }
        menus
            .offreBureaux = { _ in
                OffreBureaux(autorise: true, limiteAtteinte: false, peutFermer: true, destination: 2)
            }
        let menu = menus.menuPastille(index: 2, contenu: ContenuPastille(bureau: 5, numero: 3, fenetres: [fenetre]))
        XCTAssertEqual(menu.items.map { $0.isSeparatorItem ? "—" : $0.title }, [
            "Aller au bureau 3", "App 42", "—", "Nouveau bureau à la fin", "Ouvrir Mission Control", "—",
            "Fermer le bureau 3",
        ])
        let fermer = try element(menu, "Fermer le bureau 3")
        XCTAssertTrue(fermer.isEnabled)
        XCTAssertEqual(fermer.toolTip, "Sa fenêtre ira sur le bureau 2")
        try menus.choisir(element(menu, "Nouveau bureau à la fin"))
        menus.choisir(fermer)
        XCTAssertEqual(crees, 1)
        XCTAssertEqual(fermes, [5], "le bureau par son identifiant")
    }

    func testInfobulle_plusieursFenetres() {
        XCTAssertEqual(MenusContextuels.destinationFenetres(3, vers: 1), "Ses 3 fenêtres iront sur le bureau 1")
        XCTAssertNil(MenusContextuels.destinationFenetres(0, vers: 1))
    }

    func testMenuDeLaPastille_dernierBureau_fermerGrise() throws {
        let menus = MenusContextuels(actions: ActionsFactices(), fenetres: FenetresFactices())
        menus.offreBureaux = { _ in OffreBureaux(autorise: true, limiteAtteinte: false, peutFermer: false) }
        let menu = menus.menuPastille(index: 0, contenu: ContenuPastille(bureau: 1, numero: 1, fenetres: []))
        XCTAssertFalse(try element(menu, "Fermer le bureau 1").isEnabled)
        XCTAssertTrue(try element(menu, "Nouveau bureau à la fin").isEnabled)
    }

    func testMenuDeLaPastille_sansAccessibilite_grisesAvecInfobulle() throws {
        let menus = MenusContextuels(actions: ActionsFactices(), fenetres: FenetresFactices())
        menus.offreBureaux = { _ in OffreBureaux(autorise: false, limiteAtteinte: false, peutFermer: true) }
        let menu = menus.menuPastille(index: 0, contenu: ContenuPastille(bureau: 1, numero: 1, fenetres: []))
        for titre in ["Nouveau bureau à la fin", "Fermer le bureau 1"] {
            let item = try element(menu, titre)
            XCTAssertFalse(item.isEnabled)
            XCTAssertEqual(item.toolTip, "Nécessite l'autorisation Accessibilité")
        }
    }

    func testMenuDeLaPastille_voieIndisponible_grisesAvecInfobulle() throws {
        let menus = MenusContextuels(actions: ActionsFactices(), fenetres: FenetresFactices())
        menus.offreBureaux = { _ in
            // Même sans Accessibilité ni place, c'est la version de macOS qui est dite.
            OffreBureaux(autorise: false, limiteAtteinte: true, peutFermer: true, destination: 1, indisponible: true)
        }
        let fenetre = Fenetre(id: 10, pid: 1, bundle: "app")
        let menu = menus.menuPastille(index: 0, contenu: ContenuPastille(bureau: 1, numero: 1, fenetres: [fenetre]))
        for titre in ["Nouveau bureau à la fin", "Fermer le bureau 1"] {
            let item = try element(menu, titre)
            XCTAssertFalse(item.isEnabled)
            XCTAssertEqual(item.toolTip, "Indisponible sur cette version de macOS ; utilisez Mission Control")
        }
    }

    func testMenuDeLaPastille_seizeBureaux_nouveauGrise() throws {
        let menus = MenusContextuels(actions: ActionsFactices(), fenetres: FenetresFactices())
        menus.offreBureaux = { _ in OffreBureaux(autorise: true, limiteAtteinte: true, peutFermer: true) }
        let menu = menus.menuPastille(index: 0, contenu: ContenuPastille(bureau: 1, numero: 1, fenetres: []))
        let nouveau = try element(menu, "Nouveau bureau à la fin")
        XCTAssertFalse(nouveau.isEnabled)
        XCTAssertEqual(nouveau.toolTip, "macOS ne permet pas plus de 16 bureaux par écran", "sans point final")
    }

    func testMenuDeLaPastille_sansGestion_niNouveauNiFermer() {
        let menus = MenusContextuels(actions: ActionsFactices(), fenetres: FenetresFactices())
        let menu = menus.menuPastille(index: 0, contenu: ContenuPastille(bureau: 1, numero: 1, fenetres: []))
        XCTAssertEqual(titres(menu), ["Aller au bureau 1", "Ouvrir Mission Control"])
    }
}
