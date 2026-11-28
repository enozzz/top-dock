import XCTest
@testable import TopDock

final class LissageLoupeTests: XCTestCase {
    func testPremierMouvement_partDeLaSourisSansAgrandirDUnCoup() {
        var lissage = LissageLoupe()
        lissage.avancer(vers: 100, a: 1)
        XCTAssertEqual(lissage.pointeur, 100)
        XCTAssertLessThan(lissage.force, 0.2)
        XCTAssertFalse(lissage.arrive)
    }

    func testEntree_agrandissementCompletApresSaDuree() {
        var lissage = LissageLoupe()
        var instant = 1.0
        lissage.avancer(vers: 100, a: instant)
        while instant < 1 + LissageLoupe.dureeEntree {
            instant += 1.0 / 60
            lissage.avancer(vers: 100, a: instant)
        }
        XCTAssertEqual(lissage.agrandissement(2), 2)
        XCTAssertTrue(lissage.arrive)
    }

    func testBondDeLaSouris_rejointEnMoinsDeDixImagesSansSaut() {
        var lissage = LissageLoupe()
        lissage.avancer(vers: 0, a: 0)
        var precedent: CGFloat = 0
        for image in 1 ... 15 {
            lissage.avancer(vers: 100, a: Double(image) / 60)
            let pointeur = lissage.pointeur ?? 0
            XCTAssertLessThan(pointeur - precedent, 50, "pas de bond entier en une image")
            precedent = pointeur
        }
        XCTAssertEqual(precedent, 100, accuracy: 0.5)
    }

    func testPauseDeLaSouris_repartDUneSeuleImage() {
        var lissage = LissageLoupe()
        lissage.avancer(vers: 0, a: 0)
        lissage.avancer(vers: 100, a: 10)
        XCTAssertLessThan(lissage.pointeur ?? 100, 100 * (1 - exp(-1.0 / 30 / LissageLoupe.tempsPointeur)) + 0.01)
    }

    func testDecalage_suitLaVue() {
        var lissage = LissageLoupe()
        lissage.avancer(vers: 50, a: 0)
        lissage.decaler(10)
        XCTAssertEqual(lissage.pointeur, 60)
    }

    func testNouvellePastille_recommenceAuRepos() {
        var lissage = LissageLoupe()
        lissage.avancer(vers: 50, a: 0)
        lissage.avancer(vers: 50, a: 0.5)
        lissage.recommencer()
        XCTAssertEqual(lissage.force, 0)
        XCTAssertNil(lissage.pointeur)
    }
}
