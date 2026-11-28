import XCTest
@testable import TopDock

/// Une fenêtre qui arrive pendant la loupe, juste après, après un clic ou pendant une sélection : son
/// logo apparaît dès que la barre peut se redisposer (sinon, les logos des fenêtres
/// arrivées restaient introuvables).
@MainActor
final class ArriveeFenetreLoupeTests: BancGroupes {
    let f13 = Fenetre(id: 13, pid: 4, bundle: "app.a")

    private func monterLoupe() throws -> (Montage, BarreVue) {
        let mt = try monterGroupes()
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 790, debutIcones: 790)
        mt.barres.reglages.extensionAuSurvol = false
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let calques = try XCTUnwrap(vue.calques(du: 1))
        let couche = try XCTUnwrap(vue.contenu.layer)
        try mt.sourisSurLaBarre("A")
        let premier = try XCTUnwrap(calques.montrees.first?.cadre)
        vue.suivre(point: couche.convert(CGPoint(x: premier.midX, y: 12), from: calques.fond))
        XCTAssertTrue(vue.loupeActive)
        return (mt, vue)
    }

    private func arriver(_ mt: Montage) {
        mt.index.fenetresParBureau[1, default: []].insert(f13, at: 0)
        mt.barres.rafraichir()
    }

    private func logoLu(_ mt: Montage, _ id: CGWindowID) -> Bool {
        mt.barres.descriptionLogos().contains { $0.contains("fenêtre \(id) ") }
    }

    func testFenetrePendantLaLoupe_sonLogoApparaitALaSortie() async throws {
        let (mt, vue) = try monterLoupe()
        arriver(mt)
        mt.sourisAilleurs()
        vue.suivre(point: NSPoint(x: -500, y: 200))
        mt.barres.rafraichir()
        await avancer(jusqua: "logo de la nouvelle fenêtre lu après la sortie") { self.logoLu(mt, 13) }
    }

    func testFenetreJusteApresLaLoupe_sonLogoApparait() async throws {
        let (mt, vue) = try monterLoupe()
        mt.sourisAilleurs()
        vue.suivre(point: NSPoint(x: -500, y: 200))
        mt.barres.rafraichir()
        arriver(mt)
        await avancer(jusqua: "logo de la nouvelle fenêtre lu") { self.logoLu(mt, 13) }
    }

    func testFenetreApresUnClicSurUnLogo_souris_restee_sonLogoApparait() async throws {
        let (mt, _) = try monterLoupe()
        try cliquer(logo(mt, "A", f11, bureau: 1))
        await attente.avancer(.milliseconds(400))
        arriver(mt)
        await avancer(jusqua: "logo de la nouvelle fenêtre lu, la souris sur la barre") { self.logoLu(mt, 13) }
    }

    /// Essai interrompu juste après un ⌘ + clic : la fenêtre choisie se ferme avec le script, la souris
    /// reste sur la barre ; la fenêtre suivante doit avoir son logo.
    func testSelectionDontLaFenetreSeFerme_laFenetreSuivanteASonLogo() async throws {
        let (mt, _) = try monterLoupe()
        // Hors survol : pendant un survol, la disposition reste figée jusqu'à la sortie.
        mt.barres.survol = nil
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        XCTAssertTrue(mt.barres.selectionActive)
        mt.index.fenetresParBureau[1]?.removeAll { $0.id == f10.id }
        mt.barres.rafraichir()
        await avancer(jusqua: "sélection vidée par la fermeture") { !mt.barres.selectionActive }
        arriver(mt)
        await avancer(jusqua: "logo de la nouvelle fenêtre lu") { self.logoLu(mt, 13) }
    }

    /// Survol d'une autre pastille, retour sur un logo, ⌘ + clic, puis le processus d'une fenêtre tué (sa
    /// fenêtre se ferme, la souris remise ailleurs sans événement pour la barre).
    func testSurvolSelectionScriptInterrompu_laFenetreSuivanteASonLogo() async throws {
        let (mt, vue) = try monterLoupe()
        let deux = vue.zonesPastilles[1]
        vue.suivre(point: CGPoint(x: deux.minX + 6, y: 12))
        await attente.avancer(.milliseconds(400))
        let cadre = try XCTUnwrap(vue.cadreLogo(f10.id, bureau: 1))
        vue.suivre(point: CGPoint(x: cadre.midX, y: cadre.midY))
        await attente.avancer(.milliseconds(400))
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        XCTAssertTrue(mt.barres.selectionActive)
        mt.index.fenetresParBureau[1]?.removeAll { $0.id == f10.id }
        mt.sourisAilleurs()
        mt.barres.rafraichir()
        await attente.avancer(.seconds(3))
        arriver(mt)
        await avancer(jusqua: "logo de la nouvelle fenêtre lu") { self.logoLu(mt, 13) }
        XCTAssertNil(mt.barres.survol, "survol fini")
    }

    /// Sélection gardée, souris emmenée ailleurs sans aucun événement (le script interrompu la remet à sa
    /// place de départ) : la fenêtre suivante a son logo, au plus tard quand la sélection expire.
    func testSelectionSourisPartieSansEvenement_laFenetreSuivanteASonLogo() async throws {
        let (mt, _) = try monterLoupe()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        mt.sourisAilleurs()
        arriver(mt)
        await avancer(jusqua: "logo de la nouvelle fenêtre lu") { self.logoLu(mt, 13) }
    }
}

/// Passage de la loupe, clic sur une autre pastille puis retour (constaté : « aucune
/// pastille du bureau » après un clic, logos des fenêtres suivantes jamais lus).
@MainActor
final class LoupePuisClicTests: BancGroupes {
    let f13 = Fenetre(id: 13, pid: 4, bundle: "app.a")

    private func pastillesLues(_ mt: Montage) -> [String] {
        mt.barres.descriptionPastilles().filter { $0.hasPrefix("A ") }
    }

    private func parcours(_ mt: Montage, sortieVue: Bool, etendre: Bool = false, etroite: Bool = true) async throws {
        if etroite {
            mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 790, debutIcones: 790)
        }
        mt.barres.reglages.extensionAuSurvol = etendre
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let couche = try XCTUnwrap(vue.contenu.layer)
        try mt.sourisSurLaBarre("A")
        // Loupe sur la pastille 1, puis survol de la pastille 2.
        let calques = try XCTUnwrap(vue.calques(du: 1))
        let premier = try XCTUnwrap(calques.montrees.first?.cadre)
        vue.suivre(point: couche.convert(CGPoint(x: premier.midX, y: 12), from: calques.fond))
        XCTAssertTrue(vue.loupeActive)
        await attente.avancer(.milliseconds(400))
        let deux = vue.zonesPastilles[1]
        vue.suivre(point: CGPoint(x: deux.minX + 6, y: 12))
        await attente.avancer(.milliseconds(400))
        // Glissements finis (horloge réelle des zones affichées) avant de viser une pastille.
        try await Task.sleep(for: .milliseconds(400))
        mt.barres.finirGlissement("A")
        // Clic sur la pastille 2 : on y reste.
        try cliquer(pastille(mt, "A", 1))
        mt.espaces.afficher(2, ecran: "A")
        await attente.avancer(.milliseconds(400))
        mt.barres.rafraichir()
        XCTAssertEqual(pastillesLues(mt).count, 3, "après le clic sur la pastille 2 : \(pastillesLues(mt))")
        try await Task.sleep(for: .milliseconds(400))
        mt.barres.finirGlissement("A")
        // Retour : clic sur la pastille 1.
        try cliquer(pastille(mt, "A", 0))
        mt.espaces.afficher(1, ecran: "A")
        await attente.avancer(.milliseconds(400))
        mt.barres.rafraichir()
        XCTAssertEqual(pastillesLues(mt).count, 3, "après le retour : \(pastillesLues(mt))")
        // La souris s'en va (avec ou sans sortie vue par la barre), une fenêtre arrive.
        mt.sourisAilleurs()
        if sortieVue {
            vue.suivre(point: NSPoint(x: -500, y: 200))
        }
        mt.barres.rafraichir()
        await attente.avancer(.milliseconds(800))
        mt.index.fenetresParBureau[1, default: []].insert(f13, at: 0)
        mt.barres.rafraichir()
        await avancer(jusqua: "logo de la nouvelle fenêtre lu (sortie vue \(sortieVue))") {
            mt.barres.descriptionLogos().contains { $0.contains("fenêtre 13 ") }
        }
        XCTAssertEqual(pastillesLues(mt).count, 3, "à la fin : \(pastillesLues(mt))")
    }

    func testLoupeClicRetour_sortieVue() async throws {
        try await parcours(monterGroupes(), sortieVue: true)
    }

    func testLoupeClicRetour_sortieNonVue() async throws {
        try await parcours(monterGroupes(), sortieVue: false)
    }

    // Avec l'extension au survol : un montage par test. Dans une seule boucle, les montages partageaient
    // l'interception du banc, et le précédent, encore en vie, y republiait ses zones : un appui sur une
    // pastille du suivant n'était parfois pas avalé.

    func testLoupeClicRetour_avecExtension_sortieVue_etroite() async throws {
        try await parcours(monterGroupes(), sortieVue: true, etendre: true, etroite: true)
    }

    func testLoupeClicRetour_avecExtension_sortieNonVue_etroite() async throws {
        try await parcours(monterGroupes(), sortieVue: false, etendre: true, etroite: true)
    }

    func testLoupeClicRetour_avecExtension_sortieVue_large() async throws {
        try await parcours(monterGroupes(), sortieVue: true, etendre: true, etroite: false)
    }

    func testLoupeClicRetour_avecExtension_sortieNonVue_large() async throws {
        try await parcours(monterGroupes(), sortieVue: false, etendre: true, etroite: false)
    }
}
