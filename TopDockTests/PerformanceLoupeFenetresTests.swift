import XCTest
@testable import TopDock

/// Loupe des fenêtres d'un bureau en miniature : calculée à chaque changement de fenêtre visée, et à chaque image
/// quand la rangée ou la case glissent (même loupe sur le même bureau : cadres repris sans calcul). Médiane bien
/// sous le budget d'une image, 99e centile sous ses 8 ms, en Debug.
final class PerformanceLoupeFenetresTests: XCTestCase {
    private let zone = CGRect(x: 0, y: 0, width: 1200, height: 700)

    /// Temps processeur du fil courant, en millisecondes.
    private static func tempsProcesseur() -> Double {
        var temps = timespec()
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &temps)
        return Double(temps.tv_sec) * 1000 + Double(temps.tv_nsec) / 1e6
    }

    /// Médiane et 99e centile d'un calcul de la loupe, pour chaque fenêtre visée tour à tour, après un tour de
    /// chauffe (le premier appel paie le chargement du code).
    private func mesurer(_ fenetres: [CGRect], repetitions: Int = 5) -> (mediane: Double, centile: Double) {
        for cible in fenetres.indices {
            _ = LoupeFenetres.cadres(fenetres, cible: cible, zone: zone, facteur: 1.6)
        }
        var durees: [Double] = []
        for _ in 0 ..< repetitions {
            for cible in fenetres.indices {
                let debut = Self.tempsProcesseur()
                _ = LoupeFenetres.cadres(fenetres, cible: cible, zone: zone, facteur: 1.6)
                durees.append(Self.tempsProcesseur() - debut)
            }
        }
        durees.sort()
        return (durees[durees.count / 2], durees[(durees.count - 1) * 99 / 100])
    }

    private func verifier(_ nom: String, _ fenetres: [CGRect]) {
        let mesure = mesurer(fenetres)
        print("Performance \(nom) : médiane \(mesure.mediane) ms, 99e centile \(mesure.centile) ms")
        XCTAssertLessThan(mesure.mediane, 4, "\(nom) : médiane \(mesure.mediane) ms")
        XCTAssertLessThan(mesure.centile, 8, "\(nom) : 99e centile \(mesure.centile) ms")
    }

    func testTrenteFenetresEcartees_sousLeBudget() {
        // Six rangées de cinq fenêtres collées, de tailles variées.
        var fenetres: [CGRect] = []
        for rangee in 0 ..< 6 {
            var x: CGFloat = 12
            for colonne in 0 ..< 5 {
                let largeur = CGFloat(180 + (rangee * 7 + colonne * 13) % 50)
                fenetres.append(CGRect(x: x, y: 12 + CGFloat(rangee) * 112, width: largeur, height: 100))
                x += largeur + 12
            }
        }
        XCTAssertNotNil(LoupeFenetres.Decoupe.de(fenetres))
        verifier("30 fenêtres écartées", fenetres)
    }

    func testTrenteFenetresSuperposees_sousLeBudget() {
        let fenetres = (0 ..< 30).map { rang in
            CGRect(x: CGFloat(rang * 31 % 900), y: CGFloat(rang * 17 % 500), width: 260, height: 180)
        }
        XCTAssertNil(LoupeFenetres.Decoupe.de(fenetres))
        verifier("30 fenêtres superposées", fenetres)
    }
}
