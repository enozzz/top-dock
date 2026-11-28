import XCTest
@testable import TopDock

/// Un groupe vit sur un seul bureau : écrans branchés ou retirés et bureaux fermés (première lecture à
/// nouveau, rien n'est jugé), bureaux ajoutés (rien n'est effacé).
extension BureauxGroupesTests {
    func testEcranRetire_redevientUnePremiereLecture() throws {
        var suivi = BureauxGroupes()
        let groupes = try groupes([f10, f11, f12])
        let deuxEcrans: Set = ["A", "B"]
        _ = suivi.lire(lecture([1: [10, 11, 12]], a: 0, ecrans: deuxEcrans), groupes: groupes)
        let partie = [UInt64(1): [CGWindowID(10), 11], 2: [12]]
        XCTAssertTrue(suivi.lire(lecture(partie, a: 3, ecrans: deuxEcrans), groupes: groupes).estVide)
        // L'écran B retiré : ancres et places sont effacées, rien n'est jugé.
        XCTAssertTrue(suivi.lire(lecture(partie, a: 6, ecrans: ["A"]), groupes: groupes).estVide)
        XCTAssertNil(suivi.ailleurs[12])
        XCTAssertEqual(suivi.ancre[groupes[0].id], 1, "ancre relue à cette première lecture")
        XCTAssertEqual(suivi.places[12], 2)
        XCTAssertTrue(suivi.lire(lecture(partie, a: 9, ecrans: ["A"]), groupes: groupes).estVide)
    }

    func testBureauFerme_redevientUnePremiereLecture() throws {
        var suivi = BureauxGroupes()
        let groupes = try groupes([f10, f11, f12])
        _ = suivi.lire(lecture([2: [10, 11, 12]], a: 0), groupes: groupes)
        // Le bureau 2 fermé : ses fenêtres passent sur le 1 sans qu'on les ait déplacées.
        for instant in [3.0, 6, 9] {
            XCTAssertTrue(suivi.lire(lecture([1: [10, 11, 12]], a: instant, ordinaires: [1, 3]), groupes: groupes)
                .estVide)
        }
        XCTAssertEqual(suivi.ancre[groupes[0].id], 1)
    }

    /// Un bureau créé avec B (Mission Control, « + ») : rien n'est effacé, B est jugée et sort.
    func testBureauAjoute_avecB_elleSort() throws {
        var suivi = BureauxGroupes()
        let groupes = try groupes([f10, f11])
        _ = suivi.lire(lecture([1: [10, 11]], a: 0, ordinaires: [1]), groupes: groupes)
        let creee = [UInt64(1): [CGWindowID(10)], 3: [11]]
        XCTAssertTrue(suivi.lire(lecture(creee, a: 3, ordinaires: [1, 3]), groupes: groupes).estVide)
        XCTAssertTrue(suivi.lire(lecture(creee, a: 4, ordinaires: [1, 2, 3]), groupes: groupes).estVide, "1 s")
        XCTAssertEqual(suivi.lire(lecture(creee, a: 6, ordinaires: [1, 2, 3]), groupes: groupes).bureaux, [11: 3])
    }

    /// Un déplacement en cours de confirmation n'est pas perdu si un bureau est créé entre-temps.
    func testBureauAjoutePendantUnDeplacement_rienNEstPerdu() throws {
        var suivi = BureauxGroupes()
        let groupes = try groupes([f10, f11, f12])
        _ = suivi.lire(lecture([1: [10, 11, 12]], a: 0), groupes: groupes)
        let partie = [UInt64(1): [CGWindowID(10), 11], 2: [12]]
        _ = suivi.lire(lecture(partie, a: 3), groupes: groupes)
        XCTAssertEqual(
            suivi.lire(lecture(partie, a: 6, ordinaires: [1, 2, 3, 4]), groupes: groupes).bureaux,
            [12: 2]
        )
    }

    /// Écran 2 débranché : un groupe de trois dont une réduite, les deux autres arrivées ensemble sur un
    /// bureau de l'écran restant. Il suit, il n'est pas dissous.
    func testEcranDebranche_uneReduite_lesDeuxAutresEnsemble_ilSuit() throws {
        var suivi = BureauxGroupes()
        let groupes = try groupes([f10, f11, f12])
        let deux: Set = ["A", "B"]
        _ = suivi.lire(lecture([4: [10, 11, 12]], a: 0, ordinaires: [1, 2, 4], ecrans: deux), groupes: groupes)
        // 12 réduite, puis l'écran B (bureau 4) débranché : 10 et 11 arrivent sur le bureau 1.
        _ = suivi.lire(lecture([4: [10, 11]], a: 3, ordinaires: [1, 2, 4], ecrans: deux), groupes: groupes)
        for instant in [6.0, 9, 12] {
            let lue = lecture([1: [10, 11]], a: instant, ordinaires: [1, 2], ecrans: ["A"])
            XCTAssertTrue(suivi.lire(lue, groupes: groupes).estVide)
        }
        XCTAssertEqual(suivi.ancre[groupes[0].id], 1)
    }

    /// Écran retiré puis rendu pendant une suspension (réveil) : la lecture après la suspension est une
    /// première lecture, une fenêtre laissée ailleurs par macOS ne sort pas.
    func testEcranRetireEtRenduPendantUneSuspension_rienNeSort() throws {
        var suivi = BureauxGroupes()
        let groupes = try groupes([f10, f11, f12])
        let deux: Set = ["A", "B"]
        _ = suivi.lire(lecture([4: [10, 11, 12]], a: 0, ordinaires: [1, 4], ecrans: deux), groupes: groupes)
        _ = suivi.lire(lecture([4: [10, 11, 12]], a: 3, ordinaires: [1, 4], ecrans: deux), groupes: groupes)
        suivi.suspendre(jusqua: 10)
        // Pendant la suspension : l'écran B part (12 passe sur le bureau 1 de l'écran A), puis revient.
        _ = suivi.lire(lecture([1: [10, 11, 12]], a: 5, ordinaires: [1], ecrans: ["A"]), groupes: groupes)
        _ = suivi.lire(lecture([4: [10, 11], 1: [12]], a: 8, ordinaires: [1, 4], ecrans: deux), groupes: groupes)
        XCTAssertTrue(suivi.ancre.isEmpty, "rien n'est noté pendant la suspension")
        // Après : 12, laissée sur le bureau 1 par macOS, ne sort pas.
        for instant in [11.0, 14, 17] {
            let lue = lecture([4: [10, 11], 1: [12]], a: instant, ordinaires: [1, 4], ecrans: deux)
            XCTAssertTrue(suivi.lire(lue, groupes: groupes).estVide)
        }
        XCTAssertEqual(suivi.ancre[groupes[0].id], 4)
        XCTAssertEqual(suivi.places[12], 1)
    }
}
