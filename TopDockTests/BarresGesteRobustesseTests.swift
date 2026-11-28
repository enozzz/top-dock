import XCTest
@testable import TopDock

/// Échap, relâchement manqué, appui oublié, zones vides, survol figé, rangement interrompu, écran
/// débranché, masquage, budget d'une image.
@MainActor
final class BarresGesteRobustesseTests: BancGeste {
    func testEchap_annuleToutEtLeRelachementNeFaitRien() throws {
        let mt = monter()
        let depart = try logo(mt, "A", f10, bureau: 1)
        let arrivee = vers(depart, dx: 40)
        glisser([depart, vers(depart, dx: 8), arrivee])
        XCTAssertTrue(echap.active)
        echap.appuyer()
        XCTAssertFalse(mt.barres.gesteEnCours)
        XCTAssertEqual(ordre(mt), [1, 2, 3])
        XCTAssertNil(mt.barres.geste.fantome)
        XCTAssertTrue(mt.barres.barres["A"]?.panel.vue.ciblesMontrees(bureau: 1).isEmpty == true, "cibles refermées")
        XCTAssertFalse(echap.active)
        relacher(arrivee)
        XCTAssertTrue(rangement.demandes.isEmpty)
        XCTAssertTrue(mt.demandes.isEmpty, "ni dépôt ni clic")
        XCTAssertEqual(annonces, ["Glisser annulé"])
    }

    func testEchapEcouteDesLAppui_avantLeSeuilPasDeClic() throws {
        let mt = monter()
        let point = try pastille(mt, "A", 1)
        _ = interception.simuler(.appui(.gauche), en: point)
        XCTAssertTrue(echap.active, "écouté dès l'appui retenu")
        echap.appuyer()
        relacher(point)
        XCTAssertTrue(mt.demandes.isEmpty)
    }

    func testRelachementManquePendantLeGlissement_gesteAnnuleParLeFilet() async throws {
        let mt = monter()
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dx: 8)])
        XCTAssertTrue(mt.barres.gesteEnCours)
        bouton = false
        await attente.avancer(EtatGeste.periodeFilet * 3)
        XCTAssertFalse(mt.barres.gesteEnCours)
        XCTAssertNil(mt.barres.geste.fantome)
    }

    func testRelachementManqueAvantLeSeuil_oublieSansClic() async throws {
        let mt = monter()
        let point = try pastille(mt, "A", 1)
        _ = interception.simuler(.appui(.gauche), en: point)
        bouton = false
        await attente.avancer(EtatGeste.periodeFilet * 3)
        XCTAssertFalse(mt.barres.geste.decideur.attendRelachement)
        XCTAssertTrue(mt.demandes.isEmpty, "aucun clic")
        XCTAssertFalse(echap.active)
    }

    func testAppuiSansRelachementVu_lAppuiSuivantRepartDeZero() throws {
        let mt = monter()
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dx: 8)])
        XCTAssertNotNil(mt.barres.geste.fantome)
        // Un appui ailleurs (relâchement perdu) : l'ancien geste est oublié, le nouveau est un clic.
        let autre = try pastille(mt, "A", 2)
        _ = interception.simuler(.appui(.gauche), en: autre)
        XCTAssertNil(mt.barres.geste.fantome)
        XCTAssertFalse(mt.barres.gesteEnCours)
        relacher(autre)
        XCTAssertEqual(mt.demandes, [3])
    }

    func testZonesVides_gesteOublie() throws {
        let mt = monter()
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dx: 8)])
        mt.barres.menuOuvert = true
        mt.barres.publierZones()
        mt.barres.menuOuvert = false
        XCTAssertFalse(mt.barres.gesteEnCours)
        XCTAssertNil(mt.barres.geste.fantome)
    }

    func testPendantLeGeste_niPrevisualisationNiRetour() throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertEqual(mt.demandes, [3])
        let depart = try logo(mt, "A", f20, bureau: 2)
        glisser([depart, vers(depart, dy: 8), vers(depart, dx: 2000, dy: 300)])
        mt.barres.entrer(identifiant: "A", index: 1)
        mt.sourisAilleurs()
        mt.barres.verifierSouris()
        mt.barres.quitterPastille()
        XCTAssertEqual(mt.demandes, [3], "on reste sur le bureau visité jusqu'au dépôt")
        XCTAssertNotNil(mt.barres.survol)
    }

    func testDepotDepuisUnBureauVisite_leRangementRevientAuDepart() async throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        let depart = try logo(mt, "A", f20, bureau: 2)
        glisser([depart, vers(depart, dy: 8)])
        // Sur la poubelle, le curseur arrêté dessus : elle s'arme (voie rapide).
        let dessous = try cible(mt, .poubelle)
        _ = interception.simuler(.glisse, en: dessous)
        tenirSurLaCible(dessous)
        await attente.avancer(.milliseconds(800))
        relacher(dessous)
        await finRangement(mt)
        XCTAssertEqual(rangement.demandes, [.fermer([f20], bureau: 2, ecran: "A", retour: 1)], "retour au départ")
        XCTAssertNil(mt.barres.survol, "prévisualisation reprise par le rangement")
        XCTAssertEqual(mt.bascule.abandons, ["A"])
    }

    func testClicPendantUnRangement_lArreteApresLEtape() throws {
        let mt = monter()
        rangement.immediat = false
        lancerFermeture(mt)
        XCTAssertTrue(mt.barres.operationEnCours)
        XCTAssertTrue(echap.active, "surveillé pendant le rangement")
        _ = try interception.simuler(.appui(.gauche), en: pastille(mt, "A", 2))
        XCTAssertEqual(rangement.arretsApresEtape, 1)
        XCTAssertTrue(mt.demandes.isEmpty, "le clic ne fait rien d'autre")
    }

    func testEchapPendantUnRangement_lArreteApresLEtape() {
        let mt = monter()
        rangement.immediat = false
        lancerFermeture(mt)
        echap.appuyer()
        XCTAssertEqual(rangement.arretsApresEtape, 1)
        XCTAssertEqual(bulles.last, EtatGeste.arretUneFenetre, "une seule fenêtre : « Fermeture arrêtée »")
        XCTAssertFalse(annonces.contains(EtatGeste.arretUneFenetre), "annoncé par la bulle seule")
    }

    func testVraiAppuiPendantUnRangement_toutSArreteTouteDeSuite() {
        let mt = monter()
        rangement.immediat = false
        lancerFermeture(mt)
        echap.appuiReel()
        XCTAssertEqual(rangement.annulations, 1)
    }

    func testVraiAppuiSurUnePastillePendantUnRangement_arretApresLEtape() throws {
        let mt = monter()
        rangement.immediat = false
        lancerFermeture(mt)
        let surPastille = try pastille(mt, "A", 2)
        // La surveillance voit l'appui, puis l'interception le rend à la barre.
        echap.appuiReel(en: surPastille)
        _ = interception.simuler(.appui(.gauche), en: surPastille)
        XCTAssertEqual(rangement.annulations, 0, "pas d'arrêt immédiat")
        XCTAssertEqual(rangement.arretsApresEtape, 1)
    }

    func testEcranDebranchePendantLeRangement_arrete() async {
        let mt = monter()
        rangement.immediat = false
        let f70 = Fenetre(id: 70, pid: 7, bundle: "b")
        mt.index.fenetresParBureau[7] = [f70]
        mt.barres.rafraichir(force: true)
        lancerFermeture(mt, 70, bureau: 7, ecran: "B")
        await attendreQue("rangement demandé") { !rangement.demandes.isEmpty }
        mt.ecrans.ecrans = [mt.ecranA]
        mt.barres.rafraichir()
        XCTAssertEqual(rangement.annulations, 1)
        await finRangement(mt)
    }

    func testMasquerPendantUnRangement_lOperationNEstOublieeQuASaFin() async {
        let mt = monter()
        rangement.immediat = false
        lancerFermeture(mt)
        await attendreQue("rangement demandé") { !rangement.demandes.isEmpty }
        mt.barres.masquer()
        XCTAssertEqual(rangement.annulations, 1)
        await finRangement(mt)
        mt.barres.afficher()
        XCTAssertFalse(mt.barres.operationEnCours)
        XCTAssertFalse(mt.barres.barres["A"]?.panel.vue.logoCache(10, bureau: 1) == true)
    }

    func testMasquerPendantLeGeste_toutSArrete() throws {
        let mt = monter()
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dx: 8)])
        mt.barres.masquer()
        XCTAssertFalse(mt.barres.gesteEnCours)
        XCTAssertNil(mt.barres.geste.fantome)
        XCTAssertFalse(echap.active)
    }

    func testReprisAussitot_leLogoResteCacheMalgreLAncienRetour() async throws {
        let mt = monter()
        let depart = try logo(mt, "A", f10, bureau: 1)
        let loin = vers(depart, dy: 50)
        glisser([depart, vers(depart, dx: 8), loin])
        relacher(loin)
        // Reprise avant que le fantôme ne revienne : le retour différé ne la remontre pas.
        glisser([depart, vers(depart, dx: 8)])
        await attente.avancer(.milliseconds(500))
        XCTAssertTrue(mt.barres.barres["A"]?.panel.vue.logoCache(10, bureau: 1) == true)
    }

    func testLogoSurUnePastille_niAgrandissementNiCouleur() throws {
        let mt = monter()
        mt.apparence.animationsReduites = true
        mt.barres.rafraichir(force: true)
        let depart = try logo(mt, "A", f10, bureau: 1)
        let arrivee = try milieu(mt, "A", 1)
        glisser([depart, vers(depart, dx: 5), arrivee])
        XCTAssertEqual(mt.barres.barres["A"]?.panel.vue.echelleGlissement(bureau: 2), 1, "pas d'agrandissement")
        XCTAssertNil(mt.barres.etatCouleurs(identifiant: "A", actif: 1, ecranActif: nil, couleurs: .sombre).vu)
    }

    /// Budget d'une image : chaque glissement, même celui qui ouvre une nouvelle place, tient en 8 ms.
    func testPerformance_chaqueGlissementEnMoinsDe8ms() throws {
        let mt = monter()
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dx: 8)])
        let places = try [milieu(mt, "A", 2), milieu(mt, "A", 0), milieu(mt, "A", 1)].map { vers($0, dx: 15) }
        var pire = Duration.zero
        let horloge = ContinuousClock()
        for rang in 0 ..< 120 {
            let point = vers(places[rang % 3], dx: CGFloat(rang % 5))
            let duree = horloge.measure { _ = interception.simuler(.glisse, en: point) }
            pire = max(pire, duree)
        }
        XCTAssertLessThan(pire, .milliseconds(8), "pire glissement : \(pire)")
    }
}
