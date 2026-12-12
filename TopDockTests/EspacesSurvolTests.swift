import XCTest
@testable import TopDock

/// Bureaux lus une fois pour le survol, gardés jusqu'à l'oubli ou au plus `EspacesSurvol.duree`.
final class EspacesSurvolTests: XCTestCase {
    private let debut = Date(timeIntervalSinceReferenceDate: 1000)

    private func bureaux(actif: UInt64) -> [BureauxEcran] {
        [Fabrique.bureaux("A", [1, 2, 3], actif: actif)]
    }

    func testLuUneFois_puisGarde() {
        var espaces = EspacesSurvol()
        var lectures = 0
        let premiers = espaces.lire(maintenant: debut) {
            lectures += 1
            return bureaux(actif: 1)
        }
        let suivants = espaces.lire(maintenant: debut.addingTimeInterval(0.5)) {
            lectures += 1
            return bureaux(actif: 2)
        }
        XCTAssertEqual(lectures, 1)
        XCTAssertEqual(premiers, suivants)
    }

    func testTropAncien_relu() {
        var espaces = EspacesSurvol()
        _ = espaces.lire(maintenant: debut) { bureaux(actif: 1) }
        let relus = espaces.lire(maintenant: debut.addingTimeInterval(EspacesSurvol.duree)) { bureaux(actif: 2) }
        XCTAssertEqual(relus, bureaux(actif: 2))
        // La nouvelle lecture est gardée à son tour.
        let gardes = espaces.lire(maintenant: debut.addingTimeInterval(EspacesSurvol.duree + 0.1)) { bureaux(actif: 3) }
        XCTAssertEqual(gardes, bureaux(actif: 2))
    }

    func testOublie_relu() {
        var espaces = EspacesSurvol()
        _ = espaces.lire(maintenant: debut) { bureaux(actif: 1) }
        espaces.oublier()
        XCTAssertEqual(espaces.lire(maintenant: debut) { bureaux(actif: 2) }, bureaux(actif: 2))
    }

    func testHorlogeRevenueEnArriere_relu() {
        var espaces = EspacesSurvol()
        _ = espaces.lire(maintenant: debut) { bureaux(actif: 1) }
        let relus = espaces.lire(maintenant: debut.addingTimeInterval(-5)) { bureaux(actif: 2) }
        XCTAssertEqual(relus, bureaux(actif: 2))
    }

    func testPoses_gardesSansLecture() {
        var espaces = EspacesSurvol()
        _ = espaces.lire(maintenant: debut) { bureaux(actif: 1) }
        espaces.poser(bureaux(actif: 2), maintenant: debut.addingTimeInterval(1.5))
        var lectures = 0
        let gardes = espaces.lire(maintenant: debut.addingTimeInterval(3)) {
            lectures += 1
            return bureaux(actif: 3)
        }
        XCTAssertEqual(lectures, 0)
        XCTAssertEqual(gardes, bureaux(actif: 2))
    }

    func testLectureVide_pasGardee() {
        var espaces = EspacesSurvol()
        _ = espaces.lire(maintenant: debut) { [] }
        let relus = espaces.lire(maintenant: debut.addingTimeInterval(0.1)) { bureaux(actif: 2) }
        XCTAssertEqual(relus, bureaux(actif: 2), "SkyLight sans réponse : relu aussitôt")
        espaces.poser([], maintenant: debut.addingTimeInterval(0.2))
        let apresPose = espaces.lire(maintenant: debut.addingTimeInterval(0.3)) { bureaux(actif: 3) }
        XCTAssertEqual(apresPose, bureaux(actif: 3))
    }
}
