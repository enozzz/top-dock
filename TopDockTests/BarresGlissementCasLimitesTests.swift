import XCTest
@testable import TopDock

/// Glissement d'une fenêtre : barre honnête pendant la bascule pas à pas, raccourcis désactivés, bord
/// haut, survol en cours, réglage, VoiceOver, masquage, écran débranché, écrans décalés.
@MainActor
final class BarresGlissementCasLimitesTests: XCTestCase {
    private final class Horloge {
        var date = Date(timeIntervalSinceReferenceDate: 1000)
    }

    private var bouton = true
    private let horloge = Horloge()
    private let glissements = GlissementsFactice()
    private var annonces: [String] = []

    private func monter() -> Montage {
        let montage = Montage(interception: InterceptionFactice(), glissements: glissements)
        let horloge = horloge
        montage.barres.horloge = { horloge.date }
        montage.barres.glissementFenetre.boutonEnfonce = { [unowned self] in bouton }
        montage.barres.glissementFenetre.annoncer = { [unowned self] in annonces.append($0) }
        addTeardownBlock { @MainActor in montage.barres.masquer() }
        montage.barres.publierZones()
        return montage
    }

    /// Point de la pastille `index` de la barre `ecran` (coordonnées du haut), au milieu ou au bord haut.
    private func point(_ mt: Montage, _ ecran: String, _ index: Int, bordHaut: Bool = false) throws -> CGPoint {
        let barre = try XCTUnwrap(mt.barres.barres[ecran])
        let zones = barre.panel.vue.zonesPastilles
        XCTAssertGreaterThan(zones.count, index)
        let origine = mt.barres.origineHaut(barre)
        return CGPoint(x: origine.x + zones[index].midX, y: origine.y + (bordHaut ? 0 : zones[index].midY))
    }

    /// Glisse sur la pastille `index` et attend le délai : la bascule part.
    private func basculer(_ mt: Montage, _ index: Int, ecran: String = "A") throws {
        try glissements.simuler(.dedans(point(mt, ecran, index)))
        horloge.date = horloge.date.addingTimeInterval(0.3)
        mt.barres.echeanceGlissement()
    }

    private func etat(_ mt: Montage, _ ecran: String = "A") -> EtatCouleurs {
        let actif = mt.espaces.lire().pour(ecran)?.actif ?? 0
        return mt.barres.etatCouleurs(identifiant: ecran, actif: actif, ecranActif: nil, couleurs: .sombre)
    }

    // MARK: - Barre honnête

    func testBasculePasAPas_leGrisFonceSuitLeBureauReel() throws {
        let mt = monter()
        try basculer(mt, 2)
        XCTAssertEqual(mt.emportee.demandes.map(\.0), [3])
        XCTAssertNil(mt.barres.retenus["A"], "aucune demande retenue : macOS fait foi")
        XCTAssertEqual(etat(mt).retenu, 1, "encore sur le bureau 1")
        mt.espaces.afficher(2, ecran: "A")
        XCTAssertEqual(etat(mt).retenu, 2, "premier pas arrivé")
        XCTAssertEqual(etat(mt).vu, 3, "la cible garde la couleur de survol")
        XCTAssertEqual(mt.barres.barres["A"]?.panel.vue.enRoute(bureau: 3), true)
    }

    func testRelachementAMiChemin_leGrisFonceSurLeBureauReel() throws {
        let mt = monter()
        try basculer(mt, 2)
        mt.espaces.afficher(2, ecran: "A")
        bouton = false
        glissements.simuler(.fin)
        XCTAssertEqual(etat(mt).retenu, 2, "la fenêtre est déposée sur le bureau 2, affiché")
        XCTAssertNil(etat(mt).vu)
        XCTAssertEqual(mt.emportee.arrets, 1, "plus de pas après le relâchement")
        XCTAssertEqual(mt.barres.barres["A"]?.panel.vue.enRoute(bureau: 3), false)
    }

    func testCibleGardeSonEvidenceHorsDesPastillesJusquALArrivee() throws {
        let mt = monter()
        try basculer(mt, 2)
        glissements.simuler(.dehors)
        XCTAssertEqual(etat(mt).vu, 3, "en route : toujours en évidence")
        XCTAssertGreaterThan(mt.barres.barres["A"]?.panel.vue.echelleGlissement(bureau: 3) ?? 0, 1)
        mt.espaces.afficher(3, ecran: "A")
        mt.emportee.fin?(.arrivee(bureau: 3, ecran: "A"))
        XCTAssertNil(etat(mt).vu)
        XCTAssertEqual(etat(mt).retenu, 3)
        XCTAssertEqual(mt.barres.barres["A"]?.panel.vue.enRoute(bureau: 3), false)
        XCTAssertEqual(annonces, ["Fenêtre déplacée sur le bureau 3"])
    }

    func testAbandon_pasDAnnonce() throws {
        let mt = monter()
        try basculer(mt, 1)
        mt.emportee.fin?(.abandon)
        XCTAssertTrue(annonces.isEmpty)
        XCTAssertEqual(mt.barres.barres["A"]?.panel.vue.enRoute(bureau: 2), false)
    }

    func testAnimationsReduites_repereEnRouteFixe() throws {
        let mt = monter()
        mt.apparence.animationsReduites = true
        try basculer(mt, 2)
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        XCTAssertTrue(vue.enRoute(bureau: 3), "repère présent")
        XCTAssertFalse(vue.enRoutePulse(bureau: 3), "fixe, sans pulsation")
        XCTAssertEqual(etat(mt).vu, 3)
    }

    func testAnimationsNormales_repereEnRoutePulse() throws {
        let mt = monter()
        try basculer(mt, 2)
        XCTAssertEqual(mt.barres.barres["A"]?.panel.vue.enRoutePulse(bureau: 3), true)
    }

    func testMouvementsSurLaMemePastille_aucuneLectureDesBureaux() throws {
        let mt = monter()
        let dessus = try point(mt, "A", 2)
        glissements.simuler(.dedans(dessus))
        mt.espaces.lectures = 0
        for rang in 0 ..< 50 {
            glissements.simuler(.dedans(CGPoint(x: dessus.x + CGFloat(rang % 3), y: dessus.y)))
        }
        XCTAssertEqual(mt.espaces.lectures, 0, "couleurs réappliquées seulement quand la pastille change")
        XCTAssertEqual(etat(mt).vu, 3)
    }

    func testBordHaut_zoneDeCinqPoints() throws {
        let mt = monter()
        var auBord = try point(mt, "A", 2, bordHaut: true)
        auBord.y += 4
        glissements.simuler(.dedans(auBord))
        horloge.date = horloge.date.addingTimeInterval(0.3)
        mt.barres.echeanceGlissement()
        XCTAssertTrue(mt.emportee.demandes.isEmpty, "à 4 pt du haut : délai du bord haut")
        var dessous = try point(mt, "A", 1, bordHaut: true)
        dessous.y += 6
        glissements.simuler(.dedans(dessous))
        horloge.date = horloge.date.addingTimeInterval(0.3)
        mt.barres.echeanceGlissement()
        XCTAssertEqual(mt.emportee.demandes.map(\.0), [2], "à 6 pt : délai ordinaire")
    }

    // MARK: - Raccourcis, réglage, bord haut

    func testRaccourcisDesactives_niEvidenceNiBascule() throws {
        let mt = monter()
        mt.emportee.disponible = false
        try basculer(mt, 2)
        XCTAssertNil(etat(mt).vu)
        XCTAssertEqual(mt.barres.barres["A"]?.panel.vue.echelleGlissement(bureau: 3), 1)
        XCTAssertTrue(mt.emportee.demandes.isEmpty)
        XCTAssertTrue(mt.barres.glissementFenetreEnCours(), "pas de survol pour autant")
        XCTAssertTrue(mt.barres.lignesDiagnostic().contains(mt.emportee.ligneDiagnostic))
    }

    func testReglageDesactive_rien() throws {
        let mt = monter()
        var reglages = mt.barres.reglages
        reglages.glisserFenetres = false
        mt.barres.reglages = reglages
        try basculer(mt, 2)
        XCTAssertNil(etat(mt).vu)
        XCTAssertTrue(mt.emportee.demandes.isEmpty)
        XCTAssertFalse(mt.barres.glissementFenetreEnCours())
    }

    func testBordHaut_delaiPlusLong() throws {
        let mt = monter()
        try glissements.simuler(.dedans(point(mt, "A", 2, bordHaut: true)))
        horloge.date = horloge.date.addingTimeInterval(0.3)
        mt.barres.echeanceGlissement()
        XCTAssertTrue(mt.emportee.demandes.isEmpty, "Rectangle et la mosaïque : le temps de relâcher")
        horloge.date = horloge.date.addingTimeInterval(0.2)
        mt.barres.echeanceGlissement()
        XCTAssertEqual(mt.emportee.demandes.map(\.0), [3])
    }

    func testMemeEcheance_pasDeTacheRecreee() throws {
        let mt = monter()
        try glissements.simuler(.dedans(point(mt, "A", 2)))
        let premiere = try XCTUnwrap(mt.barres.glissementFenetre.echeance)
        var autre = try point(mt, "A", 2)
        autre.x += 1
        glissements.simuler(.dedans(autre))
        XCTAssertEqual(mt.barres.glissementFenetre.echeance, premiere)
    }

    // MARK: - Survol, masquage, écrans

    func testSurvolEnCoursAuDebut_abandonneSansRetour() throws {
        let mt = monter()
        var fins = 0
        mt.barres.finSurvol = { fins += 1 }
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        XCTAssertNotNil(mt.barres.survol)
        try glissements.simuler(.dedans(point(mt, "A", 2)))
        XCTAssertNil(mt.barres.survol)
        XCTAssertEqual(mt.bascule.abandons, ["A"], "reports et renvois de la bascule oubliés")
        XCTAssertEqual(fins, 1)
        XCTAssertEqual(mt.demandes, [2], "aucun retour au bureau de départ")
    }

    func testMasquerPendantLeGlissement_toutEstOublie() throws {
        let mt = monter()
        try basculer(mt, 2)
        mt.barres.masquer()
        XCTAssertFalse(mt.barres.glissementFenetreEnCours())
        XCTAssertNil(mt.barres.glissementFenetre.enRoute)
        XCTAssertNil(mt.barres.glissementFenetre.echeance)
        XCTAssertEqual(mt.emportee.arrets, 1)
        XCTAssertEqual(glissements.arrets, 1)
    }

    func testEcranDebrancheQuandUneBasculeLeVise() throws {
        let mt = monter()
        try basculer(mt, 1, ecran: "B")
        mt.ecrans.ecrans = [mt.ecranA]
        mt.barres.rafraichir()
        XCTAssertNil(mt.barres.barres["B"])
        XCTAssertNil(mt.barres.bureauGlisse("B"))
        // Le glissement continue sur l'écran restant.
        try glissements.simuler(.dedans(point(mt, "A", 2)))
        XCTAssertEqual(etat(mt).vu, 3)
    }

    func testDeuxEcransDeTaillesDifferentesDecalesEnY() throws {
        let mt = monter()
        // B : 2560 × 1440, haut 200 pt plus bas que celui de A (1920 × 1080).
        let decale = Ecran(
            identifiant: "B",
            cadre: CGRect(x: 60000, y: -560, width: 2560, height: 1440),
            cadreHaut: CGRect(x: 60000, y: 200, width: 2560, height: 1440),
            hauteurBarreMenus: 24
        )
        mt.ecrans.ecrans = [mt.ecranA, decale]
        mt.barres.rafraichir(force: true)
        let bandeB = try XCTUnwrap(glissements.bandes.last)
        XCTAssertEqual(bandeB.minY, 200, accuracy: 0.001, "bande au haut de B")
        try glissements.simuler(.dedans(point(mt, "B", 1, bordHaut: true)))
        XCTAssertEqual(etat(mt, "B").vu, 8)
        horloge.date = horloge.date.addingTimeInterval(0.3)
        mt.barres.echeanceGlissement()
        XCTAssertTrue(mt.emportee.demandes.isEmpty, "le bord haut de B est à y = 200")
        horloge.date = horloge.date.addingTimeInterval(0.25)
        mt.barres.echeanceGlissement()
        XCTAssertEqual(mt.emportee.demandes.map(\.1), ["B"])
    }
}
