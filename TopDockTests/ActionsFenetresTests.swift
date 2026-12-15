import Foundation
import XCTest
@testable import TopDock

/// Actions d'accessibilité (premier plan, fermeture, masquage, fin) : hors du fil principal, dans l'ordre.
@MainActor
final class ActionsFenetresTests: XCTestCase {
    func testFenetreDeTopDockMiseDevant_compteCommeDemande() {
        // `GardePremierPlan` s'efface : un second `montrer` bloquerait l'activation en cours.
        let actions = ActionsSysteme()
        let fenetre = Fenetre(id: 987_654, pid: ProcessInfo.processInfo.processIdentifier, bundle: "topdock")
        actions.mettreAuPremierPlan(fenetre, jeton: actions.jetonPremierPlan)
        XCTAssertEqual(actions.demandesPremierPlan, 1)
    }

    /// Numéro de processus qui n'existe jamais (macOS s'arrête à 99 998) : aucune app réelle n'est touchée.
    private let pidAbsent: pid_t = 99999

    /// Journal partagé entre la file et le test.
    private final class Journal: @unchecked Sendable {
        private let verrou = NSLock()
        private var valeurs: [Int] = []
        private var surLeFilPrincipal = false

        func noter(_ valeur: Int) {
            verrou.withLock {
                valeurs.append(valeur)
                surLeFilPrincipal = surLeFilPrincipal || Thread.isMainThread
            }
        }

        var lues: [Int] {
            verrou.withLock { valeurs }
        }

        var unSurLeFilPrincipal: Bool {
            verrou.withLock { surLeFilPrincipal }
        }
    }

    func testFile_gardeLOrdreEtQuitteLeFilPrincipal() async {
        let file = FileActionsAX(etiquette: "essai.ordre")
        let journal = Journal()
        for valeur in 0 ..< 200 {
            file.ajouter { journal.noter(valeur) }
        }
        await file.attendre()
        XCTAssertEqual(journal.lues, Array(0 ..< 200), "dans l'ordre des demandes")
        XCTAssertFalse(journal.unSurLeFilPrincipal, "jamais sur le fil principal")
    }

    func testFile_attendreRevientApresLesActionsDejaDemandees() async {
        let file = FileActionsAX(etiquette: "essai.attente")
        let journal = Journal()
        file.ajouter {
            Thread.sleep(forTimeInterval: 0.05)
            journal.noter(1)
        }
        await file.attendre()
        XCTAssertEqual(journal.lues, [1])
    }

    func testActiver_fenetreDevantSeule_sansRepli() {
        var replis: [pid_t] = []
        OperationsAX.activer(7, fenetreDevantSeule: { _ in true }, repli: { replis.append($0) })
        XCTAssertEqual(replis, [], "l'accessibilité ramènerait aussi les autres fenêtres de l'app")
    }

    func testActiver_appMasquee_repliSansEssaiDeLaFenetreSeule() {
        var replis: [pid_t] = []
        var essais = 0
        OperationsAX.activer(
            7,
            masquee: true,
            fenetreDevantSeule: { _ in
                essais += 1
                return true
            },
            repli: { replis.append($0) }
        )
        XCTAssertEqual(essais, 0)
        XCTAssertEqual(replis, [7], "l'app doit réapparaître")
    }

    func testActiver_macOSRefuse_repliSurLaMemeApp() {
        var replis: [pid_t] = []
        OperationsAX.activer(7, fenetreDevantSeule: { _ in false }, repli: { replis.append($0) })
        XCTAssertEqual(replis, [7])
    }

    /// Étapes de `OperationsAX.premierPlan`, dans l'ordre où elles ont été faites.
    private func etapesPremierPlan(
        masquee: Bool = false,
        fenetreSeule: Bool = true,
        valide: Bool = true
    ) -> (etapes: [String], notes: [String]) {
        var etapes: [String] = []
        var notes: [String] = []
        let etapesFaites = EtapesPremierPlan(
            fenetreSeule: { pid, id in
                etapes.append("fenêtre seule \(pid) \(id)")
                return fenetreSeule
            },
            fenetreDevantSeule: { pid in
                etapes.append("fenêtre de devant \(pid)")
                return true
            },
            lever: { etapes.append("lever") },
            repli: { etapes.append("repli \($0)") },
            noter: { notes.append($0) }
        )
        OperationsAX.premierPlan(
            Fenetre(id: 99, pid: 7, bundle: "com.apple.finder"),
            masquee: masquee,
            etapes: etapesFaites,
            valide: { valide }
        )
        return (etapes, notes)
    }

    /// Finder avec une fenêtre par écran, celle de l'écran principal clé : le clic sur la fenêtre du
    /// deuxième écran nomme celle-ci à l'activation, puis la lève ; la fenêtre de devant de l'app (sa clé,
    /// sur l'autre écran) n'est jamais activée.
    func testPremierPlan_fenetreNommeeALActivation_puisLevee() {
        let resultat = etapesPremierPlan()
        XCTAssertEqual(resultat.etapes, ["fenêtre seule 7 99", "lever"])
        XCTAssertEqual(resultat.notes, [])
    }

    func testPremierPlan_refuse_ancienneVoieNotee() {
        let resultat = etapesPremierPlan(fenetreSeule: false)
        XCTAssertEqual(resultat.etapes, ["fenêtre seule 7 99", "lever", "fenêtre de devant 7"])
        XCTAssertEqual(resultat.notes.count, 1)
    }

    func testPremierPlan_appMasquee_renduVisibleParLeRepli() {
        let resultat = etapesPremierPlan(masquee: true)
        XCTAssertEqual(resultat.etapes, ["lever", "repli 7"], "seul `activate()` rend l'app visible à coup sûr")
    }

    func testPremierPlan_abandonnee_aucuneActivation() {
        XCTAssertEqual(etapesPremierPlan(valide: false).etapes, [])
        XCTAssertEqual(etapesPremierPlan(masquee: true, valide: false).etapes, [])
    }

    /// Un autre clic arrive pendant la voie nommée refusée : la voie de secours n'active plus rien.
    func testPremierPlan_abandonneeApresLeRefus_sansSecours() {
        var lectures = 0
        var etapes: [String] = []
        let etapesFaites = EtapesPremierPlan(
            fenetreSeule: { _, _ in
                etapes.append("fenêtre seule")
                return false
            },
            fenetreDevantSeule: { _ in
                etapes.append("fenêtre de devant")
                return true
            },
            lever: { etapes.append("lever") },
            repli: { _ in etapes.append("repli") }
        )
        OperationsAX.premierPlan(
            Fenetre(id: 99, pid: 7, bundle: "com.apple.finder"),
            masquee: false,
            etapes: etapesFaites,
            valide: {
                lectures += 1
                return lectures == 1
            }
        )
        XCTAssertEqual(etapes, ["fenêtre seule", "lever"])
    }

    /// Une app figée (ici, une file bloquée) ne bloque jamais l'appelant : chaque action revient
    /// aussitôt, puis est faite dans l'ordre quand la file reprend.
    func testActionsSysteme_neBloquentPasLeFilPrincipal() async {
        let file = FileActionsAX(etiquette: "essai.blocage")
        let actions = ActionsSysteme(file: file)
        let verrou = DispatchSemaphore(value: 0)
        let journal = Journal()
        file.ajouter {
            verrou.wait()
            journal.noter(0)
        }
        let fenetre = Fenetre(id: 1, pid: pidAbsent, bundle: "essai")
        let debut = ContinuousClock.now
        actions.mettreAuPremierPlan(fenetre)
        actions.fermer(fenetre)
        actions.masquerApp(pidAbsent)
        actions.quitterApp(pidAbsent)
        file.ajouter { journal.noter(1) }
        let ecoule = ContinuousClock.now - debut
        XCTAssertLessThan(ecoule, .milliseconds(20), "rien n'attend l'app sur le fil principal")
        XCTAssertEqual(journal.lues, [], "la file est encore bloquée")
        verrou.signal()
        await actions.terminerActions()
        XCTAssertEqual(journal.lues, [0, 1], "les actions sont faites, dans l'ordre, après le blocage")
    }

    /// Plusieurs tâches attendent la même file bloquée : aucune ne revient avant la fin de l'action en
    /// cours, toutes reviennent après.
    func testAttendre_depuisPlusieursTaches_bloqueeJusquALaFin() async {
        let file = FileActionsAX(etiquette: "essai.attentes")
        let verrou = DispatchSemaphore(value: 0)
        let journal = Journal()
        file.ajouter {
            verrou.wait()
            journal.noter(0)
        }
        let revenues = Journal()
        await withTaskGroup(of: Void.self) { groupe in
            for rang in 1 ... 5 {
                groupe.addTask {
                    await file.attendre()
                    // L'action bloquante est faite avant chaque retour.
                    revenues.noter(journal.lues == [0] ? rang : -rang)
                }
            }
            try? await Task.sleep(for: .milliseconds(50))
            XCTAssertEqual(revenues.lues, [], "aucune attente ne revient tant que la file est bloquée")
            verrou.signal()
            await groupe.waitForAll()
        }
        XCTAssertEqual(revenues.lues.sorted(), [1, 2, 3, 4, 5])
    }

    func testJetons_unChangementInvalideLesAnciens() {
        let jetons = JetonsPremierPlan()
        let premier = jetons.actuel
        XCTAssertTrue(jetons.valide(premier))
        jetons.changer()
        XCTAssertFalse(jetons.valide(premier))
        XCTAssertTrue(jetons.valide(jetons.actuel))
    }

    /// Une mise au premier plan demandée puis annulée pendant que la file est occupée n'active rien : le
    /// jeton est relu à son tour (vérifié ici par `focaliser`, dont le choix n'est même pas appelé).
    func testFocaliser_annuleAvantSonTour_rienNEstChoisi() async {
        let file = FileActionsAX(etiquette: "essai.jeton")
        let actions = ActionsSysteme(file: file)
        let verrou = DispatchSemaphore(value: 0)
        file.ajouter { verrou.wait() }
        let choix = Journal()
        actions.focaliser(jeton: actions.jetonPremierPlan) { _ in
            choix.noter(1)
            return nil
        }
        actions.annulerPremiersPlansEnAttente()
        verrou.signal()
        await actions.terminerActions()
        XCTAssertEqual(choix.lues, [], "abandonnée avant de lire le focus")
    }
}
