import XCTest
@testable import TopDock

/// Mission Control ouvert : la barre de Top Dock reste devant lui, un appui sur elle lui revient (le geste peut
/// commencer) ; à côté, c'est la bande des bureaux de Mission Control.
final class FenetreSousMissionControlTests: XCTestCase {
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
    /// Deux écrans réels, en coordonnées du haut : principal 2560 × 1440, second 1920 × 1080 à gauche.
    private let principal = CGRect(x: 0, y: 0, width: 2560, height: 1440)
    private let second = CGRect(x: -1920, y: 312, width: 1920, height: 1080)
    private var deuxEcrans: [CGRect] {
        [principal, second]
    }

    private func fenetre(_ proprietaire: String, _ couche: Int, _ cadre: CGRect, _ numero: Int = 1) -> FenetreVisible {
        FenetreVisible(numero: numero, pid: 4, couche: couche, proprietaire: proprietaire, cadre: cadre)
    }

    /// Relevé sur macOS 27.2.1, Mission Control ouvert : en haut de l'écran, la barre de Top Dock (couche 26) est
    /// devant la barre de menus (24), le Dock (20) et le bouclier de WindowManager (19), un par écran.
    private var missionControlOuvert: [FenetreVisible] {
        [
            notrePanneau,
            barreDeMenus,
            fenetre("Dock", 20, principal, 12),
            fenetre("WindowManager", 19, principal, 10),
            fenetre("WindowManager", 19, second, 11),
        ]
    }

    /// Appui en `point` pendant Mission Control (`liste`, de l'avant vers l'arrière), macOS donnant `fenetre` sous
    /// la souris (`nil` : aucun numéro), par le vrai `decrire` ; `lue` est appelée à chaque lecture de la liste.
    private func appuiPendantMissionControl(
        _ fenetre: FenetreVisible?,
        en point: CGPoint,
        liste: [FenetreVisible]? = nil,
        lue: () -> Void = {}
    ) -> FenetreSous {
        PortCGEventTap.decrire(fenetre?.numero ?? 0, description: fenetre, en: point, nous: (notrePid, [])) {
            lue()
            return (liste ?? missionControlOuvert, deuxEcrans)
        }
    }

    /// Un appui sur la barre, devant Mission Control, lui revient comme ailleurs (le geste peut commencer), que
    /// macOS donne le bouclier de Mission Control, la barre de menus ou aucune fenêtre sous la souris.
    func testMissionControl_appuiSurNotreBarre_avale() {
        let bouclier = fenetre("WindowManager", 19, principal, 10)
        for donnee in [bouclier, barreDeMenus, nil] as [FenetreVisible?] {
            XCTAssertEqual(
                appuiPendantMissionControl(donnee, en: point),
                .notreDevantMissionControl,
                "\(donnee?.texte ?? "aucune")"
            )
        }
    }

    /// À côté de la barre, c'est la bande des bureaux de Mission Control : jamais avalé.
    func testMissionControl_horsDeNotreBarre_laissePasser() {
        let ailleurs = CGPoint(x: 1000, y: 0)
        let bouclier = fenetre("WindowManager", 19, principal, 10)
        XCTAssertEqual(appuiPendantMissionControl(bouclier, en: ailleurs), .autre("Mission Control"))
        XCTAssertEqual(appuiPendantMissionControl(barreDeMenus, en: ailleurs), .autre("Mission Control"))
    }

    /// Jusqu'à macOS 26, Mission Control est fait de fenêtres du Dock (couches 18 et 20) : macOS donnant l'une
    /// d'elles sous la souris, un appui sur la barre lui revient aussi.
    func testMissionControlDuDock_appuiSurNotreBarre_avale() {
        let fond = fenetre("Dock", 20, principal, 6)
        let liste = [notrePanneau, barreDeMenus, fenetre("Dock", 18, .zero, 5), fond, fenetre("Dock", 20, second, 7)]
        XCTAssertEqual(appuiPendantMissionControl(fond, en: point, liste: liste), .notreDevantMissionControl)
        XCTAssertEqual(
            appuiPendantMissionControl(fond, en: CGPoint(x: 1000, y: 0), liste: liste),
            .autre("Mission Control")
        )
    }

    /// Une autre fenêtre devant la barre pendant Mission Control (une notification) : l'appui lui revient.
    func testMissionControl_autreFenetreDevantLaBarre_laissePasser() {
        let notification = fenetre("NotificationCenter", 101, CGRect(x: 0, y: 0, width: 400, height: 80), 90)
        let bouclier = fenetre("WindowManager", 19, principal, 10)
        let resultat = appuiPendantMissionControl(bouclier, en: point, liste: [notification] + missionControlOuvert)
        XCTAssertEqual(resultat, .autre("Mission Control"))
        XCTAssertFalse(resultat.acceptee)
    }

    /// La liste n'est lue pour une autre fenêtre que si c'est une fenêtre de Mission Control.
    func testListeLue_seulementPourUneFenetreDeMissionControl() {
        var lectures = 0
        let safari = fenetre("Safari", 0, principal, 30)
        XCTAssertEqual(appuiPendantMissionControl(safari, en: point) { lectures += 1 }, .autre(safari.texte))
        XCTAssertEqual(lectures, 0, "Safari décrit seul : la liste n'est pas lue")
        _ = appuiPendantMissionControl(fenetre("WindowManager", 19, principal, 10), en: point) { lectures += 1 }
        XCTAssertEqual(lectures, 1)
        let deMissionControl = [
            fenetre("WindowManager", 19, principal),
            fenetre("Dock", 18, .zero),
            fenetre("Dock", 20, principal),
        ]
        for mc in deMissionControl {
            XCTAssertTrue(mc.deMissionControl)
            XCTAssertTrue(PortCGEventTap.doitLireLaListe(.autre(mc.texte), fenetre: mc))
        }
        XCTAssertFalse(fenetre("WindowManager", 14, principal).deMissionControl, "la bande des bureaux")
    }
}
