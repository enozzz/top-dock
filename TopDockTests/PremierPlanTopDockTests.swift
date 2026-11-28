import XCTest
@testable import TopDock

@MainActor
final class PremierPlanTopDockTests: XCTestCase {
    private func fenetre() -> NSWindow {
        let fenetre = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 200),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        fenetre.isReleasedWhenClosed = false
        addTeardownBlock { fenetre.orderOut(nil) }
        return fenetre
    }

    func testTopDockInactifActiveParLAccessibiliteSeulementApresLAttente() async {
        let reglages = fenetre()
        let appels = Appels()
        PremierPlanTopDock.montrer(
            reglages,
            actif: { false },
            centre: NotificationCenter(),
            secours: { pid, numero, _, _ in appels.noter(pid, numero) }
        )
        XCTAssertTrue(appels.lus.isEmpty, "macOS a d'abord le temps d'activer Top Dock")
        XCTAssertTrue(reglages.isVisible, "devant tout de suite")
        XCTAssertTrue(reglages.collectionBehavior.contains(.moveToActiveSpace), "sur le bureau affiché")
        try? await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(appels.lus.map(\.0), [ProcessInfo.processInfo.processIdentifier])
        XCTAssertEqual(appels.lus.map(\.1), [reglages.windowNumber])
    }

    func testActivationDeMacOSSansSecours() async {
        // Après un vrai clic, macOS active Top Dock : le repli par l'accessibilité la bloquait 1 s.
        let centre = NotificationCenter()
        let appels = Appels()
        PremierPlanTopDock.montrer(
            fenetre(),
            actif: { false },
            centre: centre,
            secours: { pid, numero, _, _ in appels.noter(pid, numero) }
        )
        centre.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        try? await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(appels.lus.isEmpty)
    }

    func testDemandeRemplacee_pasDeSecours() async {
        // La souris a quitté l'écran avant l'attente : le repli ne rend pas le clavier à Top Dock.
        var valide = true
        let appels = Appels()
        PremierPlanTopDock.montrer(
            fenetre(),
            actif: { false },
            centre: NotificationCenter(),
            valide: { valide },
            secours: { pid, numero, _, _ in appels.noter(pid, numero) }
        )
        valide = false
        try? await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(appels.lus.isEmpty)
    }

    func testFenetreSurTousLesBureaux_pasDExceptionAppKit() {
        // `.moveToActiveSpace` avec `.canJoinAllSpaces` : exception d'AppKit, l'app s'arrêtait.
        let surTous = fenetre()
        surTous.collectionBehavior = [.canJoinAllSpaces]
        PremierPlanTopDock.montrer(surTous, actif: { true }, secours: { _, _, _, _ in })
        XCTAssertFalse(surTous.collectionBehavior.contains(.moveToActiveSpace))
    }

    func testTopDockDejaActifSansSecours() {
        let appels = Appels()
        PremierPlanTopDock.montrer(
            fenetre(),
            actif: { true },
            secours: { pid, numero, _, _ in appels.noter(pid, numero) }
        )
        XCTAssertTrue(appels.lus.isEmpty)
    }

    func testAmenerAttendLaFinDuMenu() async {
        let reglages = fenetre()
        PremierPlanTopDock.amener(reglages, secours: { _, _, _, _ in })
        XCTAssertFalse(reglages.isVisible, "pas pendant le suivi du menu")
        await Task.yield()
        let attente = expectation(description: "tour suivant")
        DispatchQueue.main.async { attente.fulfill() }
        await fulfillment(of: [attente], timeout: 1)
        XCTAssertTrue(reglages.isVisible)
    }

    func testAttenteActivationUneSeuleFoisALActivation() async {
        let centre = NotificationCenter()
        var appels = 0
        AttenteActivation.attendre(delaiMaximal: 0.2, centre: centre) { active in
            XCTAssertTrue(active)
            appels += 1
        }
        XCTAssertEqual(appels, 0)
        centre.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        await attendreLaBoucle()
        XCTAssertEqual(appels, 1)
        centre.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        try? await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(appels, 1, "ni une deuxième activation, ni la fin du délai")
    }

    func testAttenteActivationBorneeParLeDelai() async {
        var appels = 0
        AttenteActivation.attendre(delaiMaximal: 0.1, centre: NotificationCenter()) { active in
            XCTAssertFalse(active)
            appels += 1
        }
        try? await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(appels, 1)
    }

    private func attendreLaBoucle() async {
        let attente = expectation(description: "tour suivant")
        DispatchQueue.main.async { attente.fulfill() }
        await fulfillment(of: [attente], timeout: 1)
    }
}

/// Appels du secours, notés de n'importe quel fil.
private final class Appels: @unchecked Sendable {
    private let verrou = NSLock()
    private var _lus: [(pid_t, Int)] = []

    var lus: [(pid_t, Int)] {
        verrou.withLock { _lus }
    }

    func noter(_ pid: pid_t, _ numero: Int) {
        verrou.withLock { _lus.append((pid, numero)) }
    }
}
