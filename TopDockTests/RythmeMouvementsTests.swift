import CoreGraphics
import XCTest
@testable import TopDock

final class RythmeMouvementsTests: XCTestCase {
    func testSansHorloge_leMouvementPartAussitot() {
        var rythme = RythmeMouvements()
        XCTAssertFalse(rythme.differer(CGPoint(x: 1, y: 2), a: 0, horlogeActive: false))
        XCTAssertNil(rythme.prendre())
    }

    func testPlusieursMouvementsDansUneImage_seulLeDernierEstGarde() {
        var rythme = RythmeMouvements()
        for (rang, x) in [CGFloat(1), 2, 3, 4].enumerated() {
            XCTAssertTrue(rythme.differer(CGPoint(x: x, y: 0), a: Double(rang) * 0.001, horlogeActive: true))
        }
        XCTAssertEqual(rythme.prendre(), CGPoint(x: 4, y: 0))
        XCTAssertNil(rythme.prendre(), "une image sans mouvement n'applique rien")
    }

    func testHorlogeArretee_lePointNAttendPasAuDelaDeLaBorne() {
        var rythme = RythmeMouvements()
        XCTAssertTrue(rythme.differer(.zero, a: 10, horlogeActive: true))
        XCTAssertTrue(rythme.differer(.zero, a: 10.04, horlogeActive: true))
        XCTAssertFalse(rythme.differer(.zero, a: 10.1, horlogeActive: true))
    }

    func testDecaler_suitLaVue() {
        var rythme = RythmeMouvements()
        _ = rythme.differer(CGPoint(x: 10, y: 3), a: 0, horlogeActive: true)
        rythme.decaler(-4)
        XCTAssertEqual(rythme.prendre(), CGPoint(x: 6, y: 3))
    }

    func testOublier_effaceLePointEnAttente() {
        var rythme = RythmeMouvements()
        _ = rythme.differer(.zero, a: 0, horlogeActive: true)
        rythme.oublier()
        XCTAssertNil(rythme.prendre())
    }
}
