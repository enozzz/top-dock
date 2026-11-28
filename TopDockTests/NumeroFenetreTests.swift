import AppKit
import XCTest
@testable import TopDock

/// Plantage constaté : `CGWindowID(-1)` fait quitter l'app.
@MainActor
final class NumeroFenetreTests: XCTestCase {
    func testNumerosSansFenetreServeur_aucunNumero() {
        XCTAssertNil(NSWindow.numeroServeur(-1))
        XCTAssertNil(NSWindow.numeroServeur(0))
        XCTAssertNil(NSWindow.numeroServeur(Int(UInt32.max) + 1))
        XCTAssertEqual(NSWindow.numeroServeur(42), 42)
    }

    func testFenetreJamaisAffichee_aucunNumero() {
        let fenetre = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 10, height: 10),
            styleMask: [.borderless],
            backing: .buffered,
            defer: true
        )
        XCTAssertLessThanOrEqual(fenetre.windowNumber, 0)
        XCTAssertNil(fenetre.numeroServeur)
    }
}
