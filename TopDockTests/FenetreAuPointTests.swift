import XCTest
@testable import TopDock

/// Numéro de fenêtre 0 : la fenêtre la plus en avant au point du clic décide (liste de CGWindowList).
final class FenetreAuPointTests: XCTestCase {
    private let notrePid: pid_t = 500
    private let point = CGPoint(x: 120, y: 0)
    private let barreDeMenus = FenetreVisible(
        numero: 3,
        pid: 90,
        couche: 24,
        proprietaire: "Window Server",
        cadre: CGRect(x: 0, y: 0, width: 1920, height: 24)
    )
    private let notrePanneau = FenetreVisible(
        numero: 42,
        pid: 500,
        couche: 26,
        proprietaire: "Top Dock",
        cadre: CGRect(x: 100, y: 0, width: 200, height: 24)
    )

    private func sous(_ liste: [FenetreVisible], nos: Set<Int> = []) -> FenetreSous {
        PortCGEventTap.fenetreAuPoint(point, parmi: liste, notrePid: notrePid, nos: nos)
    }

    func testAutreFenetreDevant_laissePasser() {
        let capture = FenetreVisible(
            numero: 77,
            pid: 61,
            couche: 1000,
            proprietaire: "screencaptureui",
            cadre: CGRect(x: 0, y: 0, width: 1920, height: 1080)
        )
        let resultat = sous([capture, notrePanneau, barreDeMenus])
        XCTAssertEqual(resultat, .autre("screencaptureui, couche 1000"))
        XCTAssertFalse(resultat.acceptee)
    }

    func testNotrePanneauDevant_avale() {
        XCTAssertEqual(sous([notrePanneau, barreDeMenus]), .notre)
        // Reconnu aussi par son numéro (transmis avec les zones).
        let autrePid = FenetreVisible(numero: 42, pid: 1, couche: 26, proprietaire: "?", cadre: notrePanneau.cadre)
        XCTAssertEqual(sous([autrePid], nos: [42]), .notre)
    }

    func testBarreDeMenusDevant_avale() {
        let resultat = sous([barreDeMenus])
        XCTAssertEqual(resultat, .barreDeMenus)
        XCTAssertTrue(resultat.acceptee)
    }

    /// Pendant un enregistrement de l'écran, le Window Server dessine le curseur dans une fenêtre sous la
    /// souris, et macOS donne son numéro à chaque appui : elle ne compte pas, ce qui est dessous décide.
    private let curseur = FenetreVisible(
        numero: 3954,
        pid: 90,
        couche: FenetreVisible.coucheCurseur,
        proprietaire: "Window Server",
        cadre: CGRect(x: 110, y: 0, width: 32, height: 32)
    )

    private func pendantUneCapture(_ liste: [FenetreVisible]) -> FenetreSous {
        let seule = PortCGEventTap.decrireDescription(curseur) ?? .autre("?")
        // Le curseur décrit seul ne suffit pas : la liste est lue pour voir dessous.
        guard PortCGEventTap.doitLireLaListe(seule, fenetre: curseur) else { return seule }
        return PortCGEventTap.decrireSous(
            seule: seule,
            en: point,
            parmi: [curseur] + liste,
            ecrans: [CGRect(x: 0, y: 0, width: 1920, height: 1080)],
            nous: (notrePid, [])
        )
    }

    func testCurseurDeLEnregistrement_estInconnu() {
        XCTAssertTrue(curseur.estCurseur)
        let autre = FenetreVisible(
            numero: 1,
            pid: 2,
            couche: curseur.couche,
            proprietaire: "screencaptureui",
            cadre: .zero
        )
        XCTAssertFalse(autre.estCurseur)
        XCTAssertEqual(PortCGEventTap.decrireDescription(curseur), .inconnue)
        XCTAssertEqual(sous([curseur, notrePanneau, barreDeMenus]), .notre)
    }

    func testCurseurAuDessusDeNotrePanneau_avale() {
        let resultat = pendantUneCapture([notrePanneau, barreDeMenus])
        XCTAssertEqual(resultat, .notre)
        XCTAssertTrue(resultat.acceptee)
    }

    func testCurseurPendantMissionControl_laissePasser() {
        // macOS 27 : deux fenêtres de WindowManager en couche 19 couvrent l'écran (voir missionControlActif).
        let missionControl = FenetreVisible(
            numero: 5,
            pid: 70,
            couche: 19,
            proprietaire: "WindowManager",
            cadre: CGRect(x: 0, y: 0, width: 1920, height: 1080)
        )
        XCTAssertEqual(pendantUneCapture([missionControl, notrePanneau]), .autre("Mission Control"))
    }

    func testCurseurSansRienDessous_laissePasser() {
        let resultat = pendantUneCapture([])
        XCTAssertEqual(resultat, .inconnue)
        XCTAssertFalse(resultat.acceptee)
    }

    func testFenetreTransparenteOuAilleurs_ignoree() {
        let transparente = FenetreVisible(
            numero: 8,
            pid: 2,
            couche: 2000,
            proprietaire: "Voile",
            cadre: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            alpha: 0
        )
        let ailleurs = FenetreVisible(
            numero: 9,
            pid: 3,
            couche: 2000,
            proprietaire: "Ailleurs",
            cadre: CGRect(x: 500, y: 0, width: 100, height: 100)
        )
        XCTAssertEqual(sous([transparente, ailleurs, notrePanneau]), .notre)
    }

    func testAucuneFenetre_jamaisAvale() {
        let resultat = sous([])
        XCTAssertEqual(resultat, .inconnue)
        XCTAssertFalse(resultat.acceptee)
    }

    /// Deux écrans réels, en coordonnées du haut (relevé : `mc.display` de WindowManager
    /// et `NSScreen` : principal 2560 × 1440, second 1920 × 1080 à gauche).
    private let principal = CGRect(x: 0, y: 0, width: 2560, height: 1440)
    private let second = CGRect(x: -1920, y: 312, width: 1920, height: 1080)
    private var deuxEcrans: [CGRect] {
        [principal, second]
    }

    private func fenetre(_ proprietaire: String, _ couche: Int, _ cadre: CGRect, _ numero: Int = 1) -> FenetreVisible {
        FenetreVisible(numero: numero, pid: 4, couche: couche, proprietaire: proprietaire, cadre: cadre)
    }

    /// Barre du Dock affiché (niveau `.dockWindow` = 20), cadre de sa liste relevé sur macOS 27.
    private var barreDuDock: FenetreVisible {
        fenetre("Dock", 20, CGRect(x: 506, y: 1361, width: 1548, height: 79))
    }

    private func actif(_ liste: [FenetreVisible], _ ecrans: [CGRect]? = nil) -> Bool {
        PortCGEventTap.missionControlActif(liste, ecrans: ecrans ?? deuxEcrans)
    }

    func testMissionControl_memeRegleQuISS() {
        func dock(_ couche: Int) -> FenetreVisible {
            fenetre("Dock", couche, .zero, couche)
        }
        XCTAssertFalse(actif([barreDeMenus, notrePanneau]))
        XCTAssertFalse(actif([dock(18), dock(20)]), "App Exposé")
        XCTAssertTrue(actif([dock(18), dock(20), dock(20)]))
    }

    /// macOS 27.0.1 (relevé sur deux écrans, Dock masqué) : ouvert, une fenêtre de
    /// WindowManager en couche 19 par écran (cadres supposés plein écran, comme les `mc.display` : à
    /// confirmer par la sonde) et la barre du Dock en couche 20 ; fermé, rien en couches 18 à 21.
    func testMissionControlOuvert_dockMasque() {
        let wm19 = [fenetre("WindowManager", 19, principal, 2), fenetre("WindowManager", 19, second, 3)]
        XCTAssertTrue(actif([barreDeMenus, barreDuDock] + wm19), "relevé réel, ouvert")
        XCTAssertTrue(actif(wm19), "la barre du Dock ne compte pas")
        XCTAssertTrue(actif([wm19[0]], [principal]), "un seul écran")
        XCTAssertFalse(actif([barreDeMenus, notrePanneau]), "relevé réel, fermé")
    }

    func testDockAffiche_sansMissionControl() {
        // Dock toujours affiché (réglage par défaut) : sa barre est en couche 20 en permanence.
        XCTAssertFalse(actif([barreDeMenus, barreDuDock, notrePanneau]))
    }

    func testDockAffiche_etStageManager() {
        // Bandes de Stage Manager (cadres supposés, à relever par la sonde) : jamais un écran entier.
        let bandes = [
            fenetre("WindowManager", 19, CGRect(x: 0, y: 200, width: 220, height: 900), 2),
            fenetre("WindowManager", 19, CGRect(x: -1920, y: 400, width: 200, height: 700), 3),
        ]
        XCTAssertFalse(actif([barreDuDock] + bandes))
        XCTAssertFalse(actif([barreDuDock, fenetre("WindowManager", 19, principal, 4)] + bandes), "une bande en plus")
    }

    func testFenetresPleinEcran_unEcranManquant_ouAutreCouche() {
        XCTAssertFalse(actif([fenetre("WindowManager", 19, principal)]), "le second écran n'est pas couvert")
        XCTAssertFalse(actif([fenetre("WindowManager", 20, principal, 2), fenetre("WindowManager", 20, second, 3)]))
        XCTAssertFalse(actif([fenetre("Dock", 19, principal, 2), fenetre("Dock", 19, second, 3)]))
        XCTAssertFalse(actif([fenetre("WindowManager", 19, principal)], []), "écrans illisibles")
        let decale = CGRect(x: 0, y: 30, width: 2560, height: 1410)
        XCTAssertFalse(actif([fenetre("WindowManager", 19, decale, 2), fenetre("WindowManager", 19, second, 3)]))
    }

    func testCouche18DuDock_regleDISS() {
        let wm19 = [fenetre("WindowManager", 19, principal, 2), fenetre("WindowManager", 19, second, 3)]
        XCTAssertFalse(actif([fenetre("Dock", 18, .zero, 5), barreDuDock] + wm19), "App Exposé selon ISS")
    }

    // MARK: - Vue d'ensemble (mesure de la place libre)

    private func vue(_ liste: [FenetreVisible], _ ecrans: [CGRect]? = nil) -> Bool {
        PortCGEventTap.vueDEnsembleAffichee(liste, ecrans: ecrans ?? deuxEcrans)
    }

    /// Règle large de la mesure : Mission Control et App Exposé, même sur un seul écran.
    func testVueDEnsemble_missionControlEtAppExpose() {
        let wm19 = [fenetre("WindowManager", 19, principal, 2), fenetre("WindowManager", 19, second, 3)]
        XCTAssertTrue(vue([barreDeMenus, barreDuDock] + wm19), "Mission Control, macOS 27")
        XCTAssertTrue(vue([fenetre("WindowManager", 19, second, 3)]), "un seul des deux écrans")
        XCTAssertTrue(vue([fenetre("Dock", 18, .zero, 5), fenetre("Dock", 20, .zero, 6)]), "App Exposé selon ISS")
        XCTAssertTrue(vue([
            fenetre("Dock", 18, .zero, 5),
            fenetre("Dock", 20, .zero, 6),
            fenetre("Dock", 20, .zero, 7),
        ]))
    }

    func testVueDEnsemble_reposDockEtStageManager() {
        let bandes = [
            fenetre("WindowManager", 19, CGRect(x: 0, y: 200, width: 220, height: 900), 2),
            fenetre("WindowManager", 19, CGRect(x: -1920, y: 400, width: 200, height: 700), 3),
        ]
        XCTAssertFalse(vue([barreDeMenus, notrePanneau]))
        XCTAssertFalse(vue([barreDeMenus, barreDuDock, notrePanneau] + bandes))
        XCTAssertFalse(vue([fenetre("WindowManager", 20, principal, 2), fenetre("Dock", 19, second, 3)]))
        XCTAssertFalse(vue([fenetre("WindowManager", 19, principal)], []), "écrans illisibles")
        let decale = CGRect(x: 0, y: 30, width: 2560, height: 1410)
        XCTAssertFalse(vue([fenetre("WindowManager", 19, decale, 2)]))
    }

    /// Relevés réels (macOS 27.0.1, deux écrans). Au repos : seules les fenêtres « Menubar »
    /// de Window Server (couche 24), qui restent aussi pendant Mission Control. Mission Control : le Dock
    /// en couche 20 plein écran, « ExposeShieldWindow » de WindowManager en couche 19 plein écran sur chaque
    /// écran, « Spaces Bar » en couche 14 (96 de haut). App Exposé : pareil, sans « Spaces Bar ».
    /// « Afficher le bureau » : aucune fenêtre du Dock ni de WindowManager en couches 14 à 30.
    func testVueDEnsemble_relevesReels() {
        let menubars = [principal, second].enumerated().map { rang, ecran in
            fenetre("Window Server", 24, CGRect(x: ecran.minX, y: ecran.minY, width: ecran.width, height: 24), 3 + rang)
        }
        let boucliers = [fenetre("WindowManager", 19, principal, 10), fenetre("WindowManager", 19, second, 11)]
        let dockPlein = [fenetre("Dock", 20, principal, 12), fenetre("Dock", 20, second, 13)]
        let bandeDesBureaux = fenetre("WindowManager", 14, CGRect(x: 0, y: 0, width: 2560, height: 96), 14)

        XCTAssertFalse(vue(menubars), "repos")
        XCTAssertFalse(vue(menubars + [barreDuDock]), "repos, Dock affiché")
        XCTAssertFalse(vue(menubars + [barreDuDock, notrePanneau]), "afficher le bureau")
        XCTAssertTrue(vue(menubars + [bandeDesBureaux] + boucliers + dockPlein), "Mission Control")
        XCTAssertTrue(vue(menubars + boucliers + dockPlein), "App Exposé")
        XCTAssertTrue(vue(menubars + [boucliers[1]] + dockPlein), "bouclier sur un seul écran (fermeture)")
        XCTAssertFalse(vue(menubars + [bandeDesBureaux] + dockPlein), "sans bouclier : plus rien de sûr")
    }

    /// Tout ce que `missionControlActif` reconnaît, la règle large le reconnaît aussi.
    func testVueDEnsemble_contientMissionControlActif() {
        let wm19 = [fenetre("WindowManager", 19, principal, 2), fenetre("WindowManager", 19, second, 3)]
        let cas: [[FenetreVisible]] = [
            wm19, [wm19[0]], [
                fenetre("Dock", 18, .zero, 5),
                fenetre("Dock", 20, .zero, 6),
                fenetre("Dock", 20, .zero, 7),
            ],
        ]
        for liste in cas {
            for ecrans in [deuxEcrans, [principal]] where actif(liste, ecrans) {
                XCTAssertTrue(vue(liste, ecrans))
            }
        }
    }

    func testLectureDUnDictionnaireDeCGWindowList() {
        let info: [String: Any] = [
            kCGWindowNumber as String: NSNumber(value: 42),
            kCGWindowOwnerPID as String: NSNumber(value: 500),
            kCGWindowLayer as String: NSNumber(value: 26),
            kCGWindowOwnerName as String: "Top Dock",
            kCGWindowAlpha as String: NSNumber(value: 1.0),
            kCGWindowBounds as String: CGRect(x: 100, y: 0, width: 200, height: 24).dictionaryRepresentation,
        ]
        XCTAssertEqual(FenetreVisible(info), notrePanneau)
        XCTAssertNil(FenetreVisible([kCGWindowNumber as String: NSNumber(value: 1)]), "sans cadre")
    }
}
