import XCTest
@testable import TopDock

/// Réglages factices des groupes : ce qui a été écrit.
@MainActor
final class MemoireGroupesFactice: MemoireGroupes {
    var donnees: Data?
    var ecritures = 0

    func lire() -> Data? {
        donnees
    }

    func ecrire(_ donnees: Data?) {
        self.donnees = donnees
        ecritures += 1
    }
}

/// Heures de lancement factices des processus (absent : le processus n'existe pas).
final class ProcessusFactice: Processus, @unchecked Sendable {
    private let verrou = NSLock()
    private var _lancements: [pid_t: UInt64] = [:]

    var lancements: [pid_t: UInt64] {
        get { verrou.withLock { _lancements } }
        set { verrou.withLock { _lancements = newValue } }
    }

    func lancement(_ pid: pid_t) -> UInt64? {
        lancements[pid]
    }
}

extension FenetresFactices {
    /// Les descriptions et l'affichage, sans doublon (toutes les fenêtres d'un processus).
    func toutes(de pid: pid_t) -> [DescriptionFenetre] {
        var vus = Set<CGWindowID>()
        return (descriptions + affichage).filter { $0.pid == pid && vus.insert($0.id).inserted }
    }
}

/// Groupes de fenêtres : état pur (création, appartenance, absorption, dissolution, renommage).
@MainActor
final class GroupesTests: XCTestCase {
    let f10 = Fenetre(id: 10, pid: 4, bundle: "app.a")
    let f11 = Fenetre(id: 11, pid: 4, bundle: "app.a")
    let f12 = Fenetre(id: 12, pid: 5, bundle: "app.b")
    let f20 = Fenetre(id: 20, pid: 6, bundle: "app.c")
    let f30 = Fenetre(id: 30, pid: 7, bundle: "app.d")

    private func membres(_ fenetres: [Fenetre]) -> [MembreGroupe] {
        fenetres.map { MembreGroupe($0) }
    }

    // MARK: - Création et appartenance

    func testCreer_nomParDefautPuisNumeroLibre() throws {
        var etat = EtatGroupes()
        let premier = try XCTUnwrap(etat.creer([f10, f11]))
        XCTAssertEqual(premier.nom, "Groupe 1")
        let second = try XCTUnwrap(etat.creer([f12, f20]))
        XCTAssertEqual(second.nom, "Groupe 2")
        etat.dissoudre(premier.id)
        XCTAssertEqual(etat.nomParDefaut, "Groupe 1", "le plus petit numéro libre")
    }

    func testCreer_sansDoublonDansLOrdre_auMoinsDeuxFenetres() throws {
        var etat = EtatGroupes()
        XCTAssertEqual(try XCTUnwrap(etat.creer([f12, f10, f12])).ids, [12, 10])
        XCTAssertNil(etat.creer([f20]), "un groupe a au moins deux fenêtres")
        XCTAssertNil(etat.creer([f20, f20]))
        XCTAssertNil(etat.creer([Fenetre]()))
    }

    func testAppartenanceUnique_regrouperRetireDeLAncien() throws {
        var etat = EtatGroupes()
        let ancien = try XCTUnwrap(etat.creer([f10, f11, f12]))
        let nouveau = try XCTUnwrap(etat.creer([f12, f20]))
        XCTAssertEqual(etat.groupe(id: ancien.id)?.ids, [10, 11])
        XCTAssertEqual(etat.groupe(de: 12)?.id, nouveau.id)
        XCTAssertEqual(etat.membres.count, 4, "chaque fenêtre une seule fois")
    }

    func testAppartenanceUnique_unGroupeReduitAUneFenetreEstDissous() throws {
        var etat = EtatGroupes()
        let ancien = try XCTUnwrap(etat.creer([f10, f11], nom: "Travail"))
        var dissous: [String] = []
        etat.creer(membres([f11, f12]), dissous: &dissous)
        XCTAssertNil(etat.groupe(id: ancien.id))
        XCTAssertNil(etat.groupe(de: 10))
        XCTAssertEqual(dissous, ["Travail"], "nom rendu pour l'annonce")
    }

    func testLimites_groupesEtMembres() {
        var etat = EtatGroupes()
        for numero in 0 ..< EtatGroupes.maximumGroupes {
            let base = CGWindowID(1000 + 2 * numero)
            etat.creer([Fenetre(id: base, pid: 1, bundle: "a"), Fenetre(id: base + 1, pid: 1, bundle: "a")])
        }
        let avant = etat
        XCTAssertNil(etat.creer([f10, f11]), "limite atteinte")
        XCTAssertEqual(etat, avant, "rien ne change")
        // Regrouper les deux fenêtres d'un groupe libère sa place.
        XCTAssertNotNil(etat.creer([Fenetre(id: 1000, pid: 1, bundle: "a"), Fenetre(id: 1001, pid: 1, bundle: "a")]))
        var grand = EtatGroupes()
        let beaucoup = (0 ..< 50).map { Fenetre(id: CGWindowID($0 + 1), pid: 1, bundle: "a") }
        XCTAssertEqual(grand.creer(beaucoup)?.membres.count, EtatGroupes.maximumMembres)
    }

    // MARK: - Absorber, ajouter

    func testGrouper_unGroupeToutEntierAbsorbeLesAutres() throws {
        var etat = EtatGroupes()
        let travail = try XCTUnwrap(etat.creer([f10, f11], nom: "Travail"))
        var dissous: [String] = []
        let resultat = etat.grouper(membres([f12, f10, f11]), dissous: &dissous)
        guard case let .agrandi(groupe, ajoutees) = resultat else { return XCTFail("\(String(describing: resultat))") }
        XCTAssertEqual(groupe.id, travail.id, "même identifiant")
        XCTAssertEqual(groupe.nom, "Travail", "même nom")
        XCTAssertEqual(groupe.ids, [10, 11, 12])
        XCTAssertEqual(ajoutees, 1)
        XCTAssertEqual(try BarresController.messageGroupement(XCTUnwrap(resultat)), "1 fenêtre ajoutée à Travail")
    }

    func testGrouper_sansGroupeEntier_unNouveauGroupe() throws {
        var etat = EtatGroupes()
        etat.creer([f10, f11, f12])
        var dissous: [String] = []
        let resultat = try XCTUnwrap(etat.grouper(membres([f10, f20]), dissous: &dissous))
        XCTAssertEqual(resultat.groupe.ids, [10, 20])
        XCTAssertEqual(etat.groupe(de: 11)?.ids, [11, 12])
        XCTAssertEqual(BarresController.messageGroupement(resultat), "Groupe 2 créé, 2 fenêtres")
    }

    func testGrouper_deuxGroupesEntiers_lePlusAncienAbsorbe() throws {
        var etat = EtatGroupes()
        let ancien = try XCTUnwrap(etat.creer([f10, f11]))
        etat.creer([f12, f20])
        var dissous: [String] = []
        let resultat = try XCTUnwrap(etat.grouper(membres([f12, f20, f10, f11]), dissous: &dissous))
        XCTAssertEqual(resultat.groupe.id, ancien.id)
        XCTAssertEqual(etat.groupes.count, 1)
        XCTAssertTrue(dissous.isEmpty, "un groupe vidé disparaît sans annonce")
    }

    func testAjouter_auPlusMaximumEtSansDoublon() throws {
        var etat = EtatGroupes()
        let groupe = try XCTUnwrap(etat.creer([f10, f11]))
        var dissous: [String] = []
        XCTAssertEqual(etat.ajouter(membres([f11, f12, f12]), a: groupe.id, dissous: &dissous), 1)
        XCTAssertEqual(etat.groupe(id: groupe.id)?.ids, [10, 11, 12])
        XCTAssertEqual(etat.ajouter(membres([f20]), a: UUID(), dissous: &dissous), 0)
    }

    // MARK: - Renommer, dissoudre, retirer, nettoyer

    func testRenommer_sansEspacesEtBorne() throws {
        var etat = EtatGroupes()
        let groupe = try XCTUnwrap(etat.creer([f10, f11]))
        XCTAssertTrue(etat.renommer(groupe.id, en: "  Travail \n"))
        XCTAssertEqual(etat.groupe(id: groupe.id)?.nom, "Travail")
        XCTAssertFalse(etat.renommer(groupe.id, en: "   "), "vide : refusé")
        etat.renommer(groupe.id, en: String(repeating: "x", count: 200))
        XCTAssertEqual(etat.groupe(id: groupe.id)?.nom.count, EtatGroupes.longueurNom)
        XCTAssertFalse(etat.renommer(UUID(), en: "Autre"))
    }

    func testNomDeLaCopie() {
        var etat = EtatGroupes()
        XCTAssertEqual(etat.nomCopie(de: "Travail"), "Travail copie")
        etat.creer([f10, f11], nom: "Travail copie")
        XCTAssertEqual(etat.nomCopie(de: "Travail"), "Travail copie 2")
        etat.creer([f12, f20], nom: "Travail copie 2")
        XCTAssertEqual(etat.nomCopie(de: "Travail"), "Travail copie 3")
        XCTAssertLessThanOrEqual(etat.nomCopie(de: String(repeating: "x", count: 60)).count, EtatGroupes.longueurNom)
    }

    func testDissoudre_lesFenetresNeSontPlusGroupees() throws {
        var etat = EtatGroupes()
        let groupe = try XCTUnwrap(etat.creer([f10, f20]))
        XCTAssertEqual(etat.dissoudre(groupe.id)?.ids, [10, 20])
        XCTAssertNil(etat.groupe(de: 10))
        XCTAssertTrue(etat.estVide)
        XCTAssertNil(etat.dissoudre(groupe.id))
    }

    func testRetirer_unGroupeDUneFenetreEstDissous() {
        var etat = EtatGroupes()
        etat.creer([f10, f11, f12], nom: "Travail")
        XCTAssertEqual(etat.retirer([11]), [], "il en reste deux")
        XCTAssertEqual(etat.retirer([12]), ["Travail"])
        XCTAssertTrue(etat.estVide)
        etat.creer([f10, f11], nom: "Vide")
        XCTAssertEqual(etat.retirer([10, 11]), [], "vide : disparaît sans annonce")
    }

    func testNettoyer_retireLesDisparues() throws {
        var etat = EtatGroupes()
        let garde = try XCTUnwrap(etat.creer([f10, f11, f12]))
        etat.creer([f20, f30], nom: "Seul")
        XCTAssertEqual(etat.nettoyer { $0.id != 11 && $0.id != 20 }, ["Seul"])
        XCTAssertEqual(etat.groupe(id: garde.id)?.ids, [10, 12])
        XCTAssertEqual(etat.nettoyer { _ in true }, [], "rien ne change")
    }

    // MARK: - Ordre des logos et du premier plan

    func testRegrouper_lesLogosDUnGroupeCoteACote() {
        let groupe = UUID()
        let fenetres = [f10, f11, f12, f20]
        let regroupees = OrdreGroupes.regrouper(fenetres, groupeDe: [10: groupe, 20: groupe])
        XCTAssertEqual(regroupees.map(\.id), [10, 20, 11, 12], "à la place du premier, dans leur ordre")
        XCTAssertEqual(OrdreGroupes.regrouper(fenetres, groupeDe: [:]), fenetres)
        let deux = UUID()
        let melange = OrdreGroupes.regrouper(fenetres, groupeDe: [11: groupe, 20: groupe, 10: deux, 12: deux])
        XCTAssertEqual(melange.map(\.id), [10, 12, 11, 20])
    }

    func testPremierPlan_dansLOrdreDesLogos() {
        let f30 = Fenetre(id: 30, pid: 9, bundle: "app.z")
        let ordre = OrdreGroupes.gaucheADroite([f10, f11, f12, f30], logos: [12, 99, 10, 11])
        XCTAssertEqual(ordre.map(\.id), [12, 10, 11, 30], "de gauche à droite, une fenêtre sans logo à la fin")
    }

    func testPremierPlan_uneActivationParApp_leveesDeDroiteAGauche_focusAGauche() {
        // f10 et f11 : app 4 ; f20 : app 6. De gauche à droite : 20, 10, 11.
        let etapes = OrdreGroupes.etapesPremierPlan([f20, f10, f11])
        XCTAssertEqual(etapes, [
            .activer(4, principale: 11), .lever(11, pid: 4), .lever(10, pid: 4),
            .activer(6, principale: 20), .lever(20, pid: 6),
            .focus(20, pid: 6),
        ], "chaque fenêtre levée son app devant ; celle de gauche finit devant avec le focus")
        // Apps mêlées (A1, B1, A2) : une activation à chaque changement d'app.
        let melees = OrdreGroupes.etapesPremierPlan([f10, f20, f11])
        XCTAssertEqual(melees, [
            .activer(4, principale: 11), .lever(11, pid: 4),
            .activer(6, principale: 20), .lever(20, pid: 6),
            .activer(4, principale: 10), .lever(10, pid: 4),
            .focus(10, pid: 4),
        ])
        XCTAssertTrue(OrdreGroupes.etapesPremierPlan([]).isEmpty)
    }

    func testSuites_logosContigusDUnMemeGroupe() {
        let groupe = UUID()
        let autre = UUID()
        let suites = BarreVue.suites(
            [1, 2, 3, 4, 5, 6],
            groupeDe: [1: groupe, 2: groupe, 4: autre, 5: groupe, 6: groupe]
        )
        XCTAssertEqual(suites, [
            SuiteGroupe(groupe: groupe, logos: [1, 2]),
            SuiteGroupe(groupe: autre, logos: [4]),
            SuiteGroupe(groupe: groupe, logos: [5, 6]),
        ], "une suite par place : un groupe coupé (en cours de regroupement) a deux fonds")
        XCTAssertTrue(BarreVue.suites([1, 2], groupeDe: [:]).isEmpty)
        let cadre = StyleFondGroupe.cadre([
            CGRect(x: 24.3, y: 2, width: 20, height: 20),
            CGRect(x: 47.3, y: 2, width: 20, height: 20),
        ])
        XCTAssertEqual(cadre, CGRect(x: 22.8, y: 0.5, width: 46, height: 23), "les deux logos et une marge")
        XCTAssertNil(StyleFondGroupe.cadre([]))
    }

    func testTeintes_douces_bordeesAvecLeContraste() {
        let neutre = TeinteFondGroupe.pour(.automatique, sombre: true, contraste: false)
        XCTAssertEqual(neutre.remplissage.alpha, 0.18, accuracy: 0.001)
        XCTAssertNil(neutre.bordure)
        XCTAssertEqual(
            TeinteFondGroupe.pour(.automatique, sombre: false, contraste: false).remplissage.alpha,
            0.1,
            accuracy: 0.001
        )
        let bleu = TeinteFondGroupe.pour(.bleu, sombre: true, contraste: true)
        XCTAssertEqual(bleu.remplissage.alpha, 0.55, accuracy: 0.001)
        XCTAssertEqual(bleu.bordure?.alpha ?? 0, 1, accuracy: 0.001)
        for couleur in CouleurGroupe.allCases {
            for sombre in [true, false] {
                let teinte = TeinteFondGroupe.pour(couleur, sombre: sombre, contraste: false)
                XCTAssertLessThanOrEqual(teinte.remplissage.alpha, 0.45, "\(couleur) : les logos restent lisibles")
                XCTAssertGreaterThan(teinte.remplissage.alpha, 0.05, "\(couleur) : visible")
            }
        }
    }

    // MARK: - Textes

    func testLibelleDUnLogoGroupe() {
        XCTAssertEqual(
            TextesAccessibilite.logo(
                app: "Safari",
                titre: "Rapport",
                rang: 1,
                total: 1,
                selectionne: true,
                groupe: "Travail"
            ),
            "Safari, Rapport, dans le groupe Travail, sélectionné"
        )
        XCTAssertEqual(
            TextesAccessibilite.logo(app: "Safari", titre: nil, rang: 1, total: 1, groupe: "Groupe 1"),
            "Safari, dans Groupe 1"
        )
        XCTAssertEqual(TextesAccessibilite.fenetresDuGroupe("Groupe 2"), "Fenêtres de Groupe 2")
        XCTAssertEqual(TextesAccessibilite.dansLeGroupe("Groupe 12"), "dans Groupe 12")
        // Un nom choisi qui commence par « Groupe » n'est pas un nom par défaut.
        XCTAssertEqual(TextesAccessibilite.dansLeGroupe("Groupes clients"), "dans le groupe Groupes clients")
        XCTAssertEqual(TextesAccessibilite.dansLeGroupe("Groupe Travail"), "dans le groupe Groupe Travail")
        XCTAssertEqual(TextesAccessibilite.dansLeGroupe("Groupe 1 copie"), "dans le groupe Groupe 1 copie")
        XCTAssertEqual(TextesAccessibilite.dansLeGroupe("Groupe "), "dans le groupe Groupe ")
        XCTAssertEqual(TextesAccessibilite.fenetresDuGroupe("Groupes clients"), "Fenêtres du groupe Groupes clients")
        XCTAssertEqual(TextesAccessibilite.fenetresDuGroupe("Travail"), "Fenêtres du groupe Travail")
    }

    func testMessagePremierPlan() {
        XCTAssertEqual(
            BarresController.messagePremierPlan("Travail", levees: 3, ailleurs: 0),
            "Travail au premier plan, 3 fenêtres"
        )
        XCTAssertEqual(
            BarresController.messagePremierPlan("Travail", levees: 1, ailleurs: 2),
            "Travail au premier plan, 1 fenêtre ; 2 fenêtres sont sur d'autres bureaux"
        )
        XCTAssertEqual(
            BarresController.messagePremierPlan("Travail", levees: 0, ailleurs: 1),
            "Aucune fenêtre de Travail n'est passée devant ; 1 fenêtre est sur un autre bureau"
        )
    }

    func testRaccourcisDEdition_duChampDeRenommage() {
        XCTAssertEqual(RenommageGroupe.actionEdition(touche: "v", modificateurs: .command), #selector(NSText.paste(_:)))
        XCTAssertEqual(RenommageGroupe.actionEdition(touche: "X", modificateurs: .command), #selector(NSText.cut(_:)))
        XCTAssertEqual(RenommageGroupe.actionEdition(touche: "c", modificateurs: .command), #selector(NSText.copy(_:)))
        XCTAssertEqual(
            RenommageGroupe.actionEdition(touche: "a", modificateurs: .command),
            #selector(NSText.selectAll(_:))
        )
        XCTAssertEqual(RenommageGroupe.actionEdition(touche: "z", modificateurs: .command), Selector(("undo:")))
        XCTAssertEqual(
            RenommageGroupe.actionEdition(touche: "z", modificateurs: [.command, .shift]),
            Selector(("redo:"))
        )
        XCTAssertNil(RenommageGroupe.actionEdition(touche: "v", modificateurs: [.command, .option]))
        XCTAssertNil(RenommageGroupe.actionEdition(touche: "v", modificateurs: []))
    }
}
