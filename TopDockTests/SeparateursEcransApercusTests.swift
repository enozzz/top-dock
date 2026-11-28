import XCTest
@testable import TopDock

/// Trait et écart entre les aperçus de deux écrans.
final class SeparateursEcransApercusTests: XCTestCase {
    private func cellule(_ x: CGFloat, y: CGFloat = 10) -> CGRect {
        CGRect(x: x, y: y, width: 100, height: 80)
    }

    private func rangee(_ cellules: [CGRect]) -> DispositionApercus {
        DispositionApercus(
            panneau: CGRect(x: 0, y: 0, width: 350, height: 100),
            cellules: cellules,
            images: cellules,
            plus: nil
        )
    }

    func testUnSeulEcran_rienNeChange() {
        let disposition = rangee([cellule(10), cellule(118)])
        XCTAssertEqual(disposition.avecSeparateursEcrans(ecrans: ["A", "A"]), disposition)
    }

    func testDeuxEcrans_ecartEtTraitAuMilieu() throws {
        let resultat = rangee([cellule(10), cellule(118), cellule(226)])
            .avecSeparateursEcrans(ecrans: ["A", "B", "B"])
        let ecart = DispositionApercus.ecartEntreEcrans
        XCTAssertEqual(resultat.cellules.map(\.minX), [10, 118 + ecart, 226 + ecart])
        XCTAssertEqual(resultat.panneau.width, 350 + ecart)
        let trait = try XCTUnwrap(resultat.separateursEcrans.first)
        XCTAssertEqual(resultat.separateursEcrans.count, 1)
        XCTAssertEqual(trait.midX, (110 + 118 + ecart) / 2, accuracy: 0.5)
        XCTAssertEqual(trait.minY, 10)
        XCTAssertEqual(trait.height, 80)
    }

    func testCaseDeBureau_decaleeEntiere_traitAuBordDeLaCase() throws {
        var disposition = rangee([cellule(10), cellule(130), cellule(150)])
        let cadre = CGRect(x: 120, y: 10, width: 200, height: 80)
        disposition.groupesInclus = [
            GroupeInclus(nom: "2", rangs: [1, 2], cadre: cadre, place: .zero, superpose: true, bureau: 2),
        ]
        let resultat = disposition.avecSeparateursEcrans(ecrans: ["A", "B", "B"])
        let ecart = DispositionApercus.ecartEntreEcrans
        XCTAssertEqual(resultat.groupesInclus.first?.cadre.minX, 120 + ecart)
        XCTAssertEqual(resultat.cellules[2].minX, 150 + ecart)
        let trait = try XCTUnwrap(resultat.separateursEcrans.first)
        XCTAssertEqual(trait.midX, (110 + 120 + ecart) / 2, accuracy: 0.5, "entre le bord de la case et la voisine")
    }

    func testChangementDeRangee_pasDeTrait() {
        let resultat = rangee([cellule(10), cellule(10, y: 100)]).avecSeparateursEcrans(ecrans: ["A", "B"])
        XCTAssertTrue(resultat.separateursEcrans.isEmpty)
    }

    func testRangeeDecoupee_leTraitSuit() throws {
        let resultat = rangee([cellule(10), cellule(118)]).avecSeparateursEcrans(ecrans: ["A", "B"])
        let trait = try XCTUnwrap(resultat.separateursEcrans.first)
        let posee = resultat.decoupee(origine: -30, bornes: 0 ... 200, marge: 10)
        XCTAssertEqual(posee.separateursEcrans.first?.minX, trait.minX - 30)
    }
}
