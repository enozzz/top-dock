import XCTest
@testable import TopDock

/// Un groupe vit sur un seul bureau, son ancre : une fenêtre qui en part de façon sûre (deux lectures
/// de suite et 2,5 s) en sort (règle pure, service des groupes, lecture de l'index).
@MainActor
final class BureauxGroupesTests: XCTestCase {
    let f10 = Fenetre(id: 10, pid: 4, bundle: "app.a")
    let f11 = Fenetre(id: 11, pid: 4, bundle: "app.a")
    let f12 = Fenetre(id: 12, pid: 5, bundle: "app.b")
    let f13 = Fenetre(id: 13, pid: 6, bundle: "app.c")

    /// Bureaux ordinaires des lectures (sauf mention).
    let ordinaires: Set<UInt64> = [1, 2, 3]

    func lecture(
        _ parBureau: [UInt64: [CGWindowID]],
        a instant: Double,
        recence: [CGWindowID: Int] = [:],
        ordinaires: Set<UInt64>? = nil,
        ecrans: Set<String> = ["A"]
    ) -> LectureBureauxGroupes {
        LectureBureauxGroupes(
            parBureau: parBureau,
            recence: recence,
            ordinaires: ordinaires ?? self.ordinaires,
            ecrans: ecrans,
            instant: instant
        )
    }

    func groupes(_ fenetres: [Fenetre]...) throws -> [GroupeFenetres] {
        var etat = EtatGroupes()
        for liste in fenetres {
            _ = try XCTUnwrap(etat.creer(liste))
        }
        return etat.groupes
    }

    /// Événements reçus du service.
    var recus: [EvenementGroupes] = []

    /// Le service avec un groupe des fenêtres données ; ses événements vont dans `recus`.
    func monterService(
        _ fenetres: [Fenetre],
        memoire: MemoireGroupesFactice? = nil,
        bureauxDe: ((CGWindowID) -> [UInt64])? = nil,
        horloge: @escaping () -> Double = { 0 }
    ) throws -> (Groupes, GroupeFenetres) {
        let service = Groupes(memoire: memoire, bureauxDe: bureauxDe, horloge: horloge)
        let groupe = try XCTUnwrap(service.creer(fenetres, nom: "Travail"))
        recus = []
        service.changement = { [unowned self] in recus.append($0) }
        return (service, groupe)
    }

    // MARK: - Règle pure

    func testFenetreDeplacee_sortApresDeuxLecturesEt2s5() throws {
        var suivi = BureauxGroupes()
        let groupes = try groupes([f10, f11, f12])
        XCTAssertTrue(suivi.lire(lecture([1: [10, 11, 12]], a: 0), groupes: groupes).estVide)
        XCTAssertEqual(suivi.ancre[groupes[0].id], 1)
        XCTAssertTrue(suivi.lire(lecture([1: [10, 11], 2: [12]], a: 3), groupes: groupes).estVide, "une lecture")
        XCTAssertEqual(suivi.lire(lecture([1: [10, 11], 2: [12]], a: 6), groupes: groupes).bureaux, [12: 2])
    }

    func testDeuxLecturesRapprochees_rienNeSort() throws {
        var suivi = BureauxGroupes()
        let groupes = try groupes([f10, f11, f12])
        _ = suivi.lire(lecture([1: [10, 11, 12]], a: 0), groupes: groupes)
        let partie = [UInt64(1): [CGWindowID(10), 11], 2: [12]]
        XCTAssertTrue(suivi.lire(lecture(partie, a: 3), groupes: groupes).estVide)
        XCTAssertTrue(suivi.lire(lecture(partie, a: 3.4), groupes: groupes).estVide, "0,4 s : pas assez")
        XCTAssertTrue(suivi.lire(lecture(partie, a: 4), groupes: groupes).estVide, "1 s : pas assez")
        XCTAssertEqual(
            suivi.lire(lecture(partie, a: 5.5), groupes: groupes).bureaux,
            [12: 2],
            "2,5 s depuis la première"
        )
    }

    /// Sans changement des écrans : deux fenêtres lues sur trois (la troisième réduite) partent ensemble,
    /// le groupe les suit.
    func testUneReduite_lesDeuxAutresEnsembleAilleurs_ilSuit() throws {
        var suivi = BureauxGroupes()
        let groupes = try groupes([f10, f11, f12])
        _ = suivi.lire(lecture([1: [10, 11, 12]], a: 0), groupes: groupes)
        XCTAssertTrue(suivi.lire(lecture([2: [10, 11]], a: 3), groupes: groupes).estVide)
        XCTAssertTrue(suivi.lire(lecture([2: [10, 11]], a: 6), groupes: groupes).estVide)
        XCTAssertEqual(suivi.ancre[groupes[0].id], 2, "le groupe a suivi")
        // Une seule fenêtre lue ne fait pas suivre le groupe : elle sort.
        _ = suivi.lire(lecture([3: [10], 2: [11]], a: 9), groupes: groupes)
        XCTAssertEqual(suivi.lire(lecture([3: [10], 2: [11]], a: 12), groupes: groupes).bureaux, [10: 3])
    }

    func testSuspendu_rienNEstCompte() throws {
        var suivi = BureauxGroupes()
        let groupes = try groupes([f10, f11, f12])
        _ = suivi.lire(lecture([1: [10, 11, 12]], a: 0), groupes: groupes)
        let partie = [UInt64(1): [CGWindowID(10), 11], 2: [12]]
        _ = suivi.lire(lecture(partie, a: 3), groupes: groupes)
        suivi.suspendre(jusqua: 8)
        XCTAssertTrue(suivi.lire(lecture(partie, a: 6), groupes: groupes).estVide)
        XCTAssertTrue(suivi.lire(lecture(partie, a: 8), groupes: groupes).estVide, "première lecture à la reprise")
        XCTAssertTrue(suivi.lire(lecture(partie, a: 11), groupes: groupes).estVide, "12 déjà là à la reprise")
        XCTAssertEqual(suivi.places[12], 2)
    }

    func testAbsenteRevenueOuTroisiemeBureau_leCompteRepart() throws {
        var suivi = BureauxGroupes()
        let groupes = try groupes([f10, f11, f12])
        _ = suivi.lire(lecture([1: [10, 11, 12]], a: 0), groupes: groupes)
        _ = suivi.lire(lecture([1: [10, 11], 2: [12]], a: 3), groupes: groupes)
        // Bureau en cours de création, lecture partielle : la fenêtre n'est nulle part.
        XCTAssertTrue(suivi.lire(lecture([1: [10, 11]], a: 6), groupes: groupes).estVide)
        XCTAssertNil(suivi.ailleurs[12])
        XCTAssertTrue(suivi.lire(lecture([1: [10, 11], 2: [12]], a: 9), groupes: groupes).estVide)
        XCTAssertTrue(suivi.lire(lecture([1: [10, 11], 3: [12]], a: 12), groupes: groupes).estVide, "troisième")
        XCTAssertTrue(suivi.lire(lecture([1: [10, 11, 12]], a: 15), groupes: groupes).estVide, "revenue")
        XCTAssertTrue(suivi.ailleurs.isEmpty)
    }

    func testDejaReparti_alaPremiereLecture_rienNeSort() throws {
        // Groupe d'un ancien format, réparti sur deux bureaux dès la première lecture.
        var suivi = BureauxGroupes()
        let groupes = try groupes([f10, f11, f12])
        for instant in stride(from: 0.0, through: 30, by: 3) {
            XCTAssertTrue(suivi.lire(lecture([1: [10, 11], 2: [12]], a: instant), groupes: groupes).estVide)
        }
        // 12 revient sur l'ancre : il reste ; s'il repart, il sort.
        _ = suivi.lire(lecture([1: [10, 11, 12]], a: 33), groupes: groupes)
        _ = suivi.lire(lecture([1: [10, 11, 12]], a: 36), groupes: groupes)
        _ = suivi.lire(lecture([1: [10, 11], 3: [12]], a: 39), groupes: groupes)
        XCTAssertEqual(suivi.lire(lecture([1: [10, 11], 3: [12]], a: 42), groupes: groupes).bureaux, [12: 3])
    }

    func testDeuxSurTroisVite_laTroisiemeNeSortPas() throws {
        var suivi = BureauxGroupes()
        let groupes = try groupes([f10, f11, f12])
        _ = suivi.lire(lecture([1: [10, 11, 12]], a: 0), groupes: groupes)
        // 10 et 11 partent ensemble au bureau 2 entre deux lectures : 12 n'a pas bougé.
        _ = suivi.lire(lecture([1: [12], 2: [10, 11]], a: 3), groupes: groupes)
        let sorties = suivi.lire(lecture([1: [12], 2: [10, 11]], a: 6), groupes: groupes)
        XCTAssertEqual(sorties.bureaux, [10: 2, 11: 2], "celles qui ont bougé sortent, pas 12")
        XCTAssertEqual(suivi.ancre[groupes[0].id], 1)
    }

    func testTroisSurQuatre_leGroupeNeSuitPas() throws {
        var suivi = BureauxGroupes()
        let groupes = try groupes([f10, f11, f12, f13])
        _ = suivi.lire(lecture([1: [10, 11, 12, 13]], a: 0), groupes: groupes)
        _ = suivi.lire(lecture([1: [13], 2: [10, 11, 12]], a: 3), groupes: groupes)
        let sorties = suivi.lire(lecture([1: [13], 2: [10, 11, 12]], a: 6), groupes: groupes)
        XCTAssertEqual(Set(sorties.bureaux.keys), [10, 11, 12])
    }

    func testToutLeGroupeEnsemble_ilSuit() throws {
        var suivi = BureauxGroupes()
        let groupes = try groupes([f10, f11, f12])
        _ = suivi.lire(lecture([1: [10, 11, 12]], a: 0), groupes: groupes)
        XCTAssertTrue(suivi.lire(lecture([2: [10, 11, 12]], a: 3), groupes: groupes).estVide)
        XCTAssertTrue(suivi.lire(lecture([2: [10, 11, 12]], a: 6), groupes: groupes).estVide)
        XCTAssertEqual(suivi.ancre[groupes[0].id], 2, "le groupe a suivi")
        // Puis une seule part : elle sort du groupe, désormais sur le bureau 2.
        _ = suivi.lire(lecture([2: [10, 11], 3: [12]], a: 9), groupes: groupes)
        XCTAssertEqual(suivi.lire(lecture([2: [10, 11], 3: [12]], a: 12), groupes: groupes).bureaux, [12: 3])
    }

    func testSurPlusieursBureaux_neBougePas() throws {
        var suivi = BureauxGroupes()
        let groupes = try groupes([f10, f11, f12])
        _ = suivi.lire(lecture([1: [10, 11, 12]], a: 0), groupes: groupes)
        // Lue sur deux bureaux par l'index.
        for instant in [3.0, 6, 9] {
            XCTAssertTrue(suivi.lire(lecture([1: [10, 11, 12], 2: [12]], a: instant), groupes: groupes).estVide)
        }
        // Lue sur un seul, mais macOS la dit sur tous les bureaux (« Tous les bureaux »).
        let tous: (CGWindowID) -> [UInt64]? = { $0 == 12 ? [1, 2, 3] : nil }
        for instant in [12.0, 15, 18] {
            let lue = lecture([1: [10, 11], 2: [12]], a: instant)
            XCTAssertTrue(suivi.lire(lue, groupes: groupes, bureauxDe: tous).estVide)
        }
    }

    func testDepotParLaBarre_sortALaPremiereLecture() throws {
        var suivi = BureauxGroupes()
        let groupes = try groupes([f10, f11, f12])
        _ = suivi.lire(lecture([1: [10, 11, 12]], a: 0), groupes: groupes)
        suivi.noterDepot(12, sur: 2, instant: 1)
        let sorties = suivi.lire(lecture([1: [10, 11], 2: [12]], a: 1.2), groupes: groupes)
        XCTAssertEqual(sorties.bureaux, [12: 2])
        XCTAssertEqual(sorties.parLaBarre, [12])
    }

    func testDepotPuisSuspension_laFenetreDeposeeNEmportePasLAncre() throws {
        var suivi = BureauxGroupes()
        let groupes = try groupes([f10, f11])
        _ = suivi.lire(lecture([1: [10, 11]], a: 0), groupes: groupes)
        suivi.noterDepot(11, sur: 2, instant: 1)
        suivi.suspendre(jusqua: 3)
        // Première lecture après la suspension : égalité, la plus récente (11) l'emporterait sans le dépôt.
        let premiere = suivi.lire(lecture([1: [10], 2: [11]], a: 3, recence: [10: 1, 11: 9]), groupes: groupes)
        XCTAssertTrue(premiere.estVide, "rien n'est jugé à la première lecture")
        let sorties = suivi.lire(lecture([1: [10], 2: [11]], a: 4), groupes: groupes)
        XCTAssertEqual(sorties.bureaux, [11: 2])
        XCTAssertEqual(sorties.parLaBarre, [11])
    }

    func testDepotSurLAncre_rienNeSort() throws {
        var suivi = BureauxGroupes()
        let groupes = try groupes([f10, f11, f12])
        _ = suivi.lire(lecture([1: [10, 11, 12]], a: 0), groupes: groupes)
        suivi.noterDepot(12, sur: 1, instant: 1)
        XCTAssertTrue(suivi.lire(lecture([1: [10, 11, 12]], a: 1.2), groupes: groupes).estVide)
    }

    func testPremiereLectureEgalite_laFenetreLaPlusRecente() {
        XCTAssertEqual(BureauxGroupes.bureauInitial([10: 1, 11: 2], recence: [10: 3, 11: 7]), 2)
        XCTAssertEqual(BureauxGroupes.bureauInitial([10: 1, 11: 2, 12: 2], recence: [10: 9]), 2, "majorité")
        XCTAssertEqual(BureauxGroupes.bureauInitial([10: 2, 11: 1], recence: [:]), 1, "plus petit numéro")
        XCTAssertNil(BureauxGroupes.bureauInitial([:], recence: [:]))
    }

    // MARK: - Service

    func testService_fenetreDeplacee_sortEtLeGroupeReste() throws {
        let memoire = MemoireGroupesFactice()
        let (service, groupe) = try monterService([f10, f11, f12], memoire: memoire)
        service.suivreBureaux(lecture([1: [10, 11, 12]], a: 0))
        service.suivreBureaux(lecture([1: [10, 11], 2: [12]], a: 3))
        XCTAssertEqual(service.etat.groupe(id: groupe.id)?.ids, [10, 11, 12], "une lecture ne suffit pas")
        service.suivreBureaux(lecture([1: [10, 11], 2: [12]], a: 6))
        XCTAssertEqual(service.etat.groupe(id: groupe.id)?.ids, [10, 11], "groupe de trois : il reste à deux")
        XCTAssertEqual(recus, [.partiesAilleurs([SortieGroupe(
            nom: "Travail",
            parties: [MembreGroupe(f12)],
            bureaux: [12: 2],
            dissous: false
        )], parLaBarre: false)])
        XCTAssertEqual(Groupes(memoire: memoire).etat, service.etat, "gardé dans les réglages")
    }

    func testService_groupeReduitAUneFenetre_dissous() throws {
        let memoire = MemoireGroupesFactice()
        let (service, _) = try monterService([f10, f11], memoire: memoire)
        service.suivreBureaux(lecture([1: [10, 11]], a: 0))
        service.suivreBureaux(lecture([1: [10], 2: [11]], a: 3))
        service.suivreBureaux(lecture([1: [10], 2: [11]], a: 6))
        XCTAssertTrue(service.etat.estVide)
        XCTAssertEqual(recus, [.partiesAilleurs([SortieGroupe(
            nom: "Travail",
            parties: [MembreGroupe(f11)],
            bureaux: [11: 2],
            dissous: true
        )], parLaBarre: false)])
        XCTAssertNil(memoire.donnees, "plus de groupe : la clé est effacée")
    }

    func testService_plusieursFenetresDeLaMemeApp_leGroupeReste() throws {
        let (service, groupe) = try monterService([f10, f11, f12])
        service.suivreBureaux(lecture([1: [10, 11, 12]], a: 0))
        service.suivreBureaux(lecture([1: [10, 11], 2: [12]], a: 3))
        service.suivreBureaux(lecture([1: [10, 11], 2: [12]], a: 6))
        XCTAssertEqual(service.etat.groupe(id: groupe.id)?.ids, [10, 11], "deux fenêtres de app.a : il reste")
    }

    func testService_transitoireNonLu_rienNeChange() throws {
        let (service, groupe) = try monterService([f10, f11])
        service.suivreBureaux(lecture([1: [10, 11]], a: 0))
        service.suivreBureaux(lecture([1: [10], 2: [11]], a: 3))
        service.suivreBureaux(lecture([1: [10]], a: 6))
        service.suivreBureaux(lecture([1: [10], 2: [11]], a: 9))
        service.suivreBureaux(lecture([:], a: 12))
        XCTAssertEqual(service.etat.groupe(id: groupe.id)?.ids, [10, 11])
        XCTAssertEqual(recus, [])
    }

    func testService_tousLesBureauxSelonMacOS_resteDansSonGroupe() throws {
        let (service, groupe) = try monterService([f10, f11], bureauxDe: { _ in [1, 2, 3] })
        for instant in [0.0, 3, 6, 9] {
            service.suivreBureaux(lecture([1: [10], 2: [11]], a: instant))
        }
        service.suivreBureaux(lecture([1: [10, 11]], a: 12))
        service.suivreBureaux(lecture([1: [10], 2: [11]], a: 15))
        service.suivreBureaux(lecture([1: [10], 2: [11]], a: 18))
        XCTAssertEqual(service.etat.groupe(id: groupe.id)?.ids, [10, 11])
    }

    func testService_depotSurUnePastille_sortTout_de_suite() throws {
        let (service, _) = try monterService([f10, f11], horloge: { 1 })
        service.suivreBureaux(lecture([1: [10, 11]], a: 0))
        service.noterDepot(11, sur: 2)
        service.suivreBureaux(lecture([1: [10], 2: [11]], a: 1.1))
        XCTAssertTrue(service.etat.estVide)
        XCTAssertEqual(recus.count, 1)
        guard case let .partiesAilleurs(_, parLaBarre)? = recus.first else { return XCTFail("événement") }
        XCTAssertTrue(parLaBarre)
    }

    func testService_suspendu() throws {
        var maintenant = 0.0
        let (service, groupe) = try monterService([f10, f11], horloge: { maintenant })
        service.suivreBureaux(lecture([1: [10, 11]], a: 0))
        maintenant = 1
        service.suspendreSuiviBureaux(pendant: 6)
        service.suivreBureaux(lecture([1: [10], 2: [11]], a: 3))
        service.suivreBureaux(lecture([1: [10], 2: [11]], a: 6))
        XCTAssertEqual(service.etat.groupe(id: groupe.id)?.ids, [10, 11], "réveil : rien n'est compté")
    }

    func testMessages() {
        let membre = MembreGroupe(f12)
        let messages = BarresController.messagesPartiesAilleurs([
            SortieGroupe(nom: "Travail", parties: [membre], bureaux: [12: 7], dissous: false),
            SortieGroupe(nom: "Loisirs", parties: [MembreGroupe(f10), MembreGroupe(f11)], bureaux: [:], dissous: true),
        ], nomApp: { _ in "Safari" }, numero: { $0 == 7 ? 2 : nil })
        XCTAssertEqual(messages, [
            "Une fenêtre de Safari a quitté Travail : elle est sur le bureau 2",
            "2 fenêtres ont quitté Loisirs, Loisirs dissous",
        ])
    }
}
