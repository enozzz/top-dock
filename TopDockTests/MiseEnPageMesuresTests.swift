import XCTest
@testable import TopDock

@MainActor
final class MiseEnPageMesuresTests: XCTestCase {
    private let grand = Fabrique.ecran("GRAND", x: 0, largeur: 2560)
    private let petit = Fabrique.ecran("PETIT", x: 2560, largeur: 1920)

    private func service(
        _ accessibilite: AccessibiliteFactice,
        fenetres: FenetresFactices = FenetresFactices(),
        evenements: Evenements = Evenements()
    ) -> MiseEnPage {
        let service = MiseEnPage(
            accessibilite: accessibilite,
            fenetres: fenetres,
            ecrans: EcransFactices(ecrans: [grand, petit]),
            evenements: evenements
        )
        // Le plafond des sondes est essayé dans MiseEnPageFiabiliteTests ; ici, une mesure va au bout.
        service.icones.sondesMax = 200
        return service
    }

    private func menus(x debut: CGFloat, largeur: CGFloat) -> [CGRect] {
        [CGRect(x: debut, y: 0, width: 30, height: 24), CGRect(x: debut + 30, y: 0, width: largeur - 30, height: 24)]
    }

    func testSansAccessibilite_placeReduite() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.autorise = false
        let service = service(accessibilite)
        XCTAssertFalse(service.mesurerTout())
        XCTAssertEqual(service.place(pour: grand).finMenus, MiseEnPage.placeReduite(largeurEcran: 2560))
        XCTAssertEqual(service.place(pour: grand).debutIcones, MiseEnPage.placeReduite(largeurEcran: 2560))
    }

    func testMenusDeLAppDevantSurLEcranDeSesMenus() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 1, nom: "Safari")
        accessibilite.menus[1] = menus(x: 2560, largeur: 500)
        let evenements = Evenements()
        var recus: [Evenement] = []
        evenements.abonner { recus.append($0) }
        let service = service(accessibilite, evenements: evenements)

        XCTAssertTrue(service.mesurerMenus())
        XCTAssertEqual(service.ecranActif, "PETIT")
        XCTAssertEqual(service.place(pour: petit).finMenus, 510)
        XCTAssertEqual(recus, [.mesures])
        XCTAssertFalse(service.mesurerMenus(), "mesure inchangée : pas de nouvel événement")
        XCTAssertEqual(recus.count, 1)
    }

    func testEcranSansFocus_menusEnGriseDeSonApp() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 1, nom: "Safari")
        accessibilite.menus[1] = menus(x: 0, largeur: 500)
        accessibilite.apps[2] = AppInfo(pid: 2, nom: "Notes")
        accessibilite.menus[2] = menus(x: 0, largeur: 300)
        let fenetres = FenetresFactices()
        fenetres.affichage = [Fabrique.description(20, pid: 2, cadre: CGRect(x: 2700, y: 100, width: 800, height: 600))]
        let service = service(accessibilite, fenetres: fenetres)

        service.mesurerMenus()
        XCTAssertEqual(service.ecranActif, "GRAND")
        XCTAssertEqual(service.place(pour: grand).finMenus, 510)
        XCTAssertEqual(service.place(pour: petit).finMenus, 310)
    }

    func testMenusPartisSurLAutreEcran_seulLeNomEstReserve() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 1, nom: "Firefox")
        accessibilite.apps[1] = AppInfo(pid: 1, nom: "Firefox")
        accessibilite.menus[1] = menus(x: 0, largeur: 600)
        let fenetres = FenetresFactices()
        // Incrustation vidéo de Firefox sur le petit écran, ses menus sur le grand écran.
        fenetres.affichage = [Fabrique.description(30, pid: 1, cadre: CGRect(x: 3000, y: 300, width: 400, height: 300))]
        let service = service(accessibilite, fenetres: fenetres)

        service.mesurerMenus()
        XCTAssertEqual(service.place(pour: grand).finMenus, 610)
        XCTAssertEqual(service.place(pour: petit).finMenus, MiseEnPage.largeurNom("Firefox"))
    }

    func testEcranDesMenusDApresLAbscisseSeulement() {
        let accessibilite = AccessibiliteFactice()
        // Obsidian donne une ordonnée fausse (0 au lieu du haut du petit écran).
        accessibilite.menus[7] = [CGRect(x: 2600, y: -500, width: 40, height: 24)]
        let service = service(accessibilite)
        XCTAssertEqual(service.ecranDesMenus(7, ecrans: [grand, petit]), petit)
    }

    func testIconesPlusLarges_prisesToutDeSuite_plusEtroites_enAttente() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.icones = 1900 ... 2560
        let service = service(accessibilite)

        XCTAssertTrue(service.mesurerIcones())
        let premiere = service.debutIcones["GRAND"] ?? 0
        XCTAssertEqual(premiere, 670, accuracy: 16)

        accessibilite.icones = 2100 ... 2560
        XCTAssertFalse(service.mesurerIcones(), "place gagnée : pas prise toute seule")
        XCTAssertEqual(service.debutIcones["GRAND"] ?? 0, premiere)
        XCTAssertNotNil(service.debutIconesEnAttente["GRAND"])

        service.prendrePlaceEnAttente()
        XCTAssertEqual(service.debutIcones["GRAND"] ?? 0, 470, accuracy: 16)
    }

    func testSondageAutourDuBordConnu_peuDeSondes() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.icones = 1900 ... 2560
        let service = service(accessibilite)
        service.mesurerIcones()
        accessibilite.sondes = 0
        service.mesurerIcones()
        XCTAssertLessThanOrEqual(accessibilite.sondes, 7, "dont une sonde du fond de la barre")
    }

    func testLargeurMenus() {
        XCTAssertEqual(MiseEnPage.largeurMenus([]), 0)
        XCTAssertEqual(MiseEnPage.largeurMenus(menus(x: 100, largeur: 400)), 410)
    }

    // MARK: - Un seul mouvement

    private func abonne(_ evenements: Evenements) -> () -> [Evenement] {
        var recus: [Evenement] = []
        evenements.abonner { recus.append($0) }
        return { recus }
    }

    func testMesurerTout_publieUneSeuleFois() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 1, nom: "Safari")
        accessibilite.menus[1] = menus(x: 0, largeur: 500)
        accessibilite.icones = 1900 ... 2560
        let evenements = Evenements()
        let recus = abonne(evenements)
        let service = service(accessibilite, evenements: evenements)

        XCTAssertTrue(service.mesurerTout())
        XCTAssertEqual(service.place(pour: grand).finMenus, 510)
        XCTAssertEqual(service.debutIcones["GRAND"] ?? 0, 670, accuracy: 4)
        XCTAssertEqual(recus(), [.mesures], "menus et icônes changés : un seul événement")
    }

    func testChangementDeMenus_mesureLesIconesEtPrendLaPlaceEnAttente() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 1, nom: "Safari")
        accessibilite.menus[1] = menus(x: 0, largeur: 500)
        accessibilite.icones = 1900 ... 2560
        let evenements = Evenements()
        let recus = abonne(evenements)
        let service = service(accessibilite, evenements: evenements)
        service.mesurerTout()

        // Icônes plus étroites : place gagnée mise en attente, sans mouvement.
        accessibilite.icones = 2100 ... 2560
        XCTAssertFalse(service.mesurerIcones())
        XCTAssertNotNil(service.debutIconesEnAttente["GRAND"])
        XCTAssertEqual(recus().count, 1)

        // Les menus changent : la place en attente est prise avec eux, en un seul mouvement.
        accessibilite.menus[1] = menus(x: 0, largeur: 600)
        XCTAssertTrue(service.mesurerMenus())
        XCTAssertEqual(service.place(pour: grand).finMenus, 610)
        XCTAssertEqual(service.debutIcones["GRAND"] ?? 0, 470, accuracy: 4)
        XCTAssertNil(service.debutIconesEnAttente["GRAND"])
        XCTAssertEqual(recus().count, 2)
    }

    func testChangementDeMenus_mesureAussiLesIcones() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 1, nom: "Safari")
        accessibilite.menus[1] = menus(x: 0, largeur: 500)
        accessibilite.icones = 1900 ... 2560
        let evenements = Evenements()
        let recus = abonne(evenements)
        let service = service(accessibilite, evenements: evenements)
        service.mesurerTout()

        // Une nouvelle app (menus) et une icône de plus en même temps : un seul mouvement.
        accessibilite.menus[1] = menus(x: 0, largeur: 300)
        accessibilite.icones = 1800 ... 2560
        XCTAssertTrue(service.mesurerMenus())
        XCTAssertEqual(service.debutIcones["GRAND"] ?? 0, 770, accuracy: 4)
        XCTAssertEqual(recus().count, 2)
    }

    func testMenusInchanges_pasDeSondeDesIcones() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 1, nom: "Safari")
        accessibilite.menus[1] = menus(x: 0, largeur: 500)
        accessibilite.icones = 1900 ... 2560
        let service = service(accessibilite)
        service.mesurerTout()
        accessibilite.sondes = 0
        XCTAssertFalse(service.mesurerMenus())
        XCTAssertEqual(accessibilite.sondes, 0)
    }

    func testIconesRevenuesALeurLargeur_attenteOubliee() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.icones = 1900 ... 2560
        let service = service(accessibilite)
        service.mesurerIcones()
        let largeur = service.debutIcones["GRAND"] ?? 0

        accessibilite.icones = 2100 ... 2560
        service.mesurerIcones()
        XCTAssertNotNil(service.debutIconesEnAttente["GRAND"])

        accessibilite.icones = 1900 ... 2560
        XCTAssertFalse(service.mesurerIcones())
        XCTAssertNil(service.debutIconesEnAttente["GRAND"], "attente périmée")
        service.prendrePlaceEnAttente()
        XCTAssertEqual(service.debutIcones["GRAND"] ?? 0, largeur)
    }

    // MARK: - Barre étendue devant les icônes

    func testBarreEtendueDevantLesIcones_rienNestNoteNiPris() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 1, nom: "Safari")
        accessibilite.menus[1] = menus(x: 0, largeur: 500)
        accessibilite.icones = 1900 ... 2560
        let evenements = Evenements()
        let recus = abonne(evenements)
        let service = service(accessibilite, evenements: evenements)
        service.mesurerTout()
        let largeur = service.debutIcones["GRAND"] ?? 0

        // Icônes plus étroites : place gagnée en attente.
        accessibilite.icones = 2100 ... 2560
        service.mesurerIcones()
        let attente = service.debutIconesEnAttente["GRAND"]
        XCTAssertNotNil(attente)

        // La barre étendue passe devant les icônes : la sonde la voit, elle abandonne.
        accessibilite.notrePanneau = 1700 ... 2300
        XCTAssertFalse(service.mesurerIcones())
        XCTAssertEqual(service.debutIcones["GRAND"] ?? 0, largeur)
        XCTAssertNil(service.debutIconesEnAttente["GRAND"], "attente oubliée : on ne sait plus où sont les icônes")

        // Même avec un changement des menus, la place en attente n'est pas prise.
        accessibilite.menus[1] = menus(x: 0, largeur: 600)
        XCTAssertTrue(service.mesurerMenus())
        XCTAssertEqual(service.debutIcones["GRAND"] ?? 0, largeur, "aucune place prise")
        XCTAssertNil(service.debutIconesEnAttente["GRAND"])
        XCTAssertEqual(recus().count, 2, "mesure initiale, puis menus seulement")

        // La barre rétractée, la mesure suivante reprend normalement.
        accessibilite.notrePanneau = nil
        accessibilite.menus[1] = menus(x: 0, largeur: 500)
        XCTAssertTrue(service.mesurerMenus())
        XCTAssertEqual(service.debutIcones["GRAND"] ?? 0, 470, accuracy: 4)
    }

    func testBarreEtendueSansBordConnu_aucuneMesure() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.icones = 1900 ... 2560
        accessibilite.notrePanneau = 1800 ... 2000
        let service = service(accessibilite)
        // Seul le petit écran (sans icône) conclut : sa première mesure complète compte comme un changement.
        service.mesurerIcones()
        XCTAssertFalse(service.icones.completes.contains("GRAND"), "masquée : pas une mesure complète")
        XCTAssertEqual(service.debutIcones["GRAND"] ?? 0, 0)
        XCTAssertNil(service.debutIconesEnAttente["GRAND"])
        // Pas compté comme un balayage vide : la mesure suivante, barre rétractée, sonde aussitôt.
        accessibilite.notrePanneau = nil
        XCTAssertTrue(service.mesurerIcones())
        XCTAssertEqual(service.debutIcones["GRAND"] ?? 0, 670, accuracy: 4)
    }

    // MARK: - Menus

    func testEcranSansApp_placeParDefautSansFinder() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 1, nom: "Safari")
        accessibilite.menus[1] = menus(x: 0, largeur: 500)
        let service = service(accessibilite)
        service.mesurerMenus()
        // Aucune fenêtre sur le petit écran, Finder illisible : place par défaut, et non le seul logo Apple.
        XCTAssertEqual(service.place(pour: petit).finMenus, MiseEnPage.finMenusParDefaut)
    }

    func testMenusLusUneSeuleFoisParAppEtParMesure() {
        let accessibilite = AccessibiliteComptee()
        accessibilite.appDevant = AppInfo(pid: 1, nom: "Safari")
        accessibilite.apps[2] = AppInfo(pid: 2, nom: "Notes")
        accessibilite.menus[1] = menus(x: 0, largeur: 500)
        accessibilite.menus[2] = menus(x: 0, largeur: 300)
        let fenetres = FenetresFactices()
        fenetres.affichage = [Fabrique.description(20, pid: 2, cadre: CGRect(x: 2700, y: 100, width: 800, height: 600))]
        let service = MiseEnPage(
            accessibilite: accessibilite,
            fenetres: fenetres,
            ecrans: EcransFactices(ecrans: [grand, petit]),
            evenements: Evenements()
        )
        service.mesurerMenus()
        XCTAssertEqual(accessibilite.lecturesMenus, [1: 1, 2: 1])
    }

    // MARK: - Sonde des icônes

    func testAucuneIconeTrouvee_balayagesEspaces() {
        let accessibilite = AccessibiliteFactice()
        let service = service(accessibilite)
        service.mesurerIcones()
        let unBalayage = accessibilite.sondes
        XCTAssertGreaterThan(unBalayage, 0)
        for _ in 0 ..< 29 {
            service.mesurerIcones()
        }
        // 30 mesures (2 min 30 au rythme du filet) : 4 balayages au plus au lieu de 30.
        XCTAssertLessThanOrEqual(accessibilite.sondes, 4 * unBalayage)
    }
}

/// Doublure qui compte les lectures des menus de chaque app.
@MainActor
final class AccessibiliteComptee: AccessibiliteSysteme {
    var autorise = true
    var appDevant: AppInfo?
    var apps: [pid_t: AppInfo] = [:]
    var menus: [pid_t: [CGRect]] = [:]
    private(set) var lecturesMenus: [pid_t: Int] = [:]

    func app(_ pid: pid_t) -> AppInfo? {
        apps[pid]
    }

    func cadresMenus(_ pid: pid_t) -> [CGRect] {
        lecturesMenus[pid, default: 0] += 1
        return menus[pid] ?? []
    }

    var finder: AppInfo?

    func titresMenus(_: pid_t) -> [String] {
        []
    }

    func sonder(_: CGPoint) -> SondeBarreMenus {
        .element(0)
    }
}
