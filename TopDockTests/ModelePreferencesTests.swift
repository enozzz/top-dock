import XCTest
@testable import TopDock

/// Préférences restées ouvertes : réglages changés ailleurs repris sans être renvoyés, écrans à jour.
@MainActor
final class ModelePreferencesTests: XCTestCase {
    private var envoyes: [Reglages] = []

    private func modele() -> ModelePreferences {
        ModelePreferences(
            reglages: .standard,
            ecrans: [EcranNomme(id: "A", nom: "Intégré")],
            lireEtatLancement: { .inactif },
            ouvrirReglagesLancement: {},
            changement: { [unowned self] in envoyes.append($0) }
        )
    }

    /// « Afficher au démarrage » décoché dans la fenêtre Autorisations, puis un réglage changé dans
    /// les Préférences : le premier n'est pas écrasé.
    func testReglageChangeAilleurs_reprisPuisGarde() {
        let modele = modele()
        var ailleurs = Reglages.standard
        ailleurs.autorisationsAuDemarrage = false
        modele.reprendre(ailleurs)
        XCTAssertTrue(envoyes.isEmpty, "repris sans être renvoyé")
        modele.reglages.apercus.toggle()
        XCTAssertEqual(envoyes.last?.autorisationsAuDemarrage, false)
    }

    func testCurseurTire_garde_puisRepriseALaFin() {
        let modele = modele()
        modele.enEdition = true
        modele.reglages.delaiApercus = 0.8
        var ailleurs = Reglages.standard
        ailleurs.autorisationsAuDemarrage = false
        modele.reprendre(ailleurs)
        XCTAssertEqual(modele.reglages.delaiApercus, 0.8, "le curseur tiré garde sa valeur")
        XCTAssertTrue(modele.reglages.autorisationsAuDemarrage, "pas encore : l'édition continue")
        modele.enEdition = false
        XCTAssertEqual(modele.reglages.delaiApercus, 0.8, "la valeur éditée reste")
        XCTAssertFalse(modele.reglages.autorisationsAuDemarrage, "la reprise est appliquée à la fin")
        XCTAssertEqual(envoyes.last?.delaiApercus, 0.8)
        XCTAssertEqual(envoyes.last?.autorisationsAuDemarrage, false)
    }

    func testFusionner_pur() {
        var edites = Reglages.standard
        edites.delaiApercus = 0.9
        var ailleurs = Reglages.standard
        ailleurs.autorisationsAuDemarrage = false
        ailleurs.delaiApercus = 0.1
        let fusion = ModelePreferences.fusionner(avant: .standard, edites: edites, ailleurs: ailleurs)
        XCTAssertEqual(fusion.delaiApercus, 0.9)
        XCTAssertFalse(fusion.autorisationsAuDemarrage)
    }

    /// La fenêtre Autorisations relit le réglage changé dans les Préférences.
    func testAutorisations_relisentLeReglageChangeAilleurs() {
        XCTAssertEqual(AutorisationsVue.affichageRelu(true, lire: { false }), false)
        XCTAssertNil(AutorisationsVue.affichageRelu(true, lire: { true }), "inchangé : rien")
        XCTAssertNil(AutorisationsVue.affichageRelu(true, lire: nil))
    }

    func testEcransBranches_aJourDansLaFenetreOuverte() {
        let modele = modele()
        modele.actualiserEcrans([EcranNomme(id: "A", nom: "Intégré"), EcranNomme(id: "B", nom: "Externe")])
        XCTAssertEqual(modele.ecrans.map(\.id), ["A", "B"])
    }
}
