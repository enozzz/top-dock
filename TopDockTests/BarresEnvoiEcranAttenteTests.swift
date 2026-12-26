import XCTest
@testable import TopDock

/// Attente d'une fenêtre envoyée sur un autre écran : essais espacés, survols, affichages brefs, barres
/// masquées, renvois, écrans instables.
final class BarresEnvoiEcranAttenteTests: BancEnvoiEcran {
    /// Bureau affiché un instant, plusieurs fois : ses échecs repartent de zéro à chaque affichage, il ne fait
    /// pas renoncer.
    func testAffichagesBrefs_neFontPasRenoncer() async throws {
        let mt = try monterGroupes()
        await envoyer(mt, vers: 8)
        for passage in 1 ... BarresController.echecsAjustementMax + 1 {
            afficher(mt, bureauB: 8)
            await attendreQue("essai \(passage) fini") { mt.barres.geste.aAjuster[10]?.enCours == false }
            afficher(mt, bureauB: 7)
        }
        XCTAssertEqual(mt.actions.ramenees.count, BarresController.echecsAjustementMax + 1)
        XCTAssertNotNil(mt.barres.geste.aAjuster[10], "toujours en attente")
        mt.actions.cadresAX[10] = debordante
        afficher(mt, bureauB: 8)
        await attendreQue("fenêtre ramenée") { mt.actions.cadresAX[10] == ramenee }
    }

    /// Bureau quitté pendant l'essai (clic sur un autre bureau) : le compte repart, et l'affichage suivant
    /// essaie aussitôt, sans attendre de relecture.
    func testBureauQuittePendantLEssai_essaiAuProchainAffichage() async throws {
        let mt = try monterGroupes()
        await envoyer(mt, vers: 8)
        mt.actions.retenirRamener = true
        afficher(mt, bureauB: 8)
        await attendreQue("essai lancé") { mt.actions.ramenees.count == 1 }
        afficher(mt, bureauB: 7)
        mt.actions.retenirRamener = false
        mt.actions.relacherRamener()
        await attendreQue("essai fini") { mt.barres.geste.aAjuster[10]?.relecture != nil }
        XCTAssertEqual(mt.barres.geste.aAjuster[10]?.echecs, 1)
        await avancer(jusqua: "compte remis à zéro") {
            mt.barres.geste.aAjuster[10]?.relecture == nil && mt.barres.geste.aAjuster[10]?.echecs == 0
        }
        mt.actions.cadresAX[10] = debordante
        afficher(mt, bureauB: 8)
        await attendreQue("ramenée sans attendre") { mt.actions.cadresAX[10] == ramenee }
        XCTAssertEqual(mt.actions.ramenees.count, 2)
    }

    /// Après un essai, les `rafraichir` qui suivent ne relancent rien avant la relecture.
    func testEssaisEspaces_malgreLesRafraichissements() async throws {
        let mt = try monterGroupes()
        await envoyer(mt, vers: 7)
        await attendreQue("premier essai fini") { mt.barres.geste.aAjuster[10]?.relecture != nil }
        let avant = mt.actions.ramenees.count
        for _ in 1 ... 4 {
            mt.barres.rafraichir(force: true)
            await Task.yield()
        }
        XCTAssertEqual(mt.actions.ramenees.count, avant)
        await avancer(jusqua: "essai suivant") { mt.actions.ramenees.count == avant + 1 }
    }

    /// Barres masquées (pause, veille) pendant une relecture, qui est annulée : l'essai repart au retour.
    func testMasqueesPendantUneRelecture_essaiAuRetour() async throws {
        let mt = try monterGroupes()
        await envoyer(mt, vers: 7)
        await attendreQue("premier essai fini") { mt.barres.geste.aAjuster[10]?.relecture != nil }
        mt.barres.masquer()
        mt.actions.cadresAX[10] = debordante
        mt.barres.afficher()
        await attendreQue("ramenée au retour") { mt.actions.cadresAX[10] == ramenee }
    }

    /// Renvoyée sur l'autre écran pendant un essai : le résultat de l'ancienne attente est ignoré.
    func testRenvoyeePendantUnEssai_ancienResultatIgnore() async throws {
        let mt = try monterGroupes()
        mt.actions.cadresAX[10] = debordante
        mt.actions.retenirRamener = true
        await envoyer(mt, vers: 7)
        await attendreQue("essai lancé") { mt.actions.ramenees.count == 1 }
        deplacerDansLIndex(mt, f10, de: 1, vers: 7)
        await envoyer(mt, vers: 2)
        let nouvelle = try XCTUnwrap(mt.barres.geste.aAjuster[10])
        XCTAssertEqual(nouvelle.ecran, "A")
        mt.actions.retenirRamener = false
        mt.actions.relacherRamener()
        let ramenee = ramenee
        await attendreQue("ancien essai fini") { mt.actions.cadresAX[10] == ramenee }
        await Task.yield()
        XCTAssertEqual(mt.barres.geste.aAjuster[10], nouvelle, "nouvelle attente intacte")
    }

    /// Écrans en train de changer : rien n'est essayé avant qu'ils soient stables.
    func testEcransInstables_essaiUneFoisStables() async throws {
        let mt = try monterGroupes()
        mt.actions.cadresAX[10] = debordante
        mt.barres.ecransInstables = true
        await envoyer(mt, vers: 7)
        XCTAssertTrue(mt.actions.ramenees.isEmpty)
        mt.barres.ecransInstables = false
        mt.barres.rafraichir(force: true)
        await attendreQue("ramenée") { mt.actions.cadresAX[10] == ramenee }
    }

    /// Une app qui ne répond jamais : douze essais en tout, quels que soient les affichages.
    func testAppQuiNeRepondJamais_douzeEssaisAuPlus() async throws {
        let mt = try monterGroupes()
        await envoyer(mt, vers: 8)
        for _ in 1 ... 6 {
            guard mt.barres.geste.aAjuster[10] != nil else { break }
            afficher(mt, bureauB: 8)
            await avancer(jusqua: "trois essais ou abandon") {
                guard let attente = mt.barres.geste.aAjuster[10] else { return true }
                return attente.echecs >= BarresController.echecsAjustementMax - 1 && !attente.enCours
            }
            afficher(mt, bureauB: 7)
        }
        XCTAssertNil(mt.barres.geste.aAjuster[10])
        XCTAssertEqual(mt.actions.ramenees.count, BarresController.essaisAjustementMax)
    }

    /// Bureau montré par un survol : rien n'est essayé ; resté dessus à la fin du survol (clic), elle est
    /// ramenée.
    func testBureauMontreParUnSurvol_essaiApresLeSurvol() async throws {
        let mt = try monterGroupes()
        await envoyer(mt, vers: 8)
        mt.actions.cadresAX[10] = debordante
        mt.barres.survol = .init(origine: 7, ecran: "B", vu: 8)
        XCTAssertTrue(mt.barres.montreParUnSurvol(8, ecran: "B"))
        XCTAssertFalse(mt.barres.montreParUnSurvol(7, ecran: "B"), "bureau de départ : affiché pour de bon")
        XCTAssertFalse(mt.barres.montreParUnSurvol(2, ecran: "A"), "autre écran")
        afficher(mt, bureauB: 8)
        for _ in 1 ... 5 {
            await Task.yield()
        }
        XCTAssertTrue(mt.actions.ramenees.isEmpty, "survol : rien n'est essayé")
        mt.barres.survol = nil
        let ramenee = ramenee
        await avancer(jusqua: "ramenée après le survol") { mt.actions.cadresAX[10] == ramenee }
    }

    /// Sortie du survol : macOS montre encore le bureau survolé un instant, le retour au départ demandé
    /// l'emporte, rien n'est essayé.
    func testSortieDuSurvol_rienNEstEssaye() async throws {
        let mt = try monterGroupes()
        await envoyer(mt, vers: 8)
        mt.actions.cadresAX[10] = debordante
        let survol = BarresController.Survol(origine: 7, ecran: "B", vu: 8)
        mt.barres.survol = survol
        afficher(mt, bureauB: 8)
        mt.barres.terminerSortie(survol)
        mt.barres.rafraichir(force: true)
        for _ in 1 ... 5 {
            await Task.yield()
        }
        XCTAssertTrue(mt.actions.ramenees.isEmpty, "les rafraichir juste après la sortie attendent")
        // Relecture passée, macOS montre encore le bureau 8 : le retour au bureau 7 demandé l'emporte (sans
        // avancer l'horloge factice : la demande se compte à l'heure réelle).
        mt.barres.geste.aAjuster[10]?.relecture = nil
        mt.barres.ajusterEnvoyees(espaces: mt.espaces.lire())
        for _ in 1 ... 5 {
            await Task.yield()
        }
        XCTAssertTrue(mt.actions.ramenees.isEmpty, "retour au bureau 7 demandé")
        XCTAssertNotNil(mt.barres.geste.aAjuster[10])
    }

    /// Visite d'un autre écran depuis la barre : son bureau montré ne compte pas non plus.
    func testVisiteDUnAutreEcran_pasEssayee() throws {
        let mt = try monterGroupes()
        mt.barres.visiteAutreEcran = .init(source: "A", ecran: "B", origine: 7, vu: 8)
        XCTAssertTrue(mt.barres.montreParUnSurvol(8, ecran: "B"))
        XCTAssertFalse(mt.barres.montreParUnSurvol(7, ecran: "B"))
        mt.barres.visiteAutreEcran = nil
        mt.barres.visiteApercu = (ecran: "B", origine: 7)
        XCTAssertTrue(mt.barres.montreParUnSurvol(8, ecran: "B"))
    }
}
