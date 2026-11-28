import XCTest
@testable import TopDock

/// Fenêtre glissée sur les pastilles : mise en évidence, délai, bascule vers l'écran de la pastille,
/// pas de retour, pas de survol ni de loupe pendant le glissement.
@MainActor
final class BarresGlissementTests: XCTestCase {
    private final class Horloge {
        var date = Date(timeIntervalSinceReferenceDate: 1000)
        func avancer(_ secondes: TimeInterval) {
            date = date.addingTimeInterval(secondes)
        }
    }

    private var bouton = true
    private let horloge = Horloge()
    private let glissements = GlissementsFactice()

    private func monter() -> Montage {
        let montage = Montage(interception: InterceptionFactice(), glissements: glissements)
        let horloge = horloge
        montage.barres.horloge = { horloge.date }
        montage.barres.glissementFenetre.boutonEnfonce = { [unowned self] in bouton }
        addTeardownBlock { @MainActor in montage.barres.masquer() }
        montage.barres.publierZones()
        return montage
    }

    /// Milieu de la pastille `index` de la barre `ecran`, en coordonnées du haut.
    private func point(_ mt: Montage, _ ecran: String, _ index: Int) throws -> CGPoint {
        let barre = try XCTUnwrap(mt.barres.barres[ecran])
        let zone = try XCTUnwrap(barre.panel.vue.zonesPastilles[safe: index])
        let origine = mt.barres.origineHaut(barre)
        return CGPoint(x: origine.x + zone.midX, y: origine.y + zone.midY)
    }

    private func etat(_ mt: Montage, _ ecran: String) -> EtatCouleurs {
        mt.barres.etatCouleurs(identifiant: ecran, actif: 1, ecranActif: nil, couleurs: .sombre)
    }

    func testBandesDesBarresVisiblesTransmises() throws {
        let mt = monter()
        let barreA = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(glissements.bandes.count, 2)
        let bande = try XCTUnwrap(glissements.bandes.first)
        XCTAssertEqual(bande.minY, 0, "bord haut compris")
        XCTAssertEqual(bande.height, 24)
        XCTAssertEqual(bande.minX, barreA.panel.frame.minX, accuracy: 0.001)
        let envois = glissements.envois
        mt.barres.publierZones()
        XCTAssertEqual(glissements.envois, envois, "bandes inchangées : pas renvoyées")
        mt.barres.masquer()
        XCTAssertEqual(glissements.bandes, [])
        XCTAssertEqual(glissements.arrets, 1)
    }

    func testDelaiAvantLaBascule_puisEcranDeLaPastille() throws {
        let mt = monter()
        try glissements.simuler(.dedans(point(mt, "A", 1)))
        XCTAssertTrue(mt.emportee.demandes.isEmpty, "pas avant le délai")
        XCTAssertEqual(etat(mt, "A").vu, 2, "couleur de survol tout de suite")
        let echelle = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue.echelleGlissement(bureau: 2))
        XCTAssertGreaterThan(echelle, 1, "légèrement agrandie")
        XCTAssertLessThanOrEqual(echelle, BarreVue.echelleGlissementMax)
        horloge.avancer(0.2)
        mt.barres.echeanceGlissement()
        XCTAssertTrue(mt.emportee.demandes.isEmpty)
        horloge.avancer(0.05)
        mt.barres.echeanceGlissement()
        XCTAssertEqual(mt.emportee.demandes.map(\.0), [2])
        XCTAssertEqual(mt.emportee.demandes.map(\.1), ["A"])
        XCTAssertTrue(mt.bascule.demandes.isEmpty, "pas de bascule par ISS, qui n'emporte pas la fenêtre")
    }

    func testBasculeVersLEcranDeLaPastille() throws {
        let mt = monter()
        try glissements.simuler(.dedans(point(mt, "B", 1)))
        horloge.avancer(0.3)
        mt.barres.echeanceGlissement()
        XCTAssertEqual(mt.emportee.demandes.map(\.0), [8])
        XCTAssertEqual(mt.emportee.demandes.map(\.1), ["B"])
        XCTAssertEqual(etat(mt, "B").vu, 8)
        XCTAssertNil(etat(mt, "A").vu, "rien en évidence sur l'autre écran")
    }

    func testEcheanceReelle_basculeSansAutreEvenement() throws {
        let mt = monter()
        try glissements.simuler(.dedans(point(mt, "A", 2)))
        horloge.avancer(0.3)
        let partie = expectation(description: "bascule")
        attendre(partie) { !mt.emportee.demandes.isEmpty }
        wait(for: [partie], timeout: 10)
        XCTAssertEqual(mt.emportee.demandes.map(\.0), [3])
    }

    func testPassageRapide_pasDeBascule() throws {
        let mt = monter()
        try glissements.simuler(.dedans(point(mt, "A", 1)))
        horloge.avancer(0.1)
        try glissements.simuler(.dedans(point(mt, "A", 2)))
        horloge.avancer(0.1)
        glissements.simuler(.dehors)
        XCTAssertNil(etat(mt, "A").vu)
        XCTAssertEqual(mt.barres.barres["A"]?.panel.vue.echelleGlissement(bureau: 3), 1, "revenue à sa taille")
        horloge.avancer(1)
        mt.barres.echeanceGlissement()
        XCTAssertTrue(mt.emportee.demandes.isEmpty)
    }

    func testRessortieSansRelachement_onResteSurLeBureauAtteint() throws {
        let mt = monter()
        try glissements.simuler(.dedans(point(mt, "A", 2)))
        horloge.avancer(0.3)
        mt.barres.echeanceGlissement()
        glissements.simuler(.dehors)
        mt.sourisAilleurs()
        mt.barres.verifierSouris()
        mt.barres.rafraichir()
        XCTAssertEqual(mt.emportee.demandes.map(\.0), [3])
        XCTAssertTrue(mt.bascule.demandes.isEmpty, "aucun retour au bureau de départ")
    }

    func testPasDeSurvolNiDeLoupePendantLeGlissement() throws {
        let mt = monter()
        var reglages = mt.barres.reglages
        reglages.loupe = true
        mt.barres.reglages = reglages
        try glissements.simuler(.dedans(point(mt, "A", 0)))
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertNil(mt.barres.survol)
        XCTAssertTrue(mt.bascule.demandes.isEmpty, "pas de prévisualisation")
        XCTAssertNil(mt.barres.barres["A"]?.panel.vue.pastilleLoupe, "pas de loupe sur les logos")
    }

    func testRelachementSurLaBarre_pasDePrevisualisationAvantDEnSortir() throws {
        let mt = monter()
        try glissements.simuler(.dedans(point(mt, "A", 1)))
        horloge.avancer(0.3)
        mt.barres.echeanceGlissement()
        try mt.sourisSurLaBarre("A")
        bouton = false
        glissements.simuler(.fin)
        XCTAssertFalse(mt.barres.glissementFenetreEnCours())
        XCTAssertNil(etat(mt, "A").vu)
        XCTAssertEqual(mt.emportee.arrets, 1, "la fenêtre est déposée là où l'on est")
        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertTrue(mt.bascule.demandes.isEmpty, "comme après un clic")
    }

    func testRelachementManque_leGlissementSeTermineQuandOnLeConstate() throws {
        let mt = monter()
        try glissements.simuler(.dedans(point(mt, "A", 1)))
        XCTAssertTrue(mt.barres.glissementFenetreEnCours())
        bouton = false
        XCTAssertFalse(mt.barres.glissementFenetreEnCours())
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertEqual(mt.demandes, [3], "le survol reprend")
    }

    func testDispositionFigeePendantLeGlissement() throws {
        let mt = monter()
        let avant = mt.barres.barres["A"]?.disposition
        try glissements.simuler(.dedans(point(mt, "A", 2)))
        horloge.avancer(0.3)
        mt.barres.echeanceGlissement()
        // Le bureau change et une fenêtre arrive : rien ne glisse sous la souris.
        mt.espaces.afficher(3, ecran: "A")
        mt.index.fenetresParBureau[3] = [Fenetre(id: 5, pid: 1, bundle: "com.apple.Safari")]
        mt.barres.rafraichir()
        XCTAssertEqual(mt.barres.barres["A"]?.disposition, avant)
        bouton = false
        glissements.simuler(.fin)
        XCTAssertNotEqual(mt.barres.barres["A"]?.disposition, avant, "redisposée au relâchement")
    }

    func testAnimationsReduites_pasDAgrandissement() throws {
        let mt = monter()
        mt.apparence.animationsReduites = true
        try glissements.simuler(.dedans(point(mt, "A", 1)))
        XCTAssertEqual(mt.barres.barres["A"]?.panel.vue.echelleGlissement(bureau: 2), 1)
        XCTAssertEqual(etat(mt, "A").vu, 2, "la couleur de survol reste")
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
