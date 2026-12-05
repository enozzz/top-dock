import XCTest
@testable import TopDock

/// Survol sous Mission Control et gestes : un geste qui mène la souris hors de la barre ne finit pas le survol, qui
/// garde donc ce qu'il a lu de Mission Control ; revenu sur la barre, il reste calme (ni loupe, ni cadre qui change).
@MainActor
final class SurvolMissionControlGesteTests: BancGeste {
    /// La souris arrive sur le logo `fenetre` de la barre A (entrée de la vue, puis mouvement).
    private func arriver(_ mt: Montage, sur fenetre: Fenetre) throws -> BarreVue {
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        try mt.sourisSurLaBarre("A")
        vue.presence?()
        try survoler(vue, fenetre, bureau: 1)
        return vue
    }

    private func survoler(_ vue: BarreVue, _ fenetre: Fenetre, bureau: UInt64) throws {
        let cadre = try XCTUnwrap(vue.cadreReposLogo(fenetre.id, bureau: bureau))
        vue.suivre(point: CGPoint(x: cadre.midX, y: vue.hauteurBarre / 2))
    }

    /// Un logo glissé sous la barre le temps de plusieurs tours du filet, puis ramené et lâché à sa place.
    func testLogoGlisseHorsDeLaBarrePuisRamene_leSurvolResteCalme() async throws {
        let mt = monter()
        mt.fenetres.missionControl = true
        let vue = try arriver(mt, sur: f10)
        XCTAssertTrue(mt.barres.survolSousMissionControl)
        XCTAssertNotNil(mt.barres.survol)

        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dy: 6), vers(depart, dy: 80)])
        mt.sourisAilleurs()
        await attente.avancer(.milliseconds(800))
        XCTAssertTrue(mt.barres.survolSousMissionControl, "le geste garde le survol, et ce qu'il a lu")
        XCTAssertTrue(mt.demandes.isEmpty, "ni le survol ni le geste ne changent de bureau")

        try mt.sourisSurLaBarre("A")
        _ = interception.simuler(.glisse, en: depart)
        relacher(depart)
        XCTAssertNil(mt.barres.geste.prise)
        let demandes = mt.demandes
        mt.barres.finirGlissement("A")
        let cadre = try XCTUnwrap(mt.barres.barres["A"]?.panel.frame)
        for fenetre in [f11, f12, f10] {
            try survoler(vue, fenetre, bureau: 1)
            await attente.avancer(.milliseconds(300))
        }
        XCTAssertTrue(mt.barres.survolSousMissionControl)
        XCTAssertFalse(vue.loupeActive, "pas de loupe au retour")
        XCTAssertEqual(mt.barres.barres["A"]?.panel.frame, cadre, "la fenêtre garde son cadre")
        XCTAssertEqual(mt.demandes, demandes, "le survol ne change pas de bureau")
    }

    /// Le geste fini souris dehors : le survol finit, et Mission Control avec lui.
    func testLogoLacheHorsDeLaBarre_MissionControlOublie() async throws {
        let mt = monter()
        mt.fenetres.missionControl = true
        _ = try arriver(mt, sur: f10)
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dy: 6), vers(depart, dy: 80)])
        mt.sourisAilleurs()
        relacher(vers(depart, dy: 80))
        await attente.avancer(.milliseconds(800))
        XCTAssertNil(mt.barres.survol)
        XCTAssertFalse(mt.barres.survolSousMissionControl)
    }
}
