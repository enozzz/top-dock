import XCTest
@testable import TopDock

/// Ce qui se fermera à la fin du survol, sans barre ni fenêtres : demandes, annulations, départs, refus.
final class FermeturesEnAttenteTests: XCTestCase {
    private var fermetures = FermeturesEnAttente()
    private let midi = Date(timeIntervalSinceReferenceDate: 0)

    private func fenetre(_ id: CGWindowID, bureau: UInt64 = 1) -> FenetreLocalisee {
        FenetreLocalisee(fenetre: Fenetre(id: id, pid: 1, bundle: "app"), bureau: bureau, ecran: "A")
    }

    func testDemandeeDeuxFois_uneSeuleFermeture() {
        fermetures.demander(fenetre(10))
        fermetures.demander(fenetre(10))
        XCTAssertEqual(fermetures.lancer(maintenant: midi).map(\.fenetre.id), [10])
    }

    func testAnnulee_plusRienASuivre() {
        fermetures.demander(fenetre(10))
        XCTAssertTrue(fermetures.annuler([10]))
        XCTAssertFalse(fermetures.aSuivre)
        XCTAssertFalse(fermetures.annuler([10]), "plus rien à annuler")
    }

    func testFenetreAnnulee_sonBureauReste() {
        fermetures.demander(fenetre(10, bureau: 1))
        fermetures.demander(fenetre(20, bureau: 2))
        fermetures.demander(CaseBureau(bureau: 1, ecran: "A"))
        fermetures.demander(CaseBureau(bureau: 2, ecran: "A"))
        fermetures.annuler([10])
        XCTAssertEqual(fermetures.bureauxEstompes, [2])
        XCTAssertEqual(fermetures.annulables, [20])
    }

    func testIconeReunie_opaciteSelonSesFenetres() {
        fermetures.demander(fenetre(10))
        XCTAssertEqual(fermetures.opacite(de: [10]), FermeturesEnAttente.opacite)
        XCTAssertEqual(fermetures.opacite(de: [10, 11]), FermeturesEnAttente.opacitePartielle)
        XCTAssertNil(fermetures.opacite(de: [11]))
    }

    func testLancee_estompeeJusquASonDepart_maisPlusAnnulable() {
        fermetures.demander(fenetre(10))
        _ = fermetures.lancer(maintenant: midi)
        XCTAssertEqual(fermetures.estompees, [10])
        XCTAssertFalse(fermetures.annuler([10]))
        fermetures.relire(ouvertes: [11])
        XCTAssertFalse(fermetures.aSuivre)
    }

    /// Une fenêtre qui demande d'enregistrer reste : elle redevient pleine.
    func testRefus_oublieApresLeDelai_queLesOperationsRepoussent() {
        fermetures.demander(fenetre(10))
        _ = fermetures.lancer(maintenant: midi)
        let plusTard = midi + FermeturesEnAttente.delaiDepart
        fermetures.patienter(maintenant: midi + 1)
        fermetures.oublierRefus(maintenant: plusTard)
        XCTAssertEqual(fermetures.estompees, [10], "le délai repart de la fin de l'opération")
        fermetures.oublierRefus(maintenant: plusTard + 1)
        XCTAssertTrue(fermetures.estompees.isEmpty)
    }

    func testPartieSousLesApercus_estompeeJusquALaFinDuSurvol() {
        fermetures.relire(ouvertes: [11], montrees: [10, 11])
        XCTAssertEqual(fermetures.parties, [10])
        XCTAssertEqual(fermetures.opacite(de: [10]), FermeturesEnAttente.opacite)
        fermetures.relire(ouvertes: [11], montrees: [11])
        XCTAssertEqual(fermetures.parties, [10], "même si les aperçus montrent autre chose")
        fermetures.relire(ouvertes: [10, 11], montrees: [11])
        XCTAssertTrue(fermetures.parties.isEmpty, "revenue, elle n'est plus estompée")
    }

    func testBureaux_lUnApresLAutre() {
        fermetures.demander(CaseBureau(bureau: 2, ecran: "A"))
        fermetures.demander(CaseBureau(bureau: 3, ecran: "A"))
        XCTAssertEqual(fermetures.prochainBureau()?.bureau, 2)
        XCTAssertEqual(fermetures.bureauxEstompes, [2, 3], "estompé jusqu'à son départ")
        fermetures.bureauFini()
        XCTAssertEqual(fermetures.prochainBureau()?.bureau, 3)
        fermetures.bureauFini()
        XCTAssertNil(fermetures.prochainBureau())
        XCTAssertFalse(fermetures.aSuivre)
    }
}
