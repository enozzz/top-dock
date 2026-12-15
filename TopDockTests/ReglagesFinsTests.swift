import XCTest
@testable import TopDock

/// Réglages fins : aperçus par bureau, logos des autres bureaux, délais.
final class ReglagesFinsTests: XCTestCase {
    func testAncienJSON_nouveauxReglagesParDefaut() throws {
        let reglages = try JSONDecoder().decode(Reglages.self, from: Data(#"{"apercus":true}"#.utf8))
        XCTAssertEqual(reglages.apercusCourant, ReglagesApercus())
        XCTAssertEqual(reglages.apercusAutres, ReglagesApercus())
        XCTAssertFalse(reglages.logosAutresBureauxActifs, "comme avant : un clic va d'abord au bureau")
        XCTAssertEqual(reglages.delaiSurvolPastille, 0)
        XCTAssertEqual(reglages.delaisApercus, DelaisApercus(), "délais d'avant")
    }

    func testDelais_bornesEtConversion() throws {
        let json = """
        {"delaiTailleReelle":9,"delaiVoisineReelle":-1,"delaiFermetureApercus":0.5,"delaiSurvolPastille":0.2}
        """
        let reglages = try JSONDecoder().decode(Reglages.self, from: Data(json.utf8))
        XCTAssertEqual(reglages.delaiTailleReelle, Reglages.bornesDelaiTailleReelle.upperBound)
        XCTAssertEqual(reglages.delaiVoisineReelle, 0)
        XCTAssertEqual(reglages.delaisApercus.grace, .milliseconds(500))
        XCTAssertEqual(reglages.delaisApercus.tailleReelle, .milliseconds(2000))
        XCTAssertEqual(reglages.delaiSurvolPastille, 0.2, accuracy: 0.0001)
    }

    func testApercusPermis_parBureau() {
        var reglages = Reglages.standard
        reglages.apercusDistincts = true
        reglages.apercusCourant.actifs = false
        XCTAssertFalse(reglages.apercusPermis(courant: true))
        XCTAssertTrue(reglages.apercusPermis(courant: false))
        reglages.apercus = false
        XCTAssertFalse(reglages.apercusPermis(courant: false), "l'interrupteur général les coupe tous")
        reglages.apercus = true
        reglages.logosAffiches = false
        XCTAssertFalse(reglages.apercusPermis(courant: false), "pas de logos, pas d'aperçus")
        reglages.apercusAutres.mode = .bureau
        XCTAssertTrue(reglages.apercusPermis(courant: false), "le bureau en miniature se passe des logos")
    }

    func testAnciensReglagesDAperçus_recopiesPourLesDeuxGenresDeBureaux() throws {
        let json = #"{"apercusAutresBureaux":false,"apercuTailleReelle":false,"modeApercus":"bureau","#
            + #""ecarterFenetres":false}"#
        let reglages = try JSONDecoder().decode(Reglages.self, from: Data(json.utf8))
        XCTAssertTrue(reglages.apercusCourant.actifs)
        XCTAssertFalse(reglages.apercusAutres.actifs)
        for profil in [reglages.apercusCourant, reglages.apercusAutres] {
            XCTAssertEqual(profil.mode, .bureau)
            XCTAssertFalse(profil.tailleReelle)
            XCTAssertFalse(profil.ecarter)
        }
    }

    func testReglagesDAperçus_bornes() throws {
        let json = #"{"apercusAutres":{"taille":9,"maintien":5,"ecartPastilles":"inconnu","resterPres":false}}"#
        let reglages = try JSONDecoder().decode(Reglages.self, from: Data(json.utf8))
        XCTAssertEqual(reglages.apercusAutres.taille, ReglagesApercus.bornesTaille.upperBound)
        XCTAssertEqual(reglages.apercusAutres.maintien, ReglagesApercus.bornesMaintien.upperBound)
        XCTAssertEqual(reglages.apercusAutres.ecartPastilles, .aucun, "valeur inconnue : celle par défaut")
        XCTAssertFalse(reglages.apercusAutres.resterPres)
        XCTAssertEqual(reglages.apercusCourant, ReglagesApercus(), "l'autre genre garde ses valeurs")
    }

    func testEnregistreEtRecharge() throws {
        var reglages = Reglages.standard
        reglages.apercusDistincts = true
        reglages.apercusAutres.actifs = false
        reglages.apercusAutres.ecartPastilles = .sonBureau
        reglages.apercusAutres.ecartApercus = .tous
        reglages.apercusAutres.grouperParApp = false
        reglages.logosAutresBureauxActifs = true
        reglages.delaiApercusLoupe = 0.25
        let donnees = try JSONEncoder().encode(reglages)
        XCTAssertEqual(try JSONDecoder().decode(Reglages.self, from: donnees), reglages)
    }
}

/// Les réglages fins appliqués par les barres.
@MainActor
final class BarresReglagesFinsTests: XCTestCase {
    private func monter(attente: AttenteFactice? = nil) -> MontageApercus {
        let montage = MontageApercus(attente: attente)
        addTeardownBlock { @MainActor in montage.barres.masquer() }
        return montage
    }

    func testApercusDesAutresBureauxCoupes_rienSurUnBureauNonAffiche() throws {
        let mt = monter()
        mt.regler {
            $0.survol = .clicSeulement
            $0.apercusDistincts = true
            $0.apercusAutres.actifs = false
        }
        try mt.survolerLogo(10)
        XCTAssertEqual(mt.apercus?.ouvert, false, "bureau 2 non affiché (clic seulement)")
        mt.regler { $0.apercusAutres.actifs = true }
        try mt.survolerLogo(11)
        XCTAssertEqual(mt.apercus?.ouvert, true)
    }

    func testBureauMontreParLeSurvol_prendLesReglagesDesAutresBureaux() throws {
        let mt = monter()
        mt.regler {
            $0.apercusDistincts = true
            $0.apercusCourant.actifs = false
        }
        try mt.survolerLogo(10)
        XCTAssertEqual(mt.apercus?.ouvert, true, "le bureau 2, montré par le survol, n'est pas le bureau courant")
        mt.apercus?.fermer()
        mt.regler {
            $0.apercusCourant.actifs = true
            $0.apercusAutres.actifs = false
        }
        try mt.survolerLogo(11)
        XCTAssertEqual(mt.apercus?.ouvert, false)
    }

    func testBureauCourant_sesPropresReglages() throws {
        let mt = monter()
        mt.espaces.afficher(2, ecran: "A")
        mt.regler {
            $0.survol = .clicSeulement
            $0.apercusDistincts = true
            $0.apercusCourant.actifs = false
        }
        try mt.survolerLogo(10)
        XCTAssertEqual(mt.apercus?.ouvert, false, "bureau 2 courant : ses aperçus sont coupés")
        mt.regler {
            $0.apercusCourant.actifs = true
            $0.apercusCourant.taille = 1.5
            $0.apercusAutres.taille = 0.8
        }
        try mt.survolerLogo(11)
        XCTAssertEqual(mt.apercus?.ouvert, true)
        XCTAssertEqual(mt.apercus?.taille, 1.5, "la taille du bureau courant")
    }

    func testLogosInertesSurLeBureauMontreParLeSurvol() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente: attente)
        try mt.sourisSurLaBarre()
        mt.barres.entrer(identifiant: "A", index: 1)
        XCTAssertEqual(mt.barres.survol?.vu, 2)
        XCTAssertNotEqual(mt.barres.barres["A"]?.panel.vue.pastilleLoupe, 1, "pas de loupe sur le bureau visité")
        // Le clic vaut pour la pastille : le bureau 2 devient le bureau courant (sa loupe revient ensuite).
        mt.barres.cliquerLogo(identifiant: "A", index: 1, fenetre: 12)
        await attente.avancer(.milliseconds(400))
        XCTAssertTrue(mt.actions.premierPlan.isEmpty, "logo du bureau visité : un clic vaut pour la pastille")
    }

    func testDelaisReglesTransmisAuxApercus() throws {
        let mt = monter()
        mt.regler {
            $0.delaiTailleReelle = 1
            $0.delaiFermetureApercus = 0.6
        }
        try mt.survolerLogo(10)
        XCTAssertEqual(mt.apercus?.delais.tailleReelle, .seconds(1))
        XCTAssertEqual(mt.apercus?.delais.grace, .milliseconds(600))
    }

    func testLogosDesAutresBureauxActifs_clicDirectSurLaFenetre() async throws {
        let mt = monter()
        mt.regler {
            $0.survol = .clicSeulement
            $0.logosAutresBureauxActifs = true
        }
        try mt.sourisSurLaBarre()
        mt.barres.cliquerLogo(identifiant: "A", index: 1, fenetre: 12)
        XCTAssertEqual(mt.bascule.demandes.map(\.0), [2], "va au bureau de la fenêtre")
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(mt.actions.premierPlan.map(\.id), [12], "et la met au premier plan")
    }

    func testDelaiDeSurvol_leBureauAttendPuisSAffiche() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente: attente)
        mt.regler { $0.delaiSurvolPastille = 0.3 }
        try mt.sourisSurLaBarre()
        mt.barres.entrer(identifiant: "A", index: 1)
        XCTAssertTrue(mt.bascule.demandes.isEmpty, "pas avant le délai")
        await attente.avancer(.milliseconds(310))
        try? await Task.sleep(for: .milliseconds(10))
        XCTAssertEqual(mt.bascule.demandes.map(\.0), [2])
        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertEqual(mt.bascule.demandes.map(\.0), [2, 3], "d'une pastille à l'autre : aussitôt")
    }

    func testDelaiDeSurvol_sortieAvant_rien() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente: attente)
        mt.regler { $0.delaiSurvolPastille = 0.3 }
        try mt.sourisSurLaBarre()
        mt.barres.entrer(identifiant: "A", index: 1)
        mt.barres.quitterPastille()
        await attente.avancer(.milliseconds(400))
        try? await Task.sleep(for: .milliseconds(10))
        XCTAssertTrue(mt.bascule.demandes.isEmpty)
    }
}
