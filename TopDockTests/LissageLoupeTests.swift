import QuartzCore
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

    /// La montée suit le ressort des glissements de la barre : ce que l'entrée fait glisser et ce que la loupe étire
    /// avancent ensemble.
    func testMontee_memeCourbeQueLesGlissementsDeLaBarre() {
        let ressort = CASpringAnimation(perceptualDuration: GlissementAdditif.dureePercue, bounce: 0)
        let pulsation = (ressort.stiffness / ressort.mass).squareRoot()
        XCTAssertEqual(pulsation, LissageLoupe.pulsation, accuracy: 0.01)
        XCTAssertEqual(ressort.damping, 2 * (ressort.stiffness * ressort.mass).squareRoot(), accuracy: 0.01, "critique")
        var lissage = LissageLoupe()
        lissage.avancer(vers: 100, a: 1)
        XCTAssertEqual(lissage.force, LissageLoupe.montee(LissageLoupe.image), accuracy: 0.001)
        for image in 1 ... 20 {
            let instant = 1 + Double(image) / 60
            lissage.avancer(vers: 100, a: instant)
            XCTAssertEqual(lissage.force, LissageLoupe.montee(instant - 1 + LissageLoupe.image), accuracy: 0.001)
        }
    }

    /// Le fil principal saute des images : la loupe reprend où en sont les glissements, sans finir après eux.
    func testImagesSautees_resteALaPlaceDesGlissements() {
        var lissage = LissageLoupe()
        lissage.avancer(vers: 100, a: 1)
        lissage.avancer(vers: 100, a: 1 + 1.0 / 60)
        lissage.avancer(vers: 100, a: 1.12)
        XCTAssertEqual(lissage.force, LissageLoupe.montee(0.12 + LissageLoupe.image), accuracy: 0.001)
    }

    /// Une pause plus longue que la montée (menu ouvert) : elle reprend d'une seule image, sans sauter au bout.
    func testPauseDuneMenu_reprendSansSauter() {
        var lissage = LissageLoupe()
        lissage.avancer(vers: 100, a: 1)
        lissage.avancer(vers: 100, a: 1 + 1.0 / 60)
        let avant = lissage.force
        lissage.avancer(vers: 100, a: 3)
        XCTAssertLessThan(lissage.force, 0.75, "pas au bout d'un coup")
        XCTAssertEqual(lissage.force, LissageLoupe.montee(2.0 / 60 + LissageLoupe.pasMax), accuracy: 0.001)
        XCTAssertGreaterThan(lissage.force, avant)
    }

    /// Recalée sur la fin de l'entrée, la montée en part ; plus tard, plus rien ne la recale.
    func testRecaler_seulementALaPremiereImage() {
        var lissage = LissageLoupe()
        lissage.avancer(vers: 100, a: 1)
        lissage.recaler(a: 1.01)
        lissage.avancer(vers: 100, a: 1.01 + 1.0 / 60)
        XCTAssertEqual(lissage.force, LissageLoupe.montee(2.0 / 60), accuracy: 0.001)
        lissage.recaler(a: 2)
        lissage.avancer(vers: 100, a: 1.01 + 2.0 / 60)
        XCTAssertEqual(lissage.force, LissageLoupe.montee(3.0 / 60), accuracy: 0.001)
    }

    /// Le bilan de la montée dit le plus long écart entre deux images (fil principal retenu) et quand il commence.
    func testImagesMontee_plusLongEcart() {
        var images = ImagesMontee(debut: 10)
        images.noter(10 + 1.0 / 60)
        images.noter(10 + 1.0 / 60)
        images.noter(10.1)
        images.noter(10.1 + 1.0 / 60)
        XCTAssertEqual(images.images, 4, "un même instant ne compte qu'une image")
        XCTAssertEqual(images.ecartMax, 0.1 - 1.0 / 60, accuracy: 0.0001)
        XCTAssertEqual(images.bilan, "montée en 117 ms, 4 images, plus long écart 83 ms (à 17 ms)")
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
