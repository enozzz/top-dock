import XCTest
@testable import TopDock

/// Lecture de l'arbre de Mission Control dans deux processus : WindowManager d'abord (macOS 27), le
/// Dock en repli (avant), d'après un relevé réel sur macOS 27.
final class ArbreMissionControlTests: XCTestCase {
    /// macOS 27.0.1 : écran principal 3 (4 bureaux) puis écran 2 (2 bureaux) sous WindowManager, groupe
    /// `mc` du Dock vide.
    private func macOS27() -> AccesMCFactice {
        AccesMCFactice(windowManager: [
            NoeudMC.display(ecran: 3, bureaux: 4),
            NoeudMC.display(ecran: 2, bureaux: 2),
        ])
    }

    private let bureau = [kAXPressAction, ArbreMissionControlAX.actionRetrait]

    func testMacOS27_ecransSousWindowManager_dockVide() {
        let acces = macOS27()
        let arbre = ArbreMissionControlLu(acces: acces)
        XCTAssertNil(arbre.ecrans(), "fermé : aucun processus ne montre Mission Control")
        acces.basculer()
        XCTAssertEqual(arbre.ecrans(), [3, 2])
        XCTAssertEqual(arbre.source, .windowManager)
        XCTAssertEqual(arbre.barre(ecran: 1), BarreBureauxMC(ajout: [kAXPressAction], bureaux: [bureau, bureau]))
        XCTAssertEqual(arbre.barre(ecran: 0)?.bureaux?.count, 4)
        XCTAssertNil(arbre.barre(ecran: 2))
    }

    /// La source se lit sans attendre une lecture lente de l'arbre en cours sur un autre fil.
    func testSource_lueSansAttendreUneLectureEnCours() {
        let acces = macOS27()
        let arbre = ArbreMissionControlLu(acces: acces)
        acces.basculer()
        _ = arbre.ecrans()
        let entree = DispatchSemaphore(value: 0)
        let reprise = DispatchSemaphore(value: 0)
        acces.pendantEnfants = {
            entree.signal()
            reprise.wait()
        }
        let lecture = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            _ = arbre.ecrans()
            lecture.signal()
        }
        XCTAssertEqual(entree.wait(timeout: .now() + 2), .success)
        let lue = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            _ = arbre.source
            lue.signal()
        }
        XCTAssertEqual(lue.wait(timeout: .now() + 0.5), .success, "source lue pendant la lecture")
        acces.pendantEnfants = nil
        reprise.signal()
        XCTAssertEqual(lecture.wait(timeout: .now() + 2), .success)
        XCTAssertEqual(arbre.source, .windowManager)
    }

    func testAvantMacOS27_ecransDansLeDock() {
        let acces = AccesMCFactice(dock: [NoeudMC.display(ecran: 1, bureaux: 3)])
        acces.autresWindowManager = [NoeudMC("stage.manager")]
        let arbre = ArbreMissionControlLu(acces: acces)
        XCTAssertNil(arbre.ecrans())
        acces.basculer()
        XCTAssertEqual(arbre.ecrans(), [1])
        XCTAssertEqual(arbre.source, .dock)
        XCTAssertEqual(arbre.barre(ecran: 0)?.bureaux?.count, 3)
    }

    func testFerme_windowManagerAvecDAutresEnfants_rienDOuvert() {
        let acces = macOS27()
        acces.autresWindowManager = [NoeudMC("stage.manager"), NoeudMC(nil)]
        XCTAssertNil(ArbreMissionControlLu(acces: acces).ecrans())
    }

    func testDeuxProcessusVides_arbreVide() {
        // Seul cas d'un arbre vide (constat possible) : le groupe `mc` du Dock lu sans écran, et aucun
        // `mc.display` sous WindowManager.
        let acces = AccesMCFactice()
        acces.basculer()
        let arbre = ArbreMissionControlLu(acces: acces)
        XCTAssertEqual(arbre.ecrans(), [])
        XCTAssertNil(arbre.source)
        acces.basculer()
        XCTAssertNil(arbre.ecrans(), "groupe gardé, retiré du Dock (il répond encore, vide) : fermé")
    }

    func testRetirer_AXRemoveDesktopSurLeBonBouton() {
        let acces = macOS27()
        acces.basculer()
        let arbre = ArbreMissionControlLu(acces: acces)
        _ = arbre.ecrans()
        _ = arbre.barre(ecran: 0)
        let vise = acces.ecransWindowManager[0].liste?.enfants[2]
        XCTAssertEqual(arbre.retirer(bureau: 2, ecran: 0), .reussie)
        XCTAssertEqual(acces.actionsFaites.count, 1)
        XCTAssertTrue(acces.actionsFaites.first?.0 === vise)
        XCTAssertEqual(acces.actionsFaites.first?.1, "AXRemoveDesktop")
        XCTAssertEqual(acces.ecransWindowManager[0].liste?.enfants.count, 3)
        XCTAssertEqual(acces.ecransWindowManager[1].liste?.enfants.count, 2, "l'autre écran n'a pas changé")
    }

    func testAjout_AXPressSurMcSpacesAddDeLEcran() {
        let acces = macOS27()
        acces.basculer()
        let arbre = ArbreMissionControlLu(acces: acces)
        _ = arbre.ecrans()
        _ = arbre.barre(ecran: 1)
        XCTAssertEqual(arbre.appuyerAjout(ecran: 1), .reussie)
        XCTAssertTrue(acces.actionsFaites.first?.0 === acces.ecransWindowManager[1].ajout)
        XCTAssertEqual(acces.actionsFaites.first?.1, kAXPressAction)
        XCTAssertEqual(arbre.appuyerAjout(ecran: 0), .passagere, "barre de cet écran pas encore lue : rien")
        XCTAssertEqual(acces.actionsFaites.count, 1)
    }

    func testApplicationsGardees_puisCherchéesDeNouveauApresUneRelance() {
        let acces = macOS27()
        acces.basculer()
        let arbre = ArbreMissionControlLu(acces: acces)
        for _ in 0 ..< 5 {
            XCTAssertEqual(arbre.ecrans(), [3, 2])
        }
        XCTAssertEqual(acces.resolutions(.windowManager), 1, "pid gardé")
        XCTAssertEqual(acces.resolutions(.dock), 0, "WindowManager suffit : le Dock n'est pas lu")
        acces.relancer(.windowManager)
        XCTAssertEqual(arbre.ecrans(), [3, 2], "nouveau processus trouvé dans la même lecture")
        XCTAssertEqual(acces.resolutions(.windowManager), 2)
    }

    func testWindowManagerMuet_inconnuPasLeGroupeVideDuDock() {
        let acces = macOS27()
        acces.basculer()
        acces.windowManagerMuet = true
        let arbre = ArbreMissionControlLu(acces: acces)
        XCTAssertNil(arbre.ecrans(), "WindowManager sans réponse : on ne sait pas, jamais un arbre vide")
        XCTAssertEqual(acces.resolutions(.windowManager), 1, "cherché de nouveau une fois")
        acces.windowManagerMuet = false
        XCTAssertEqual(arbre.ecrans(), [3, 2])
    }

    func testBarreGardee_sansRelireLesIdentifiants() {
        let acces = macOS27()
        acces.basculer()
        let arbre = ArbreMissionControlLu(acces: acces)
        _ = arbre.ecrans()
        _ = arbre.barre(ecran: 0)
        let avant = acces.identifiantsLus
        XCTAssertEqual(arbre.barre(ecran: 0)?.bureaux?.count, 4)
        XCTAssertEqual(acces.identifiantsLus, avant, "mc.spaces, la liste et l'ajout gardés")
        XCTAssertEqual(arbre.appuyerAjout(ecran: 0), .reussie)
        XCTAssertEqual(arbre.barre(ecran: 0)?.bureaux?.count, 5, "liste gardée, relue à jour")
    }

    func testBarreGardee_displayRemplace_chercheDeNouveau() {
        let acces = macOS27()
        acces.basculer()
        let arbre = ArbreMissionControlLu(acces: acces)
        _ = arbre.ecrans()
        _ = arbre.barre(ecran: 0)
        acces.ecransWindowManager = [NoeudMC.display(ecran: 3, bureaux: 6), NoeudMC.display(ecran: 2, bureaux: 2)]
        _ = arbre.ecrans()
        XCTAssertEqual(arbre.barre(ecran: 0)?.bureaux?.count, 6)
    }

    func testMcSpacesCherche_enPartantDeLaFin() {
        let acces = macOS27()
        acces.basculer()
        let arbre = ArbreMissionControlLu(acces: acces)
        _ = arbre.ecrans()
        let avant = acces.identifiantsLus
        _ = arbre.barre(ecran: 0)
        // mc.spaces (dernier enfant du display : un seul identifiant, pas les vignettes), puis
        // mc.spaces.add (2 : la liste vient avant) et mc.spaces.list (1).
        XCTAssertEqual(acces.identifiantsLus - avant, 4)
    }

    // MARK: - Pilotage complet

    private func pilote(_ acces: AccesMCFactice) -> PiloteMissionControl {
        pilote(ArbreMissionControlLu(acces: acces))
    }

    private func pilote(_ arbre: ArbreMissionControl) -> PiloteMissionControl {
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

    func testMacOS27_creerSurLEcran2_unSeulAppuiEtRefermé() async {
        let acces = macOS27()
        let erreur = await pilote(acces).creer(CibleEcranMC(numero: 2, seul: false))
        XCTAssertNil(erreur, "Dock vide mais WindowManager plein : pas d'indisponibilité")
        XCTAssertEqual(acces.actionsFaites.count, 1)
        XCTAssertEqual(acces.ecransWindowManager[1].liste?.enfants.count, 3)
        XCTAssertEqual(acces.ecransWindowManager[0].liste?.enfants.count, 4)
        XCTAssertFalse(acces.vraimentOuvert)
        XCTAssertEqual(acces.bascules, 2)
    }

    func testMacOS27_fermerSurLEcranPrincipal() async {
        let acces = macOS27()
        let erreur = await pilote(acces).fermer(rang: 1, nombre: 4, CibleEcranMC(numero: 3, seul: false))
        XCTAssertNil(erreur)
        XCTAssertEqual(acces.actionsFaites.map(\.1), ["AXRemoveDesktop"])
        XCTAssertEqual(acces.ecransWindowManager[0].liste?.enfants.count, 3)
        XCTAssertFalse(acces.vraimentOuvert)
    }

    func testMacOS27_nombreDifferent_aucuneAction() async {
        let acces = macOS27()
        let erreur = await pilote(acces).fermer(rang: 1, nombre: 3, CibleEcranMC(numero: 3, seul: false))
        XCTAssertEqual(erreur, .bureauIntrouvable)
        XCTAssertTrue(acces.actionsFaites.isEmpty)
        XCTAssertFalse(acces.vraimentOuvert)
    }

    func testMacOS27_ecranInconnu_aucuneAction() async {
        let acces = macOS27()
        let erreur = await pilote(acces).creer(CibleEcranMC(numero: 1, seul: false))
        XCTAssertEqual(erreur, .ecranIntrouvable)
        XCTAssertTrue(acces.actionsFaites.isEmpty)
        XCTAssertFalse(acces.vraimentOuvert)
    }

    func testDeuxProcessusVides_indisponibleEtRefermé() async {
        let acces = AccesMCFactice()
        let erreur = await pilote(acces).creer(CibleEcranMC(numero: 3, seul: true))
        XCTAssertEqual(erreur, .indisponible)
        XCTAssertTrue(acces.actionsFaites.isEmpty)
        XCTAssertFalse(acces.vraimentOuvert)
    }

    @MainActor
    func testGestion_macOS27_disponibleEtSourceWindowManager() async {
        // Un seul écran : « Main » vaut l'unique `mc.display`, quel que soit l'écran principal du Mac.
        let acces = AccesMCFactice(windowManager: [NoeudMC.display(ecran: 3, bureaux: 4)])
        let stockage = MemoireFactice()
        let arbre = ArbreMissionControlLu(acces: acces)
        let gestion = GestionMissionControl(arbre: arbre, memoire: stockage.memoire)
        gestion.autorisation = { true }
        gestion.pilote = pilote(arbre)
        XCTAssertNil(gestion.sourceArbre)
        do throws(ErreurBureaux) {
            try await gestion.creer(ecran: "Main")
        } catch {
            XCTFail("création attendue : \(error)")
        }
        XCTAssertEqual(gestion.voie, .disponible, "jamais de constat d'indisponibilité")
        XCTAssertEqual(gestion.sourceArbre, .windowManager)
        XCTAssertNil(stockage.valeur)
        XCTAssertFalse(acces.vraimentOuvert)
    }

    func testWindowManagerMuet_jamaisIndisponible() async {
        let acces = macOS27()
        acces.windowManagerMuet = true
        let erreur = await pilote(acces).creer(CibleEcranMC(numero: 3, seul: true))
        XCTAssertEqual(erreur, .missionControlMuet, "échec passager, pas de constat")
        XCTAssertTrue(acces.actionsFaites.isEmpty)
        XCTAssertFalse(acces.vraimentOuvert)
    }

    func testArbreQuiDisparaitEnRetard_uneSeuleBasculeDeFermeture() async {
        // attenteFermeture : 20 lectures ; l'arbre reste 10 puis 30 lectures (attente prolongée une fois).
        for retard in [10, 30] {
            let acces = macOS27()
            acces.lecturesApresFermeture = retard
            let erreur = await pilote(acces).creer(CibleEcranMC(numero: 2, seul: false))
            XCTAssertNil(erreur)
            XCTAssertEqual(acces.bascules, 2, "ouverture et une seule fermeture (retard \(retard))")
            XCTAssertFalse(acces.vraimentOuvert)
        }
    }

    @MainActor
    func testGestion_windowManagerMuet_voieInconnue() async {
        let acces = macOS27()
        acces.windowManagerMuet = true
        let stockage = MemoireFactice()
        let arbre = ArbreMissionControlLu(acces: acces)
        let gestion = GestionMissionControl(arbre: arbre, memoire: stockage.memoire)
        gestion.autorisation = { true }
        gestion.pilote = pilote(arbre)
        do throws(ErreurBureaux) {
            try await gestion.creer(ecran: "Main")
            XCTFail("échec attendu")
        } catch {
            XCTAssertEqual(error, .missionControlMuet)
        }
        XCTAssertEqual(gestion.voie, .inconnue)
        XCTAssertNil(stockage.valeur)
    }
}
