import XCTest
@testable import TopDock

/// Genre des fenêtres lu par l'accessibilité : une fois, gardé si la réponse est sûre, redemandé sinon.
final class LecteurGenresTests: XCTestCase {
    private func lire(
        _ descriptions: [DescriptionFenetre],
        affichees: Set<CGWindowID>,
        suivi: SuiviGenres = SuiviGenres(),
        systeme: FenetresFactices,
        devant: pid_t? = nil,
        instant: Double = 0
    ) -> (genres: [CGWindowID: GenreFenetre], suivi: SuiviGenres) {
        LecteurGenres.lire(
            descriptions,
            affichees: affichees,
            suivi: suivi,
            systeme: systeme,
            contexte: ContexteGenres(appDevant: devant, monPid: 1, instant: instant)
        )
    }

    func testLuUneFoisParFenetreAfficheeEtGarde() {
        let systeme = FenetresFactices()
        systeme.ax.fenetres = [100: [
            10: LectureAX(sousRole: "AXDialog", titre: "Copie"),
            11: LectureAX(sousRole: "AXFloatingWindow", titre: nil),
        ]]
        let descriptions = [Fabrique.description(10, pid: 100), Fabrique.description(11, pid: 100, couche: 3)]
        let premiere = lire(descriptions, affichees: [10, 11], systeme: systeme)
        XCTAssertEqual(premiere.genres, [10: .dialogue, 11: .flottante])
        XCTAssertEqual(premiere.suivi.genres, [10: .dialogue, 11: .flottante], "l'app les a décrites : gardés")
        let seconde = lire(descriptions, affichees: [10, 11], suivi: premiere.suivi, systeme: systeme)
        XCTAssertEqual(seconde.genres, premiere.genres)
        XCTAssertEqual(systeme.ax.demandes, [100], "une seule lecture d'accessibilité")
    }

    func testBureauNonAfficheRegleDAvantSansGarder() {
        let systeme = FenetresFactices()
        let lu = lire(
            [Fabrique.description(10, pid: 100), Fabrique.description(11, pid: 100, couche: 3)],
            affichees: [],
            systeme: systeme
        )
        XCTAssertEqual(lu.genres, [10: .normale, 11: .exclue])
        XCTAssertTrue(lu.suivi.genres.isEmpty, "redemandé quand on la verra")
        XCTAssertTrue(systeme.ax.demandes.isEmpty)
    }

    func testAppQuiNeRepondPasRedemandeeApresUnDelaiQuiDouble() {
        let systeme = FenetresFactices()
        let descriptions = [Fabrique.description(10, pid: 100)]
        var lu = lire(descriptions, affichees: [10], systeme: systeme, instant: 0)
        XCTAssertEqual(lu.genres, [10: .normale], "la règle d'avant en attendant")
        XCTAssertTrue(lu.suivi.genres.isEmpty)
        lu = lire(descriptions, affichees: [10], suivi: lu.suivi, systeme: systeme, instant: 3)
        XCTAssertEqual(systeme.ax.demandes, [100], "pas redemandée avant 5 s")
        lu = lire(descriptions, affichees: [10], suivi: lu.suivi, systeme: systeme, instant: 6)
        XCTAssertEqual(systeme.ax.demandes, [100, 100])
        lu = lire(descriptions, affichees: [10], suivi: lu.suivi, systeme: systeme, instant: 12)
        XCTAssertEqual(systeme.ax.demandes.count, 2, "le délai a doublé : 10 s")
        lu = lire(
            descriptions + [Fabrique.description(12, pid: 100)],
            affichees: [10, 12],
            suivi: lu.suivi,
            systeme: systeme,
            instant: 13
        )
        XCTAssertEqual(systeme.ax.demandes.count, 3, "une nouvelle fenêtre : redemandée aussitôt")
    }

    func testFenetreAbsenteDeLaReponseGardeeALaTroisiemeFois() {
        // L'accessibilité ne voit que le bureau affiché, qui a pu changer entre les deux lectures.
        let systeme = FenetresFactices()
        systeme.ax.fenetres = [100: [10: LectureAX(sousRole: "AXStandardWindow", titre: "Doc")]]
        let descriptions = [Fabrique.description(10, pid: 100), Fabrique.description(11, pid: 100, couche: 3)]
        var lu = lire(descriptions, affichees: [10, 11], systeme: systeme)
        XCTAssertEqual(lu.genres[11], .exclue)
        XCTAssertNil(lu.suivi.genres[11], "redemandée")
        lu = lire(descriptions, affichees: [11], suivi: lu.suivi, systeme: systeme)
        XCTAssertNil(lu.suivi.genres[11])
        systeme.ax.fenetres = [100: [11: LectureAX(sousRole: "AXFloatingWindow", titre: nil)]]
        lu = lire(descriptions, affichees: [11], suivi: lu.suivi, systeme: systeme)
        XCTAssertEqual(lu.suivi.genres[11], .flottante, "vue enfin : son vrai genre")
        XCTAssertTrue(lu.suivi.absences.isEmpty)

        let absente = [Fabrique.description(20, pid: 200)]
        systeme.ax.fenetres[200] = [:]
        var autre = lire(absente, affichees: [20], systeme: systeme)
        autre = lire(absente, affichees: [20], suivi: autre.suivi, systeme: systeme)
        XCTAssertNil(autre.suivi.genres[20])
        autre = lire(absente, affichees: [20], suivi: autre.suivi, systeme: systeme)
        XCTAssertEqual(autre.suivi.genres[20], .normale, "jamais vue par l'accessibilité : la règle d'avant, gardée")
    }

    func testReglagesDUneAppDeLaBarreDeMenusSansTitreRedemandes() {
        let systeme = FenetresFactices()
        systeme.ax.natures = [100: .barreDeMenus]
        systeme.ax.fenetres = [100: [10: LectureAX(sousRole: "AXStandardWindow", titre: "")]]
        let descriptions = [Fabrique.description(10, pid: 100)]
        var lu = lire(descriptions, affichees: [10], systeme: systeme, instant: 0)
        XCTAssertEqual(lu.genres, [10: .exclue])
        XCTAssertTrue(lu.suivi.genres.isEmpty, "le titre peut arriver")
        systeme.ax.fenetres = [100: [10: LectureAX(sousRole: "AXStandardWindow", titre: "Réglages")]]
        lu = lire(descriptions, affichees: [10], suivi: lu.suivi, systeme: systeme, instant: 6)
        XCTAssertEqual(lu.suivi.genres, [10: .normale])
    }

    func testTopDockEtCoupDOeilJamaisDemandes() {
        let systeme = FenetresFactices()
        systeme.ax.natures = [200: .coupDOeil]
        let lu = LecteurGenres.lire(
            [Fabrique.description(10, pid: 1), Fabrique.description(20, pid: 200)],
            affichees: [10, 20],
            suivi: SuiviGenres(),
            systeme: systeme,
            contexte: ContexteGenres(appDevant: 100, monPid: 1, instant: 0)
        )
        XCTAssertTrue(systeme.ax.demandes.isEmpty)
        XCTAssertEqual(lu.genres, [10: .normale, 20: .coupDOeil(hote: 100)])
        XCTAssertEqual(lu.suivi.genres, [20: .coupDOeil(hote: 100)], "son hôte est celui de son apparition")
    }

    func testCoupDOeilDevantLuiMemeVaAuFinder() {
        let systeme = FenetresFactices()
        systeme.ax.natures = [200: .coupDOeil]
        let lu = LecteurGenres.lire(
            [Fabrique.description(20, pid: 200)],
            affichees: [20],
            suivi: SuiviGenres(),
            systeme: systeme,
            contexte: ContexteGenres(appDevant: 200, monPid: 1, instant: 0)
        )
        XCTAssertEqual(lu.genres, [20: .coupDOeil(hote: nil)])
    }

    func testDeuxFenetresSansTitreDUneAppDeLaBarreDeMenusAttendentLeDelai() {
        let systeme = FenetresFactices()
        systeme.ax.natures = [100: .barreDeMenus]
        systeme.ax.fenetres = [100: [
            10: LectureAX(sousRole: "AXStandardWindow", titre: ""),
            11: LectureAX(sousRole: "AXStandardWindow", titre: nil),
        ]]
        let descriptions = [Fabrique.description(10, pid: 100), Fabrique.description(11, pid: 100)]
        var lu = lire(descriptions, affichees: [10, 11], systeme: systeme, instant: 0)
        lu = lire(descriptions, affichees: [10, 11], suivi: lu.suivi, systeme: systeme, instant: 3)
        _ = lire(descriptions, affichees: [10, 11], suivi: lu.suivi, systeme: systeme, instant: 4)
        XCTAssertEqual(systeme.ax.demandes, [100], "une seule lecture avant la fin du délai")
    }
}
