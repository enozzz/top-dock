import XCTest
@testable import TopDock

@MainActor
final class RetardsPendantMenuTests: XCTestCase {
    func testRetardsAuDelaDeLaPeriode() {
        let retards = RetardsPendantMenu()
        for instant in [10.0, 10.02, 10.04, 10.1, 10.12, 10.3] {
            retards.noterTour(a: instant)
        }
        XCTAssertEqual(retards.pire, 0.16, accuracy: 0.001)
        XCTAssertEqual(retards.nombre, 2, "40 ms et 160 ms de retard ; 0 ms sinon")
        XCTAssertEqual(retards.arreter(), "fil principal retenu 160 ms au plus, 2 fois plus de 25 ms en 6 tours")
    }
}
