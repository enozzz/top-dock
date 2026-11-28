import XCTest
@testable import TopDock

/// Zone de prise d'un logo : toute la hauteur de la barre (bord haut de l'écran compris) et jusqu'à la
/// moitié de l'écart avec ses voisins ; le numéro reste à la pastille (un appui à côté
/// d'un logo prenait la pastille).
@MainActor
final class BarresZonePriseLogosTests: BancGeste {
    /// Cadres des logos du bureau 1 sur l'écran A, de gauche à droite (coordonnées du haut).
    private func cadresLogos(_ mt: Montage) throws -> [(Fenetre, CGRect)] {
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let origine = mt.barres.origineHaut(barre)
        return try [f10, f11, f12].map { fenetre in
            let cadre = try XCTUnwrap(barre.panel.vue.cadreLogo(fenetre.id, bureau: 1))
            return (fenetre, cadre.offsetBy(dx: origine.x, dy: origine.y))
        }
        .sorted { $0.1.minX < $1.1.minX }
    }

    private func fenetrePrise(_ mt: Montage, en point: CGPoint) -> CGWindowID? {
        guard case let .logo(_, _, _, fenetre) = mt.barres.prise(en: point) else { return nil }
        return fenetre.id
    }

    func testAppuiEntreDeuxLogos_leLogoLePlusProche() async throws {
        let mt = monter()
        let cadres = try cadresLogos(mt)
        let (gauche, droite) = (cadres[0], cadres[1])
        let milieu = (gauche.1.maxX + droite.1.minX) / 2
        XCTAssertGreaterThan(droite.1.minX - gauche.1.maxX, 2, "un vrai écart entre les deux logos")
        let y = gauche.1.midY
        XCTAssertEqual(fenetrePrise(mt, en: CGPoint(x: milieu - 0.3, y: y)), gauche.0.id)
        XCTAssertEqual(fenetrePrise(mt, en: CGPoint(x: milieu + 0.3, y: y)), droite.0.id)
        // Le clic suit la même zone : la fenêtre du logo est mise au premier plan.
        let point = CGPoint(x: milieu - 0.3, y: y)
        _ = interception.simuler(.appui(.gauche), en: point)
        relacher(point)
        await attente.avancer(.milliseconds(200))
        XCTAssertEqual(mt.actions.premierPlan.map(\.id), [gauche.0.id])
    }

    func testAppuiAuBordHautAuDessusDUnLogo_leLogo() throws {
        let mt = monter()
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let haut = barre.ecran.cadreHaut.minY
        let (fenetre, cadre) = try cadresLogos(mt)[1]
        XCTAssertGreaterThan(cadre.minY - haut, 1, "le logo ne touche pas le bord haut")
        XCTAssertEqual(fenetrePrise(mt, en: CGPoint(x: cadre.midX, y: haut)), fenetre.id, "bord haut de l'écran")
        // Au bord haut et dans l'écart avec le logo voisin : le cadre élargi de 1 pt n'y arrive pas.
        let voisin = try cadresLogos(mt)[2].1
        let ecart = CGPoint(x: (cadre.maxX + voisin.minX) / 2 - 0.3, y: haut)
        XCTAssertEqual(fenetrePrise(mt, en: ecart), fenetre.id, "bord haut, entre deux logos")
        let bas = haut + barre.panel.vue.hauteurBarre
        XCTAssertEqual(fenetrePrise(mt, en: CGPoint(x: cadre.midX, y: bas - 0.5)), fenetre.id, "bas de la barre")
    }

    func testAppuiSurLeNumero_laPastille() throws {
        let mt = monter()
        let point = try pastille(mt, "A", 0)
        XCTAssertEqual(mt.barres.prise(en: point), .pastille(ecran: "A", index: 0, bureau: 1))
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let haut = barre.ecran.cadreHaut.minY
        XCTAssertEqual(
            mt.barres.prise(en: CGPoint(x: point.x, y: haut)),
            .pastille(ecran: "A", index: 0, bureau: 1),
            "au bord haut aussi"
        )
    }

    func testApresLeDernierLogo_auDelaDeLaMoitieDUnEcart_laPastille() throws {
        let mt = monter()
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let origine = mt.barres.origineHaut(barre)
        let fin = origine.x + barre.panel.vue.zonesPastilles[0].maxX
        let dernier = try XCTUnwrap(cadresLogos(mt).last)
        let ecart = mt.barres.dependances.miseEnPage.parametres.ecartLogos
        XCTAssertGreaterThan(fin - dernier.1.maxX, ecart, "montage : place après le dernier logo")
        XCTAssertEqual(
            mt.barres.prise(en: CGPoint(x: dernier.1.maxX + ecart / 2 + 1, y: dernier.1.midY)),
            .pastille(ecran: "A", index: 0, bureau: 1)
        )
    }
}
