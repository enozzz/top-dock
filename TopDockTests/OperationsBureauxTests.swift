import XCTest
@testable import TopDock

/// Création et fermeture des bureaux avec un Mission Control factice, et leurs échecs.
@MainActor
final class OperationsBureauxTests: XCTestCase {
    private var espaces = EspacesFactices()
    private var messages: [Signalement] = []
    private var annonces: [String] = []

    private func monter(
        _ bureaux: BureauxEcran = Fabrique.bureaux("A", [1, 2, 3], actif: 1)
    ) -> (OperationsBureaux, GestionBureauxFactice) {
        espaces = EspacesFactices(ecrans: [bureaux])
        let gestion = GestionBureauxFactice()
        gestion.espaces = espaces
        let operations = OperationsBureaux(gestion: gestion, espaces: espaces)
        // Attente sans temps réel : chaque pas laisse tourner les autres tâches.
        operations.attendre = { _ in await Task.yield() }
        operations.journal = { _ in }
        operations.signaler = { [weak self] in self?.messages.append($0) }
        operations.annoncer = { [weak self] in self?.annonces.append($0) }
        return (operations, gestion)
    }

    private var textes: [String] {
        messages.map(\.texte)
    }

    func testCreer_reussi_annonceEtTermineAvant() async {
        let (operations, gestion) = monter()
        var etats: [Bool] = []
        operations.terminee = { _ in etats.append(operations.enCours) }
        let cree = await operations.creer(ecran: "A")
        XCTAssertEqual(cree, 100)
        XCTAssertEqual(gestion.creations, ["A"])
        XCTAssertEqual(espaces.lire().pour("A")?.numerotes.count, 4)
        XCTAssertEqual(etats, [false], "terminée une fois, après la fin de l'opération")
        XCTAssertEqual(annonces, ["Bureau 4 créé"])
        XCTAssertEqual(messages, [])
    }

    func testCreer_missionControlMuet_messageHumain() async {
        let (operations, gestion) = monter()
        gestion.erreur = .missionControlMuet
        var termineeAvantLeMessage = false
        operations.terminee = { [weak self] _ in termineeAvantLeMessage = self?.messages.isEmpty == true }
        let cree = await operations.creer(ecran: "A")
        XCTAssertNil(cree)
        XCTAssertEqual(
            messages,
            [Signalement(ecran: "A", texte: "Mission Control n'a pas répondu. Réessayez.", reglages: false)]
        )
        XCTAssertTrue(termineeAvantLeMessage)
        XCTAssertFalse(textes[0].contains("AXError"), "le code reste dans le journal")
    }

    func testCreer_sansAccessibilite_boutonReglages() async {
        let (operations, gestion) = monter()
        gestion.autorise = false
        XCTAssertFalse(operations.disponible)
        XCTAssertTrue(operations.proposee)
        await operations.creer(ecran: "A")
        XCTAssertTrue(gestion.creations.isEmpty)
        XCTAssertEqual(messages.first?.reglages, true)
    }

    func testCreer_indisponible_bulleClaireEtPlusDisponible() async {
        let (operations, gestion) = monter()
        XCTAssertEqual(operations.ligneDiagnostic?.contains("pas encore essayées"), true)
        gestion.erreur = .indisponible
        let cree = await operations.creer(ecran: "A")
        XCTAssertNil(cree)
        XCTAssertEqual(textes, [ErreurBureaux.indisponible.message])
        XCTAssertEqual(messages.first?.reglages, false)
        XCTAssertEqual(messages.first?.missionControl, true, "bouton « Ouvrir Mission Control »")
        XCTAssertEqual(
            textes.first,
            "Sur cette version de macOS, Top Dock ne peut ni créer ni fermer de bureau. Utilisez Mission Control."
        )
        XCTAssertTrue(operations.indisponible)
        XCTAssertFalse(operations.disponible, "ni « + » ni corbeille")
        XCTAssertTrue(operations.proposee, "les éléments restent, grisés")
        XCTAssertEqual(
            operations.ligneDiagnostic,
            "Création et fermeture des bureaux : INDISPONIBLE sur cette version de macOS "
                + "(Mission Control sans arbre d'accessibilité, ni sous WindowManager ni dans le Dock), "
                + "plus d'essai avant « Réessayer » dans les Préférences ou une mise à jour de macOS"
        )
    }

    func testLigneDiagnostic_disponibleEtSansAccessibilite() {
        let (operations, gestion) = monter()
        gestion.voie = .disponible
        gestion.sourceArbre = .windowManager
        XCTAssertEqual(
            operations.ligneDiagnostic,
            "Création et fermeture des bureaux : disponibles (Mission Control a répondu, arbre lu dans WindowManager)"
        )
        gestion.autorise = false
        XCTAssertEqual(operations.ligneDiagnostic?.hasSuffix(", sans Accessibilité"), true)
        XCTAssertNil(OperationsBureaux(gestion: nil, espaces: espaces).ligneDiagnostic)
    }

    func testCreer_rienNeChange_puisBureauEnRetard_bulleRetiree() async {
        let (operations, gestion) = monter()
        gestion.espaces = nil
        var retirees: [String] = []
        operations.retirerSignalement = { retirees.append($0) }
        let cree = await operations.creer(ecran: "A")
        XCTAssertNil(cree)
        XCTAssertEqual(textes, ["Mission Control n'a pas répondu. Réessayez."])
        espaces.ajouterBureau(50, ecran: "A")
        await attendreQue("bulle retirée") { retirees == ["A"] }
        XCTAssertEqual(annonces, ["Bureau 4 créé"])
    }

    func testCreer_ecranDebranche_rienNestCree() async {
        let (operations, gestion) = monter(Fabrique.bureaux("B", [7, 8], actif: 7))
        let cree = await operations.creer(ecran: "A")
        XCTAssertNil(cree)
        XCTAssertTrue(gestion.creations.isEmpty, "Mission Control n'est pas ouvert pour un autre écran")
        XCTAssertEqual(messages.count, 1)
    }

    func testFermer_annonceOuSontLesFenetres() async {
        // La fenêtre 10 du bureau 2 se retrouve sur le bureau 1 après la fermeture.
        espaces = EspacesFactices(
            ecrans: [Fabrique.bureaux("A", [1, 2, 3], actif: 1)],
            fenetres: [2: [10], 1: [10, 11]]
        )
        let gestion = GestionBureauxFactice()
        gestion.espaces = espaces
        let operations = OperationsBureaux(gestion: gestion, espaces: espaces)
        operations.attendre = { _ in await Task.yield() }
        operations.annoncer = { [weak self] in self?.annonces.append($0) }
        await operations.fermer(2, ecran: "A")
        XCTAssertEqual(annonces, ["Bureau 2 fermé, ses fenêtres sont sur le bureau 1"])
    }

    func testFermer_fenetresIntrouvables_bureauSuppose() async {
        espaces = EspacesFactices(ecrans: [Fabrique.bureaux("A", [1, 2, 3], actif: 3)], fenetres: [1: [10]])
        let gestion = GestionBureauxFactice()
        gestion.espaces = espaces
        let operations = OperationsBureaux(gestion: gestion, espaces: espaces)
        operations.attendre = { _ in await Task.yield() }
        operations.annoncer = { [weak self] in self?.annonces.append($0) }
        await operations.fermer(1, ecran: "A")
        XCTAssertEqual(annonces, ["Bureau 1 fermé, ses fenêtres sont sur le bureau 1"], "le nouveau premier bureau")
    }

    func testCreer_seizeBureaux_refuse() async {
        let (operations, gestion) = monter(Fabrique.bureaux("A", Array(1 ... 16), actif: 1))
        XCTAssertTrue(operations.limiteAtteinte(ecran: "A"))
        await operations.creer(ecran: "A")
        XCTAssertTrue(gestion.creations.isEmpty)
        XCTAssertEqual(textes, ["macOS ne permet pas plus de 16 bureaux par écran."])
    }

    func testCreer_arriveeJamaisAtteinte_creeQuandMeme() async {
        let (operations, gestion) = monter()
        let cree = await operations.creer(ecran: "A", apres: 3)
        XCTAssertEqual(cree, 100)
        XCTAssertEqual(gestion.creations, ["A"])
    }

    func testCreer_uneSeuleOperationALaFois() async {
        let (operations, gestion) = monter()
        var reprendre: CheckedContinuation<Void, Never>?
        gestion.pendantCreation = { await withCheckedContinuation { reprendre = $0 } }
        let premiere = Task { await operations.creer(ecran: "A") }
        await attendreQue("création en cours") { reprendre != nil }
        let seconde = await operations.creer(ecran: "A")
        XCTAssertNil(seconde)
        reprendre?.resume()
        let resultat = await premiere.value
        XCTAssertEqual(resultat, 100)
        XCTAssertEqual(gestion.creations, ["A"])
    }

    func testFermer_reussi_rangEtNombreDeMissionControl() async {
        let (operations, gestion) = monter()
        let reussi = await operations.fermer(2, ecran: "A")
        XCTAssertTrue(reussi)
        XCTAssertEqual(gestion.fermetures, [.init(rang: 1, nombre: 3, ecran: "A")])
        XCTAssertEqual(espaces.lire().pour("A")?.tous.map(\.id), [1, 3])
        XCTAssertEqual(annonces, ["Bureau 2 fermé"])
    }

    func testFermer_rangParmiTousLesBureauxPleinEcranCompris() async {
        let bureaux = BureauxEcran(
            identifiant: "A",
            tous: [
                Bureau(id: 1, genre: .utilisateur),
                Bureau(id: 9, genre: .pleinEcran),
                Bureau(id: 2, genre: .utilisateur),
            ],
            actif: 1
        )
        let (operations, gestion) = monter(bureaux)
        await operations.fermer(2, ecran: "A")
        XCTAssertEqual(gestion.fermetures, [.init(rang: 2, nombre: 3, ecran: "A")])
    }

    func testFermer_pleinEcran_refuse() async {
        let bureaux = BureauxEcran(
            identifiant: "A",
            tous: [
                Bureau(id: 1, genre: .utilisateur),
                Bureau(id: 9, genre: .pleinEcran),
                Bureau(id: 2, genre: .utilisateur),
            ],
            actif: 1
        )
        let (operations, gestion) = monter(bureaux)
        XCTAssertFalse(operations.peutFermer(9, ecran: "A"))
        let reussi = await operations.fermer(9, ecran: "A")
        XCTAssertFalse(reussi)
        XCTAssertTrue(gestion.fermetures.isEmpty)
        XCTAssertEqual(messages.count, 1)
    }

    func testFermer_dernierBureau_refuse() async {
        let (operations, gestion) = monter(Fabrique.bureaux("A", [1], actif: 1))
        XCTAssertFalse(operations.peutFermer(1, ecran: "A"))
        await operations.fermer(1, ecran: "A")
        XCTAssertTrue(gestion.fermetures.isEmpty)
        XCTAssertEqual(textes, ["Le dernier bureau d'un écran ne peut pas être fermé."])
    }

    func testFermer_bureauEncoreAffiche_rienNestFerme() async {
        let (operations, gestion) = monter()
        await operations.fermer(1, ecran: "A")
        XCTAssertTrue(gestion.fermetures.isEmpty, "Mission Control ne ferme pas le bureau affiché")
        XCTAssertEqual(textes, ["Top Dock n'a pas pu quitter ce bureau avant de le fermer. Réessayez."])
    }

    func testFermer_bureauAjoutePendantLAttente_rangEtNombreRelus() async {
        let bureaux = Fabrique.bureaux("A", [1, 2, 3], actif: 2)
        let (operations, gestion) = monter(bureaux)
        operations.attendre = { [espaces] _ in
            if espaces.lire().pour("A")?.tous.count == 3 {
                // Un bureau ajouté devant, puis l'arrivée sur un autre bureau.
                espaces.ecrans = [BureauxEcran(
                    identifiant: "A",
                    tous: [Bureau(id: 7, genre: .utilisateur)] + bureaux.tous,
                    actif: 1
                )]
            }
            await Task.yield()
        }
        await operations.fermer(2, ecran: "A")
        XCTAssertEqual(gestion.fermetures, [.init(rang: 2, nombre: 4, ecran: "A")])
    }

    func testFermer_bureauRetireEntreTemps_rienNestFerme() async {
        let (operations, gestion) = monter(Fabrique.bureaux("A", [1, 2, 3], actif: 2))
        operations.attendre = { [espaces] _ in
            espaces.ecrans = [Fabrique.bureaux("A", [1, 3], actif: 1)]
            await Task.yield()
        }
        await operations.fermer(2, ecran: "A")
        XCTAssertTrue(gestion.fermetures.isEmpty)
        XCTAssertEqual(textes, ["Mission Control n'a pas répondu. Réessayez."])
    }

    func testFermer_ecranDisparu_rienNestFerme() async {
        let (operations, gestion) = monter(Fabrique.bureaux("A", [1, 2, 3], actif: 2))
        operations.attendre = { [espaces] _ in
            espaces.ecrans = [Fabrique.bureaux("B", [7, 8], actif: 7), Fabrique.bureaux("C", [9], actif: 9)]
            await Task.yield()
        }
        await operations.fermer(2, ecran: "A")
        XCTAssertTrue(gestion.fermetures.isEmpty)
        XCTAssertEqual(messages.count, 1)
    }

    func testUnSeulEcranLuQuiNestPasLeBon_rienNestFerme() async {
        let (operations, gestion) = monter(Fabrique.bureaux("B", [7, 8], actif: 8))
        XCTAssertFalse(operations.peutFermer(7, ecran: "A"))
        await operations.fermer(7, ecran: "A")
        XCTAssertTrue(gestion.fermetures.isEmpty, "jamais un bureau d'un autre écran")
        XCTAssertNil([Fabrique.bureaux("B", [7], actif: 7)].strictementPour("A"))
        XCTAssertNotNil([Fabrique.bureaux("Main", [7], actif: 7)].strictementPour("A"))
    }

    func testFermer_attendLArriveeSurUnAutreBureau() async {
        let (operations, gestion) = monter()
        var pas = 0
        operations.attendre = { [espaces] _ in
            pas += 1
            if pas == 2 {
                espaces.afficher(2, ecran: "A")
            }
            await Task.yield()
        }
        let reussi = await operations.fermer(1, ecran: "A")
        XCTAssertTrue(reussi)
        XCTAssertEqual(gestion.fermetures, [.init(rang: 0, nombre: 3, ecran: "A")])
    }

    func testFermer_bureauIntrouvableDansMissionControl_message() async {
        let (operations, gestion) = monter()
        gestion.erreur = .bureauIntrouvable
        await operations.fermer(3, ecran: "A")
        XCTAssertEqual(textes, ["Mission Control n'a pas répondu. Réessayez."])
        XCTAssertEqual(annonces, [])
    }

    func testSansGestion_rienNestPropose() async {
        let operations = OperationsBureaux(gestion: nil, espaces: EspacesFactices())
        XCTAssertFalse(operations.proposee)
        XCTAssertFalse(operations.disponible)
        let cree = await operations.creer(ecran: "A")
        XCTAssertNil(cree)
    }

    func testAnnulee_rienNestSignale() async {
        let (operations, gestion) = monter()
        gestion.erreur = .annulee
        await operations.creer(ecran: "A")
        XCTAssertEqual(messages, [])
    }
}
