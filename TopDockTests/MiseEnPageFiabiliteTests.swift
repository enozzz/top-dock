import XCTest
@testable import TopDock

/// Mesures douteuses ou impossibles : la place retenue ne doit jamais être plus grande que la vraie
/// (sinon la barre recouvre les menus ou les icônes hors survol).
@MainActor
final class MiseEnPageFiabiliteTests: XCTestCase {
    private let grand = Fabrique.ecran("GRAND", x: 0, largeur: 2560)
    private let petit = Fabrique.ecran("PETIT", x: 2560, largeur: 1920)

    fileprivate func service(_ accessibilite: AccessibiliteFactice, fenetres: FenetresFactices? = nil) -> MiseEnPage {
        MiseEnPage(
            accessibilite: accessibilite,
            fenetres: fenetres ?? FenetresFactices(),
            ecrans: EcransFactices(ecrans: [grand, petit]),
            evenements: Evenements()
        )
    }

    /// Mesure des icônes jusqu'au bout (une sonde arrêtée au plafond reprend depuis son bord).
    private func mesurerLesIcones(_ service: MiseEnPage) {
        for _ in 0 ..< 5 {
            service.mesurerIcones()
            if !service.icones.incomplete {
                return
            }
        }
    }

    /// Cadre de l'icône de Top Dock (repère d'AppKit) à l'abscisse donnée, dans la barre de menus du grand écran.
    private func iconeTopDock(_ x: CGFloat) -> CGRect {
        CGRect(x: x, y: 1056, width: 24, height: 24)
    }

    fileprivate func menus(_ largeur: CGFloat) -> [CGRect] {
        [CGRect(x: 10, y: 0, width: 34, height: 24), CGRect(x: 44, y: 0, width: largeur - 44, height: 24)]
    }

    // MARK: - Icônes

    func testIconesDeChaqueEcran_mesureesSurSaPropreBarre() {
        let accessibilite = AccessibiliteFactice()
        // macOS cache des icônes sur le petit écran (menus longs) : moins larges que sur le grand écran.
        accessibilite.icones = 1900 ... 2560
        accessibilite.iconesCommeFond = 4100 ... 4480
        accessibilite.pidFond = 5
        let service = service(accessibilite)
        mesurerLesIcones(service)
        XCTAssertEqual(service.place(pour: grand).debutIcones, 670, accuracy: 4)
        XCTAssertEqual(service.place(pour: petit).debutIcones, 390, accuracy: 4)
    }

    func testEcranSansFocus_iconesVuesCommeLeFondDAutresApps() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 1, nom: "Safari")
        accessibilite.icones = 1800 ... 2560
        // Sur le petit écran : les icônes de droite sont des « AXMenuBar » d'autres apps, et certaines
        // (Stats, Top Dock) ne répondent pas ; le fond est la barre d'Obsidian.
        accessibilite.pidFond = 5
        accessibilite.iconesCommeFond = 4100 ... 4480
        accessibilite.rien = 3740 ... 4099
        let service = service(accessibilite)
        mesurerLesIcones(service)
        XCTAssertEqual(service.place(pour: petit).debutIcones, 750, accuracy: 4, "tout, comme sur le grand écran")
    }

    func testFondDeLEcran_appDontLesMenusSontAffiches() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 1, nom: "Safari")
        accessibilite.menus[1] = menus(500)
        accessibilite.apps[5] = AppInfo(pid: 5, nom: "Obsidian")
        accessibilite.menus[5] = menus(500).map { $0.offsetBy(dx: 2560, dy: 0) }
        // Fond du petit écran : la barre d'Obsidian ; son bord gauche est illisible.
        accessibilite.pidFond = 5
        accessibilite.rien = 2560 ... 2600
        accessibilite.iconesCommeFond = 4200 ... 4480
        let fenetres = FenetresFactices()
        fenetres.affichage = [Fabrique.description(50, pid: 5, cadre: CGRect(x: 2700, y: 100, width: 800, height: 600))]
        let service = service(accessibilite, fenetres: fenetres)
        service.mesurerMenus()
        mesurerLesIcones(service)
        XCTAssertEqual(
            service.place(pour: petit).debutIcones,
            290,
            accuracy: 4,
            "le fond d'Obsidian n'est pas une icône"
        )
    }

    /// Bug vu en vrai : VS Code (cadres de menus faux) passe devant sur le grand écran, puis Firefox au premier plan
    /// sur le petit écran ; les icônes sont mesurées avant les menus. Le fond retenu (Safari) n'était plus celui
    /// affiché : le fond de la barre de VS Code comptait comme des icônes jusqu'à la barre, et les deux
    /// barres se cachaient (icônes sur 1856 et 1136 pt).
    func testFondChangeAvantLaMesureDesMenus_pasPrisPourDesIcones() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 1, nom: "Safari")
        accessibilite.menus[1] = menus(489)
        accessibilite.icones = 1829 ... 2560
        accessibilite.iconesCommeFond = 3690 ... 4480
        let service = service(accessibilite)
        mesurerLesIcones(service)
        service.mesurerMenus()
        XCTAssertEqual(service.place(pour: grand).debutIcones, 741, accuracy: 4)

        // VS Code s'ouvre sur le grand écran (cadres faux), Firefox passe au premier plan sur le petit écran.
        accessibilite.appDevant = AppInfo(pid: 8, nom: "Firefox")
        accessibilite.menus[6] = [CGRect(x: 10, y: 0, width: 34, height: 24)]
            + Array(repeating: CGRect(x: -1920, y: 342, width: -1, height: 0), count: 4)
        accessibilite.pidFond = nil
        accessibilite.fondsParZone = [(0 ... 2560, 6), (2560 ... 4480, 8)]
        accessibilite.menusAffiches = [(2570 ... 3330, 8)]
        let barres = [CGRect(x: 774, y: 0, width: 978, height: 24), CGRect(x: 3378, y: 312, width: 294, height: 24)]
        accessibilite.nosFenetres = { barres.map { $0.minX ... $0.maxX } }
        service.cadresBarres = { barres }
        // Les icônes d'abord (lancement de VS Code), avant toute mesure des menus.
        mesurerLesIcones(service)
        XCTAssertEqual(
            service.place(pour: grand).debutIcones,
            741,
            accuracy: 4,
            "le fond de VS Code n'est pas une icône"
        )
        XCTAssertEqual(service.place(pour: petit).debutIcones, 800, accuracy: 4)
    }

    /// L'app au premier plan (menus sur le grand écran) a une icône ; sur le petit écran, elle répond comme
    /// le fond de sa barre. Elle ne doit pas compter comme du fond, à gauche ou au milieu de la rangée.
    func testIconeDeLAppDevantSurLEcranSansFocus_compteeCommeIcone() {
        for zone: ClosedRange<CGFloat> in [3880 ... 3980, 4130 ... 4230] {
            let accessibilite = AccessibiliteFactice()
            accessibilite.appDevant = AppInfo(pid: 8, nom: "Dropbox")
            accessibilite.menus[8] = menus(500)
            accessibilite.icones = 1900 ... 2560
            accessibilite.pidFond = nil
            accessibilite.fondsParZone = [(0 ... 2560, 8), (2560 ... 4480, 5)]
            accessibilite.iconesCommeFond = 3880 ... 4480
            accessibilite.iconesDuDevant = zone
            let service = service(accessibilite)
            service.mesurerMenus()
            XCTAssertEqual(service.ecranActif, "GRAND")
            mesurerLesIcones(service)
            XCTAssertGreaterThanOrEqual(service.place(pour: petit).debutIcones, 4480 - 3880, "\(zone)")
        }
    }

    func testIconesJusquAuxMenus_bordInconnu_barreCachee() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.icones = 1900 ... 2560
        // Jusqu'aux menus (450 pt, place par défaut sans app) : le bord est inconnu.
        accessibilite.iconesCommeFond = 2980 ... 4480
        accessibilite.pidFond = 5
        let service = service(accessibilite)
        mesurerLesIcones(service)
        XCTAssertEqual(service.place(pour: petit).debutIcones, 1920, "toute la largeur réservée")
        XCTAssertNil(ParametresMiseEnPage.standard.disposer(logos: [1, 2], place: service.place(pour: petit)))
        // Les icônes reculent : la mesure suivante (depuis la droite) retrouve leur bord.
        accessibilite.iconesCommeFond = 4080 ... 4480
        mesurerLesIcones(service)
        XCTAssertEqual(service.place(pour: petit).debutIcones, 410, accuracy: 4)
    }

    /// Constaté sur l'écran de 1920 pt : menus jusqu'à 504 et icônes jusqu'à 935, au-delà
    /// du milieu. La sonde va jusqu'à la fin des menus : le vrai bord est retenu, la barre tient entre les deux.
    func testIconesAuDelaDuMilieu_menusCourts_bordTrouve() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 1, nom: "Safari")
        accessibilite.menus[1] = menus(600)
        accessibilite.apps[2] = AppInfo(pid: 2, nom: "Finder")
        accessibilite.menus[2] = [
            CGRect(x: 2570, y: 0, width: 34, height: 24),
            CGRect(x: 2604, y: 0, width: 450, height: 24),
        ]
        accessibilite.icones = 1900 ... 2560
        accessibilite.iconesCommeFond = 3495 ... 4480
        accessibilite.pidFond = 5
        let fenetres = FenetresFactices()
        fenetres.affichage = [Fabrique.description(20, pid: 2, cadre: CGRect(x: 2700, y: 100, width: 800, height: 600))]
        let service = service(accessibilite, fenetres: fenetres)
        service.mesurerMenus()
        XCTAssertEqual(service.place(pour: petit).finMenus, 494, accuracy: 1)
        mesurerLesIcones(service)
        XCTAssertEqual(service.place(pour: petit).debutIcones, 4480 - 3495 + MesureIcones.marge, accuracy: 4)
        XCTAssertNotNil(ParametresMiseEnPage.standard.disposer(logos: [1], place: service.place(pour: petit)))
    }

    func testLimiteGauche_finDesMenusOuMilieu() {
        let cadre = CGRect(x: 2560, y: 0, width: 1920, height: 30)
        XCTAssertEqual(MesureIcones.limiteGauche(cadre, finMenus: nil), cadre.midX)
        XCTAssertEqual(MesureIcones.limiteGauche(cadre, finMenus: 0), cadre.midX)
        XCTAssertEqual(MesureIcones.limiteGauche(cadre, finMenus: 504), 2560 + 504 + MesureIcones.marge)
        XCTAssertEqual(MesureIcones.limiteGauche(cadre, finMenus: 1200), cadre.midX, "jamais au-delà du milieu")
    }

    func testBarreAGaucheDesIconesApresUnTrou_finDesIcones() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.icones = 1900 ... 2560
        // La barre (non étendue) à 40 pt des icônes : à portée des sondes vides, elle ne cache rien.
        accessibilite.notrePanneau = 1000 ... 1860
        let service = service(accessibilite)
        mesurerLesIcones(service)
        XCTAssertEqual(service.place(pour: grand).debutIcones, 670, accuracy: 4)
        // Remesure depuis le bord connu : toujours pas masquée.
        accessibilite.icones = 1850 ... 2560
        accessibilite.notrePanneau = 1000 ... 1800
        XCTAssertTrue(service.mesurerIcones())
        XCTAssertEqual(service.place(pour: grand).debutIcones, 720, accuracy: 4)
    }

    func testBarreCollee_nouvelleIconeSousLaBarre_placeGrandit() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.icones = 1900 ... 2560
        let service = service(accessibilite)
        mesurerLesIcones(service)
        XCTAssertEqual(service.place(pour: grand).debutIcones, 670, accuracy: 4)

        // Ice révèle une icône de 80 pt, qui pousse sous la barre (non étendue) collée aux icônes.
        let barre = CGRect(x: 1000, y: 0, width: 850, height: 24)
        service.cadresBarres = { [barre] }
        accessibilite.icones = 1820 ... 2560
        accessibilite.notrePanneau = barre.minX ... barre.maxX
        XCTAssertTrue(service.mesurerIcones())
        XCTAssertEqual(service.place(pour: grand).debutIcones, 2560 - 1000 + 10, "supposées jusqu'au bord de la barre")

        // La barre recule : la mesure suivante voit le vrai bord, et le prend tout de suite.
        accessibilite.notrePanneau = 400 ... 700
        service.cadresBarres = { [CGRect(x: 400, y: 0, width: 300, height: 24)] }
        mesurerLesIcones(service)
        XCTAssertEqual(service.place(pour: grand).debutIcones, 750, accuracy: 4)
    }

    func testBarreEtendue_iconesCachees_rienNestSuppose() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.icones = 1900 ... 2560
        let service = service(accessibilite)
        mesurerLesIcones(service)
        // Pendant un survol, les cadres des barres ne sont pas donnés : on ne suppose rien.
        service.cadresBarres = { nil }
        accessibilite.notrePanneau = 1000 ... 2300
        XCTAssertFalse(service.mesurerIcones())
        XCTAssertTrue(service.icones.masquees)
        XCTAssertEqual(service.place(pour: grand).debutIcones, 670, accuracy: 4)
    }

    func testMesureMasquee_attenteOubliee() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.icones = 1900 ... 2560
        let service = service(accessibilite)
        mesurerLesIcones(service)
        accessibilite.icones = 2100 ... 2560
        service.mesurerIcones()
        XCTAssertNotNil(service.debutIconesEnAttente["GRAND"])
        accessibilite.notrePanneau = 1000 ... 2300
        service.mesurerIcones()
        XCTAssertNil(service.debutIconesEnAttente["GRAND"], "pas de place gagnée prise à l'aveugle")
    }

    func testSondesPlafonnees_reprisesAuTourSuivant() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.icones = 1800 ... 2560
        let service = service(accessibilite)
        var suites = 0
        service.suiteDeMesure = { suites += 1 }
        accessibilite.sondes = 0
        service.mesurerIcones()
        XCTAssertLessThanOrEqual(accessibilite.sondes, 2 * (MesureIcones.sondesMaxParDefaut + 1), "30 par écran")
        XCTAssertTrue(service.icones.incomplete)
        XCTAssertEqual(suites, 1, "suite demandée")
        // Démarrage : le minimum trouvé est retenu, la place prudente reste réservée jusqu'à la mesure complète.
        XCTAssertLessThan(service.debutIcones["GRAND"] ?? 0, 770)
        XCTAssertEqual(service.place(pour: grand).debutIcones, MiseEnPage.placeReduite(largeurEcran: 2560))
        mesurerLesIcones(service)
        XCTAssertEqual(service.place(pour: grand).debutIcones, 770, accuracy: 4)
    }

    func testEcranQuiNeRepondPas_pasPrisPourDesIcones() {
        let accessibilite = AccessibiliteFactice()
        // Rien de lisible sur le grand écran : pas une icône au-delà de six sondes sans vraie icône.
        accessibilite.rien = 0 ... 2560
        let service = service(accessibilite)
        mesurerLesIcones(service)
        XCTAssertNil(service.debutIcones["GRAND"])
        XCTAssertEqual(service.place(pour: grand).debutIcones, MiseEnPage.debutIconesParDefaut)
    }

    func testFenetreDevantLaBarreDeMenus_pasUneIcone() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.icones = 2300 ... 2560
        // Une fenêtre d'une autre app (plus haute que la barre de menus) juste à gauche des icônes.
        accessibilite.fenetres = 1700 ... 2299
        let service = service(accessibilite)
        mesurerLesIcones(service)
        XCTAssertEqual(service.place(pour: grand).debutIcones, 270, accuracy: 4)
    }

    func testEstIcone() {
        XCTAssertEqual(MiseEnPage.estIcone(.icone, fonds: [1]), true)
        XCTAssertEqual(MiseEnPage.estIcone(.rien, fonds: [1]), true, "illisible : compté comme une icône")
        XCTAssertEqual(MiseEnPage.estIcone(.element(1), fonds: [1]), false, "fond ou menus")
        XCTAssertEqual(MiseEnPage.estIcone(.element(3), fonds: [1, 3]), false, "autre app du fond")
        XCTAssertEqual(MiseEnPage.estIcone(.element(2), fonds: [1]), true, "barre d'une autre app")
        XCTAssertEqual(MiseEnPage.estIcone(.element(2), fonds: []), true, "fond inconnu : une icône")
        XCTAssertEqual(MiseEnPage.estIcone(.menu(2), fonds: []), false, "un menu n'est jamais une icône")
        XCTAssertEqual(MiseEnPage.estIcone(.fenetre, fonds: [1]), false)
        XCTAssertNil(MiseEnPage.estIcone(.notrePanneau, fonds: [1]))
    }

    // MARK: - Icône de Top Dock

    func testIconeDeTopDock_borneSure() {
        let accessibilite = AccessibiliteFactice()
        // La sonde ne voit que les dernières icônes ; l'icône de Top Dock est plus à gauche.
        accessibilite.icones = 2300 ... 2560
        let service = service(accessibilite)
        service.cadreIconeTopDock = { self.iconeTopDock(1829) }
        mesurerLesIcones(service)
        XCTAssertEqual(service.place(pour: grand).debutIcones, 741)
        XCTAssertEqual(service.place(pour: petit).debutIcones, 741, "mêmes icônes sur chaque écran")
    }

    func testIconeDeTopDock_ignoreeHorsDeLaBarreDeMenusOuDeLaMoitieDroite() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.icones = 2300 ... 2560
        let cadres = [
            iconeTopDock(100),
            CGRect(x: 1829, y: 500, width: 24, height: 24),
            CGRect(x: 9000, y: 1056, width: 24, height: 24),
        ]
        for cadre in cadres {
            let service = service(accessibilite)
            service.cadreIconeTopDock = { cadre }
            mesurerLesIcones(service)
            XCTAssertEqual(service.place(pour: grand).debutIcones, 270, accuracy: 4, "\(cadre)")
        }
    }

    func testIconeDeTopDock_borneSansSonder() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.icones = 2300 ... 2560
        let service = service(accessibilite)
        mesurerLesIcones(service)
        service.cadreIconeTopDock = { self.iconeTopDock(1829) }
        accessibilite.sondes = 0
        XCTAssertTrue(service.prendreBorneIcones())
        XCTAssertEqual(accessibilite.sondes, 0)
        XCTAssertEqual(service.place(pour: grand).debutIcones, 741)
    }

    // MARK: - Mode réduit

    func testModeReduit_placeReserveePrudente() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.autorise = false
        let service = service(accessibilite)
        // 40 % de l'écran de chaque côté, au moins 450 pt.
        XCTAssertEqual(service.place(pour: grand).finMenus, 1024)
        XCTAssertEqual(service.place(pour: grand).debutIcones, 1024)
        XCTAssertEqual(service.place(pour: petit).finMenus, 768)
        XCTAssertEqual(MiseEnPage.placeReduite(largeurEcran: 1000), 450)

        // L'icône de Top Dock plus à gauche encore : sa borne l'emporte.
        service.cadreIconeTopDock = { CGRect(x: 1300, y: 1056, width: 24, height: 24) }
        XCTAssertTrue(service.prendreBorneIcones())
        XCTAssertEqual(service.place(pour: grand).debutIcones, 1270)

        // La barre se cache si elle n'y tient pas.
        let disposition = ParametresMiseEnPage.standard.disposer(
            logos: Array(repeating: 3, count: 15),
            place: service.place(pour: petit)
        )
        XCTAssertNil(disposition)
    }
}

// MARK: - Menus

extension MiseEnPageFiabiliteTests {
    func testCadresFaux_estimationDApresLesTitres() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 1, nom: "Safari")
        accessibilite.menus[1] = menus(500)
        accessibilite.apps[2] = AppInfo(pid: 2, nom: "Notes")
        // Notes sans focus donne des cadres à x = -1, de largeur nulle.
        accessibilite.menus[2] = Array(repeating: CGRect(x: -1, y: 0, width: 1, height: 24), count: 8)
        let titres = ["Apple", "Notes", "Fichier", "Édition", "Format", "Présentation", "Fenêtre", "Aide"]
        accessibilite.titres[2] = titres
        let fenetres = FenetresFactices()
        fenetres.affichage = [Fabrique.description(20, pid: 2, cadre: CGRect(x: 2700, y: 100, width: 800, height: 600))]
        let service = service(accessibilite, fenetres: fenetres)

        service.mesurerMenus()
        XCTAssertEqual(service.place(pour: petit).finMenus, MiseEnPage.largeurEstimee(titres))
        XCTAssertGreaterThan(service.place(pour: petit).finMenus, 400)
        XCTAssertEqual(accessibilite.lecturesTitres, 1, "titres lus seulement pour les cadres faux")
    }

    func testVSCodeSansFocus_unSeulCadreJuste() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 1, nom: "Safari")
        accessibilite.menus[1] = menus(500).map { $0.offsetBy(dx: 2560, dy: 0) }
        accessibilite.apps[6] = AppInfo(pid: 6, nom: "Code")
        // Relevé sur le vrai Mac : Apple juste, les autres à x -1920, y 342, largeur -1, hauteur 0.
        accessibilite.menus[6] = [CGRect(x: 10, y: 0, width: 34, height: 24)]
            + Array(repeating: CGRect(x: -1920, y: 342, width: -1, height: 0), count: 4)
        let titres = ["Apple", "Code", "File", "Window", "Help"]
        accessibilite.titres[6] = titres
        let fenetres = FenetresFactices()
        fenetres.affichage = [Fabrique.description(60, pid: 6, cadre: CGRect(x: 100, y: 100, width: 800, height: 600))]
        let service = service(accessibilite, fenetres: fenetres)
        service.mesurerMenus()
        XCTAssertEqual(service.place(pour: grand).finMenus, MiseEnPage.largeurEstimee(titres), "et non 1974")
        XCTAssertLessThan(service.place(pour: grand).finMenus, 400)
        XCTAssertEqual(MiseEnPage.cadresValides(accessibilite.menus[6] ?? []).count, 1)
    }

    func testCadresValides() {
        let menus = menus(489)
        XCTAssertEqual(MiseEnPage.cadresValides(menus), menus)
        // Autre ligne, autre écran, taille nulle : rejetés.
        let autreLigne = CGRect(x: 489, y: 300, width: 40, height: 24)
        let loin = CGRect(x: 3000, y: 0, width: 40, height: 24)
        let nul = CGRect(x: 489, y: 0, width: 0, height: 24)
        XCTAssertEqual(MiseEnPage.cadresValides(menus + [autreLigne, loin, nul]), menus)
    }

    func testAucunMenuLisible_placeParDefaut() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 1, nom: "Safari")
        accessibilite.menus[1] = menus(500)
        accessibilite.apps[3] = AppInfo(pid: 3, nom: "Jeu")
        let fenetres = FenetresFactices()
        fenetres.affichage = [Fabrique.description(30, pid: 3, cadre: CGRect(x: 2700, y: 100, width: 800, height: 600))]
        let service = service(accessibilite, fenetres: fenetres)

        service.mesurerMenus()
        XCTAssertEqual(service.place(pour: petit).finMenus, MiseEnPage.finMenusParDefaut, "et non le seul logo Apple")
    }

    func testEcranSansFenetre_menusDuFinder() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 1, nom: "Safari")
        accessibilite.menus[1] = menus(500)
        accessibilite.finder = AppInfo(pid: 9, nom: "Finder")
        accessibilite.menus[9] = menus(504)
        let service = service(accessibilite)
        service.mesurerMenus()
        XCTAssertEqual(service.place(pour: petit).finMenus, 504)

        let sansFinder = AccessibiliteFactice()
        sansFinder.appDevant = AppInfo(pid: 1, nom: "Safari")
        sansFinder.menus[1] = menus(500)
        let autre = self.service(sansFinder)
        autre.mesurerMenus()
        XCTAssertEqual(autre.place(pour: petit).finMenus, MiseEnPage.finMenusParDefaut)
    }

    func testAppDevantAuxCadresFaux_ecranDeSaFenetre() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 4, nom: "Code")
        accessibilite.apps[4] = AppInfo(pid: 4, nom: "Code")
        accessibilite.menus[4] = Array(repeating: CGRect(x: -1, y: 0, width: 9, height: 24), count: 5)
        let titres = ["Apple", "Code", "File", "Window", "Help"]
        accessibilite.titres[4] = titres
        let fenetres = FenetresFactices()
        fenetres.affichage = [Fabrique.description(40, pid: 4, cadre: CGRect(x: 2700, y: 100, width: 800, height: 600))]
        let service = service(accessibilite, fenetres: fenetres)

        service.mesurerMenus()
        XCTAssertEqual(service.ecranActif, "PETIT", "les menus suivent sa fenêtre, pas son cadre à x = -1")
        XCTAssertEqual(service.place(pour: petit).finMenus, MiseEnPage.largeurEstimee(titres))
    }

    func testCadresCredibles() {
        XCTAssertFalse(MiseEnPage.cadresCredibles([]))
        XCTAssertFalse(MiseEnPage.cadresCredibles(Array(
            repeating: CGRect(x: -1, y: 0, width: 1, height: 24),
            count: 8
        )))
        XCTAssertTrue(MiseEnPage.cadresCredibles(menus(489)))
    }

    func testEstimationDesTitres_unPeuLarge() {
        // Menus d'une app : 489 pt mesurés sur macOS 27.
        let estimee = MiseEnPage.largeurEstimee([
            "Apple",
            "Safari",
            "Fichier",
            "Édition",
            "Affichage",
            "Aller",
            "Fenêtre",
            "Aide",
        ])
        XCTAssertGreaterThanOrEqual(estimee, 470)
        XCTAssertLessThan(estimee, 560)
    }
}
