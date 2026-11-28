import AppKit
import XCTest
@testable import TopDock

/// Attentes des déclencheurs sans vraie minuterie : chaque attente est notée et rend la main aussitôt.
final class AttentesFactices: @unchecked Sendable {
    private let verrou = NSLock()
    private var _delais: [Duration] = []

    var delais: [Duration] {
        verrou.withLock { _delais }
    }

    func attendre(_ delai: Duration) async {
        verrou.withLock { _delais.append(delai) }
        await Task.yield()
    }
}

/// Mesures relancées par les observateurs (accessibilité, icône de Top Dock, apps lancées), avec des
/// doublures et une horloge factice : une rafale ne donne qu'une mesure, rien pendant un survol (remis à
/// sa fin), tout est arrêté en pause.
@MainActor
final class DeclencheursMesuresTests: XCTestCase {
    private let miseEnPage = MiseEnPageFactice()
    private let observation = ObservationFactice()
    private let accessibilite = AccessibiliteFactice()
    private let espace = NotificationCenter()
    private let attentes = AttentesFactices()
    private var maintenant = Date(timeIntervalSinceReferenceDate: 1000)
    private var survol = false
    private var remises = 0

    private func declencheurs() -> DeclencheursMesures {
        let attentes = attentes
        let declencheurs = DeclencheursMesures(
            miseEnPage: miseEnPage,
            observation: observation,
            accessibilite: accessibilite,
            espace: espace,
            enSurvol: { [unowned self] in survol },
            remettre: { [unowned self] in remises += 1 },
            horloge: { [unowned self] in maintenant },
            attendre: { await attentes.attendre($0) }
        )
        addTeardownBlock { @MainActor in declencheurs.arreter() }
        return declencheurs
    }

    /// Laisse les tâches en attente s'exécuter.
    private func laisserFiler() async {
        for _ in 0 ..< 10 {
            await Task.yield()
        }
    }

    private func fenetreIcone(x: CGFloat = 50000) -> NSWindow {
        NSWindow(
            contentRect: NSRect(x: x, y: 0, width: 24, height: 24),
            styleMask: [.borderless],
            backing: .buffered,
            defer: true
        )
    }

    func testSuitLAppDevantPuisLaSuivanteAChaqueActivation() async {
        accessibilite.appDevant = AppInfo(pid: 10, nom: "Safari")
        let declencheurs = declencheurs()
        declencheurs.demarrer(fenetreIcone: { nil })
        XCTAssertEqual(observation.suivies.compactMap(\.self), [10])

        accessibilite.appDevant = AppInfo(pid: 11, nom: "Xcode")
        espace.post(name: NSWorkspace.didActivateApplicationNotification, object: nil)
        await laisserFiler()
        XCTAssertEqual(observation.suivies.compactMap(\.self), [10, 11])
    }

    func testRafaleDeNotifications_uneSeuleMesureDesMenus() async {
        accessibilite.appDevant = AppInfo(pid: 10, nom: "Safari")
        let declencheurs = declencheurs()
        declencheurs.demarrer(fenetreIcone: { nil })
        // Une fenêtre qu'on fait glisser d'un écran à l'autre, et la seconde mesure d'une activation.
        for _ in 0 ..< 10 {
            observation.notifier()
        }
        declencheurs.menusChanges(apres: .milliseconds(400))
        await laisserFiler()
        XCTAssertEqual(miseEnPage.mesuresMenus, 1, "une seule tâche de calme pour tous les chemins")
        XCTAssertTrue(attentes.delais.contains(.milliseconds(400)))
        XCTAssertFalse(declencheurs.enAttente)
    }

    func testRafaleSansFin_mesureAuPlusTardAuBoutDUneSeconde() async {
        let declencheurs = declencheurs()
        declencheurs.demarrer(fenetreIcone: { nil })
        declencheurs.menusChanges()
        maintenant += 0.9
        // La rafale continue : la dernière demande n'attend que ce qui reste de la seconde.
        declencheurs.menusChanges()
        await laisserFiler()
        XCTAssertTrue(attentes.delais.contains(.milliseconds(100)), "\(attentes.delais)")
        XCTAssertEqual(miseEnPage.mesuresMenus, 1)
    }

    func testNotificationPendantLeSurvol_mesureALaFin() async {
        accessibilite.appDevant = AppInfo(pid: 10, nom: "Safari")
        let declencheurs = declencheurs()
        declencheurs.demarrer(fenetreIcone: { nil })
        survol = true
        observation.notifier()
        declencheurs.iconesChangees(apres: .milliseconds(10))
        await laisserFiler()
        XCTAssertEqual(miseEnPage.mesuresMenus, 0)
        XCTAssertEqual(miseEnPage.mesuresIcones, 0)
        XCTAssertEqual(remises, 2)
        XCTAssertTrue(declencheurs.menusAMesurer)
        XCTAssertTrue(declencheurs.iconesAMesurer)

        survol = false
        declencheurs.finDeSurvol()
        XCTAssertEqual(miseEnPage.mesuresMenus, 1, "menus remis à la fin du survol")
        XCTAssertEqual(miseEnPage.mesuresIcones, 1, "icônes aussi")
        declencheurs.finDeSurvol()
        XCTAssertEqual(miseEnPage.mesuresMenus, 1, "une seule fois")
        XCTAssertEqual(miseEnPage.mesuresIcones, 1)
    }

    func testIconeDeTopDockQuiBouge_borneSeulementSansVraiMouvement() async {
        let fenetre = fenetreIcone()
        let declencheurs = declencheurs()
        declencheurs.demarrer(fenetreIcone: { fenetre })
        // Premier mouvement : sonde complète (bord jamais sondé).
        NotificationCenter.default.post(name: NSWindow.didMoveNotification, object: fenetre)
        await laisserFiler()
        XCTAssertEqual(miseEnPage.bornesPrises, 1)
        XCTAssertEqual(miseEnPage.mesuresIcones, 1)

        // Stats ou l'horloge la font bouger de 2 pt : la borne seulement, aucune sonde.
        maintenant += 10
        // (Le déplacement de la fenêtre envoie lui-même la notification.)
        fenetre.setFrameOrigin(NSPoint(x: fenetre.frame.minX - 2, y: 0))
        await laisserFiler()
        XCTAssertEqual(miseEnPage.bornesPrises, 2)
        XCTAssertEqual(miseEnPage.mesuresIcones, 1)

        // Vrai mouvement moins de 3 s après la dernière sonde : sonde repoussée à la fin des 3 s.
        maintenant += 1
        miseEnPage.mesuresIcones = 0
        declencheurs.iconesChangees(apres: .zero)
        await laisserFiler()
        maintenant += 0.5
        fenetre.setFrameOrigin(NSPoint(x: fenetre.frame.minX - 60, y: 0))
        await laisserFiler()
        XCTAssertTrue(attentes.delais.contains(.milliseconds(2500)), "\(attentes.delais)")
    }

    func testAutreFenetreQuiBouge_ignoree() async {
        let fenetre = fenetreIcone()
        let declencheurs = declencheurs()
        declencheurs.demarrer(fenetreIcone: { fenetre })
        NotificationCenter.default.post(name: NSWindow.didMoveNotification, object: fenetreIcone())
        await laisserFiler()
        XCTAssertEqual(miseEnPage.bornesPrises, 0)
    }

    func testFenetreDeLIconeRemplacee_suiviReinscrit() async {
        var fenetre = fenetreIcone()
        let declencheurs = declencheurs()
        declencheurs.demarrer(fenetreIcone: { fenetre })
        let ancienne = fenetre
        fenetre = fenetreIcone(x: 51000)
        declencheurs.verifierFenetreIcone()
        NotificationCenter.default.post(name: NSWindow.didMoveNotification, object: ancienne)
        await laisserFiler()
        XCTAssertEqual(miseEnPage.bornesPrises, 0, "l'ancienne fenêtre n'est plus suivie")
        NotificationCenter.default.post(name: NSWindow.didMoveNotification, object: fenetre)
        await laisserFiler()
        XCTAssertEqual(miseEnPage.bornesPrises, 1)
    }

    func testAppLanceeOuQuittee_iconesSondeesUneSecondePlusTard() async {
        let declencheurs = declencheurs()
        declencheurs.demarrer(fenetreIcone: { nil })
        espace.post(name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        espace.post(name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        await laisserFiler()
        XCTAssertEqual(miseEnPage.mesuresIcones, 1, "une seule sonde pour les deux")
        XCTAssertEqual(attentes.delais.last, DeclencheursMesures.calmeApps)
    }

    func testFilet_pendantUnSurvol_toutEstRemis() {
        let declencheurs = declencheurs()
        declencheurs.demarrer(fenetreIcone: { nil })
        survol = true
        declencheurs.filet()
        XCTAssertEqual(miseEnPage.mesuresIcones, 0)
        XCTAssertEqual(remises, 1)
        survol = false
        declencheurs.filet()
        XCTAssertEqual(miseEnPage.mesuresIcones, 1)
        XCTAssertEqual(miseEnPage.mesuresMenus, 1)
    }

    func testArret_plusRienNestSuiviNiAttendu() async {
        accessibilite.appDevant = AppInfo(pid: 10, nom: "Safari")
        let fenetre = fenetreIcone()
        let declencheurs = declencheurs()
        declencheurs.demarrer(fenetreIcone: { fenetre })
        XCTAssertEqual(declencheurs.nombreObservateurs, 4)
        observation.notifier()
        declencheurs.arreter()
        XCTAssertEqual(declencheurs.nombreObservateurs, 0)
        XCTAssertEqual(observation.suivies.last, .some(nil))
        espace.post(name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        NotificationCenter.default.post(name: NSWindow.didMoveNotification, object: fenetre)
        observation.notifier()
        await laisserFiler()
        XCTAssertEqual(miseEnPage.mesuresMenus, 0)
        XCTAssertEqual(miseEnPage.bornesPrises, 0)
        XCTAssertFalse(declencheurs.enAttente)
    }
}
