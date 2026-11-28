import XCTest
@testable import TopDock

/// Fermeture de fenêtres par la barre : sur leur bureau, bouton de fermeture, vérification, retour.
@MainActor
final class RangementFenetresTests: XCTestCase {
    private let espaces = EspacesFactices(
        ecrans: [Fabrique.bureaux("A", [1, 2, 3], actif: 1)],
        bureauxDesFenetres: [10: [1], 11: [1], 30: [3]]
    )
    private let bascule = BasculeFactice()
    private let actions = ActionsFactices()
    private var visites: [UInt64] = []
    /// Fenêtres encore là après la demande de fermeture.
    private var restantes: Set<CGWindowID> = []
    /// Ce que CGWindowList dit d'une fenêtre restante (affichée par défaut).
    private var presences: [CGWindowID: PresenceFenetre] = [:]
    private var activees: [pid_t] {
        actions.activees
    }

    private var verifications = 0
    /// Une fenêtre restante disparaît après ce nombre de vérifications (app lente à fermer).
    private var disparaitApres = Int.max
    /// L'arrivée sur un bureau attend `arriver()` : le rangement reste en cours.
    private var bloque = false
    private var suiteBureau: CheckedContinuation<Void, Never>?

    private func fenetre(_ id: CGWindowID) -> Fenetre {
        Fenetre(id: id, pid: 4, bundle: "app")
    }

    private func outils(arrive: Bool = true) -> OutilsRangement {
        let espaces = espaces
        return OutilsRangement(
            attendreBureau: { [unowned self] ecran, bureau in
                visites.append(bureau)
                if bloque {
                    await withCheckedContinuation { suiteBureau = $0 }
                }
                guard arrive else { return false }
                espaces.afficher(bureau, ecran: ecran)
                return true
            },
            attendre: { _ in },
            presence: { [unowned self] id in
                verifications += 1
                actions.journal.noter(.autre("vérification \(id)"))
                guard restantes.contains(id), verifications <= disparaitApres else { return .absente }
                return presences[id] ?? .affichee
            },
            premierPlan: { 77 }
        )
    }

    private func monter(arrive: Bool = true) -> RangementFenetresAX {
        RangementFenetresAX(espaces: espaces, bascule: bascule, actions: actions, outils: outils(arrive: arrive))
    }

    private var affiche: UInt64? {
        espaces.lire().pour("A")?.actif
    }

    /// Le bureau demandé est atteint (rangement tenu par `bloque`).
    private func arriver() {
        bloque = false
        let suite = suiteBureau
        suiteBureau = nil
        suite?.resume()
    }

    /// L'app de départ est remise devant par la file des actions, avec le jeton du retour : un clic sur
    /// un logo passé avant son tour l'emporte.
    func testRetour_appDeDepartParLaFile_abandonneeApresUnClic() async {
        actions.differee = true
        let rangement = monter()
        _ = await rangement.fermer([fenetre(30)], bureau: 3, ecran: "A", retour: 1)
        XCTAssertTrue(actions.activees.isEmpty, "pas encore : dans la file")
        actions.annulerPremiersPlansEnAttente()
        actions.executer()
        XCTAssertTrue(actions.activees.isEmpty)
        XCTAssertEqual(actions.journal.evenements.last, .activationAbandonnee(77))
    }

    func testRetour_lAppQuiEtaitDevantLeRedevient() async {
        let rangement = monter()
        let bilan = await rangement.fermer([fenetre(30)], bureau: 3, ecran: "A", retour: 1)
        XCTAssertTrue(bilan.complet)
        XCTAssertEqual(activees, [77])
        XCTAssertFalse(rangement.enCours)
    }

    func testDeuxRangementsALaFois_leSecondRefuse() async {
        bloque = true
        let rangement = monter()
        let premier = Task { await rangement.fermer([fenetre(30)], bureau: 3, ecran: "A", retour: 1) }
        await attendreQue("bureau demandé") { suiteBureau != nil }
        let second = await rangement.fermer([fenetre(11)], bureau: 1, ecran: "A", retour: nil)
        XCTAssertTrue(second.annule)
        XCTAssertTrue(actions.fermees.isEmpty)
        arriver()
        _ = await premier.value
        XCTAssertEqual(actions.fermees.map(\.id), [30])
    }

    /// Échap ou appui sur une pastille en route : rien n'est fermé, retour au bureau de départ.
    func testArreterApresEtape_rienNEstFerme_retour() async {
        bloque = true
        let rangement = monter()
        let tache = Task { await rangement.fermer([fenetre(30)], bureau: 3, ecran: "A", retour: 1) }
        await attendreQue("bureau demandé") { suiteBureau != nil }
        rangement.arreterApresEtape()
        arriver()
        let bilan = await tache.value
        XCTAssertTrue(bilan.annule)
        XCTAssertTrue(actions.fermees.isEmpty)
        XCTAssertEqual(affiche, 1, "retour au bureau de départ")
        XCTAssertEqual(rangement.journal.last, "arrêté")
    }

    func testAnnuler_pasDeRetourAuDepart() async {
        bloque = true
        let rangement = monter()
        let tache = Task { await rangement.fermer([fenetre(30)], bureau: 3, ecran: "A", retour: 1) }
        await attendreQue("bureau demandé") { suiteBureau != nil }
        rangement.annuler()
        arriver()
        let bilan = await tache.value
        XCTAssertTrue(bilan.annule)
        XCTAssertEqual(bascule.demandes.map(\.0), [3], "arrêt immédiat (veille, écran retiré) : on reste")
        XCTAssertTrue(activees.isEmpty)
        rangement.annuler()
        XCTAssertFalse(rangement.enCours, "sans effet hors d'un rangement")
    }

    func testFermerSurLeBureauAffiche() async {
        let rangement = monter()
        let bilan = await rangement.fermer([fenetre(10)], bureau: 1, ecran: "A", retour: 1)
        XCTAssertEqual(bilan.reussis, 1)
        XCTAssertEqual(actions.fermees.map(\.id), [10])
        XCTAssertTrue(bascule.demandes.isEmpty, "aucun changement de bureau")
    }

    /// Les boutons sont pressés hors du fil principal : la vérification attend la file.
    func testFermer_attenteDeLaFilePuisVerification() async {
        actions.differee = true
        let rangement = monter()
        let bilan = await rangement.fermer([fenetre(10), fenetre(11)], bureau: 1, ecran: "A", retour: 1)
        XCTAssertEqual(bilan.reussis, 2)
        XCTAssertEqual(actions.journal.evenements, [
            .fermeture(10), .fermeture(11), .attente, .autre("vérification 10"), .autre("vérification 11"),
        ])
    }

    func testFermerSurUnAutreBureau_onYPassePuisOnRevient() async {
        let rangement = monter()
        let bilan = await rangement.fermer([fenetre(30)], bureau: 3, ecran: "A", retour: 1)
        XCTAssertEqual(bilan.reussis, 1)
        XCTAssertEqual(bascule.demandes.map(\.0), [3, 1])
        XCTAssertEqual(affiche, 1)
    }

    func testFenetreQuiDemandeUneConfirmation_nonCompteeEtOnResteSurSonBureau() async {
        restantes = [30]
        let rangement = monter()
        let bilan = await rangement.fermer([fenetre(30)], bureau: 3, ecran: "A", retour: 1)
        XCTAssertEqual(bilan.reussis, 0)
        XCTAssertEqual(bilan.enAttente, 1)
        XCTAssertEqual(bascule.demandes.map(\.0), [3], "pas de retour : la demande de l'app est sur ce bureau")
        XCTAssertEqual(affiche, 3)
    }

    func testFermetureLente_reverifieeAUneSeconde() async {
        restantes = [30]
        disparaitApres = 1
        let rangement = monter()
        let bilan = await rangement.fermer([fenetre(30)], bureau: 3, ecran: "A", retour: 1)
        XCTAssertEqual(bilan.reussis, 1, "partie entre 300 ms et 1 s")
        XCTAssertEqual(bilan.enAttente, 0)
        XCTAssertEqual(verifications, 2)
        XCTAssertEqual(affiche, 1, "retour au départ")
    }

    // MARK: - Fermeture vérifiée : trois états

    func testHorsEcranSurUnBureau_encoreLa_pasDeRetour() async {
        // Réduite, masquée, sur un autre bureau ou onglet : pas fermée.
        restantes = [30]
        presences = [30: .horsEcran]
        let rangement = monter()
        let bilan = await rangement.fermer([fenetre(30)], bureau: 3, ecran: "A", retour: 1)
        XCTAssertEqual(bilan.reussis, 0)
        XCTAssertEqual(bilan.enAttente, 1)
        XCTAssertEqual(bascule.demandes.map(\.0), [3], "pas de retour")
        XCTAssertEqual(affiche, 3)
    }

    func testHorsEcranSurAucunBureau_fermee_retour() async {
        // Gardée par son app après `orderOut` (`isReleasedWhenClosed` faux) : elle n'est plus sur un bureau.
        restantes = [30]
        presences = [30: .horsEcran]
        espaces.placer(fenetre: 30, sur: [])
        let rangement = monter()
        let bilan = await rangement.fermer([fenetre(30)], bureau: 3, ecran: "A", retour: 1)
        XCTAssertEqual(bilan.reussis, 1)
        XCTAssertEqual(bilan.enAttente, 0)
        XCTAssertEqual(bascule.demandes.map(\.0), [3, 1], "retour au départ")
    }

    func testAbsenteDeLaListe_fermee() async {
        presences = [30: .horsEcran]
        let rangement = monter()
        let bilan = await rangement.fermer([fenetre(30)], bureau: 3, ecran: "A", retour: 1)
        XCTAssertEqual(bilan.reussis, 1)
        XCTAssertEqual(bilan.enAttente, 0)
        XCTAssertEqual(affiche, 1)
    }

    func testFermerSansArriverSurLeBureau_rienNEstFerme() async {
        let rangement = monter(arrive: false)
        let bilan = await rangement.fermer([fenetre(30)], bureau: 3, ecran: "A", retour: 1)
        XCTAssertEqual(bilan.reussis, 0)
        XCTAssertTrue(actions.fermees.isEmpty, "l'accessibilité ne verrait pas la fenêtre")
        XCTAssertEqual(rangement.journal.last, "bureau 3 pas atteint")
    }
}

// MARK: - Journal de --diagnostic

extension RangementFenetresTests {
    func testJournal_fermeture() async {
        restantes = [30]
        let rangement = monter()
        _ = await rangement.fermer([fenetre(30)], bureau: 3, ecran: "A", retour: 1)
        XCTAssertEqual(rangement.journal, [
            "fermer les fenêtres 30 du bureau 3",
            "bouton de fermeture pressé",
            "encore là après 1 s : 30",
        ])
        restantes = []
        _ = await rangement.fermer([fenetre(30)], bureau: 3, ecran: "A", retour: 1)
        XCTAssertEqual(rangement.journal.last, "fermées", "chaque rangement repart d'un journal neuf")
        XCTAssertEqual(rangement.journal.count, 3)
    }
}
