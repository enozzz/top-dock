import XCTest
@testable import TopDock

/// Fenêtres de Top Dock visées par un logo : jamais de conversion d'un numéro négatif, jamais
/// d'accessibilité sur notre propre processus.
@MainActor
final class FenetresDeTopDockTests: XCTestCase {
    func testNumeroNegatifNePlantePas() {
        // Une fenêtre jamais affichée (ou fermée selon les cas) a pour numéro -1 : sa conversion en
        // `CGWindowID` faisait planter le clic sur le logo des Réglages.
        let differee = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
            styleMask: [.titled],
            backing: .buffered,
            defer: true
        )
        let affichee = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        for fenetre in [differee, affichee] {
            fenetre.isReleasedWhenClosed = false
        }
        affichee.orderBack(nil)
        defer { affichee.orderOut(nil) }
        XCTAssertLessThan(differee.windowNumber, 0)

        let trouvee = ActionsSysteme.fenetreDeTopDock(CGWindowID(affichee.windowNumber), parmi: [differee, affichee])
        XCTAssertTrue(trouvee === affichee)
        XCTAssertNil(ActionsSysteme.fenetreDeTopDock(CGWindowID.max, parmi: [differee, affichee]))
    }

    func testPassageDeSouris_annuleLeRepliPasLeClic() {
        let actions = ActionsSysteme()
        let jeton = actions.jetonPremierPlan
        let repli = actions.validiteRepli(jeton: jeton)
        XCTAssertTrue(repli())
        actions.annulerReplisTopDock()
        XCTAssertFalse(repli(), "le repli des Préférences est abandonné")
        XCTAssertEqual(actions.jetonPremierPlan, jeton, "le clic en attente continue")
    }

    func testAutreClic_annuleAussiLeRepli() {
        let actions = ActionsSysteme()
        let repli = actions.validiteRepli(jeton: actions.jetonPremierPlan)
        actions.annulerPremiersPlansEnAttente()
        XCTAssertFalse(repli())
    }

    func testFenetresDeTopDockReconnues() {
        let moi = ProcessInfo.processInfo.processIdentifier
        XCTAssertTrue(ActionsSysteme.estDeTopDock(Fenetre(id: 1, pid: moi, bundle: "io.github.enozzz.topdock")))
        XCTAssertFalse(ActionsSysteme.estDeTopDock(Fenetre(id: 2, pid: moi + 1, bundle: "com.apple.Notes")))
    }
}

@MainActor
final class SurLeFilPrincipalTests: XCTestCase {
    func testDejaSurLeFilPrincipalToutDeSuite() {
        var fait = false
        ActionsSysteme.surLeFilPrincipal { fait = true }
        XCTAssertTrue(fait, "pas de tour de boucle de plus")
    }
}
