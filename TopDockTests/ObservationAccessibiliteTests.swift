import ApplicationServices
import XCTest
@testable import TopDock

@MainActor
final class ObservationAccessibiliteTests: XCTestCase {
    private let notifications = ["a", "b", "c", "d"]

    func testDemander_toutesDemandees_refusCompris() {
        var demandees: [String] = []
        let resultat = ObservationAX.demander(notifications) {
            demandees.append($0 as String)
            return $0 as String == "b" ? .notificationUnsupported : .success
        }
        XCTAssertEqual(demandees, notifications)
        XCTAssertEqual(resultat.reussies, 3)
        XCTAssertTrue(resultat.complet, "un refus est une réponse")
    }

    /// App figée : une seule demande retient le fil principal, pas une par notification.
    func testDemander_sansReponse_sArreteAussitot() {
        var demandees: [String] = []
        let resultat = ObservationAX.demander(notifications) {
            demandees.append($0 as String)
            return $0 as String == "b" ? .cannotComplete : .success
        }
        XCTAssertEqual(demandees, ["a", "b"])
        XCTAssertEqual(resultat.reussies, 1)
        XCTAssertFalse(resultat.complet)
    }

    /// Une app qui ne répond qu'à moitié est redemandée, de plus en plus tard ; suivie enfin, ce qui a changé
    /// pendant l'attente est relu.
    func testReprises_appQuiFinitParRepondre_changementRelu() async {
        let attente = AttenteFactice()
        var reponses: [AXError] = [.success, .cannotComplete, .cannotComplete, .success, .success, .success, .success]
        var demandes = 0
        let observation = ObservationAX(
            notifications: notifications,
            ajouter: { _, _, _, _ in
                demandes += 1
                return reponses.isEmpty ? .success : reponses.removeFirst()
            },
            attendre: { try await attente.attendre($0) }
        )
        var changements = 0
        observation.suivre(getppid()) { changements += 1 }
        XCTAssertEqual(demandes, 2, "arrêtée à la première demande sans réponse")
        await attente.avancer(.seconds(1))
        XCTAssertEqual(demandes, 3, "encore muette")
        XCTAssertEqual(changements, 0)
        await attente.avancer(.seconds(3))
        XCTAssertEqual(demandes, 7, "toutes redemandées")
        XCTAssertEqual(changements, 1)
        await attente.avancer(.seconds(60), par: .seconds(1))
        XCTAssertEqual(demandes, 7, "suivie : plus aucune reprise")
        observation.suivre(nil) {}
    }
}
