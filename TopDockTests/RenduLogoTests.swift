import AppKit
import XCTest
@testable import TopDock

@MainActor
final class RenduLogoTests: XCTestCase {
    func testIconeAgrandie_gardeSesRepresentationsSansToucherLOriginale() {
        let icone = NSWorkspace.shared.icon(forFile: "/System/Applications/Calculator.app")
        let tailleInitiale = icone.size
        let agrandie = RenduLogo.pourCalque(icone)
        XCTAssertEqual(agrandie.size, NSSize(width: RenduLogo.cote, height: RenduLogo.cote))
        XCTAssertEqual(icone.size, tailleInitiale)
        XCTAssertEqual(agrandie.representations.count, icone.representations.count)
    }

    /// Sur l'écran 5K, un logo de 26 points agrandi deux fois fait 104 pixels : l'image doit les avoir.
    func testIconeAgrandie_couvreLeLogoAgrandiParDefaut() {
        let reglages = Reglages()
        XCTAssertGreaterThanOrEqual(RenduLogo.cote, reglages.tailleLogo * reglages.agrandissementLoupe)
    }

    func testCalqueDeLogo() {
        let calque = CALayer()
        calque.preparerCommeLogo()
        XCTAssertEqual(calque.minificationFilter, .trilinear)
        XCTAssertEqual(calque.minificationFilterBias, RenduLogo.biaisReduction)
    }
}
