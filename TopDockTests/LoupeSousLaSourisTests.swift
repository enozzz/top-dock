import XCTest
@testable import TopDock

/// Le logo sous la souris est le plus grand, comme dans le Dock (quand la rangée butait sur
/// un bord, le plus grand s'affichait à côté de la souris).
extension LoupeSurLaBarreTests {
    /// Comme dans le Dock : souris au centre d'un logo (au début, au milieu, à la fin de la pastille), le
    /// logo affiché sous elle est le plus grand, c'est celui qui était là au repos, et la prise le prend.
    func testSourisSurUnLogo_leLogoSousLaSourisEstLePlusGrandEtLeBon() async throws {
        for largeur in [CGFloat(2560), 1920] {
            for nombre in [6, 12] {
                let mt = monter(logos: [1: nombre, 2: 4, 3: 2], largeurEcran: largeur)
                try await entrerDansLaLoupe(mt, ecran: "E0", bureau: 1)
                let vue = try XCTUnwrap(mt.barres.barres["E0"]?.panel.vue)
                let calques = try XCTUnwrap(vue.calques(du: 1))
                let couche = try XCTUnwrap(vue.contenu.layer)
                let montrees = calques.montrees
                for rang in [0, 1, montrees.count / 2, montrees.count - 2, montrees.count - 1] {
                    let visee = montrees[rang]
                    let point = couche.convert(CGPoint(x: visee.cadre.midX, y: 12), from: calques.fond)
                    vue.suivre(point: point)
                    vue.suivre(point: NSPoint(x: point.x + 0.01, y: point.y))
                    let local = calques.fond.convert(point, from: couche)
                    let sous = calques.fenetre(a: CGPoint(x: local.x, y: 12), hauteurEntiere: true)
                    let contexte = "\(Int(largeur)), \(nombre) logos, logo \(rang + 1)"
                    XCTAssertEqual(sous, visee.fenetre.id, "\(contexte) : celui qui était là au repos")
                    let tailles = montrees.compactMap { calques.logos[$0.fenetre.id]?.frame.width }
                    let taille = try XCTUnwrap(calques.logos[visee.fenetre.id]?.frame.width)
                    XCTAssertEqual(taille, tailles.max() ?? 0, accuracy: 0.01, "\(contexte) : le plus grand")
                    let barre = try XCTUnwrap(mt.barres.barres["E0"])
                    let origine = mt.barres.origineHaut(barre)
                    if case let .logo(_, _, _, prise) = mt.barres.prise(en: CGPoint(
                        x: point.x + origine.x,
                        y: 12 + origine.y
                    )) {
                        XCTAssertEqual(prise.id, visee.fenetre.id, "\(contexte) : la prise")
                    } else {
                        XCTFail("\(contexte) : pas de prise")
                    }
                }
                mt.sourisAilleurs()
                vue.suivre(point: NSPoint(x: -500, y: 200))
            }
        }
    }
}
