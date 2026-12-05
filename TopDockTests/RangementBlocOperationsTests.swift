import XCTest
@testable import TopDock

/// Ranger plusieurs bureaux sous `OperationsBureaux`, cas limites : un déplacement du milieu arrivé en retard, un
/// bureau ou l'écran partis entre deux déplacements, un autre changement d'ordre pendant l'attente.
@MainActor
final class RangementBlocOperationsTests: BancGestionParPont {
    private var annonces: [String] = []
    private var signalements: [String] = []
    private var retirees: [String] = []
    private var remises: [Bool] = []

    private func operations(_ gestion: GestionParPont) -> OperationsBureaux {
        espaces.ecrans = [Fabrique.bureaux("A", [1, 2, 3, 4, 5], actif: 1)]
        let operations = OperationsBureaux(gestion: gestion, espaces: espaces)
        operations.attendre = { _ in }
        operations.annoncer = { [unowned self] in annonces.append($0) }
        operations.signaler = { [unowned self] in signalements.append($0.texte) }
        operations.retirerSignalement = { [unowned self] in retirees.append($0) }
        return operations
    }

    private func ordre() -> [UInt64]? {
        espaces.lire().pour("A")?.tous.map(\.id)
    }

    /// Le deuxième déplacement sur trois arrive en retard : l'échec ne compte plus (le pont est noté réussi), mais
    /// le troisième n'a pas été fait : la bulle reste et la barre n'est pas remise une seconde fois.
    func testRetardDUnDeplacementDuMilieu_laBulleReste() async {
        let gestion = monter(pont: pontQuiRange())
        let operations = operations(gestion)
        let attente = AttenteFactice()
        operations.attendre = { try await attente.attendre($0) }
        let reussi = pont.rangement
        pont.rangement = { bureau, ecran, rang in bureau == 4 || reussi(bureau, ecran, rang) }
        let range = await operations
            .ranger(bloc: [3, 4, 5], vers: [3, 4, 5, 1, 2], ecran: "A") { self.remises.append($0) }
        XCTAssertFalse(range)
        XCTAssertEqual(ordre(), [3, 1, 2, 4, 5])
        XCTAssertEqual(signalements, [OperationsBureaux.texteRangementPartiel])
        XCTAssertEqual(remises, [false])

        espaces.rangerBureau(4, rang: 1, ecran: "A")
        await attente.avancer(.milliseconds(500))
        await attendreQue("vu en retard") { gestion.derniere?.voie == .pont }
        XCTAssertEqual(gestion.derniere, OperationBureauxNotee(genre: .rangement, voie: .pont))
        XCTAssertTrue(retirees.isEmpty, "la bulle reste : 5 n'a pas été rangé")
        XCTAssertEqual(remises, [false])
        XCTAssertTrue(annonces.isEmpty)
    }

    /// Le premier déplacement échoue, puis arrive en retard : le second n'avait plus rien à faire, l'ordre final est
    /// atteint : réussite, bulle retirée, barre remise.
    func testRetard_ordreFinalAtteint_reussite() async {
        let gestion = monter(pont: pontQuiRange(rangement: false))
        let operations = operations(gestion)
        let attente = AttenteFactice()
        operations.attendre = { try await attente.attendre($0) }
        // 2 et 4 posés au rang 2 parmi 1, 3, 5 : 2 va après 3, et 4 est déjà après 2.
        let range = await operations.ranger(bloc: [2, 4], vers: [1, 3, 2, 4, 5], ecran: "A") {
            self.remises.append($0)
        }
        XCTAssertFalse(range)
        XCTAssertEqual(pont.demandesRangement.map(\.bureau), [2])
        XCTAssertEqual(signalements, ["macOS n'a pas répondu. Réessayez."], "rien n'a bougé : pas « en partie »")
        espaces.rangerBureau(2, rang: 2, ecran: "A")
        await attente.avancer(.milliseconds(500))
        await attendreQue("vu en retard") { !retirees.isEmpty }
        XCTAssertEqual(remises, [false, true])
        XCTAssertEqual(annonces, ["Bureaux déplacés, maintenant bureaux 3 et 4"])
    }

    /// Un bureau du bloc parti pendant le déplacement d'un autre (app sortie du plein écran) est sauté : les autres
    /// se rangent quand même, et l'annonce ne compte que ceux qui restent.
    func testBureauParti_estSaute() async {
        let gestion = monter()
        let operations = operations(gestion)
        pont.rangement = { [espaces] bureau, ecran, rang in
            espaces.rangerBureau(bureau, rang: rang, ecran: ecran)
            if bureau == 3 {
                espaces.retirerBureau(4, ecran: ecran)
            }
            return true
        }
        let range = await operations
            .ranger(bloc: [3, 4, 5], vers: [3, 4, 5, 1, 2], ecran: "A") { self.remises.append($0) }
        XCTAssertTrue(range)
        XCTAssertEqual(pont.demandesRangement.map(\.bureau), [3, 5])
        XCTAssertEqual(ordre(), [3, 5, 1, 2])
        XCTAssertEqual(remises, [true])
        XCTAssertEqual(annonces, ["Bureaux déplacés, maintenant bureaux 1 et 2"])
        XCTAssertTrue(signalements.isEmpty)
    }

    /// L'écran disparaît pendant le deuxième déplacement : rien à signaler, la barre est remise d'après l'ordre lu.
    func testEcranParti_rienASignaler() async {
        let gestion = monter()
        let operations = operations(gestion)
        pont.rangement = { [espaces] bureau, ecran, rang in
            if bureau == 4 {
                espaces.ecrans = []
            } else {
                espaces.rangerBureau(bureau, rang: rang, ecran: ecran)
            }
            return true
        }
        let range = await operations.ranger(bloc: [3, 4], vers: [3, 4, 1, 2, 5], ecran: "A") { self.remises.append($0) }
        XCTAssertFalse(range)
        XCTAssertEqual(remises, [false])
        XCTAssertTrue(signalements.isEmpty)
        XCTAssertTrue(annonces.isEmpty)
        XCTAssertEqual(gestion.derniere, OperationBureauxNotee(genre: .rangement, voie: .pont), "pas d'échec compté")
    }

    /// Un autre bureau déplacé pendant l'attente (Mission Control) ne cache pas un déplacement réussi : le bureau
    /// est entre les voisins attendus, la suite continue.
    func testAutreChangementPendantLAttente_deplacementConfirme() async {
        let gestion = monter()
        let operations = operations(gestion)
        pont.rangement = { [espaces] bureau, ecran, rang in
            espaces.rangerBureau(bureau, rang: rang, ecran: ecran)
            if bureau == 4 {
                espaces.rangerBureau(3, rang: 2, ecran: ecran)
            }
            return true
        }
        let range = await operations.ranger(bloc: [4, 5], vers: [4, 5, 1, 2, 3], ecran: "A") {
            self.remises.append($0)
        }
        XCTAssertTrue(range)
        XCTAssertEqual(ordre(), [4, 5, 1, 3, 2], "2 et 3 échangés pendant l'attente : rien n'est défait")
        XCTAssertEqual(remises, [true])
    }

    // MARK: - Guet et bureaux partis

    /// Un bureau parti pendant son propre déplacement est sauté comme un bureau parti avant : la suite continue.
    func testBureauPartiPendantSonDeplacement_estSaute() async {
        let gestion = monter()
        let operations = operations(gestion)
        pont.rangement = { [espaces] bureau, ecran, rang in
            if bureau == 4 {
                espaces.retirerBureau(4, ecran: ecran)
            } else {
                espaces.rangerBureau(bureau, rang: rang, ecran: ecran)
            }
            return true
        }
        let range = await operations.ranger(bloc: [3, 4, 5], vers: [3, 4, 5, 1, 2], ecran: "A") {
            self.remises.append($0)
        }
        XCTAssertTrue(range)
        XCTAssertEqual(ordre(), [3, 5, 1, 2])
        XCTAssertTrue(signalements.isEmpty)
    }

    /// Un bureau du bloc sauté n'arrête pas le guet : le dernier déplacement arrivé en retard atteint l'ordre final
    /// (sans le bureau parti), la bulle est retirée.
    func testGuet_bureauSaute_puisDernierEnRetard() async {
        let gestion = monter()
        let operations = operations(gestion)
        let attente = AttenteFactice()
        operations.attendre = { try await attente.attendre($0) }
        pont.rangement = { [espaces] bureau, ecran, rang in
            if bureau == 3 {
                espaces.rangerBureau(3, rang: rang, ecran: ecran)
                espaces.retirerBureau(4, ecran: ecran)
            }
            return true
        }
        let range = await operations.ranger(bloc: [3, 4, 5], vers: [3, 4, 5, 1, 2], ecran: "A") {
            self.remises.append($0)
        }
        XCTAssertFalse(range)
        XCTAssertEqual(signalements, [OperationsBureaux.texteRangementPartiel])
        espaces.rangerBureau(5, rang: 1, ecran: "A")
        await attente.avancer(.milliseconds(500))
        await attendreQue("vu en retard") { !retirees.isEmpty }
        XCTAssertEqual(remises, [false, true])
        XCTAssertEqual(annonces, ["Bureaux déplacés, maintenant bureaux 1 et 2"])
    }

    /// Le déplacement en échec arrive en retard pendant qu'un autre bureau change de place : reconnu à ses voisins,
    /// l'échec ne compte plus ; l'ordre final n'est pas atteint, la bulle reste.
    func testGuet_retardPendantUnAutreChangement_reconnu() async {
        let gestion = monter(pont: pontQuiRange(rangement: false))
        let operations = operations(gestion)
        let attente = AttenteFactice()
        operations.attendre = { try await attente.attendre($0) }
        let range = await operations.ranger(bloc: [4, 5], vers: [4, 5, 1, 2, 3], ecran: "A") {
            self.remises.append($0)
        }
        XCTAssertFalse(range)
        espaces.rangerBureau(4, rang: 0, ecran: "A")
        espaces.rangerBureau(3, rang: 2, ecran: "A")
        await attente.avancer(.milliseconds(500))
        await attendreQue("vu en retard") { gestion.derniere?.voie == .pont }
        XCTAssertTrue(retirees.isEmpty)
        XCTAssertEqual(remises, [false])
    }

    /// Le bureau du déplacement en échec est fermé pendant l'attente : l'ordre final paraît atteint parmi ceux qui
    /// restent (bulle retirée, barre remise), mais l'échec du pont reste compté.
    func testGuet_bureauEnEchecFerme_echecResteCompte() async {
        let gestion = monter(pont: pontQuiRange(rangement: false))
        let operations = operations(gestion)
        let attente = AttenteFactice()
        operations.attendre = { try await attente.attendre($0) }
        let range = await operations.ranger(bloc: [2, 4], vers: [1, 3, 2, 4, 5], ecran: "A") {
            self.remises.append($0)
        }
        XCTAssertFalse(range)
        let echec = gestion.derniere
        espaces.retirerBureau(2, ecran: "A")
        await attente.avancer(.milliseconds(500))
        await attendreQue("ordre final vu") { !retirees.isEmpty }
        XCTAssertEqual(remises, [false, true])
        XCTAssertEqual(gestion.derniere, echec, "le pont n'est pas crédité")
        XCTAssertNotEqual(gestion.derniere?.voie, .pont)
    }
}
