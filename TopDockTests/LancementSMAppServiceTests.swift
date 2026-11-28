import ServiceManagement
import XCTest
@testable import TopDock

/// `SMAppService` sans macOS : statut choisi, inscriptions et désinscriptions comptées.
@MainActor
final class ServiceOuvertureFactice: ServiceOuverture {
    var status: SMAppService.Status
    private(set) var inscriptions = 0
    private(set) var desinscriptions = 0

    init(_ status: SMAppService.Status) {
        self.status = status
    }

    func register() throws {
        inscriptions += 1
        status = .enabled
    }

    func unregister() throws {
        desinscriptions += 1
        status = .notRegistered
    }
}

/// Chaque inscription peut faire afficher « Élément d'ouverture ajouté » : une seule, et seulement si
/// macOS ne connaît pas encore Top Dock.
@MainActor
final class LancementSMAppServiceTests: XCTestCase {
    func testEtatLu() {
        XCTAssertEqual(LancementSMAppService.etat(.enabled), .actif)
        XCTAssertEqual(LancementSMAppService.etat(.requiresApproval), .aApprouver)
        XCTAssertEqual(LancementSMAppService.etat(.notRegistered), .inactif)
        XCTAssertEqual(LancementSMAppService.etat(.notFound), .inactif)
    }

    func testNonInscrit_inscritUneSeuleFois() throws {
        let service = ServiceOuvertureFactice(.notRegistered)
        let lancement = LancementSMAppService(service: service)
        try lancement.activer(true)
        try lancement.activer(true)
        XCTAssertEqual(service.inscriptions, 1)
        XCTAssertEqual(lancement.etat, .actif)
    }

    func testIntrouvable_inscrit() throws {
        let service = ServiceOuvertureFactice(.notFound)
        try LancementSMAppService(service: service).activer(true)
        XCTAssertEqual(service.inscriptions, 1)
    }

    func testDejaActif_jamaisReinscrit() throws {
        let service = ServiceOuvertureFactice(.enabled)
        try LancementSMAppService(service: service).activer(true)
        XCTAssertEqual(service.inscriptions, 0)
    }

    /// En attente de l'accord (ou désactivé dans Réglages Système) : le choix de l'utilisateur est gardé.
    func testAApprouver_jamaisReinscrit() throws {
        let service = ServiceOuvertureFactice(.requiresApproval)
        try LancementSMAppService(service: service).activer(true)
        XCTAssertEqual(service.inscriptions, 0)
        XCTAssertEqual(service.status, .requiresApproval)
    }

    func testDesactiver_seulementSiInscrit() throws {
        let inscrit = ServiceOuvertureFactice(.enabled)
        try LancementSMAppService(service: inscrit).activer(false)
        XCTAssertEqual(inscrit.desinscriptions, 1)
        let aApprouver = ServiceOuvertureFactice(.requiresApproval)
        try LancementSMAppService(service: aApprouver).activer(false)
        XCTAssertEqual(aApprouver.desinscriptions, 1, "retiré aussi de la liste d'attente")
        let absent = ServiceOuvertureFactice(.notRegistered)
        try LancementSMAppService(service: absent).activer(false)
        XCTAssertEqual(absent.desinscriptions, 0)
        XCTAssertEqual(absent.inscriptions, 0)
    }

    /// Au démarrage, le coordinateur n'inscrit rien, même avec l'intention « lancer à l'ouverture »
    /// (voir `CoordinateurTests.testDemarrage_neReappliquePasLIntention`) : seul l'interrupteur inscrit.
    func testCreation_rienDemande() {
        let service = ServiceOuvertureFactice(.notRegistered)
        _ = LancementSMAppService(service: service).etat
        XCTAssertEqual(service.inscriptions, 0)
        XCTAssertEqual(service.desinscriptions, 0)
    }
}
