import XCTest
@testable import TopDock

/// Fenêtre que la loupe des aperçus grossit : celle sous la souris, aussitôt.
final class IntentionLoupeTests: XCTestCase {
    func testArrivee_laFenetreSousLaSourisEstPriseAussitot() {
        var intention = IntentionLoupe()
        XCTAssertTrue(intention.suivre(2))
        XCTAssertEqual(intention.retenue, 2)
        XCTAssertFalse(intention.suivre(2), "rien de nouveau sur la même fenêtre")
    }

    func testDUneFenetreALAutre_aussitot() {
        var intention = IntentionLoupe()
        _ = intention.suivre(0)
        XCTAssertTrue(intention.suivre(1))
        XCTAssertEqual(intention.retenue, 1)
    }

    func testSurLeFond_laLoupeSeRetireAussitot() {
        var intention = IntentionLoupe()
        _ = intention.suivre(0)
        XCTAssertTrue(intention.suivre(nil))
        XCTAssertNil(intention.retenue)
        XCTAssertFalse(intention.suivre(nil))
    }

    func testReprendre_aperçusRefaitsSousLaSouris_laFenetreGrossieLeReste() {
        var intention = IntentionLoupe()
        _ = intention.suivre(0)
        // Panneau refait : la fenêtre grossie a maintenant le rang 2.
        intention.reprendre(2)
        XCTAssertEqual(intention.retenue, 2)
        XCTAssertFalse(intention.suivre(2))
        XCTAssertTrue(intention.suivre(3))
    }

    func testOublier_plusRienDeGrossi() {
        var intention = IntentionLoupe()
        _ = intention.suivre(0)
        intention.oublier()
        XCTAssertNil(intention.retenue)
        XCTAssertTrue(intention.suivre(0), "la prochaine arrivée la reprend")
    }
}
