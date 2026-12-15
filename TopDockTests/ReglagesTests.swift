import XCTest
@testable import TopDock

final class ReglagesTests: XCTestCase {
    private func magasinVide() throws -> MagasinUserDefaults {
        let nom = "TopDockTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: nom))
        addTeardownBlock { UserDefaults(suiteName: nom)?.removePersistentDomain(forName: nom) }
        return MagasinUserDefaults(defaults: defaults)
    }

    func testReglagesParDefautSiRienNEstEnregistre() throws {
        XCTAssertEqual(try magasinVide().charger(), .standard)
    }

    func testEnregistreEtRecharge() throws {
        let magasin = try magasinVide()
        var reglages = Reglages.standard
        reglages.survol = .clicSeulement
        reglages.loupe = false
        reglages.largeurMaxPastille = 180
        magasin.enregistrer(reglages)
        XCTAssertEqual(magasin.charger(), reglages)
    }

    func testEnregistreEtRecharge_nouveauxReglages() throws {
        let magasin = try magasinVide()
        var reglages = Reglages.standard
        reglages.ordreLogos = .parApp
        reglages.fondFlou = .chevauchement
        reglages.opaciteLogoAutre = 0.3
        reglages.margeNormale = 40
        reglages.ecransMasques = ["B"]
        reglages.autorisationsAuDemarrage = false
        reglages.apercus = false
        reglages.delaiApercus = 0.5
        reglages.apercusDistincts = true
        reglages.apercusAutres.tailleReelle = false
        magasin.enregistrer(reglages)
        XCTAssertEqual(magasin.charger(), reglages)
        XCTAssertFalse(reglages.barreAffichee(sur: "B"))
        XCTAssertTrue(reglages.barreAffichee(sur: "A"))
    }

    private func decoder(_ json: String) throws -> Reglages {
        try JSONDecoder().decode(Reglages.self, from: Data(json.utf8))
    }

    /// Réglages enregistrés par une version qui ne connaissait pas les nouvelles clés.
    func testAncienJSON_sansCertainesCles() throws {
        let ancien = """
        {"survol":"clicSeulement","extensionAuSurvol":false,"loupe":true,"agrandissementLoupe":2.5,
         "largeurMaxPastille":180,"tailleLogo":16,"logosAffiches":true,"lancementALOuverture":true}
        """
        let reglages = try decoder(ancien)
        XCTAssertEqual(reglages.survol, .clicSeulement)
        XCTAssertFalse(reglages.extensionAuSurvol)
        XCTAssertEqual(reglages.agrandissementLoupe, 2.5)
        XCTAssertEqual(reglages.largeurMaxPastille, 180)
        XCTAssertEqual(reglages.tailleLogo, 16)
        XCTAssertTrue(reglages.lancementALOuverture)
        XCTAssertEqual(reglages.margeNormale, Reglages.standard.margeNormale)
        XCTAssertEqual(reglages.ordreLogos, .recent)
        XCTAssertEqual(reglages.fondFlou, .toujours)
        XCTAssertEqual(reglages.ecransMasques, [])
        XCTAssertTrue(reglages.autorisationsAuDemarrage)
        XCTAssertTrue(reglages.apercus, "aperçus activés par défaut")
        XCTAssertEqual(reglages.delaiApercus, 0.3)
        XCTAssertTrue(reglages.apercusCourant.tailleReelle, "aperçu taille réelle activé par défaut")
        XCTAssertTrue(reglages.apercusAutres.tailleReelle)
    }

    func testCleAbsenteOuIllisible_lesAutresSontGardees() throws {
        let reglages = try decoder("""
        {"survol":"inconnu","loupe":"oui","tailleLogo":18,"cleFuture":42}
        """)
        XCTAssertEqual(reglages.survol, .basculeInstantanee, "valeur inconnue : défaut")
        XCTAssertTrue(reglages.loupe, "type inattendu : défaut")
        XCTAssertEqual(reglages.tailleLogo, 18)
        XCTAssertEqual(try decoder("{}"), .standard)
    }

    /// Réglage retiré (« Réordonner les bureaux », réordonnancement supprimé) : ignoré sans erreur, les
    /// autres sont gardés, et il n'est plus réécrit.
    func testReglageRetire_reordonnerBureaux_ignore() throws {
        let nom = "TopDockTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: nom))
        addTeardownBlock { UserDefaults(suiteName: nom)?.removePersistentDomain(forName: nom) }
        defaults.set(
            Data(#"{"reordonnerBureaux":true,"glisserDeposer":false,"tailleLogo":18}"#.utf8),
            forKey: "reglages"
        )
        let magasin = MagasinUserDefaults(defaults: defaults)
        let reglages = magasin.charger()
        XCTAssertFalse(reglages.glisserDeposer)
        XCTAssertEqual(reglages.tailleLogo, 18)
        magasin.enregistrer(reglages)
        let texte = try XCTUnwrap(defaults.data(forKey: "reglages").flatMap { String(bytes: $0, encoding: .utf8) })
        XCTAssertFalse(texte.contains("reordonnerBureaux"), texte)
    }

    func testMagasin_ancienneVersion() throws {
        let nom = "TopDockTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: nom))
        addTeardownBlock { UserDefaults(suiteName: nom)?.removePersistentDomain(forName: nom) }
        defaults.set(Data(#"{"largeurMaxPastille":120}"#.utf8), forKey: "reglages")
        XCTAssertEqual(MagasinUserDefaults(defaults: defaults).charger().largeurMaxPastille, 120)
    }

    func testValeursHorsBornes_ramenees() throws {
        let reglages = try decoder("""
        {"agrandissementLoupe":9,"largeurMaxPastille":5,"tailleLogo":100,"margeNormale":-4,
         "margeReduite":80,"opaciteLogoActif":3,"opaciteLogoAutre":0,"delaiApercus":4}
        """)
        XCTAssertEqual(reglages.agrandissementLoupe, Reglages.bornesLoupe.upperBound)
        XCTAssertEqual(reglages.largeurMaxPastille, Reglages.bornesLargeurMax.lowerBound)
        XCTAssertEqual(reglages.tailleLogo, Reglages.bornesTailleLogo.upperBound)
        XCTAssertEqual(reglages.margeNormale, Reglages.bornesMargeNormale.lowerBound)
        XCTAssertEqual(reglages.margeReduite, reglages.margeNormale, "jamais plus que la marge normale")
        XCTAssertEqual(reglages.opaciteLogoActif, 1)
        XCTAssertEqual(reglages.opaciteLogoAutre, Reglages.bornesOpacite.lowerBound)
        XCTAssertEqual(reglages.delaiApercus, Reglages.bornesDelaiApercus.upperBound)
    }

    func testBornes_valeurNonFinie() {
        var reglages = Reglages.standard
        reglages.tailleLogo = .nan
        reglages.largeurMaxPastille = .infinity
        XCTAssertEqual(reglages.bornes().tailleLogo, Reglages.standard.tailleLogo)
        XCTAssertEqual(reglages.bornes().largeurMaxPastille, Reglages.standard.largeurMaxPastille)
        XCTAssertEqual(Reglages.standard.bornes(), .standard)
    }

    func testParametresDeMiseEnPage_marges() {
        var reglages = Reglages.standard
        reglages.margeNormale = 40
        reglages.margeReduite = 50
        XCTAssertEqual(reglages.parametres.margeNormale, 40)
        XCTAssertEqual(reglages.parametres.margeReduite, 40)
    }

    func testParametresDeMiseEnPage() {
        var reglages = Reglages.standard
        reglages.largeurMaxPastille = 10
        reglages.tailleLogo = 16
        XCTAssertEqual(reglages.parametres.largeurMaxPastille, 26, "jamais sous la largeur minimale")
        XCTAssertEqual(reglages.parametres.tailleLogo, 16)
        // Logos de 26 pt par défaut : la pastille grandit d'autant (un point de bord en haut et en bas).
        var attendus = ParametresMiseEnPage.standard
        attendus.tailleLogo = 26
        attendus.hauteurPastille = 28
        // Marge de 8 pt entre les dessins : moins le vide autour des deux icônes.
        attendus.ecartLogos = 8 - 2 * Reglages.videIcones * 26
        XCTAssertEqual(Reglages.standard.parametres, attendus)
    }
}

@MainActor
final class ReglagesBarresTests: XCTestCase {
    private func monter() -> Montage {
        let montage = Montage()
        addTeardownBlock { @MainActor in montage.barres.masquer() }
        return montage
    }

    func testClicSeulement_rienAuSurvol() throws {
        let mt = monter()
        mt.barres.reglages.survol = .clicSeulement
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertTrue(mt.demandes.isEmpty)
        mt.barres.cliquer(identifiant: "A", index: 2)
        XCTAssertEqual(mt.demandes, [3])
    }

    func testLogosMasques() {
        let mt = monter()
        mt.index.fenetresParBureau[1] = [Fenetre(id: 10, pid: 1, bundle: "app")]
        mt.barres.reglages.logosAffiches = false
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.first?.fenetres, [])
    }

    func testSansExtension_laBarreNeSEtendPas() throws {
        let mt = monter()
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 820, debutIcones: 820)
        mt.index.fenetresParBureau = [2: (0 ..< 12).map { Fenetre(id: CGWindowID($0), pid: 1, bundle: "app") }]
        mt.barres.reglages.extensionAuSurvol = false
        // La disposition vient de changer sous la souris : on n'attend pas la fin de l'animation.
        mt.barres.barres["A"]?.ignorerJusqua = .distantPast
        let avant = mt.barres.barres["A"]?.disposition
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        XCTAssertEqual(mt.barres.barres["A"]?.disposition, avant)
    }

    func testAvecExtension_toutDevientVisible() throws {
        let mt = monter()
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 820, debutIcones: 820)
        mt.index.fenetresParBureau = [2: (0 ..< 12).map { Fenetre(id: CGWindowID($0), pid: 1, bundle: "app") }]
        mt.barres.rafraichir(force: true)
        mt.barres.barres["A"]?.ignorerJusqua = .distantPast
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 0)
        let pastille = try XCTUnwrap(mt.barres.barres["A"]?.disposition?.pastilles[1])
        XCTAssertEqual(pastille.logos.positions.count, 12)
        XCTAssertEqual(pastille.logos.reste, 0)
    }

    func testMargeIcones_zeroBordABord_etAncienneMargeReprise() throws {
        var reglages = Reglages.standard
        reglages.tailleLogo = 20
        reglages.margeIcones = 0
        XCTAssertEqual(reglages.parametres.ecartLogos, -2 * Reglages.videIcones * 20, accuracy: 0.001)
        reglages.margeIcones = -20
        XCTAssertEqual(reglages.bornes().margeIcones, -8)
        // Réglages d'avant (écart de 3 pt entre les cadres, logos de 22 pt) : exactement le même rendu.
        let ancien = try JSONDecoder().decode(Reglages.self, from: Data(#"{"ecartIcones":3,"tailleLogo":22}"#.utf8))
        XCTAssertEqual(ancien.parametres.ecartLogos, 3, accuracy: 0.001)
        let sansCle = try JSONDecoder().decode(Reglages.self, from: Data(#"{"tailleLogo":22}"#.utf8))
        XCTAssertEqual(sansCle.parametres.ecartLogos, 3, accuracy: 0.001, "sans marge enregistrée : même rendu")
    }
}

/// Repère de la valeur par défaut dans les Réglages : l'aimant des curseurs.
final class DefautReglagesTests: XCTestCase {
    func testAimant_aMoinsDUnDemiPasOuDe2PourCent() {
        XCTAssertEqual(Defaut.aimanter(25.4, defaut: 26, pas: 2, bornes: 16 ... 40), 26)
        XCTAssertEqual(Defaut.aimanter(28, defaut: 26, pas: 2, bornes: 16 ... 40), 28)
        XCTAssertEqual(Defaut.aimanter(0.31, defaut: 0.3, pas: 0.01, bornes: 0 ... 1), 0.3, "2 % de la course")
    }
}
