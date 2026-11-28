import XCTest
@testable import TopDock

/// Passer d'une pastille à l'autre quand le survol affiche le bureau survolé : la loupe ne se ferme pas
/// pour se rouvrir à l'arrivée du bureau (double rebond) ; la vague passe d'une pastille à l'autre.
@MainActor
final class LoupePassageTests: BancGroupes {
    private func monterLoupe(survol: Reglages.Survol) throws -> BarreVue {
        let mt = try monterGroupes()
        // f20 assez loin de la pastille 1 pour que la loupe, sur elle, ne l'atteigne plus.
        mt.index.fenetresParBureau[2, default: []].insert(
            contentsOf: [Fenetre(id: 21, pid: 2, bundle: "app.a"), Fenetre(id: 22, pid: 2, bundle: "app.b")],
            at: 0
        )
        mt.barres.reglages.extensionAuSurvol = false
        mt.barres.reglages.survol = survol
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        try mt.sourisSurLaBarre("A")
        return vue
    }

    func testBasculeAuSurvol_laLoupePasseSansSeFermer() throws {
        let vue = try monterLoupe(survol: .basculeInstantanee)
        var ouvertures = 0
        let agrandir = vue.agrandissement
        vue.agrandissement = { ouvrir in
            ouvertures += ouvrir ? 1 : 0
            agrandir?(ouvrir)
        }
        let premier = try XCTUnwrap(vue.cadreReposLogo(f12.id, bureau: 1))
        vue.suivre(point: CGPoint(x: premier.midX, y: 12))
        XCTAssertTrue(vue.loupeActive)
        // Cadres relus une fois la loupe ouverte : la fenêtre s'est élargie sur les côtés.
        let dernier = try XCTUnwrap(vue.cadreReposLogo(f12.id, bureau: 1))
        let suivant = try XCTUnwrap(vue.cadreReposLogo(f20.id, bureau: 2))
        // Juste après le bord de la pastille 1, sur la 2.
        let bord = try XCTUnwrap(vue.zones.dropFirst().first).lowerBound + 2
        vue.suivre(point: CGPoint(x: bord, y: 12))
        XCTAssertTrue(vue.loupeActive, "pas de fermeture au passage")
        XCTAssertEqual(vue.pastilleLoupe, 1)
        vue.suivre(point: CGPoint(x: suivant.midX, y: 12))
        XCTAssertTrue(vue.loupeActive)
        XCTAssertEqual(ouvertures, 1, "une seule ouverture de la place de la loupe")
        let agrandi = try XCTUnwrap(vue.cadreLogo(f20.id, bureau: 2))
        XCTAssertGreaterThan(agrandi.width, suivant.width, "f20 agrandi sous la souris")
        // Une sortie signalée par macOS au changement de bureau, souris toujours sur la barre : rien ne change
        // (`sourisToujoursDessus`, lu sur la vraie souris).
        // Pastille 1 quittée : remontée dès la frontière, logos à leur taille du repos ; la rangée s'étirant
        // autour de la souris, elle est poussée d'un bloc vers la gauche, sans toucher la pastille 2.
        XCTAssertEqual(vue.calques(du: 1)?.etendue?.descente ?? 0, 0, "remontée")
        XCTAssertEqual(vue.calques(du: 2)?.etendue?.descente ?? 0, vue.vagueLoupe?.descenteMax ?? -1, accuracy: 0.01)
        let auRepos = try XCTUnwrap(vue.cadreLogo(f12.id, bureau: 1))
        XCTAssertEqual(auRepos.size, dernier.size)
        XCTAssertLessThanOrEqual(auRepos.minX, dernier.minX + 0.01, "poussée vers la gauche, jamais vers la souris")
        let deDeux = [20, 21, 22].compactMap { vue.cadreLogo($0, bureau: 2)?.minX }
        XCTAssertEqual(deDeux.count, 3)
        XCTAssertLessThan(auRepos.maxX, deDeux.min() ?? 0, "aucun chevauchement")
    }

    /// « Clic seulement », logos des autres bureaux inertes : la loupe n'agrandit que la pastille du bureau
    /// affiché ; sur une autre, la vague continue (sans fermer ni rouvrir la place de la loupe) mais ses
    /// logos ne grossissent pas et elle ne s'élargit pas : elle descend seulement, mise en valeur comme une
    /// pastille vide.
    func testClicSeulement_laLoupeNAgranditQueLeBureauAffiche() throws {
        let vue = try monterLoupe(survol: .clicSeulement)
        let dernier = try XCTUnwrap(vue.cadreReposLogo(f12.id, bureau: 1))
        let suivant = try XCTUnwrap(vue.cadreReposLogo(f20.id, bureau: 2))
        vue.suivre(point: CGPoint(x: dernier.midX, y: 12))
        XCTAssertTrue(vue.loupeActive)
        XCTAssertGreaterThan(try XCTUnwrap(vue.cadreLogo(f12.id, bureau: 1)).width, dernier.width)
        vue.suivre(point: CGPoint(x: suivant.midX, y: 12))
        XCTAssertTrue(vue.loupeActive, "pas de fermeture au passage")
        XCTAssertEqual(try XCTUnwrap(vue.cadreLogo(f20.id, bureau: 2)).size, suivant.size, "logo inerte")
        let etendue = try XCTUnwrap(vue.calques(du: 2)?.etendue)
        XCTAssertEqual(etendue.descente, try XCTUnwrap(vue.vagueLoupe).descenteMax, accuracy: 0.01, "mise en valeur")
        XCTAssertEqual(etendue.elargissement, 0, "elle ne s'élargit pas")
    }
}
