import ApplicationServices
import XCTest
@testable import TopDock

final class EspacesTests: XCTestCase {
    private let ecran: [String: Any] = [
        "Display Identifier": "00000000-0000-0000-0000-0000000000E1",
        "Current Space": ["id64": NSNumber(value: 5), "type": NSNumber(value: 0)],
        "Spaces": [
            ["id64": NSNumber(value: 1), "type": NSNumber(value: 0)],
            ["id64": NSNumber(value: 42), "type": NSNumber(value: 4)],
            ["id64": NSNumber(value: 5), "type": NSNumber(value: 0)],
        ],
    ]

    func testDecodeLesBureauxDUnEcran() throws {
        let bureaux = try XCTUnwrap(DecodeurEspaces.decoder(ecran))
        XCTAssertEqual(bureaux.identifiant, "00000000-0000-0000-0000-0000000000E1")
        XCTAssertEqual(bureaux.tous.map(\.id), [1, 42, 5])
        XCTAssertEqual(bureaux.actif, 5)
        XCTAssertFalse(bureaux.actifEstPleinEcran)
    }

    func testLesBureauxPleinEcranNeSontPasNumerotes() throws {
        let bureaux = try XCTUnwrap(DecodeurEspaces.decoder(ecran))
        XCTAssertEqual(bureaux.numerotes.map(\.id), [1, 5])
    }

    func testIndexPourISSCompteTousLesBureaux() throws {
        let bureaux = try XCTUnwrap(DecodeurEspaces.decoder(ecran))
        XCTAssertEqual(bureaux.index(de: 5), 2)
        XCTAssertNil(bureaux.index(de: 99))
    }

    func testEcranIncompletIgnore() {
        XCTAssertNil(DecodeurEspaces.decoder(["Spaces": []]))
    }

    // MARK: Repli sans SkyLight (fonctions liées en faible)

    func testSkyLightPresentSurCeMac() {
        XCTAssertTrue(EspacesSkyLight.apiDisponibles, "les quatre fonctions de SkyLight existent")
        XCTAssertTrue(EspacesSkyLight().disponible, "par défaut, l'adaptateur suit leur présence")
        XCTAssertFalse(EspacesSkyLight().lire().isEmpty, "des bureaux lus quand elles sont là")
    }

    func testSansSkyLight_rienNEstLuEtRienNePlante() {
        let espaces = EspacesSkyLight(disponible: false)
        XCTAssertEqual(espaces.lire(), [], "aucun bureau : mode réduit")
        XCTAssertEqual(espaces.fenetres(du: 1), [])
        XCTAssertEqual(espaces.bureaux(deLaFenetre: 1), [])
    }

    func testSansNumeroDeFenetreAX_nilSansAppel() {
        XCTAssertTrue(NumeroFenetreAX.disponible, "_AXUIElementGetWindow existe sur ce macOS")
        let element = AXUIElementCreateApplication(ProcessInfo.processInfo.processIdentifier)
        XCTAssertNil(NumeroFenetreAX.lire(element, disponible: false), "repli : aucun numéro")
    }

    @MainActor
    func testSansSkyLight_reglagesLeDisent() {
        let modele = ModelePreferences(
            reglages: .standard,
            ecrans: [],
            lireEtatLancement: { .inactif },
            ouvrirReglagesLancement: {},
            changement: { _ in },
            bureauxIllisibles: !EspacesSkyLight(disponible: false).disponible
        )
        XCTAssertTrue(modele.bureauxIllisibles)
        XCTAssertTrue(AutorisationsVue.messageBureauxIllisibles.hasPrefix(
            "Cette version de macOS empêche Top Dock de lire les bureaux"
        ))
    }
}
