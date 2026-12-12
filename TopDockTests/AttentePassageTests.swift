import XCTest
@testable import TopDock

/// Quand Top Dock se referme, la souris tenue entre la barre et ses aperçus (règles pures).
final class AttentePassageTests: XCTestCase {
    private let depart = Date(timeIntervalSinceReferenceDate: 1000)

    private func a(_ secondes: TimeInterval) -> Date {
        depart.addingTimeInterval(secondes)
    }

    func testArretAvantLesApercus_refermeApres015s() throws {
        var attente = AttentePassage()
        attente.suivre(.passage, point: CGPoint(x: 100, y: 40), a: a(0))
        XCTAssertFalse(attente.echue(a: a(0.14)))
        XCTAssertTrue(attente.echue(a: a(0.15)))
        // Une main qui tremble reste arrêtée.
        attente.suivre(.passage, point: CGPoint(x: 103, y: 41), a: a(0.1))
        XCTAssertEqual(try XCTUnwrap(attente.echeance).timeIntervalSince(depart), 0.15, accuracy: 0.0001)
    }

    func testTraverseeAvantLesApercus_lArretRepartDeChaqueMouvement() throws {
        var attente = AttentePassage()
        for pas in 0 ..< 5 {
            attente.suivre(.passage, point: CGPoint(x: 100 + 10 * Double(pas), y: 40), a: a(0.05 * Double(pas)))
        }
        XCTAssertFalse(attente.echue(a: a(0.3)), "elle bouge encore")
        XCTAssertEqual(try XCTUnwrap(attente.echeance).timeIntervalSince(depart), 0.35, accuracy: 0.0001)
        attente.suivre(.panneau, point: CGPoint(x: 140, y: 0), a: a(0.25))
        XCTAssertNil(attente.echeance, "arrivée sur les aperçus")
        XCTAssertTrue(attente.panneauVisite)
    }

    func testSejourDe04s_memeEnBougeant() {
        var attente = AttentePassage()
        for pas in 0 ... 12 {
            attente.suivre(.passage, point: CGPoint(x: 100 + 10 * Double(pas), y: 40), a: a(0.03 * Double(pas)))
        }
        XCTAssertFalse(attente.echue(a: a(0.39)))
        XCTAssertTrue(attente.echue(a: a(0.4)))
    }

    func testApresLesApercus_seulLeSejourCompte() {
        var attente = AttentePassage()
        attente.suivre(.panneau, point: .zero, a: a(0))
        attente.suivre(.passage, point: CGPoint(x: 100, y: 40), a: a(1))
        XCTAssertFalse(attente.echue(a: a(1.3)), "arrêtée, mais après les aperçus : la navette continue")
        XCTAssertTrue(attente.echue(a: a(1.4)))
    }

    func testSortieDuPassage_toutRepartDeLaProchaineArrivee() {
        var attente = AttentePassage()
        attente.suivre(.passage, point: CGPoint(x: 100, y: 40), a: a(0))
        attente.suivre(.ailleurs, point: CGPoint(x: 100, y: 10), a: a(0.1))
        XCTAssertNil(attente.echeance)
        attente.suivre(.passage, point: CGPoint(x: 100, y: 40), a: a(0.2))
        XCTAssertFalse(attente.echue(a: a(0.3)))
        XCTAssertTrue(attente.echue(a: a(0.35)))
    }

    func testApercusRefermes_laVisiteEstOubliee() {
        var attente = AttentePassage()
        attente.suivre(.panneau, point: .zero, a: a(0))
        attente.oublier()
        XCTAssertFalse(attente.panneauVisite)
        attente.suivre(.passage, point: CGPoint(x: 100, y: 40), a: a(1))
        XCTAssertTrue(attente.echue(a: a(1.15)))
    }
}
