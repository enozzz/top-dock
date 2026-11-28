import CoreGraphics
import XCTest
@testable import TopDock

/// Numéros et séparateurs : leur fondu part avant le dégradé de la barre, vers le centre de la zone.
final class ZoneFonduDetailsTests: XCTestCase {
    func testDetails_sEffacentAvantLeDegrade() throws {
        var stricte = PlaceBarre(largeurEcran: 1920, finMenus: 894, debutIcones: 500)
        stricte.menusMesures = true
        let zone = try XCTUnwrap(ZoneFondu(stricte: stricte))
        XCTAssertEqual(zone.debut, 900)
        let avance = ZoneFondu.avanceDetails
        XCTAssertGreaterThan(zone.opacite(a: 900 + avance), 0, "le fond se voit encore")
        XCTAssertEqual(zone.opaciteDetails(a: 900 + avance), 0, "le numéro, plus")
        XCTAssertEqual(zone.opaciteDetails(a: zone.fin - avance), 0)
        XCTAssertEqual(zone.opaciteDetails(a: 900 + ZoneFondu.longueur + avance), 1)
        XCTAssertEqual(zone.opaciteDetails(a: zone.fin - ZoneFondu.longueur - avance), 1)
    }

    func testDetails_menusNonMesures_rienAGauche() throws {
        var stricte = PlaceBarre(largeurEcran: 1920, finMenus: 300, debutIcones: 500)
        stricte.menusMesures = false
        let zone = try XCTUnwrap(ZoneFondu(stricte: stricte))
        XCTAssertEqual(zone.opaciteDetails(a: 5), 1, "aucun dégradé de ce côté")
    }
}
