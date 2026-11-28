import XCTest
@testable import TopDock

/// Raccourcis « bureau à gauche / à droite » lus dans `com.apple.symbolichotkeys`.
final class RaccourcisBureauxTests: XCTestCase {
    private func entree(actif: Bool = true, touche: Int, modificateurs: UInt64) -> [String: Any] {
        [
            "enabled": NSNumber(value: actif),
            "value": ["parameters": [NSNumber(value: 65535), NSNumber(value: touche), NSNumber(value: modificateurs)]],
        ]
    }

    /// Le domaine est relu sur disque avant chaque lecture (changé dans Réglages Système depuis).
    @MainActor
    func testLecture_domaineSynchroniseDAbord() {
        var journal: [String] = []
        let clavier = ClavierSysteme(
            synchroniser: { journal.append("synchroniser") },
            copier: {
                journal.append("copier")
                return nil
            }
        )
        clavier.relire()
        XCTAssertEqual(clavier.raccourcis(), .parDefaut)
        XCTAssertEqual(clavier.raccourcis(), .parDefaut)
        XCTAssertEqual(journal, ["synchroniser", "copier", "copier"], "relu sur disque une fois, sur demande")
    }

    func testAbsents_parDefaut() {
        XCTAssertEqual(RaccourcisEspaces.decoder(nil), .parDefaut)
        XCTAssertEqual(RaccourcisEspaces.decoder([:]), .parDefaut)
        XCTAssertTrue(RaccourcisEspaces.parDefaut.utilisables)
    }

    func testCeuxDuMac_CtrlFleche() {
        // Valeurs lues sur un Mac réel : Ctrl (262144) + flèche.
        let lus = RaccourcisEspaces.decoder([
            "79": entree(touche: 123, modificateurs: 262_144),
            "81": entree(touche: 124, modificateurs: 262_144),
        ])
        XCTAssertEqual(lus, .parDefaut)
    }

    func testReaffectes_modificateursEtTouche() {
        let lus = RaccourcisEspaces.decoder([
            "79": entree(touche: 123, modificateurs: CGEventFlags([.maskControl, .maskAlternate]).rawValue),
            "81": entree(touche: 2, modificateurs: CGEventFlags.maskCommand.rawValue),
        ])
        XCTAssertEqual(lus.gauche, Raccourci(touche: 123, modificateurs: [.maskControl, .maskAlternate]))
        XCTAssertEqual(lus.droite, Raccourci(touche: 2, modificateurs: .maskCommand))
        XCTAssertTrue(lus.ligneDiagnostic.contains("réaffectés"))
    }

    func testDesactive_inutilisable() {
        let lus = RaccourcisEspaces.decoder(["81": entree(actif: false, touche: 124, modificateurs: 262_144)])
        XCTAssertNil(lus.droite)
        XCTAssertNotNil(lus.gauche)
        XCTAssertFalse(lus.utilisables)
        XCTAssertTrue(lus.ligneDiagnostic.contains("désactivés"))
    }

    @MainActor
    func testReglages_explicationQuandDesactives() {
        let modele = ModelePreferences(
            reglages: .standard,
            ecrans: [],
            lireEtatLancement: { .inactif },
            ouvrirReglagesLancement: {},
            changement: { _ in },
            lireRaccourcisBureaux: { RaccourcisEspaces(gauche: nil, droite: nil) }
        )
        XCTAssertNotNil(modele.raisonGlissementInactif)
        modele.reglages.glisserFenetres = false
        XCTAssertNil(modele.raisonGlissementInactif, "fonction coupée : rien à expliquer")
    }

    @MainActor
    func testReglages_bureauxIndisponibles_reessayer() {
        var indisponibles = true
        var reessais = 0
        let modele = ModelePreferences(
            reglages: .standard,
            ecrans: [],
            lireEtatLancement: { .inactif },
            ouvrirReglagesLancement: {},
            changement: { _ in },
            lireBureauxIndisponibles: { indisponibles },
            reessayerBureaux: {
                reessais += 1
                indisponibles = false
            }
        )
        XCTAssertTrue(modele.bureauxIndisponibles)
        modele.reessayerBureaux()
        XCTAssertEqual(reessais, 1)
        XCTAssertFalse(modele.bureauxIndisponibles, "le bouton disparaît")
        indisponibles = true
        modele.actualiser()
        XCTAssertTrue(modele.bureauxIndisponibles, "relu à l'activation de la fenêtre")
    }

    func testReglage_decodeEtParDefautActif() throws {
        XCTAssertTrue(Reglages.standard.glisserFenetres)
        var reglages = Reglages.standard
        reglages.glisserFenetres = false
        let relus = try JSONDecoder().decode(Reglages.self, from: JSONEncoder().encode(reglages))
        XCTAssertFalse(relus.glisserFenetres)
    }
}
