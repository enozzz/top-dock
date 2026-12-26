import XCTest
@testable import TopDock

/// Réglage « Aperçu des groupes » : un cadre aux fenêtres à leur place (par défaut), ou leurs miniatures
/// côte à côte, dans l'ordre des logos du groupe, sous l'en-tête à son nom avec le crayon.
@MainActor
final class ApercuGroupesTests: XCTestCase {
    private var clics: [CGWindowID] = []

    private func monter(_ mode: Reglages.ApercuDesGroupes? = nil) throws -> MontageApercus {
        let groupes = Groupes(memoire: nil)
        let mt = MontageApercus(groupes: groupes)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        if let mode {
            mt.regler { $0.apercusGroupes = mode }
        }
        groupes.creer(
            [Fenetre(id: 12, pid: 2, bundle: "autre"), Fenetre(id: 10, pid: 1, bundle: "app")],
            nom: "Travail"
        )
        try mt.survolerLogo(10)
        return mt
    }

    func testParDefaut_unCadre_rienNeChange() throws {
        XCTAssertEqual(Reglages.standard.apercusGroupes, .cadre)
        let mt = try monter()
        XCTAssertNotNil(mt.apercus?.panel.vue.disposition?.cadreCommun, "un seul cadre")
    }

    func testCoteACote_miniaturesDansLOrdreDesLogos_sousLeNomDuGroupe_avecLeCrayon() throws {
        let mt = try monter(.coteACote)
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        XCTAssertNil(vue.disposition?.cadreCommun, "des miniatures séparées")
        let logos = try XCTUnwrap(mt.barres.barres["A"]?.contenus[1].toutesLesFenetres.map(\.id))
        XCTAssertEqual(apercus.fenetres.map(\.id), logos.filter { [10, 12].contains($0) }, "ordre des logos")
        XCTAssertEqual(vue.texteEntete, "Travail")
        XCTAssertNotNil(vue.groupe.zoneCrayon, "« Modifier le groupe » reste accessible")
        // Les miniatures sont sous l'en-tête.
        let cellules = try XCTUnwrap(vue.disposition?.cellules)
        XCTAssertTrue(cellules.allSatisfy { $0.minY >= DispositionApercus.hauteurEntete })
    }

    func testCoteACote_clicSurUneMiniature_cetteFenetre() throws {
        let mt = try monter(.coteACote)
        let apercus = try XCTUnwrap(mt.apercus)
        apercus.clic = { [weak self] fenetre, _, _ in self?.clics.append(fenetre.id) }
        let seconde = try XCTUnwrap(apercus.fenetres.last?.id)
        apercus.cliquer(apercus.fenetres.count - 1)
        XCTAssertEqual(clics, [seconde])
    }

    func testCoteACote_lesIconesSePosentSurLesMiniatures() throws {
        let mt = try monter(.coteACote)
        let apercus = try XCTUnwrap(mt.apercus)
        try mt.sourisSurLePanneau()
        apercus.panel.vue.entree?()
        XCTAssertEqual(Set(apercus.centresAlignes.keys), [10, 12])
    }

    /// Une icône par app dans le groupe : l'aperçu montre quand même toutes ses fenêtres, et les garde quand la barre
    /// change.
    func testUneIconeParApp_toutesLesFenetresDuGroupe() throws {
        let groupes = Groupes(memoire: nil)
        let mt = MontageApercus(groupes: groupes)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.regler {
            $0.regrouperParApp = true
            $0.regrouperDansLesGroupes = true
        }
        groupes.creer([
            Fenetre(id: 10, pid: 1, bundle: "app"),
            Fenetre(id: 11, pid: 1, bundle: "app"),
            Fenetre(id: 12, pid: 2, bundle: "autre"),
        ], nom: "Travail")
        let contenu = try XCTUnwrap(mt.barres.barres["A"]?.contenus[1])
        XCTAssertEqual(contenu.fenetres.count, 2, "deux icônes")
        try mt.survolerLogo(contenu.fenetres[0].id)
        let apercus = try XCTUnwrap(mt.apercus)
        XCTAssertEqual(Set(apercus.fenetres.map(\.id)), [10, 11, 12])
        let ouvert = try XCTUnwrap(apercus.ouverts?.groupe)
        let restantes = try ouvert.restantes(dans: XCTUnwrap(mt.barres.barres["A"]?.contenus))
        XCTAssertEqual(Set(restantes.map(\.fenetre.id)), [10, 11, 12])
    }

    func testBureauEnMiniature_resteUnCadre() throws {
        let mt = try monter(.coteACote)
        mt.regler {
            $0.apercusDistincts = true
            $0.apercusAutres.mode = .bureau
        }
        mt.quitterLogo()
        mt.sourisAilleurs()
        mt.barres.verifierSouris()
        try mt.survolerLogo(10)
        XCTAssertEqual(mt.apercus?.ouverts?.groupe?.bureauEntier, true)
        XCTAssertNotNil(mt.apercus?.panel.vue.disposition?.cadreCommun)
    }

    /// Après un aperçu large (toutes les fenêtres, sur une bande), l'aperçu
    /// d'un groupe de deux fenêtres côte à côte gardait la largeur du précédent (1684 pt au lieu de 430).
    func testApresUnAperçuLarge_lePanneauDuGroupeColleASesMiniatures() throws {
        let groupes = Groupes(memoire: nil)
        let mt = MontageApercus(groupes: groupes)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.regler {
            $0.apercusGroupes = .coteACote
            $0.apercusQuoi = .toutes
        }
        let ids = (100 ..< 120).map { CGWindowID($0) }
        mt.index.fenetresParBureau[2] = [
            Fenetre(id: 10, pid: 1, bundle: "app"),
            Fenetre(id: 12, pid: 2, bundle: "autre"),
        ]
            + ids.map { Fenetre(id: $0, pid: 3, bundle: "tiers") }
        mt.fenetres.descriptions += ids.map { Fabrique.description($0, pid: 3) }
        mt.barres.rafraichir(force: true)
        let tiers = try XCTUnwrap(mt.barres.barres["A"]?.contenus[1].fenetres.first { $0.bundle == "tiers" })
        try mt.survolerLogo(tiers.id)
        let apercus = try XCTUnwrap(mt.apercus)
        XCTAssertNotNil(apercus.panel.vue.disposition?.bande, "un aperçu large d'abord")
        let large = apercus.panel.frame.width
        // Le panneau se ferme (il garde sa fenêtre large), puis s'ouvre sur un groupe de deux fenêtres.
        mt.quitterLogo()
        mt.sourisAilleurs()
        mt.barres.verifierSouris()
        groupes.creer(
            [Fenetre(id: 12, pid: 2, bundle: "autre"), Fenetre(id: 10, pid: 1, bundle: "app")],
            nom: "Travail"
        )
        // « Toutes les fenêtres » montrerait aussi le reste du bureau : l'aperçu du groupe seul vient avec
        // « Toutes celles de la même app ».
        mt.regler { $0.apercusQuoi = .memeApp }
        mt.barres.rafraichir(force: true)
        try mt.survolerLogo(10)
        XCTAssertEqual(apercus.fenetres.map(\.id).sorted(), [10, 12])
        apercus.panel.contentView?.layoutSubtreeIfNeeded()
        apercus.panel.displayIfNeeded()
        let voulu = try XCTUnwrap(apercus.cadrePanneau)
        XCTAssertLessThan(voulu.width, large)
        XCTAssertEqual(apercus.panel.corps.width, voulu.width, "le panneau a la largeur de ses miniatures")
        let cellules = try XCTUnwrap(apercus.panel.vue.disposition?.cellules)
        XCTAssertEqual(
            try XCTUnwrap(cellules.map(\.maxX).max()) + DispositionApercus.Parametres.standard.marge,
            voulu.width,
            accuracy: 1
        )
    }
}
