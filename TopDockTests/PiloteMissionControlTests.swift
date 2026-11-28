import XCTest
@testable import TopDock

/// Choix de l'écran dans Mission Control.
final class CibleEcranMCTests: XCTestCase {
    func testDeuxEcrans_seulLeBonNumero() {
        XCTAssertEqual(CibleEcranMC(numero: 2, seul: false).rang(parmi: [1, 2]), 1)
        XCTAssertEqual(CibleEcranMC(numero: 1, seul: false).rang(parmi: [1, 2]), 0)
    }

    func testUnSeulDisplayPourLEcranB_refuse() {
        // Deux écrans branchés, Mission Control n'en montre qu'un : ce n'est pas forcément le bon.
        XCTAssertNil(CibleEcranMC(numero: 2, seul: false).rang(parmi: [1]))
        XCTAssertNil(CibleEcranMC(numero: 2, seul: false).rang(parmi: [nil]))
    }

    func testMainOuUnSeulEcran_lUniqueDisplayConvient() {
        XCTAssertEqual(CibleEcranMC(numero: 1, seul: true).rang(parmi: [nil]), 0)
        XCTAssertEqual(CibleEcranMC(numero: 1, seul: true).rang(parmi: [1, 2]), 0, "plusieurs : le numéro")
        XCTAssertNil(CibleEcranMC(numero: 3, seul: true).rang(parmi: [1, 2]))
    }

    func testNumeroInconnu_ecranIntrouvable() {
        XCTAssertNil(CibleEcranMC(numero: nil, seul: false).rang(parmi: [1, 2]))
    }
}

/// Pilotage de Mission Control sur un arbre factice : une seule action, toujours refermé.
final class PiloteMissionControlTests: XCTestCase {
    /// Pilote sans temps réel : chaque attente laisse seulement tourner les autres tâches ; les délais
    /// se comptent en lectures (`attenteMax` : 50 lectures ; arbre vide : 100 en tout). macOS 27 par
    /// défaut (l'arbre vide peut y être constaté).
    private func pilote(_ arbre: ArbreFactice) -> PiloteMissionControl {
        var pilote = PiloteMissionControl(arbre: arbre)
        pilote.arbreVidePossible = true
        pilote.attenteArbreVide = .seconds(1)
        pilote.pas = .milliseconds(10)
        pilote.attenteMax = .milliseconds(500)
        pilote.attenteResultat = .milliseconds(200)
        pilote.attenteFermeture = .milliseconds(200)
        pilote.attenteOuverture = .milliseconds(100)
        pilote.pause = .milliseconds(30)
        pilote.attendre = { _ in await Task.yield() }
        pilote.dormir = { _ in await Task.yield() }
        return pilote
    }

    private let un = CibleEcranMC(numero: 1, seul: false)

    // MARK: - Écran

    func testEcranAbsent_aucuneActionEtRefermé() async {
        let arbre = ArbreFactice()
        arbre.ecransMontres = [1]
        let erreur = await pilote(arbre).fermer(rang: 0, nombre: 3, CibleEcranMC(numero: 2, seul: false))
        XCTAssertEqual(erreur, .ecranIntrouvable)
        XCTAssertTrue(arbre.retraits.isEmpty)
        XCTAssertFalse(arbre.vraimentOuvert)
    }

    func testDeuxEcrans_laBarreDuBonEstLue() async {
        let arbre = ArbreFactice()
        arbre.ecransMontres = [1, 2]
        let erreur = await pilote(arbre).creer(CibleEcranMC(numero: 2, seul: false))
        XCTAssertNil(erreur)
        XCTAssertEqual(Set(arbre.ecransLus), [1])
    }

    // MARK: - Fermer

    func testFermer_nombreDifferent_aucuneAction() async {
        let arbre = ArbreFactice(bureaux: 4)
        let erreur = await pilote(arbre).fermer(rang: 1, nombre: 3, un)
        XCTAssertEqual(erreur, .bureauIntrouvable)
        XCTAssertTrue(arbre.retraits.isEmpty)
        XCTAssertFalse(arbre.vraimentOuvert)
    }

    func testFermer_actionAbsentePuisPresente_uneSeuleAction() async {
        let arbre = ArbreFactice()
        arbre.lecturesAvantRetrait = 5
        let erreur = await pilote(arbre).fermer(rang: 1, nombre: 3, un)
        XCTAssertNil(erreur)
        XCTAssertEqual(arbre.retraits, [1])
        XCTAssertEqual(arbre.barreBureaux.bureaux?.count, 2)
    }

    func testFermer_erreurPuisBureauDisparu_reussite() async {
        let arbre = ArbreFactice()
        arbre.resultats = [.refusee(-25200)]
        arbre.disparaitSurRefus = true
        let erreur = await pilote(arbre).fermer(rang: 0, nombre: 3, un)
        XCTAssertNil(erreur)
        XCTAssertEqual(arbre.retraits, [0])
    }

    func testFermer_refusSansEffet_erreur() async {
        let arbre = ArbreFactice()
        arbre.resultats = [.refusee(-25200)]
        let erreur = await pilote(arbre).fermer(rang: 0, nombre: 3, un)
        XCTAssertEqual(erreur, .refus(-25200))
        XCTAssertEqual(arbre.retraits, [0], "pas de nouvel essai après un refus")
    }

    func testFermer_refusPassager_puisReussi() async {
        let arbre = ArbreFactice()
        arbre.resultats = [.passagere]
        let erreur = await pilote(arbre).fermer(rang: 2, nombre: 3, un)
        XCTAssertNil(erreur)
        XCTAssertEqual(arbre.retraits, [2, 2])
        XCTAssertEqual(arbre.reussis, 1)
    }

    func testFermer_jamaisDeuxActionsReussies() async {
        let arbre = ArbreFactice()
        arbre.sansEffet = true
        let erreur = await pilote(arbre).fermer(rang: 0, nombre: 3, un)
        XCTAssertNil(erreur, "action faite : les bureaux lus par macOS trancheront")
        XCTAssertEqual(arbre.reussis, 1)
        XCTAssertEqual(arbre.retraits, [0])
    }

    // MARK: - Créer

    func testCreer_appuiAbsentAuDebut_unSeulAppui() async {
        let arbre = ArbreFactice()
        arbre.lecturesAvantAjout = 4
        let erreur = await pilote(arbre).creer(un)
        XCTAssertNil(erreur)
        XCTAssertEqual(arbre.appuis, 1)
        XCTAssertEqual(arbre.barreBureaux.bureaux?.count, 4)
        XCTAssertFalse(arbre.vraimentOuvert)
    }

    func testCreer_refusPassager_puisUnAppuiReussi() async {
        let arbre = ArbreFactice()
        arbre.resultats = [.passagere]
        let erreur = await pilote(arbre).creer(un)
        XCTAssertNil(erreur)
        XCTAssertEqual(arbre.appuis, 2)
        XCTAssertEqual(arbre.reussis, 1)
    }

    func testCreer_listeLenteAJour_pasDeSecondAppui() async {
        let arbre = ArbreFactice()
        arbre.sansEffet = true
        let erreur = await pilote(arbre).creer(un)
        XCTAssertNil(erreur)
        XCTAssertEqual(arbre.appuis, 1)
    }

    func testCreer_refus_erreur() async {
        let arbre = ArbreFactice()
        arbre.resultats = [.refusee(-25205)]
        let erreur = await pilote(arbre).creer(un)
        XCTAssertEqual(erreur, .refus(-25205))
        XCTAssertFalse(arbre.vraimentOuvert)
    }

    func testCreer_sansBoutonAjout_erreur() async {
        let arbre = ArbreFactice()
        arbre.barreBureaux = BarreBureauxMC(ajout: [], bureaux: [[], []])
        let erreur = await pilote(arbre).creer(un)
        XCTAssertEqual(erreur, .boutonIntrouvable)
        XCTAssertEqual(arbre.appuis, 0)
    }

    // MARK: - Arbre vide (macOS 27)

    func testArbreVide_indisponibleEtRefermé() async {
        let arbre = ArbreFactice()
        // Groupe `mc` affiché, sans aucun `mc.display`.
        arbre.ecransMontres = []
        let erreur = await pilote(arbre).creer(un)
        XCTAssertEqual(erreur, .indisponible)
        XCTAssertEqual(arbre.appuis, 0)
        XCTAssertEqual(arbre.bascules, 2, "ouvert puis refermé")
        XCTAssertFalse(arbre.vraimentOuvert)
    }

    func testArbreVide_fermer_indisponible() async {
        let arbre = ArbreFactice()
        arbre.ecransMontres = []
        let erreur = await pilote(arbre).fermer(rang: 1, nombre: 3, un)
        XCTAssertEqual(erreur, .indisponible)
        XCTAssertTrue(arbre.retraits.isEmpty)
        XCTAssertFalse(arbre.vraimentOuvert)
    }

    func testAutreEcranSeulement_pasIndisponible() async {
        // Mission Control montre des écrans, pas le bon : la voie existe, l'écran manque.
        let arbre = ArbreFactice()
        arbre.ecransMontres = [1]
        let erreur = await pilote(arbre).creer(CibleEcranMC(numero: 2, seul: false))
        XCTAssertEqual(erreur, .ecranIntrouvable)
    }

    func testArbreVidePuisEcrans_reussite() async {
        // Groupe vide au-delà du premier délai (50 lectures), puis rempli : l'attente prolongée suffit.
        let arbre = ArbreFactice()
        arbre.lecturesSansEcran = 70
        let erreur = await pilote(arbre).creer(un)
        XCTAssertNil(erreur)
        XCTAssertEqual(arbre.appuis, 1)
        XCTAssertFalse(arbre.vraimentOuvert)
    }

    func testArbreVide_avantMacOS27_echecPassager() async {
        let arbre = ArbreFactice()
        arbre.ecransMontres = []
        var pilote = pilote(arbre)
        pilote.arbreVidePossible = false
        let erreur = await pilote.creer(un)
        XCTAssertEqual(erreur, .missionControlMuet)
        XCTAssertFalse(arbre.vraimentOuvert)
    }

    func testRefermeParLUtilisateurPendantLeSondage_pasIndisponible() async {
        let arbre = ArbreFactice()
        arbre.ecransMontres = []
        arbre.fermeParLUtilisateurApres = 5
        let erreur = await pilote(arbre).creer(un)
        XCTAssertNotEqual(erreur, .indisponible)
        XCTAssertNotNil(erreur)
        XCTAssertFalse(arbre.vraimentOuvert)
    }

    // MARK: - Toujours refermé

    func testArbreAbsent_refermeQuandMeme() async {
        let arbre = ArbreFactice()
        arbre.arbreVisible = false
        let erreur = await pilote(arbre).creer(un)
        XCTAssertEqual(erreur, .missionControlMuet)
        XCTAssertEqual(arbre.bascules, 2, "ouvert puis refermé")
        XCTAssertFalse(arbre.vraimentOuvert)
    }

    func testOuvertureTardive_refermee() async {
        let arbre = ArbreFactice()
        // Montré seulement après toutes les lectures du sondage.
        arbre.retardOuverture = 60
        let erreur = await pilote(arbre).creer(un)
        XCTAssertEqual(erreur, .missionControlMuet)
        XCTAssertFalse(arbre.vraimentOuvert)
        XCTAssertEqual(arbre.bascules, 2)
    }

    func testAnnulation_refermeQuandMeme() async {
        let arbre = ArbreFactice()
        arbre.lecturesAvantAjout = 100_000
        var pilote = pilote(arbre)
        // Sondage bien plus long que la boucle du test : sous charge, il ne finit jamais avant l'annulation.
        pilote.attenteMax = .seconds(1000)
        let cible = un
        let tache = Task { [pilote] in await pilote.creer(cible) }
        while arbre.ecransLus.count < 3 {
            await Task.yield()
        }
        tache.cancel()
        let erreur = await tache.value
        XCTAssertEqual(erreur, .annulee)
        XCTAssertFalse(arbre.vraimentOuvert)
    }

    func testAnnuleAvantLeDepart_missionControlPasOuvert() async {
        let arbre = ArbreFactice()
        let pilote = pilote(arbre)
        let cible = un
        let tache = Task { [pilote] in
            withUnsafeCurrentTask { $0?.cancel() }
            return await pilote.creer(cible)
        }
        let erreur = await tache.value
        XCTAssertEqual(erreur, .annulee)
        XCTAssertEqual(arbre.bascules, 0)
    }

    func testDejaOuvert_resteOuvert() async {
        let arbre = ArbreFactice(ouvert: true)
        let erreur = await pilote(arbre).creer(un)
        XCTAssertNil(erreur)
        XCTAssertEqual(arbre.bascules, 0)
        XCTAssertTrue(arbre.vraimentOuvert)
    }

    func testAnnulationPendantLaFermeture_lecturesBornees() async {
        let arbre = ArbreFactice()
        arbre.refuseFermeture = true
        let pilote = pilote(arbre)
        let cible = un
        let tache = Task { [pilote] in await pilote.creer(cible) }
        while arbre.bascules < 2 {
            await Task.yield()
        }
        tache.cancel()
        _ = await tache.value
        XCTAssertEqual(arbre.bascules, 3, "ouverture puis deux essais de fermeture, pas plus")
        // Deux lectures par vérification (fenêtres du Dock, puis arbre) : 2 × (20 + 20 + 3) au plus,
        // plus le sondage et le dernier essai.
        XCTAssertLessThan(arbre.lecturesOuvert, 200, "jamais de boucle active")
    }
}

/// Constat d'indisponibilité gardé en mémoire (les réglages de l'app dans la vraie).
final class MemoireFactice: @unchecked Sendable {
    var valeur: String?
    var version = "Version 27.0.1 (Build 26A434)"
    /// Constat de l'ancienne règle (clé v1).
    var ancien: String?

    var memoire: MemoireVoieBureaux {
        MemoireVoieBureaux(
            lire: { self.valeur },
            ecrire: { self.valeur = $0 },
            version: version,
            effacerAnciens: { self.ancien = nil }
        )
    }
}

/// Disponibilité de la voie, constatée à la première tentative et gardée pour cette version de macOS.
@MainActor
final class GestionMissionControlTests: XCTestCase {
    private let stockage = MemoireFactice()

    private func gestion(_ arbre: ArbreFactice) -> GestionMissionControl {
        let gestion = GestionMissionControl(arbre: arbre, memoire: stockage.memoire)
        gestion.autorisation = { true }
        gestion.pilote.arbreVidePossible = true
        gestion.pilote.attenteArbreVide = .milliseconds(300)
        gestion.pilote.pas = .milliseconds(10)
        gestion.pilote.attenteMax = .milliseconds(200)
        gestion.pilote.attenteResultat = .milliseconds(100)
        gestion.pilote.attenteFermeture = .milliseconds(100)
        gestion.pilote.attenteOuverture = .milliseconds(50)
        gestion.pilote.pause = .milliseconds(20)
        gestion.pilote.attendre = { _ in await Task.yield() }
        gestion.pilote.dormir = { _ in await Task.yield() }
        return gestion
    }

    private func creer(_ gestion: GestionMissionControl) async -> ErreurBureaux? {
        do throws(ErreurBureaux) {
            try await gestion.creer(ecran: "Main")
            return nil
        } catch {
            return error
        }
    }

    private func fermer(_ gestion: GestionMissionControl) async -> ErreurBureaux? {
        do throws(ErreurBureaux) {
            try await gestion.fermer(rang: 1, nombre: 3, ecran: "Main")
            return nil
        } catch {
            return error
        }
    }

    func testArbreVide_indisponiblePuisPlusDEssai() async {
        let arbre = ArbreFactice()
        arbre.ecransMontres = []
        let gestion = gestion(arbre)
        XCTAssertEqual(gestion.voie, .inconnue)
        let premiere = await creer(gestion)
        XCTAssertEqual(premiere, .indisponible)
        XCTAssertEqual(gestion.voie, .indisponible)
        XCTAssertFalse(arbre.vraimentOuvert)
        let bascules = arbre.bascules
        let fermeture = await fermer(gestion)
        XCTAssertEqual(fermeture, .indisponible)
        XCTAssertEqual(arbre.bascules, bascules, "Mission Control n'est plus ouvert de la session")
        XCTAssertEqual(stockage.valeur, stockage.version, "constat gardé pour cette version de macOS")
    }

    func testConstatGarde_memeVersion_indisponibleSansOuvrir() async {
        stockage.valeur = stockage.version
        let arbre = ArbreFactice()
        let gestion = gestion(arbre)
        XCTAssertEqual(gestion.voie, .indisponible)
        let resultat = await creer(gestion)
        XCTAssertEqual(resultat, .indisponible)
        XCTAssertEqual(arbre.bascules, 0)
    }

    func testMemoireAucune_essaiReelToujoursVrai() async {
        // `TopDock --essai-bureaux` : rien n'est lu ni écrit, chaque essai repasse par Mission Control.
        let arbre = ArbreFactice()
        arbre.ecransMontres = []
        let essai = GestionMissionControl(arbre: arbre, memoire: .aucune)
        essai.autorisation = { true }
        essai.pilote = gestion(arbre).pilote
        XCTAssertEqual(essai.voie, .inconnue)
        do throws(ErreurBureaux) {
            try await essai.creer(ecran: "Main")
            XCTFail("arbre vide : échec attendu")
        } catch {
            XCTAssertEqual(error, .indisponible)
        }
        XCTAssertEqual(GestionMissionControl(arbre: arbre, memoire: .aucune).voie, .inconnue)
        XCTAssertNil(stockage.valeur)
    }

    func testConstatDeLAncienneRegle_effaceEtIgnore() {
        // Constat v1 tiré sur ce build alors que WindowManager montrait l'arbre : faux, effacé.
        stockage.ancien = stockage.version
        let gestion = gestion(ArbreFactice())
        XCTAssertEqual(gestion.voie, .inconnue)
        XCTAssertNil(stockage.ancien)
        XCTAssertNotEqual(MemoireVoieBureaux.cle, "bureauxIndisponiblesSurMacOS")
        XCTAssertEqual(MemoireVoieBureaux.anciennesCles, ["bureauxIndisponiblesSurMacOS"])
    }

    func testConstatDUneAutreVersion_oublie() {
        stockage.valeur = "Version 27.0 (Build 26A100)"
        let gestion = gestion(ArbreFactice())
        XCTAssertEqual(gestion.voie, .inconnue, "macOS mis à jour : on réessaiera")
        XCTAssertNil(stockage.valeur)
    }

    func testReessayer_oublieLeConstat() async {
        stockage.valeur = stockage.version
        let arbre = ArbreFactice()
        let gestion = gestion(arbre)
        gestion.reessayer()
        XCTAssertEqual(gestion.voie, .inconnue)
        XCTAssertNil(stockage.valeur)
        let resultat = await creer(gestion)
        XCTAssertNil(resultat)
        XCTAssertEqual(gestion.voie, .disponible)
    }

    func testDisponiblePuisArbreVide_resteDisponible() async {
        let arbre = ArbreFactice()
        let gestion = gestion(arbre)
        let reussite = await creer(gestion)
        XCTAssertNil(reussite)
        arbre.ecransMontres = []
        let resultat = await creer(gestion)
        XCTAssertEqual(resultat, .missionControlMuet, "un arbre vide après une réussite est passager")
        XCTAssertEqual(gestion.voie, .disponible)
        XCTAssertNil(stockage.valeur)
    }

    func testReussite_disponible() async {
        let gestion = gestion(ArbreFactice())
        let resultat = await creer(gestion)
        XCTAssertNil(resultat)
        XCTAssertEqual(gestion.voie, .disponible)
    }

    func testEchecPassager_voieInchangee() async {
        let arbre = ArbreFactice()
        arbre.arbreVisible = false
        let gestion = gestion(arbre)
        let resultat = await creer(gestion)
        XCTAssertEqual(resultat, .missionControlMuet)
        XCTAssertEqual(gestion.voie, .inconnue, "on réessaiera")
    }

    func testSansAccessibilite_rienNestOuvert() async {
        let arbre = ArbreFactice()
        let gestion = gestion(arbre)
        gestion.autorisation = { false }
        let resultat = await creer(gestion)
        XCTAssertEqual(resultat, .sansAccessibilite)
        XCTAssertEqual(arbre.bascules, 0)
        XCTAssertEqual(gestion.voie, .inconnue)
    }
}
