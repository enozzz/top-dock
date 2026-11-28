import XCTest
@testable import TopDock

/// La loupe, retirée pendant un geste, revient après : geste annulé, objet lâché nulle part, dépôt sur un
/// logo, passage par la poubelle dont la fermeture est refusée (souris sur la pastille active).
@MainActor
final class LoupeApresGesteTests: BancGroupes {
    private func monterLoupe() throws -> (Montage, BarreVue) {
        let mt = try monterGroupes()
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 790, debutIcones: 790)
        mt.barres.reglages.extensionAuSurvol = false
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        try mt.sourisSurLaBarre("A")
        try survolerLogo(vue, f10)
        XCTAssertTrue(vue.loupeActive)
        return (mt, vue)
    }

    private func survolerLogo(_ vue: BarreVue, _ fenetre: Fenetre) throws {
        let cadre = try XCTUnwrap(vue.cadreReposLogo(fenetre.id, bureau: 1))
        vue.suivre(point: CGPoint(x: cadre.midX, y: 12))
    }

    private func verifierLoupe(_ mt: Montage, _ vue: BarreVue, _ contexte: String) async throws {
        XCTAssertNil(mt.barres.geste.prise, "\(contexte) : geste fini")
        XCTAssertNotNil(vue.pastilleLoupe, "\(contexte) : pastille de la loupe rendue")
        mt.barres.finirGlissement("A")
        // Glissement de fin du geste fini (horloge réelle de `enGlissement`) : les zones sont celles du modèle.
        try await Task.sleep(for: .milliseconds(400))
        try mt.sourisSurLaBarre("A")
        try survolerLogo(vue, f11)
        XCTAssertTrue(vue.loupeActive, "\(contexte) : la loupe se rouvre")
    }

    func testGesteAnnule_laLoupeRevient() async throws {
        let (mt, vue) = try monterLoupe()
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dy: 6), vers(depart, dx: 12, dy: 6)])
        XCTAssertNil(vue.pastilleLoupe, "pas de loupe pendant le geste")
        echap.appuyer()
        relacher(vers(depart, dx: 12, dy: 6))
        try await verifierLoupe(mt, vue, "Échap")
    }

    func testLacheNullePart_laLoupeRevient() async throws {
        let (mt, vue) = try monterLoupe()
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dy: 6), vers(depart, dy: 60)])
        relacher(vers(depart, dy: 60))
        try await verifierLoupe(mt, vue, "lâché nulle part")
    }

    func testDepotSurUnLogo_laLoupeRevient() async throws {
        let (mt, vue) = try monterLoupe()
        let depart = try logo(mt, "A", f10, bureau: 1)
        let surF12 = try await glisserSur(mt, depart, logo: f12, bureau: 1)
        relacher(surF12)
        try await verifierLoupe(mt, vue, "dépôt sur un logo")
    }

    func testPoubelleRefusee_laLoupeRevient() async throws {
        let (mt, vue) = try monterLoupe()
        rangement.bilan = BilanRangement(reussis: 0, total: 1, annule: false, enAttente: 1)
        let depart = try logo(mt, "A", f10, bureau: 1)
        let surPoubelle = try glisserSur(mt, depart, .poubelle)
        relacher(surPoubelle)
        await finRangement(mt)
        try await verifierLoupe(mt, vue, "poubelle refusée")
    }
}
