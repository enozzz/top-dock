import XCTest
@testable import TopDock

/// Ranger un bureau par le pont seulement : confirmé par la lecture de l'ordre, sans Mission Control en secours ;
/// absent si le pont manque, ne sait pas ranger ou est écarté pour la session (même disjoncteur que créer et
/// fermer), et sous `OperationsBureaux`.
@MainActor
final class GestionParPontRangementTests: BancGestionParPont {
    private func ranger(_ gestion: GestionParPont, _ bureau: UInt64, rang: Int) async -> ErreurBureaux? {
        do throws(ErreurBureaux) {
            try await gestion.ranger(bureau, rang: rang, ecran: "A")
            return nil
        } catch {
            return error
        }
    }

    func testRanger_parLePont_ordreConfirme() async {
        let gestion = monter(pont: pontQuiRange())
        XCTAssertTrue(gestion.rangementPossible)
        let erreur = await ranger(gestion, 1, rang: 2)
        XCTAssertNil(erreur)
        XCTAssertEqual(pont.demandesRangement, [.init(bureau: 1, ecran: "A", rang: 2)])
        XCTAssertEqual(espaces.lire().pour("A")?.tous.map(\.id), [2, 3, 1])
        XCTAssertEqual(espaces.lire().pour("A")?.actif, 1, "le bureau affiché reste affiché")
        XCTAssertEqual(gestion.derniere, OperationBureauxNotee(genre: .rangement, voie: .pont))
        XCTAssertTrue(secours.creations.isEmpty && secours.fermetures.isEmpty)
    }

    /// Le rang est celui de tous les bureaux de l'écran : un bureau plein écran compte.
    func testRanger_pleinEcranCompte() async {
        let gestion = monter(pont: pontQuiRange())
        espaces.ecrans = [
            BureauxEcran(identifiant: "A", tous: [
                Bureau(id: 1, genre: .utilisateur),
                Bureau(id: 9, genre: .pleinEcran),
                Bureau(id: 2, genre: .utilisateur),
            ], actif: 1),
        ]
        let erreur = await ranger(gestion, 2, rang: 1)
        XCTAssertNil(erreur)
        XCTAssertEqual(espaces.lire().pour("A")?.tous.map(\.id), [1, 2, 9])
    }

    /// La demande part, mais l'ordre ne change pas à temps : échec du pont, sans secours, et la bulle est neutre.
    func testRanger_pasConfirme_echecSansSecours() async {
        let gestion = monter(pont: pontQuiRange(rangement: false))
        let erreur = await ranger(gestion, 1, rang: 2)
        XCTAssertEqual(erreur, .pontSansEffet)
        XCTAssertEqual(erreur?.message, "macOS n'a pas répondu. Réessayez.")
        XCTAssertEqual(espaces.lire().pour("A")?.tous.map(\.id), [1, 2, 3])
        XCTAssertEqual(gestion.derniere?.voie, .echec("pont sans effet, bureau 1 pas au rang 2 en 300 ms"))
        XCTAssertTrue(secours.creations.isEmpty && secours.fermetures.isEmpty)
    }

    func testRanger_demandeImpossible() async {
        let gestion = monter()
        let erreur = await ranger(gestion, 1, rang: 2)
        XCTAssertEqual(erreur, .pontSansEffet)
        XCTAssertEqual(pont.rangements, [1])
        XCTAssertEqual(gestion.derniere?.voie, .echec("pont sans effet, demande impossible"))
    }

    func testRanger_appelSansReponse() async {
        let gestion = monter()
        gestion.delaiAppel = .milliseconds(20)
        pont.rangement = { _, _, _ in
            // Juste au-delà du délai : la file des appels, commune aux tests, est vite libre.
            Thread.sleep(forTimeInterval: 0.06)
            return true
        }
        let erreur = await ranger(gestion, 1, rang: 2)
        XCTAssertEqual(erreur, .pontSansEffet)
        XCTAssertEqual(gestion.derniere?.voie, .echec("pont sans effet, demande sans réponse en 20 ms"))
    }

    /// Deux échecs de suite écartent le pont pour la session : plus de rangement (ni geste ni menu), comme la
    /// création et la fermeture passent à Mission Control.
    func testDeuxEchecs_disjoncteurOuvert_plusDeRangement() async {
        let gestion = monter(pont: pontQuiRange(rangement: false))
        _ = await ranger(gestion, 1, rang: 2)
        XCTAssertTrue(gestion.rangementPossible)
        XCTAssertFalse(gestion.rangementCoupe)
        _ = await ranger(gestion, 1, rang: 2)
        XCTAssertFalse(gestion.rangementPossible)
        XCTAssertTrue(gestion.rangementCoupe, "le geste dira « macOS refuse »")
        XCTAssertFalse(gestion.fenetresVersBureauAffiche)
        let erreur = await ranger(gestion, 1, rang: 2)
        XCTAssertEqual(erreur, .pontSansEffet)
        XCTAssertEqual(pont.rangements, [1, 1], "plus aucune demande au pont")
        gestion.reessayer()
        XCTAssertTrue(gestion.rangementPossible, "« Réessayer » le remet en jeu")
        XCTAssertFalse(gestion.rangementCoupe)
    }

    func testPontSansRangement_ouIndisponible_rangementAbsent() {
        let sansRangement = PontBureauxFactice()
        sansRangement.rangementDisponible = false
        XCTAssertFalse(monter(pont: sansRangement).rangementPossible)
        XCTAssertFalse(monter(pont: sansRangement).rangementCoupe, "ce macOS ne sait pas ranger : pas « coupé »")
        XCTAssertTrue(monter(pont: sansRangement).fenetresVersBureauAffiche, "créer et fermer gardent le pont")
        let indisponible = monter(pont: PontBureauxFactice(disponible: false))
        XCTAssertFalse(indisponible.rangementPossible)
        XCTAssertFalse(indisponible.rangementCoupe)
        XCTAssertFalse(indisponible.fenetresVersBureauAffiche)
    }

    func testDejaASaPlace_aucuneDemande() async {
        let gestion = monter(pont: pontQuiRange())
        let erreur = await ranger(gestion, 2, rang: 1)
        XCTAssertNil(erreur)
        XCTAssertTrue(pont.rangements.isEmpty)
    }

    /// Bureau parti entre le geste et la demande : rien n'est demandé ni signalé.
    func testBureauDisparu_annule() async {
        let gestion = monter(pont: pontQuiRange())
        let erreur = await ranger(gestion, 42, rang: 0)
        XCTAssertEqual(erreur, .annulee)
        XCTAssertTrue(pont.rangements.isEmpty)
    }

    /// Bureaux partagés entre écrans : la demande part pour l'écran de SkyLight, « Main ».
    func testRanger_bureauxPartages_demandePourMain() async {
        let gestion = monter(pont: pontQuiRange())
        espaces.ecrans = [Fabrique.bureaux("Main", [1, 2, 3], actif: 1)]
        let erreur = await ranger(gestion, 3, rang: 0)
        XCTAssertNil(erreur)
        XCTAssertEqual(pont.demandesRangement, [.init(bureau: 3, ecran: "Main", rang: 0)])
        XCTAssertEqual(espaces.lire().pour("Main")?.tous.map(\.id), [3, 1, 2])
    }

    /// Une app passe en plein écran pendant l'attente : le bureau est bien rangé parmi les autres, c'est une
    /// réussite.
    func testRanger_pleinEcranArrivePendantLAttente_reussite() async {
        let gestion = monter()
        pont.rangement = { [espaces] bureau, ecran, rang in
            espaces.rangerBureau(bureau, rang: rang, ecran: ecran)
            espaces.ecrans = espaces.ecrans.map { bureaux in
                BureauxEcran(
                    identifiant: bureaux.identifiant,
                    tous: [Bureau(id: 9, genre: .pleinEcran)] + bureaux.tous,
                    actif: bureaux.actif
                )
            }
            return true
        }
        let erreur = await ranger(gestion, 1, rang: 2)
        XCTAssertNil(erreur)
        XCTAssertEqual(gestion.derniere, OperationBureauxNotee(genre: .rangement, voie: .pont))
    }

    /// L'ordre change autrement pendant l'attente (un autre bureau déplacé) : ni réussite ni échec compté.
    func testRanger_ordreChangeAutrement_niEchecNiBulle() async {
        let gestion = monter()
        pont.rangement = { [espaces] _, ecran, _ in
            espaces.rangerBureau(3, rang: 0, ecran: ecran)
            return true
        }
        let erreur = await ranger(gestion, 1, rang: 2)
        XCTAssertEqual(erreur, .annulee)
        // Un seul vrai échec ensuite : le premier n'a pas été compté, le pont reste en jeu.
        pont.rangement = { _, _, _ in true }
        let echec = await ranger(gestion, 1, rang: 2)
        XCTAssertEqual(echec, .pontSansEffet)
        XCTAssertTrue(gestion.rangementPossible)
    }

    /// L'écran disparaît pendant l'attente : rien à signaler, rien de compté.
    func testRanger_ecranRetirePendantLAttente_annule() async {
        let gestion = monter()
        pont.rangement = { [espaces] _, _, _ in
            espaces.ecrans = espaces.ecrans.filter { $0.identifiant != "A" }
            return true
        }
        let erreur = await ranger(gestion, 1, rang: 2)
        XCTAssertEqual(erreur, .annulee)
        XCTAssertNil(gestion.derniere, "ni réussite ni échec noté")
    }

    /// Le disjoncteur est commun : deux rangements refusés font passer la création par Mission Control.
    func testDeuxRangementsRefuses_creationParMissionControl() async {
        let gestion = monter(pont: pontQuiRange(rangement: false))
        _ = await ranger(gestion, 1, rang: 2)
        _ = await ranger(gestion, 1, rang: 2)
        _ = await creer(gestion)
        XCTAssertEqual(secours.creations, ["A"], "Mission Control en secours")
        XCTAssertTrue(pont.creations.isEmpty, "plus de demande au pont")
    }

    /// Une réussite entre deux échecs remet le compte à zéro.
    func testReussiteEntreDeuxEchecs_rangementGarde() async {
        let gestion = monter(pont: pontQuiRange(rangement: false))
        let refuse = pont.rangement
        _ = await ranger(gestion, 1, rang: 2)
        pont.rangement = pontQuiRange().rangement
        let reussi = await ranger(gestion, 1, rang: 2)
        XCTAssertNil(reussi)
        pont.rangement = refuse
        let echec = await ranger(gestion, 2, rang: 2)
        XCTAssertEqual(echec, .pontSansEffet)
        XCTAssertTrue(gestion.rangementPossible, "un seul échec depuis la réussite")
    }

    // MARK: - Sous OperationsBureaux

    func testOperations_reussite_annonceLaPosition() async {
        let gestion = monter(pont: pontQuiRange())
        let operations = OperationsBureaux(gestion: gestion, espaces: espaces)
        var annonces: [String] = []
        var signalements: [String] = []
        var remises: [Bool] = []
        var terminees = 0
        operations.annoncer = { annonces.append($0) }
        operations.signaler = { signalements.append($0.texte) }
        operations.terminee = { _ in terminees += 1 }
        XCTAssertTrue(operations.rangementPossible)
        let range = await operations.ranger(3, rang: 0, ecran: "A") { remises.append($0) }
        XCTAssertTrue(range)
        XCTAssertEqual(annonces, ["Bureau déplacé, maintenant bureau 1"])
        XCTAssertEqual(signalements, [])
        XCTAssertEqual(remises, [true], "la barre est remise par celui qui a demandé le rangement")
        XCTAssertEqual(terminees, 0, "pas la suite d'une création ou d'une fermeture")
        XCTAssertFalse(operations.occupe)
    }

    /// Le nouvel ordre arrive après le délai : la bulle est retirée, la barre redisposée, la réussite annoncée.
    func testOperations_ordreEnRetard_bulleRetiree() async {
        let gestion = monter(pont: pontQuiRange(rangement: false))
        let operations = OperationsBureaux(gestion: gestion, espaces: espaces)
        let attente = AttenteFactice()
        operations.attendre = { try await attente.attendre($0) }
        var annonces: [String] = []
        var retirees: [String] = []
        var remises: [Bool] = []
        operations.annoncer = { annonces.append($0) }
        operations.signaler = { _ in }
        operations.retirerSignalement = { retirees.append($0) }
        let range = await operations.ranger(1, rang: 2, ecran: "A") { remises.append($0) }
        XCTAssertFalse(range)
        XCTAssertEqual(remises, [false], "barre remise avant la bulle")
        espaces.rangerBureau(1, rang: 2, ecran: "A")
        await attente.avancer(.milliseconds(500))
        await attendreQue("vu en retard") { !retirees.isEmpty }
        XCTAssertEqual(retirees, ["A"])
        XCTAssertEqual(remises, [false, true])
        XCTAssertEqual(annonces, ["Bureau déplacé, maintenant bureau 3"])
    }

    /// Un ordre arrivé en retard efface l'échec compté : deux rangements lents ne coupent pas le pont, et un pont
    /// coupé par le second est remis en jeu quand son ordre arrive.
    func testOperations_ordreEnRetard_neCoupePasLePont() async {
        let gestion = monter(pont: pontQuiRange(rangement: false))
        let operations = OperationsBureaux(gestion: gestion, espaces: espaces)
        let attente = AttenteFactice()
        operations.attendre = { try await attente.attendre($0) }
        operations.annoncer = { _ in }
        operations.signaler = { _ in }
        var retirees = 0
        operations.retirerSignalement = { _ in retirees += 1 }
        _ = await operations.ranger(1, rang: 2, ecran: "A")
        espaces.rangerBureau(1, rang: 2, ecran: "A")
        await attente.avancer(.milliseconds(500))
        await attendreQue("vu en retard") { retirees == 1 }
        _ = await operations.ranger(2, rang: 2, ecran: "A")
        XCTAssertTrue(gestion.rangementPossible, "un seul échec compté")

        _ = await operations.ranger(3, rang: 2, ecran: "A")
        XCTAssertFalse(gestion.rangementPossible, "deux échecs de suite : coupé")
        XCTAssertEqual(espaces.lire().pour("A")?.tous.map(\.id), [2, 3, 1])
        espaces.rangerBureau(3, rang: 2, ecran: "A")
        await attente.avancer(.milliseconds(500))
        await attendreQue("vu en retard") { retirees == 2 }
        XCTAssertTrue(gestion.rangementPossible, "remis en jeu")
    }

    /// Plusieurs bureaux : un déplacement par bureau, confirmé avant le suivant ; le premier qui échoue arrête la
    /// suite, sans défaire ceux déjà faits, et la bulle dit qu'une partie seulement a été déplacée.
    func testOperations_bloc_unParUn_puisEchecAuMilieu() async {
        let gestion = monter(pont: pontQuiRange())
        espaces.ecrans = [Fabrique.bureaux("A", [1, 2, 3, 4, 5], actif: 1)]
        let operations = OperationsBureaux(gestion: gestion, espaces: espaces)
        operations.attendre = { _ in }
        var annonces: [String] = []
        var signalements: [String] = []
        var remises: [Bool] = []
        operations.annoncer = { annonces.append($0) }
        operations.signaler = { signalements.append($0.texte) }
        let range = await operations.ranger(bloc: [1, 3], vers: [2, 4, 1, 3, 5], ecran: "A") { remises.append($0) }
        XCTAssertTrue(range)
        XCTAssertEqual(pont.demandesRangement, [
            .init(bureau: 1, ecran: "A", rang: 3),
            .init(bureau: 3, ecran: "A", rang: 3),
        ])
        XCTAssertEqual(espaces.lire().pour("A")?.tous.map(\.id), [2, 4, 1, 3, 5])
        XCTAssertEqual(annonces, ["Bureaux déplacés, maintenant bureaux 3 et 4"])
        XCTAssertEqual(remises, [true])

        // 3 ne se range pas : 2 est rangé, puis la suite s'arrête.
        let reussi = pont.rangement
        pont.rangement = { bureau, ecran, rang in bureau == 3 || reussi(bureau, ecran, rang) }
        let echoue = await operations.ranger(bloc: [2, 3], vers: [4, 2, 3, 1, 5], ecran: "A") { remises.append($0) }
        XCTAssertFalse(echoue)
        XCTAssertEqual(espaces.lire().pour("A")?.tous.map(\.id), [4, 2, 1, 3, 5], "2 reste rangé")
        XCTAssertEqual(remises, [true, false], "barre remise avant la bulle")
        XCTAssertEqual(signalements, [OperationsBureaux.texteRangementPartiel])
        XCTAssertEqual(annonces.count, 1, "pas de réussite annoncée")
    }

    /// Le pont coupé par ce deuxième échec : la bulle le dit, avec le bouton de Mission Control.
    func testOperations_pontCoupe_bulleMissionControl() async {
        let gestion = monter(pont: pontQuiRange(rangement: false))
        let operations = OperationsBureaux(gestion: gestion, espaces: espaces)
        operations.attendre = { _ in }
        var signalements: [Signalement] = []
        operations.annoncer = { _ in }
        operations.signaler = { signalements.append($0) }
        _ = await operations.ranger(3, rang: 0, ecran: "A")
        _ = await operations.ranger(3, rang: 0, ecran: "A")
        XCTAssertEqual(signalements.map(\.texte), [
            "macOS n'a pas répondu. Réessayez.",
            "macOS refuse de ranger les bureaux depuis Top Dock. Utilisez Mission Control.",
        ])
        XCTAssertEqual(signalements.map(\.missionControl), [false, true])
    }

    func testOperations_echec_bulleNeutre() async {
        let gestion = monter(pont: pontQuiRange(rangement: false))
        let operations = OperationsBureaux(gestion: gestion, espaces: espaces)
        var signalements: [String] = []
        operations.annoncer = { _ in }
        operations.signaler = { signalements.append($0.texte) }
        let range = await operations.ranger(3, rang: 0, ecran: "A")
        XCTAssertFalse(range)
        XCTAssertEqual(signalements, ["macOS n'a pas répondu. Réessayez."])
    }
}
