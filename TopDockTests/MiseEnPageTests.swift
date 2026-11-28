import XCTest
@testable import TopDock

@MainActor
final class MiseEnPageTests: XCTestCase {
    func testParametresStandard() {
        let parametres = ParametresMiseEnPage.standard
        XCTAssertEqual(parametres.largeurMinPastille, 26)
        XCTAssertEqual(parametres.largeurMaxPastille, 240)
        XCTAssertEqual(parametres.hauteurPastille, 24)
        XCTAssertEqual(parametres.ecartPastilles, 4)
        XCTAssertEqual(parametres.margeNormale, 60)
        XCTAssertEqual(parametres.margeReduite, 30)
        XCTAssertEqual(parametres.tailleLogo, 20)
        XCTAssertEqual(parametres.ecartLogos, 3)
    }
}
