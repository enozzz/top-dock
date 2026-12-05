import XCTest
@testable import TopDock

/// Contour de sélection d'une série de pastilles : il suit chaque forme, une pastille descendue fait une marche,
/// et le nombre de pièces ne dépend que du nombre de pastilles. Les traits empiètent d'un point sur les coins
/// (`ContourPastilles.chevauchement`) et d'une épaisseur sur le bas des pastilles voisines du pont.
final class ContourPastillesTests: XCTestCase {
    private typealias Forme = ContourPastilles.Forme

    /// Pastille au repos : 40 × 25 à partir de `x`, coins de 7,5.
    private func repos(_ x: CGFloat) -> Forme {
        Forme(cadre: CGRect(x: x, y: 2, width: 40, height: 25), rayon: 7.5)
    }

    private func geometrie(_ formes: [Forme]) throws -> ContourPastilles.Geometrie {
        try XCTUnwrap(ContourPastilles.geometrie(formes, epaisseur: 1))
    }

    /// Les traits (ceux de largeur ou de hauteur nulle ne se voient pas).
    private func visibles(_ traits: [CGRect]) -> [CGRect] {
        traits.filter { $0.width > 0 && $0.height > 0 }
    }

    func testAucuneForme_rien() {
        XCTAssertNil(ContourPastilles.geometrie([], epaisseur: 1))
    }

    /// Une pastille : un rectangle arrondi autour d'elle, comme son cadre ; les traits empiètent d'un point sur
    /// les coins.
    func testUnePastille_rectangleArrondi() throws {
        let contour = try geometrie([repos(10)])
        XCTAssertEqual(contour.boite, CGRect(x: 10, y: 2, width: 40, height: 25))
        XCTAssertEqual(contour.fond, [repos(10)])
        XCTAssertEqual(contour.traits, [
            CGRect(x: 16.5, y: 2, width: 27, height: 1),
            CGRect(x: 10, y: 8.5, width: 1, height: 12),
            CGRect(x: 49, y: 8.5, width: 1, height: 12),
            CGRect(x: 16.5, y: 26, width: 27, height: 1),
        ])
        XCTAssertEqual(contour.coins.map(\.boite), [
            CGRect(x: 10, y: 2, width: 7.5, height: 7.5),
            CGRect(x: 42.5, y: 2, width: 7.5, height: 7.5),
            CGRect(x: 10, y: 19.5, width: 7.5, height: 7.5),
            CGRect(x: 42.5, y: 19.5, width: 7.5, height: 7.5),
        ])
        XCTAssertEqual(contour.coins.map(\.gauche), [true, false, true, false])
        XCTAssertEqual(contour.coins.map(\.haut), [true, true, false, false])
    }

    /// Deux pastilles au repos : un seul contour, le bas d'un seul tenant, l'écart couvert, sans coin entre
    /// elles.
    func testDeuxPastillesAuRepos_unSeulContour() throws {
        let contour = try geometrie([repos(10), repos(56)])
        XCTAssertEqual(contour.boite, CGRect(x: 10, y: 2, width: 86, height: 25))
        XCTAssertEqual(contour.fond[2], Forme(cadre: CGRect(x: 42.5, y: 2, width: 21, height: 25), rayon: 0), "pont")
        XCTAssertEqual(
            contour.fond.dropFirst(3).filter { $0.cadre.width > 0 && $0.cadre.height > 0 },
            [],
            "aucune marche"
        )
        XCTAssertEqual(contour.traits.first, CGRect(x: 16.5, y: 2, width: 73, height: 1), "haut d'un seul tenant")
        let bas = visibles(contour.traits).filter { $0.maxY == 27 }.sorted { $0.minX < $1.minX }
        XCTAssertEqual(bas.map(\.minX).min(), 16.5)
        XCTAssertEqual(bas.map(\.maxX).max(), 89.5)
        var fin = try XCTUnwrap(bas.first).maxX
        for trait in bas.dropFirst() {
            XCTAssertLessThan(trait.minX, fin, "chaque jointure du bas se chevauche : \(bas)")
            fin = max(fin, trait.maxX)
        }
        XCTAssertEqual(contour.coins.dropFirst(4).map(\.boite.width), [0, 0], "aucun coin entre elles")
        XCTAssertFalse(
            visibles(contour.traits).contains { $0.width == 1 && $0.height > 1 && $0.minX > 11 && $0.maxX < 95 },
            "aucun côté entre elles"
        )
    }

    /// La pastille de droite descendue : le pont va jusqu'au bas de celle de gauche, puis une marche le long de
    /// la descendue, avec son coin arrondi.
    func testDroiteDescendue_marcheDeSonCote() throws {
        let descendue = Forme(cadre: CGRect(x: 56, y: 2, width: 50, height: 45), rayon: 12)
        let contour = try geometrie([repos(10), descendue])
        XCTAssertEqual(contour.boite, CGRect(x: 10, y: 2, width: 96, height: 45))
        XCTAssertEqual(contour.fond[2].cadre, CGRect(x: 42.5, y: 2, width: 25.5, height: 25), "jusqu'au bas de A")
        XCTAssertTrue(contour.traits.contains(CGRect(x: 49, y: 26, width: 8, height: 1)), "bas du pont")
        XCTAssertTrue(contour.traits.contains(CGRect(x: 56, y: 26, width: 1, height: 10)), "marche le long de B")
        XCTAssertTrue(contour.traits.contains(CGRect(x: 67, y: 46, width: 28, height: 1)), "bas de B")
        XCTAssertTrue(contour.traits.contains(CGRect(x: 105, y: 13, width: 1, height: 23)), "côté droit de B")
        XCTAssertEqual(
            contour.fond[5],
            Forme(cadre: CGRect(x: 56, y: 23, width: 24, height: 24), rayon: 12),
            "marche plus haute que le rayon : le disque est le coin de B"
        )
        XCTAssertEqual(contour.coins[5], ContourPastilles.Coin(
            boite: CGRect(x: 56, y: 35, width: 12, height: 12),
            gauche: true,
            haut: false
        ))
        XCTAssertEqual(contour.coins[4].boite.width, 0, "A ne descend pas plus bas que B")
    }

    func testGaucheDescendue_marcheDeSonCote() throws {
        let descendue = Forme(cadre: CGRect(x: 10, y: 2, width: 40, height: 45), rayon: 12)
        let contour = try geometrie([descendue, repos(56)])
        XCTAssertTrue(contour.traits.contains(CGRect(x: 49, y: 26, width: 1, height: 10)), "marche le long de A")
        XCTAssertTrue(contour.traits.contains(CGRect(x: 21, y: 46, width: 18, height: 1)), "bas de A")
        XCTAssertTrue(contour.traits.contains(CGRect(x: 56, y: 26, width: 33.5, height: 1)), "bas de B")
        XCTAssertEqual(contour.fond[3], Forme(cadre: CGRect(x: 26, y: 23, width: 24, height: 24), rayon: 12))
        XCTAssertEqual(contour.coins[4], ContourPastilles.Coin(
            boite: CGRect(x: 38, y: 35, width: 12, height: 12),
            gauche: false,
            haut: false
        ))
    }

    /// Une marche plus basse que le rayon : son coin n'en prend que la hauteur, et le fond le suit (un disque de ce
    /// rayon dans le coin, la bande du bas jusqu'où l'arrondi de la pastille s'arrête).
    func testPetiteMarche_coinDeSaHauteur() throws {
        let peu = Forme(cadre: CGRect(x: 56, y: 2, width: 40, height: 28), rayon: 7.5)
        let contour = try geometrie([repos(10), peu])
        XCTAssertEqual(contour.coins[5].boite, CGRect(x: 56, y: 27, width: 3, height: 3))
        XCTAssertTrue(contour.traits.contains(CGRect(x: 56, y: 26, width: 1, height: 2)))
        XCTAssertTrue(contour.traits.contains(CGRect(x: 58, y: 29, width: 31.5, height: 1)))
        XCTAssertEqual(contour.fond[5], Forme(cadre: CGRect(x: 56, y: 24, width: 6, height: 6), rayon: 3), "disque")
        XCTAssertEqual(contour.fond[6], Forme(cadre: CGRect(x: 59, y: 27, width: 4.5, height: 3), rayon: 0), "bande")
    }

    /// Les pièces ne changent pas en nombre quand une pastille descend ou remonte : elles glissent.
    func testNombreDePieces_neDependQueDuNombreDePastilles() throws {
        let descendue = Forme(cadre: CGRect(x: 56, y: 2, width: 50, height: 45), rayon: 12)
        let series = [
            [repos(10), repos(56), repos(102)],
            [repos(10), descendue, repos(112)],
            [Forme(cadre: CGRect(x: 10, y: 2, width: 50, height: 45), rayon: 12), repos(66), repos(112)],
        ]
        for formes in series {
            let contour = try geometrie(formes)
            XCTAssertEqual(contour.fond.count, 3 + 5 * 2)
            XCTAssertEqual(contour.traits.count, 3 + 3 + 2 * 3)
            XCTAssertEqual(contour.coins.count, 4 + 2 * 2)
        }
    }

    /// Le rayon ne dépasse jamais la moitié de la forme.
    func testRayonBorne() throws {
        let etroite = Forme(cadre: CGRect(x: 0, y: 0, width: 10, height: 25), rayon: 7.5)
        let contour = try geometrie([etroite])
        XCTAssertEqual(contour.fond.first?.rayon, 5)
        XCTAssertEqual(contour.coins.first?.boite.width, 5)
    }
}
