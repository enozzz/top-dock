import XCTest
@testable import TopDock

/// Montages des fenêtres envoyées sur le bureau d'un autre écran.
@MainActor
class BancEnvoiEcran: BancGroupes {
    /// Écran B des montages (1920 × 1080, barre de menus de 24 pt), sans Dock.
    let zoneB = CGRect(x: 60000, y: 24, width: 1920, height: 1056)
    /// Où macOS pose une fenêtre venue d'un écran plus haut : elle dépasse par le haut.
    let debordante = CGRect(x: 60100, y: -200, width: 1600, height: 1400)
    let ramenee = CGRect(x: 60100, y: 24, width: 1600, height: 1056)

    override func setUp() async throws {
        try await super.setUp()
        deplacement = DeplacementFactice()
    }

    func envoyer(_ mt: Montage, _ fenetres: [CGWindowID] = [10], vers bureau: UInt64) async {
        mt.barres.envoyerFenetres(fenetres, vers: bureau, ecran: "A")
        await finRangement(mt)
    }

    func afficher(_ mt: Montage, bureauB: UInt64) {
        mt.espaces.ecrans = [Fabrique.bureaux("A", [1, 2, 3], actif: 1), Fabrique.bureaux("B", [7, 8], actif: bureauB)]
        mt.barres.rafraichir(force: true)
    }

    func deplacerDansLIndex(_ mt: Montage, _ fenetre: Fenetre, de depart: UInt64, vers arrivee: UInt64) {
        mt.index.fenetresParBureau[depart]?.removeAll { $0.id == fenetre.id }
        mt.index.fenetresParBureau[arrivee, default: []].insert(fenetre, at: 0)
        mt.barres.rafraichir(force: true)
    }
}

/// Fenêtre envoyée sur le bureau d'un autre écran : macOS garde sa taille, elle est ramenée dans la zone
/// utile de son nouvel écran, aussitôt si son bureau est affiché, sinon quand il l'est.
final class BarresEnvoiEcranTests: BancEnvoiEcran {
    func testVersLeBureauAfficheDUnAutreEcran_rameneeAussitot() async throws {
        let mt = try monterGroupes()
        mt.actions.cadresAX[10] = debordante
        await envoyer(mt, vers: 7)
        await attendreQue("fenêtre ramenée") { mt.actions.cadresAX[10] == ramenee }
        XCTAssertEqual(mt.actions.ramenees, [.init(id: 10, zone: zoneB)])
        // Relue : restée dans l'écran, elle est oubliée.
        await avancer(jusqua: "relue puis oubliée") { mt.barres.geste.aAjuster.isEmpty }
        XCTAssertEqual(mt.actions.ramenees.count, 1 + BarresController.lecturesDedans)
        XCTAssertEqual(mt.actions.cadresAX[10], ramenee)
    }

    /// macOS ne donne la fenêtre à l'accessibilité qu'une fois son bureau affiché : elle attend.
    func testVersUnBureauCacheDUnAutreEcran_rameneeQuandIlEstAffiche() async throws {
        let mt = try monterGroupes()
        await envoyer(mt, vers: 8)
        await attente.avancer(.seconds(1))
        XCTAssertTrue(mt.actions.ramenees.isEmpty, "bureau caché : rien n'est essayé")
        XCTAssertEqual(mt.barres.ligneAjustements, "Fenêtres à ramener : 10 (bureau 8, écran B)")
        mt.actions.cadresAX[10] = debordante
        afficher(mt, bureauB: 8)
        await attendreQue("fenêtre ramenée") { mt.actions.cadresAX[10] == ramenee }
        XCTAssertEqual(mt.actions.ramenees.first, .init(id: 10, zone: zoneB))
    }

    /// Sur le même écran, la fenêtre garde un cadre qui y tenait déjà.
    func testVersUnBureauDuMemeEcran_rienNEstTouche() async throws {
        let mt = try monterGroupes()
        mt.actions.cadresAX[10] = debordante
        await envoyer(mt, vers: 2)
        await attente.avancer(.seconds(1))
        XCTAssertTrue(mt.actions.ramenees.isEmpty)
        XCTAssertTrue(mt.barres.geste.aAjuster.isEmpty)
    }

    func testDejaDansLEcran_rienNEstTouche() async throws {
        let mt = try monterGroupes()
        let cadre = CGRect(x: 60100, y: 100, width: 800, height: 600)
        mt.actions.cadresAX[10] = cadre
        await envoyer(mt, vers: 7)
        await avancer(jusqua: "oubliée") { mt.barres.geste.aAjuster.isEmpty }
        XCTAssertEqual(mt.actions.ramenees.count, BarresController.lecturesDedans)
        XCTAssertEqual(mt.actions.cadresAX[10], cadre)
    }

    /// Dans l'écran à l'arrivée, puis son app la replace trop haut : ramenée.
    func testReplaceeParSonAppApresLArrivee_ramenee() async throws {
        let mt = try monterGroupes()
        mt.actions.cadresAX[10] = CGRect(x: 60100, y: 100, width: 800, height: 600)
        await envoyer(mt, vers: 7)
        await attendreQue("première lecture") { mt.barres.geste.aAjuster[10]?.dedans == 1 }
        mt.actions.cadresAX[10] = debordante
        let ramenee = ramenee
        await avancer(jusqua: "ramenée") { mt.actions.cadresAX[10] == ramenee }
    }

    /// Plusieurs fenêtres d'un coup (groupe, sélection) : chacune la sienne.
    func testPlusieursFenetres_chacuneRamenee() async throws {
        let mt = try monterGroupes()
        mt.actions.cadresAX = [10: debordante, 12: CGRect(x: 61500, y: 300, width: 900, height: 500)]
        await envoyer(mt, [10, 12], vers: 7)
        await attendreQue("deux fenêtres essayées") { mt.actions.ramenees.count >= 2 }
        await attendreQue("ramenées") { mt.actions.cadresAX[12]?.maxX == zoneB.maxX }
        XCTAssertEqual(mt.actions.cadresAX[10], ramenee)
        XCTAssertEqual(mt.actions.cadresAX[12], CGRect(x: 61020, y: 300, width: 900, height: 500))
    }

    /// Pas d'élément d'accessibilité, bureau affiché (l'accessibilité en retard, une app qui ne répond pas) :
    /// essayée de nouveau, puis abandonnée.
    func testSansAccessibilite_reessayeePuisAbandonnee() async throws {
        let mt = try monterGroupes()
        await envoyer(mt, vers: 7)
        await avancer(jusqua: "abandonnée") { mt.barres.geste.aAjuster.isEmpty }
        XCTAssertEqual(mt.actions.ramenees.count, BarresController.echecsAjustementMax)
    }

    /// L'accessibilité la donne au deuxième essai.
    func testAccessibiliteEnRetard_rameneeAuDeuxiemeEssai() async throws {
        let mt = try monterGroupes()
        await envoyer(mt, vers: 7)
        await attendreQue("premier essai") { mt.actions.ramenees.count == 1 }
        mt.actions.cadresAX[10] = debordante
        let ramenee = ramenee
        await avancer(jusqua: "ramenée") { mt.actions.cadresAX[10] == ramenee }
    }

    /// Une app qui la replace chaque fois l'emporte : deux ajustements au plus.
    func testAppQuiLaReplace_deuxAjustementsAuPlus() async throws {
        let mt = try monterGroupes()
        mt.actions.cadresAX[10] = debordante
        mt.actions.replacees[10] = debordante
        await envoyer(mt, vers: 7)
        await avancer(jusqua: "oubliée") { mt.barres.geste.aAjuster.isEmpty }
        XCTAssertEqual(mt.actions.ramenees.count, BarresController.ajustementsMax)
    }

    /// Fermée avant que son bureau soit affiché : oubliée.
    func testFermeeEnAttente_oubliee() async throws {
        let mt = try monterGroupes()
        await envoyer(mt, vers: 8)
        mt.index.fenetresParBureau[1]?.removeAll { $0.id == 10 }
        afficher(mt, bureauB: 8)
        XCTAssertTrue(mt.barres.geste.aAjuster.isEmpty)
        await attente.avancer(.seconds(1))
        XCTAssertTrue(mt.actions.ramenees.isEmpty)
    }

    /// Renvoyée sur un bureau de son premier écran avant que l'autre soit affiché : oubliée.
    func testRepartieAilleursEnAttente_oubliee() async throws {
        let mt = try monterGroupes()
        await envoyer(mt, vers: 8)
        mt.index.fenetresParBureau[1]?.removeAll { $0.id == 10 }
        mt.index.fenetresParBureau[2, default: []].append(f10)
        afficher(mt, bureauB: 8)
        XCTAssertTrue(mt.barres.geste.aAjuster.isEmpty)
        XCTAssertTrue(mt.actions.ramenees.isEmpty)
    }

    /// Le cas réel : l'index la voit arrivée sur le bureau caché (l'envoi est oublié), puis le bureau s'affiche.
    func testIndexAJour_rameneeQuandSonBureauEstAffiche() async throws {
        let mt = try monterGroupes()
        await envoyer(mt, vers: 8)
        deplacerDansLIndex(mt, f10, de: 1, vers: 8)
        XCTAssertNil(mt.barres.geste.envoyees[10], "envoi oublié : l'index la voit arrivée")
        XCTAssertNotNil(mt.barres.geste.aAjuster[10])
        mt.actions.cadresAX[10] = debordante
        afficher(mt, bureauB: 8)
        await attendreQue("fenêtre ramenée") { mt.actions.cadresAX[10] == ramenee }
    }

    /// Renvoyée sur un autre bureau du même écran avant d'avoir été ramenée : elle y est suivie.
    func testRenvoyeeSurUnAutreBureauDuMemeEcran_suivie() async throws {
        let mt = try monterGroupes()
        await envoyer(mt, vers: 8)
        deplacerDansLIndex(mt, f10, de: 1, vers: 8)
        mt.actions.cadresAX[10] = debordante
        await envoyer(mt, vers: 7)
        await attendreQue("fenêtre ramenée sur le bureau 7") { mt.actions.cadresAX[10] == ramenee }
    }

    /// Une app qui refuse de bouger sa fenêtre : rien n'est réessayé.
    func testAppQuiRefuse_oubliee() async throws {
        let mt = try monterGroupes()
        mt.actions.cadresAX[10] = debordante
        mt.actions.figees = [10]
        await envoyer(mt, vers: 7)
        await avancer(jusqua: "oubliée") { mt.barres.geste.aAjuster.isEmpty }
        XCTAssertEqual(mt.actions.ramenees.count, 1)
        XCTAssertEqual(mt.actions.cadresAX[10], debordante)
    }

    /// Lue sur l'écran A (ramenée là à la main) : jamais tirée sur B, laissée où elle est.
    func testLueSurUnAutreEcran_laisseeOuElleEst() async throws {
        let mt = try monterGroupes()
        let surA = CGRect(x: 50100, y: 100, width: 800, height: 600)
        mt.actions.cadresAX[10] = surA
        await envoyer(mt, vers: 7)
        await avancer(jusqua: "oubliée") { mt.barres.geste.aAjuster.isEmpty }
        XCTAssertEqual(mt.actions.ramenees.count, BarresController.echecsAjustementMax)
        XCTAssertEqual(mt.actions.cadresAX[10], surA)
    }

    /// macOS replace la fenêtre sans le dire à son app, qui la croit encore sur l'écran quitté : sa vraie place
    /// compte, pas celle que donne l'accessibilité.
    func testCrueEncoreSurLEcranQuitte_rameneeDepuisSaVraiePlace() async throws {
        let mt = try monterGroupes()
        mt.actions.cadresAX[10] = debordante
        mt.actions.croyances[10] = CGRect(x: 50100, y: 24, width: 1600, height: 1400)
        await envoyer(mt, vers: 7)
        await attendreQue("fenêtre ramenée") { mt.actions.cadresAX[10] == ramenee }
    }

    /// Au retour, son app la croit déjà où elle doit aller : elle y est ramenée quand même.
    func testCrueDejaASaPlace_rameneeQuandMeme() async throws {
        let mt = try monterGroupes()
        mt.actions.cadresAX[10] = CGRect(x: 60100, y: -330, width: 1600, height: 1000)
        let place = CGRect(x: 60100, y: 24, width: 1600, height: 1000)
        mt.actions.croyances[10] = place
        await envoyer(mt, vers: 7)
        await attendreQue("fenêtre ramenée") { mt.actions.cadresAX[10] == place }
    }

    /// Son app la croit déjà à sa place et refuse de la bouger : deux essais, puis elle est
    /// oubliée où elle est.
    func testCrueDejaASaPlaceEtRefusee_deuxEssais() async throws {
        let mt = try monterGroupes()
        let tropHaut = CGRect(x: 60100, y: -330, width: 1600, height: 1000)
        mt.actions.cadresAX[10] = tropHaut
        mt.actions.croyances[10] = CGRect(x: 60100, y: 24, width: 1600, height: 1000)
        mt.actions.figees = [10]
        await envoyer(mt, vers: 7)
        await avancer(jusqua: "oubliée") { mt.barres.geste.aAjuster.isEmpty }
        XCTAssertEqual(mt.actions.ramenees.count, BarresController.ajustementsMax)
        XCTAssertEqual(mt.actions.cadresAX[10], tropHaut)
    }

    /// Juste après l'envoi, son cadre peut encore être celui de l'écran quitté : l'essai suivant la ramène.
    func testCadrePasEncoreAJour_rameneeAuDeuxiemeEssai() async throws {
        let mt = try monterGroupes()
        mt.actions.cadresAX[10] = CGRect(x: 50100, y: -200, width: 1600, height: 1400)
        await envoyer(mt, vers: 7)
        await attendreQue("premier essai") { mt.actions.ramenees.count == 1 }
        mt.actions.cadresAX[10] = debordante
        let ramenee = ramenee
        await avancer(jusqua: "ramenée") { mt.actions.cadresAX[10] == ramenee }
    }

    /// Écran B absent alors que ses bureaux sont encore lus (écrans en train de changer) : oubliée.
    func testEcranAbsentEnAttente_oubliee() async throws {
        let mt = try monterGroupes()
        await envoyer(mt, vers: 8)
        mt.ecrans.ecrans = [mt.ecranA]
        mt.barres.rafraichir(force: true)
        XCTAssertTrue(mt.barres.geste.aAjuster.isEmpty)
        XCTAssertTrue(mt.actions.ramenees.isEmpty)
    }

    /// Écran B débranché pendant l'attente : macOS a mis ses bureaux sur A, la fenêtre est oubliée.
    func testEcranDebrancheEnAttente_oubliee() async throws {
        let mt = try monterGroupes()
        await envoyer(mt, vers: 8)
        mt.ecrans.ecrans = [mt.ecranA]
        mt.espaces.ecrans = [Fabrique.bureaux("A", [1, 2, 3, 7, 8], actif: 1)]
        mt.barres.rafraichir(force: true)
        XCTAssertTrue(mt.barres.geste.aAjuster.isEmpty)
        XCTAssertTrue(mt.actions.ramenees.isEmpty)
    }
}
