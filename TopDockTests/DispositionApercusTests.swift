import XCTest
@testable import TopDock

/// Disposition des miniatures sous la barre, dans l'écran.
final class DispositionApercusTests: XCTestCase {
    private let ecran = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    func testSousLaBarre_centreeSousLeLogo() {
        let disposition = DispositionApercus.disposer(proportions: [1.6, 0.66], ancre: 900, haut: 1056, ecran: ecran)
        XCTAssertEqual(disposition.panneau.maxY, 1056, "collé sous la barre")
        XCTAssertEqual(disposition.panneau.midX, 900, accuracy: 1)
        XCTAssertEqual(disposition.cellules.count, 2)
        XCTAssertLessThan(disposition.cellules[0].maxX, disposition.cellules[1].minX, "sans chevauchement")
        for (cellule, image) in zip(disposition.cellules, disposition.images) {
            XCTAssertTrue(cellule.insetBy(dx: -0.5, dy: -0.5).contains(image))
        }
        // Proportions gardées.
        XCTAssertEqual(disposition.images[0].width / disposition.images[0].height, 1.6, accuracy: 0.05)
        XCTAssertEqual(disposition.images[1].width / disposition.images[1].height, 0.66, accuracy: 0.05)
    }

    func testPresDuBord_gardeeDansLEcran() {
        for ancre: CGFloat in [0, 5, 1915, 1920] {
            let disposition = DispositionApercus.disposer(
                proportions: [1.6, 1.6, 1.6],
                ancre: ancre,
                haut: 1056,
                ecran: ecran
            )
            XCTAssertGreaterThanOrEqual(disposition.panneau.minX, ecran.minX + 8)
            XCTAssertLessThanOrEqual(disposition.panneau.maxX, ecran.maxX - 8)
        }
    }

    func testDeuxiemeEcran_aGauche() {
        let gauche = CGRect(x: -2560, y: 0, width: 2560, height: 1440)
        let disposition = DispositionApercus.disposer(proportions: [1.6], ancre: -10, haut: 1416, ecran: gauche)
        XCTAssertLessThanOrEqual(disposition.panneau.maxX, gauche.maxX - 8)
        XCTAssertEqual(disposition.panneau.maxY, 1416)
    }

    func testBeaucoupDeFenetres_reduitesPuisSurPlusieursRangees() {
        let disposition = DispositionApercus.disposer(
            proportions: Array(repeating: 1.6, count: 30),
            ancre: 960,
            haut: 1056,
            ecran: ecran
        )
        XCTAssertGreaterThanOrEqual(disposition.panneau.minX, 8)
        XCTAssertLessThanOrEqual(disposition.panneau.maxX, 1912)
        XCTAssertGreaterThan(Set(disposition.cellules.map(\.minY)).count, 1, "plusieurs rangées")
        XCTAssertGreaterThanOrEqual(disposition.panneau.minY, 0)
        for (rang, cellule) in disposition.cellules.enumerated() {
            for autre in disposition.cellules[(rang + 1)...] {
                XCTAssertFalse(cellule.intersects(autre))
            }
            XCTAssertTrue(CGRect(origin: .zero, size: disposition.panneau.size).contains(cellule))
        }
    }

    func testProportionInconnue_valeurParDefaut() {
        let disposition = DispositionApercus.disposer(proportions: [.nan, 0], ancre: 500, haut: 1056, ecran: ecran)
        XCTAssertTrue(disposition.images.allSatisfy { $0.width > 0 && $0.height > 0 })
    }

    func testCelluleSousLaSouris() {
        let disposition = DispositionApercus.disposer(proportions: [1.6, 1.6], ancre: 900, haut: 1056, ecran: ecran)
        XCTAssertEqual(
            disposition.cellule(a: CGPoint(x: disposition.cellules[1].midX, y: disposition.cellules[1].midY)),
            1
        )
        XCTAssertNil(disposition.cellule(a: .zero), "marge du panneau")
    }

    /// Bureau en miniature : la fenêtre survolée d'un groupe devant, ses compagnes juste derrière. Une
    /// compagne sous la souris l'emporte sur une fenêtre hors du groupe restée derrière (dessinée plus
    /// tard dans l'ordre d'origine).
    func testCadreCommun_lesCompagnesDuGroupePassentAvantLesAutres() {
        let commun = CGRect(x: 10, y: 10, width: 300, height: 200)
        let cadres = [
            CGRect(x: 20, y: 20, width: 120, height: 80), // 0 : du groupe
            CGRect(x: 60, y: 40, width: 120, height: 80), // 1 : du groupe, devant
            CGRect(x: 30, y: 30, width: 120, height: 80), // 2 : hors du groupe, dessinée après 0
        ]
        var disposition = DispositionApercus(panneau: .zero, cellules: cadres, images: cadres, plus: nil)
        disposition.cadreCommun = commun
        let point = CGPoint(x: 40, y: 35) // dans 0 et 2, hors de 1
        XCTAssertEqual(disposition.cellule(a: point, devant: 1), 2, "sans compagnes : la plus en avant")
        XCTAssertEqual(disposition.cellule(a: point, devant: 1, associees: [0]), 0, "la compagne remontée")
        XCTAssertEqual(disposition.cellule(a: CGPoint(x: 100, y: 60), devant: 1, associees: [0]), 1, "devant d'abord")
    }

    func testPlusN_unePlaceApresLesMiniatures() throws {
        let disposition = DispositionApercus.disposer(
            proportions: [1.6, 1.6],
            reste: 5,
            ancre: 900,
            haut: 1056,
            ecran: ecran
        )
        let plus = try XCTUnwrap(disposition.plus)
        XCTAssertEqual(disposition.cellules.count, 2)
        XCTAssertGreaterThan(plus.minX, disposition.cellules[1].maxX)
        XCTAssertTrue(CGRect(origin: .zero, size: disposition.panneau.size).contains(plus))
        XCTAssertNil(DispositionApercus.disposer(proportions: [1.6], ancre: 900, haut: 1056, ecran: ecran).plus)
    }

    func testBorneeEnHauteur_dansLeCadreVisible() {
        // Cadre visible bas (Dock haut) et écran étroit : il faut réduire encore pour tenir.
        let visible = CGRect(x: 0, y: 700, width: 600, height: 356)
        let disposition = DispositionApercus.disposer(
            proportions: Array(repeating: 1.6, count: 12),
            reste: 28,
            ancre: 300,
            haut: 1056,
            ecran: visible
        )
        XCTAssertGreaterThanOrEqual(disposition.panneau.minY, visible.minY)
        XCTAssertGreaterThanOrEqual(disposition.panneau.minX, visible.minX)
        XCTAssertLessThanOrEqual(disposition.panneau.maxX, visible.maxX)
    }
}
