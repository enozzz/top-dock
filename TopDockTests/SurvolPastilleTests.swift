import XCTest
@testable import TopDock

/// La pastille sous la souris répond toujours, et la transparence des logos change toujours en douceur.
@MainActor
final class SurvolPastilleTests: XCTestCase {
    private func monter(_ regler: (inout Reglages) -> Void = { _ in }) -> Montage {
        let mt = Montage()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        var reglages = mt.barres.reglages
        regler(&reglages)
        mt.barres.reglages = reglages
        return mt
    }

    func testClicSeulement_lAutrePastilleSeTeinte_avecAnimation_sansChangerDeBureau() throws {
        let mt = monter { $0.survol = .clicSeulement }
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        try mt.sourisSurLaBarre("A")
        let forme = try XCTUnwrap(vue.calques(du: 3)?.forme)
        forme.removeAllAnimations()
        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertNotNil(forme.animation(forKey: "backgroundColor"))
        XCTAssertEqual(vue.dernierEtat?.vu, 3)
        XCTAssertEqual(vue.dernierEtat?.retenu, mt.barres.survol?.origine)
        XCTAssertTrue(mt.bascule.demandes.isEmpty, "le bureau ne change pas")
    }

    func testArriveeDansLaMargeDuBas_rienNEstSurvoleTantQuElleNEnSortPas() throws {
        let mt = monter()
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let x = try XCTUnwrap(mt.barres.barres["A"]?.disposition?.pastilles.first).x + 10
        let marge = NSPoint(x: x, y: vue.hauteurBarre - 1)
        vue.noterArrivee(a: marge)
        vue.suivre(point: marge)
        XCTAssertNil(vue.survolee, "frôler le bas de la barre ne survole rien")
        XCTAssertEqual(vue.pastille(a: marge), 0, "un clic y arrive quand même à la pastille")
        vue.suivre(point: NSPoint(x: x + 5, y: vue.hauteurBarre - 1))
        XCTAssertNil(vue.survolee, "toujours rien en longeant le bas")
        vue.suivre(point: NSPoint(x: x, y: vue.hauteurBarre - BarreVue.margeBasSurvol))
        XCTAssertEqual(vue.survolee, 0, "au-dessus de la marge, le survol commence")
    }

    func testSurvolEnCours_laMargeDuBasResteSurvolee() throws {
        let mt = monter()
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let x = try XCTUnwrap(mt.barres.barres["A"]?.disposition?.pastilles.first).x + 10
        vue.noterArrivee(a: NSPoint(x: x, y: 10))
        vue.suivre(point: NSPoint(x: x, y: 10))
        XCTAssertEqual(vue.survolee, 0)
        // La loupe ouverte, la fenêtre s'est élargie sur les côtés : la souris a bougé dans la vue.
        let marge = vue.pointDepuisLaBarre(x, y: vue.hauteurBarre - 1)
        vue.suivre(point: marge)
        XCTAssertEqual(vue.survolee, 0, "descendre dans la marge ne quitte pas la pastille")
        vue.noterArrivee(a: marge)
        vue.suivre(point: marge)
        XCTAssertEqual(vue.survolee, 0, "fenêtre redimensionnée sous la souris : le survol reste")
    }

    func testRetourDansLaMargePendantUnSurvol_laPastilleRepond() throws {
        let mt = monter()
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let x = try XCTUnwrap(mt.barres.barres["A"]?.disposition?.pastilles.first).x + 10
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 0, differee: true)
        XCTAssertNotNil(mt.barres.survol)
        // Souris partie sur les aperçus, puis revenue par le bas de la barre.
        vue.survolee = nil
        let marge = NSPoint(x: x, y: vue.hauteurBarre - 1)
        vue.noterArrivee(a: marge)
        vue.suivre(point: marge)
        XCTAssertEqual(vue.survolee, 0, "un survol en cours garde toute la hauteur")
    }

    func testArriveeAuMilieuDeLaBarre_survolImmediat() throws {
        let mt = monter()
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let x = try XCTUnwrap(mt.barres.barres["A"]?.disposition?.pastilles.first).x + 10
        let point = NSPoint(x: x, y: vue.hauteurBarre / 2)
        vue.noterArrivee(a: point)
        vue.suivre(point: point)
        XCTAssertEqual(vue.survolee, 0)
    }

    func testClicSeulement_sortieDeLaBarre_laTeinteRevient() throws {
        let mt = monter { $0.survol = .clicSeulement }
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 2)
        mt.sourisAilleurs()
        mt.barres.quitterPastille()
        XCTAssertNil(mt.barres.pastilleSurvolee)
        XCTAssertNil(vue.dernierEtat?.vu)
    }

    func testTeinteGardeeVersLesApercus_retireeParLeFilet() throws {
        let mt = monter {
            $0.survol = .basculeInstantanee
            $0.delaiSurvolPastille = 0.3
        }
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertNil(mt.barres.survol)
        mt.sourisAilleurs()
        mt.barres.verifierSouris()
        XCTAssertNil(mt.barres.pastilleSurvolee)
        XCTAssertNil(vue.dernierEtat?.vu)
    }

    func testDelaiDuSurvol_laPastilleSeTeinteSansAttendre() throws {
        let mt = monter {
            $0.survol = .basculeInstantanee
            $0.delaiSurvolPastille = 0.3
        }
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertNil(mt.barres.survol, "le survol attend son délai")
        XCTAssertEqual(vue.dernierEtat?.vu, 3)
    }

    func testFocusSurLAutreEcran_laTransparenceDesLogosSAnime() throws {
        let mt = monter()
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let calques = try XCTUnwrap(vue.calques(du: 1))
        calques.calqueLogos.removeAllAnimations()
        let avant = calques.calqueLogos.opacity
        mt.miseEnPage.ecranActif = "B"
        mt.barres.colorer()
        XCTAssertNotEqual(calques.calqueLogos.opacity, avant)
        XCTAssertNotNil(calques.calqueLogos.animation(forKey: "opacity"))
    }

    func testNouvellePastille_surUnEcranSansFocus_nePartPasPleine() throws {
        let mt = monter()
        mt.miseEnPage.ecranActif = "B"
        mt.barres.colorer()
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let attenuation = try XCTUnwrap(vue.dernierEtat?.attenuation)
        XCTAssertEqual(attenuation, Couleurs.ecranInactif, accuracy: 0.001)
    }
}
