import XCTest
@testable import TopDock

/// Service des groupes et format gardé dans les réglages : version, champs facultatifs, bornes, heure
/// de lancement des processus, événements.
@MainActor
final class GroupesPersistanceTests: XCTestCase {
    let f10 = Fenetre(id: 10, pid: 4, bundle: "app.a")
    let f11 = Fenetre(id: 11, pid: 4, bundle: "app.a")
    let f12 = Fenetre(id: 12, pid: 5, bundle: "app.b")
    let f20 = Fenetre(id: 20, pid: 6, bundle: "app.c")

    func testRelance_avecLesMemesGroupes() throws {
        let memoire = MemoireGroupesFactice()
        let service = Groupes(memoire: memoire)
        let groupe = try XCTUnwrap(service.creer([f10, f12], nom: nil))
        service.renommer(groupe.id, en: "Travail")
        XCTAssertEqual(memoire.ecritures, 2, "écrit après chaque changement")
        let relance = Groupes(memoire: memoire)
        XCTAssertEqual(relance.etat, service.etat)
        XCTAssertEqual(relance.etat.groupe(de: 12)?.nom, "Travail")
        service.dissoudre(groupe.id)
        XCTAssertNil(memoire.donnees, "plus de groupe : la clé est effacée")
    }

    func testFormat_versionneEtLisible() throws {
        var etat = EtatGroupes()
        etat.creer([f10, f11], nom: "A")
        let objet = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(etat.encoder())) as? [String: Any])
        XCTAssertEqual(objet["version"] as? Int, EtatGroupes.version)
        XCTAssertNotNil(objet["groupes"])
    }

    func testFormat_champsFacultatifsEtInconnus() throws {
        let json = """
        {"version": 7, "autre": true, "groupes": [
          {"membres": [{"id": 10, "pid": 4, "bundle": "app.a", "futur": 1}, {"id": 11, "pid": 4, "bundle": "app.a"},
                       {"id": "x"}, {"pid": 4}]},
          {"id": "00000000-0000-0000-0000-000000000001", "nom": "Sans fenêtres"}
        ]}
        """
        let etat = try XCTUnwrap(EtatGroupes.decoder(Data(json.utf8)))
        XCTAssertEqual(etat.groupes.count, 1)
        XCTAssertEqual(etat.groupes.first?.ids, [10, 11], "une fenêtre illisible est écartée, pas les autres")
        XCTAssertEqual(etat.groupes.first?.nom, "Groupe 1", "sans nom : le nom par défaut")
    }

    func testCouleur_gardeeAuRelancement_etEvenement() throws {
        let memoire = MemoireGroupesFactice()
        let service = Groupes(memoire: memoire)
        var evenements: [EvenementGroupes] = []
        service.changement = { evenements.append($0) }
        let groupe = try XCTUnwrap(service.creer([f10, f12], nom: "Travail"))
        XCTAssertEqual(groupe.couleur, .automatique, "par défaut")
        XCTAssertTrue(service.colorer(groupe.id, en: .bleu))
        XCTAssertFalse(service.colorer(groupe.id, en: .bleu), "déjà bleu : rien")
        XCTAssertFalse(service.colorer(UUID(), en: .rouge), "groupe inconnu")
        XCTAssertEqual(evenements.last, .colore(groupe.id))
        XCTAssertEqual(evenements.count, 2)
        XCTAssertEqual(Groupes(memoire: memoire).etat.groupe(de: 10)?.couleur, .bleu)
    }

    func testCouleur_decodageTolerant() throws {
        let json = """
        {"version": 1, "groupes": [
          {"nom": "Ancien",
           "membres": [{"id": 10, "pid": 4, "bundle": "app.a"}, {"id": 11, "pid": 4, "bundle": "app.a"}]},
          {"nom": "Futur", "couleur": "turquoise",
           "membres": [{"id": 20, "pid": 6, "bundle": "app.c"}, {"id": 21, "pid": 6, "bundle": "app.c"}]},
          {"nom": "Abîmé", "couleur": 3,
           "membres": [{"id": 30, "pid": 6, "bundle": "app.c"}, {"id": 31, "pid": 6, "bundle": "app.c"}]},
          {"nom": "Vert", "couleur": "vert",
           "membres": [{"id": 40, "pid": 6, "bundle": "app.c"}, {"id": 41, "pid": 6, "bundle": "app.c"}]}
        ]}
        """
        let etat = try XCTUnwrap(EtatGroupes.decoder(Data(json.utf8)))
        XCTAssertEqual(etat.groupes.map(\.couleur), [.automatique, .automatique, .automatique, .vert])
        XCTAssertEqual(etat.groupes.count, 4, "une couleur illisible ne fait pas perdre le groupe")
    }

    func testCouleur_automatiqueNonEcrite() throws {
        var etat = EtatGroupes()
        let groupe = try XCTUnwrap(etat.creer([f10, f11], nom: "A"))
        let texte = try XCTUnwrap(etat.encoder().flatMap { String(bytes: $0, encoding: .utf8) })
        XCTAssertFalse(texte.contains("couleur"), "format d'avant tant qu'aucune couleur n'est choisie")
        etat.colorer(groupe.id, en: .rose)
        let colore = try XCTUnwrap(etat.encoder().flatMap { String(bytes: $0, encoding: .utf8) })
        XCTAssertTrue(colore.contains("\"couleur\":\"rose\""))
    }

    func testFormat_donneesAbimeesOuTropGrosses_ignorees() {
        let memoire = MemoireGroupesFactice()
        memoire.donnees = Data("pas du json".utf8)
        XCTAssertTrue(Groupes(memoire: memoire).etat.estVide)
        XCTAssertNil(EtatGroupes.decoder(Data(count: EtatGroupes.tailleMaximale + 1)))
    }

    func testFormat_lectureBorneeSansDoublonDeFenetreNiDIdentifiant() throws {
        struct Brut: Encodable {
            let groupes: [GroupeFenetres]
        }
        let id = UUID()
        let premier = GroupeFenetres(id: id, nom: "  ", membres: [MembreGroupe(f10), MembreGroupe(f11)])
        let memeId = GroupeFenetres(id: id, nom: "Double", membres: [MembreGroupe(f12), MembreGroupe(f20)])
        let doublon = GroupeFenetres(id: UUID(), nom: "B", membres: [MembreGroupe(f10), MembreGroupe(f12)])
        let trop: [GroupeFenetres] = (0 ..< 40).map { (rang: Int) -> GroupeFenetres in
            let base = CGWindowID(500 + 2 * rang)
            let membres = [MembreGroupe(id: base, pid: 1, bundle: "a"), MembreGroupe(id: base + 1, pid: 1, bundle: "a")]
            return GroupeFenetres(id: UUID(), nom: "G\(rang)", membres: membres)
        }
        let donnees = try JSONEncoder().encode(Brut(groupes: [premier, memeId, doublon] + trop))
        let etat = try XCTUnwrap(EtatGroupes.decoder(donnees))
        XCTAssertEqual(etat.groupes.count, EtatGroupes.maximumGroupes)
        XCTAssertEqual(etat.groupes.first?.nom, "Groupe 1", "nom vide remplacé")
        XCTAssertNil(etat.groupe(de: 20), "identifiant en double : écarté")
        XCTAssertNil(etat.groupe(id: doublon.id), "une fenêtre déjà prise : il ne restait qu'une fenêtre")
    }

    func testMemoire_auDelaDeLaBorne_gardeLAncienneValeur() throws {
        let reglages = try XCTUnwrap(UserDefaults(suiteName: "topdock.tests.groupes.\(UUID().uuidString)"))
        let memoire = MemoireGroupesReglages(reglages: reglages)
        memoire.ecrire(Data("ancienne".utf8))
        memoire.ecrire(Data(count: EtatGroupes.tailleMaximale + 1))
        XCTAssertEqual(memoire.lire(), Data("ancienne".utf8))
        memoire.ecrire(nil)
        XCTAssertNil(memoire.lire())
    }

    // MARK: - Heure de lancement

    func testLancement_noteALEntreeEtCompareAuChargement() {
        let memoire = MemoireGroupesFactice()
        let processus = ProcessusFactice()
        processus.lancements = [4: 100, 5: 200, 6: 300]
        let service = Groupes(memoire: memoire, processus: processus)
        service.creer([f10, f11, f12], nom: "Travail")
        service.creer([f20, Fenetre(id: 21, pid: 6, bundle: "app.c")], nom: "Parti")
        XCTAssertEqual(service.etat.groupe(de: 10)?.membres.first?.lancement, 100)
        // L'app 5 a été relancée (même numéro, autre heure), l'app 6 a quitté.
        processus.lancements = [4: 100, 5: 999]
        let relance = Groupes(memoire: memoire, processus: processus)
        XCTAssertEqual(relance.etat.groupe(de: 10)?.ids, [10, 11])
        XCTAssertNil(relance.etat.groupe(de: 12))
        XCTAssertNil(relance.etat.groupe(de: 20))
    }

    // MARK: - Événements

    func testService_publieSesEvenements() throws {
        let service = Groupes(memoire: nil)
        var recus: [EvenementGroupes] = []
        service.changement = { recus.append($0) }
        let groupe = try XCTUnwrap(service.creer([f10, f11, f12], nom: "A"))
        service.renommer(groupe.id, en: "B")
        service.ajouter([f20], a: groupe.id)
        service.retirer([10])
        service.nettoyer { _ in true }
        service.retirer([11, 12])
        XCTAssertEqual(recus, [
            .cree(groupe.id),
            .renomme(groupe.id),
            .agrandi(groupe.id),
            .retirees(dissous: []),
            .retirees(dissous: ["B"]),
        ])
        XCTAssertTrue(service.etat.estVide)
    }

    func testService_grouperDejaGroupe_rienNePart() {
        let service = Groupes(memoire: nil)
        service.creer([f10, f11], nom: "A")
        var recus = 0
        service.changement = { _ in recus += 1 }
        XCTAssertEqual(
            service.grouper([f11, f10]).map(BarresController.messageGroupement),
            "Ces fenêtres forment déjà A"
        )
        XCTAssertEqual(recus, 0)
    }
}
