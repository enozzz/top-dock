import XCTest
@testable import TopDock

/// Où va la souris : vers le panneau des aperçus, ou le long de la barre (coordonnées d'AppKit, panneau sous elle).
final class TrajetSourisTests: XCTestCase {
    /// Panneau sous la barre, de 400 à 800 en largeur, son haut 60 pt sous la souris.
    private let panneau = CGRect(x: 400, y: 600, width: 400, height: 250)

    private func trajet(_ points: [CGPoint]) -> TrajetSouris {
        var trajet = TrajetSouris()
        points.forEach { trajet.noter($0) }
        return trajet
    }

    func testLeLongDeLaBarre_pasVersLePanneau() {
        let points = (0 ..< 6).map { CGPoint(x: 600 + CGFloat($0) * 4, y: 910) }
        XCTAssertFalse(trajet(points).versLePanneau(panneau))
    }

    func testLeLongDeLaBarreEnTremblant_pasVersLePanneau() {
        let points = [
            CGPoint(x: 600, y: 910),
            CGPoint(x: 605, y: 909),
            CGPoint(x: 611, y: 910),
            CGPoint(x: 616, y: 909),
        ]
        XCTAssertFalse(trajet(points).versLePanneau(panneau), "un point plus bas sur 16 pt : la barre, pas le panneau")
    }

    func testDeCote_leLongDUnePastille() {
        let points = (0 ..< 4).map { CGPoint(x: 600 + CGFloat($0) * 2, y: 890 + CGFloat($0 % 2)) }
        XCTAssertTrue(trajet(points).deCote, "lent, un peu tremblé : de côté")
    }

    func testDeCote_pasEnDescendantNiEnRemontant() {
        let descente = (0 ..< 4).map { CGPoint(x: 600 + CGFloat($0) * 4, y: 890 - CGFloat($0) * 4) }
        XCTAssertFalse(trajet(descente).deCote, "à 45° vers le bas")
        let montee = (0 ..< 4).map { CGPoint(x: 600 + CGFloat($0), y: 860 + CGFloat($0) * 5) }
        XCTAssertFalse(trajet(montee).deCote, "en remontant")
        XCTAssertFalse(trajet([CGPoint(x: 600, y: 890)]).deCote, "un seul point")
    }

    func testEnBiaisVersLePanneau() {
        let points = (0 ..< 4).map { CGPoint(x: 700 + CGFloat($0) * 4, y: 910 - CGFloat($0) * 3) }
        XCTAssertTrue(trajet(points).versLePanneau(panneau))
    }

    func testDroitVersLeBas() {
        let points = (0 ..< 4).map { CGPoint(x: 500, y: 910 - CGFloat($0) * 2) }
        XCTAssertTrue(trajet(points).versLePanneau(panneau))
    }

    func testEnRemontant_pasVersLePanneau() {
        let points = (0 ..< 4).map { CGPoint(x: 700 + CGFloat($0) * 4, y: 900 + CGFloat($0) * 3) }
        XCTAssertFalse(trajet(points).versLePanneau(panneau))
    }

    func testVersLeBasMaisLoinDuPanneau_pasVersLui() {
        // Bien au-delà de son bord droit (et de la tolérance) : ailleurs que vers lui.
        let points = (0 ..< 4).map { CGPoint(x: 820 + CGFloat($0) * 6, y: 910 - CGFloat($0) * 2) }
        XCTAssertFalse(trajet(points).versLePanneau(panneau))
    }

    func testDejaAHauteurDuPanneau_pasVersLui() {
        let points = (0 ..< 4).map { CGPoint(x: 600, y: 700 - CGFloat($0) * 2) }
        XCTAssertFalse(trajet(points).versLePanneau(panneau))
    }

    func testTropPeuDePoints_ouImmobile() {
        XCTAssertFalse(TrajetSouris().versLePanneau(panneau))
        XCTAssertFalse(trajet([CGPoint(x: 600, y: 910)]).versLePanneau(panneau))
        XCTAssertFalse(trajet([CGPoint(x: 600, y: 910), CGPoint(x: 600, y: 910)]).versLePanneau(panneau))
    }

    func testGardeLesDerniersPoints() {
        var suivi = TrajetSouris()
        // Descente d'abord, puis le long de la barre : seuls les derniers points comptent.
        (0 ..< 4).forEach { suivi.noter(CGPoint(x: 600, y: 920 - CGFloat($0) * 3)) }
        XCTAssertTrue(suivi.versLePanneau(panneau))
        (1 ... TrajetSouris.longueur).forEach { suivi.noter(CGPoint(x: 600 + CGFloat($0) * 5, y: 911)) }
        XCTAssertEqual(suivi.points.count, TrajetSouris.longueur)
        XCTAssertFalse(suivi.versLePanneau(panneau))
        suivi.oublier()
        XCTAssertTrue(suivi.points.isEmpty)
    }

    func testPanneauLargeEtProche_uneDerive_pasVersLui() {
        // Bureaux côte à côte : le panneau couvre presque l'écran, son haut 35 pt sous la souris.
        let large = CGRect(x: 0, y: 625, width: 1600, height: 250)
        let derive = [
            CGPoint(x: 600, y: 910),
            CGPoint(x: 605, y: 910),
            CGPoint(x: 611, y: 909),
            CGPoint(x: 616, y: 909),
        ]
        XCTAssertFalse(trajet(derive).versLePanneau(large), "1 pt plus bas sur 16 : le long de la barre")
        XCTAssertTrue(trajet(derive).suivreAussitot(large))
        let biais = (0 ..< 4).map { CGPoint(x: 600 + CGFloat($0) * 4, y: 910 - CGFloat($0) * 2) }
        XCTAssertTrue(trajet(biais).versLePanneau(large), "en biais, vers lui")
        XCTAssertFalse(trajet(biais).suivreAussitot(large))
    }

    func testApresUnArret_lesPointsDAvantOublies() {
        var suivi = TrajetSouris()
        // Remontée depuis le panneau, puis arrêt : ces points ne disent plus où elle va.
        [(880, 0.0), (890, 0.01), (900, 0.02)].forEach { suivi.noter(CGPoint(x: 700, y: $0.0), instant: $0.1) }
        suivi.noter(CGPoint(x: 705, y: 905), instant: 1)
        XCTAssertEqual(suivi.points, [CGPoint(x: 705, y: 905)])
        XCTAssertFalse(suivi.suivreAussitot(panneau), "un seul point : la visée décide")
        // Puis elle repart en biais vers le panneau : vers lui.
        suivi.noter(CGPoint(x: 709, y: 902), instant: 1.01)
        suivi.noter(CGPoint(x: 713, y: 899), instant: 1.02)
        XCTAssertTrue(suivi.versLePanneau(panneau))
        XCTAssertFalse(suivi.suivreAussitot(panneau))
    }

    func testTremblementSurLaFrontiere_pasAussitot() {
        let points = [
            CGPoint(x: 600, y: 910),
            CGPoint(x: 601, y: 910),
            CGPoint(x: 600, y: 911),
            CGPoint(x: 601, y: 910),
        ]
        XCTAssertFalse(trajet(points).suivreAussitot(panneau), "la visée absorbe le tremblement")
    }

    func testLeLongDeLaBarreOuEnRemontant_aussitot() {
        let long = (0 ..< 4).map { CGPoint(x: 600 + CGFloat($0) * 3, y: 910) }
        XCTAssertTrue(trajet(long).suivreAussitot(panneau))
        let montee = (0 ..< 4).map { CGPoint(x: 700, y: 880 + CGFloat($0) * 4) }
        XCTAssertTrue(trajet(montee).suivreAussitot(panneau))
        XCTAssertFalse(TrajetSouris().suivreAussitot(panneau))
        XCTAssertFalse(trajet([CGPoint(x: 600, y: 910)]).suivreAussitot(panneau))
    }

    /// Points notés tous les `pas` secondes, depuis l'instant 10.
    private func trajet(_ points: [CGPoint], pas: TimeInterval) -> TrajetSouris {
        var trajet = TrajetSouris()
        for (rang, point) in points.enumerated() {
            trajet.noter(point, instant: 10 + Double(rang) * pas)
        }
        return trajet
    }

    func testVitesse_lanceeJusquAuRalenti() {
        // 30 pt toutes les 8 ms : 3750 pt/s, lancée.
        var suivi = TrajetSouris()
        var instant: TimeInterval = 10
        var x: CGFloat = 600
        for _ in 0 ..< 4 {
            suivi.noter(CGPoint(x: x, y: 910), instant: instant)
            x += 30
            instant += 0.008
        }
        XCTAssertEqual(try XCTUnwrap(suivi.vitesse), 3750, accuracy: 1)
        XCTAssertTrue(suivi.lancee)
        // Elle ralentit à 8 pt toutes les 8 ms (1000 pt/s) : toujours lancée.
        for _ in 0 ..< 4 {
            suivi.noter(CGPoint(x: x, y: 910), instant: instant)
            x += 8
            instant += 0.008
        }
        XCTAssertEqual(try XCTUnwrap(suivi.vitesse), 1000, accuracy: 1)
        XCTAssertTrue(suivi.lancee, "entre les deux vitesses, elle le reste")
        // Puis à 2 pt toutes les 8 ms (250 pt/s) : elle s'arrête.
        for _ in 0 ..< 4 {
            suivi.noter(CGPoint(x: x, y: 910), instant: instant)
            x += 2
            instant += 0.008
        }
        XCTAssertFalse(suivi.lancee)
        // Lente dès le départ : jamais lancée.
        XCTAssertFalse(trajet((0 ..< 4).map { CGPoint(x: 600 + CGFloat($0) * 8, y: 910) }, pas: 0.008).lancee)
        // Après un arrêt, plus de vitesse.
        suivi.noter(CGPoint(x: x + 40, y: 910), instant: instant + 1)
        XCTAssertNil(suivi.vitesse)
        XCTAssertFalse(suivi.lancee)
    }
}
