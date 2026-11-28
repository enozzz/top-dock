import XCTest
@testable import TopDock

/// Décodage tolérant du choix entre décalage et fondu.
final class ReglagesFonduTests: XCTestCase {
    func testRecouvrementAncien_seDecodeSansFondu() throws {
        let json = Data(#"{"recouvrirMenus":true,"recouvrirIcones":false,"limiteMenus":200,"limiteIcones":160}"#.utf8)
        let lu = try JSONDecoder().decode(RecouvrementZones.self, from: json)
        XCTAssertTrue(lu.recouvrirMenus)
        XCTAssertEqual(lu.limiteMenus, 200)
        XCTAssertEqual(lu.chevauchement, .decaler)
    }

    func testChevauchementIllisible_gardeLeReste() throws {
        let json = Data(#"{"recouvrirIcones":true,"chevauchement":"autre"}"#.utf8)
        let lu = try JSONDecoder().decode(RecouvrementZones.self, from: json)
        XCTAssertTrue(lu.recouvrirIcones)
        XCTAssertEqual(lu.chevauchement, .decaler)
    }
}
