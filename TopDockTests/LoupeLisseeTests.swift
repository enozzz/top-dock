import AppKit
import XCTest
@testable import TopDock

/// Chemin réel de la loupe adoucie dans la vue (`LissageLoupe` seul : `LissageLoupeTests`).
extension LoupeSurLaBarreTests {
    func testEntreeSansMouvement_laLoupeFinitDeMonterPuisSArrete() async throws {
        let mt = monter(logos: [1: 6, 2: 4, 3: 2], largeurEcran: 2560)
        try mt.sourisSurLaBarre("E0")
        let vue = try XCTUnwrap(mt.barres.barres["E0"]?.panel.vue)
        vue.loupeLissee = true
        let calques = try XCTUnwrap(vue.calques(du: 1))
        let couche = try XCTUnwrap(vue.contenu.layer)
        let visee = try XCTUnwrap(calques.montrees.dropFirst(2).first)
        let repos = visee.cadre.width
        let point = couche.convert(CGPoint(x: visee.cadre.midX, y: 12), from: calques.fond)

        vue.suivre(point: point)
        let debut = try XCTUnwrap(calques.logos[visee.fenetre.id]?.frame.width)
        XCTAssertLessThan(debut, repos * vue.loupe.agrandissementMax * 0.75, "pas de bond à l'entrée")

        for _ in 0 ..< 20 where !vue.lissageLoupe.arrive {
            try await Task.sleep(for: .milliseconds(35))
            vue.continuerLoupe()
        }
        XCTAssertTrue(vue.lissageLoupe.arrive)
        let fin = try XCTUnwrap(calques.logos[visee.fenetre.id]?.frame.width)
        XCTAssertEqual(fin, repos * vue.loupe.agrandissementMax, accuracy: 1)
        vue.arreterLoupe()
        XCTAssertNil(vue.horlogeMouvements)
    }
}
