import XCTest
@testable import TopDock

/// Densité de l'écran changée : les textes des pastilles et des miniatures suivent
/// (`viewDidChangeBackingProperties`).
@MainActor
final class EchelleEcranTests: XCTestCase {
    func testBarre_lesTextesSuiventLaDensite() throws {
        let mt = Montage()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.index.fenetresParBureau[1] = [Fenetre(id: 10, pid: 1, bundle: "app")]
        mt.barres.rafraichir(force: true)
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let calques = try XCTUnwrap(vue.calques(du: 1))
        calques.numero.contentsScale = 7
        calques.plus.contentsScale = 7
        vue.viewDidChangeBackingProperties()
        let attendue = vue.window?.backingScaleFactor ?? 2
        XCTAssertEqual(calques.numero.contentsScale, attendue)
        XCTAssertEqual(calques.plus.contentsScale, attendue)
        let logo = try XCTUnwrap(calques.logos.values.first)
        XCTAssertEqual(logo.contentsScale, attendue, "les logos aussi, à l'échelle de l'écran de la barre")
        calques.changerEchelle(3)
        XCTAssertEqual(logo.contentsScale, 3)
    }

    func testFantome_alEchelleDeLaBarre() {
        let objet = CALayer()
        objet.bounds = CGRect(x: 0, y: 0, width: 20, height: 20)
        let fantome = FantomeGeste(objet: objet, prise: .zero, point: .zero, hautPrincipal: 1080, echelle: 1)
        XCTAssertEqual(fantome.echelleTextes, [1, 1])
        fantome.fermer()
    }

    func testMiniatures_lesTextesEtImagesSuiventLaDensite() throws {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        try mt.survolerLogo()
        let vue = try XCTUnwrap(mt.apercus?.panel.vue)
        let miniature = try XCTUnwrap(vue.calquesMiniatures.first)
        miniature.titre.contentsScale = 7
        miniature.image.contentsScale = 7
        vue.viewDidChangeBackingProperties()
        let attendue = vue.window?.backingScaleFactor ?? 2
        XCTAssertEqual(miniature.titre.contentsScale, attendue)
        XCTAssertEqual(miniature.image.contentsScale, attendue)
    }
}
