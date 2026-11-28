import XCTest
@testable import TopDock

/// Ordre d'importance : liste complète, éléments actifs, déplacement, effet sur la mise en page.
final class ImportanceTests: XCTestCase {
    func testComplet_uniquesPuisManquantsALaFin() {
        // « Fenêtre au premier plan », ajoutée plus tard, va en tête ; les autres manquants à la fin.
        let suite: [ElementImportance] = [
            .groupes, .regrouperParApp, .ecransAutres, .menusVisibles, .iconesVisibles, .iconesPlacees,
            .appsSansFenetre,
        ]
        XCTAssertEqual(
            ElementImportance.complet([.autresBureaux]),
            [.fenetreAuPremierPlan, .autresBureaux, .iconesBureauCourant] + suite
        )
        XCTAssertEqual(
            ElementImportance.complet([.autresBureaux, .autresBureaux, .iconesBureauCourant]),
            [.fenetreAuPremierPlan, .autresBureaux, .iconesBureauCourant] + suite
        )
        XCTAssertEqual(ElementImportance.complet([]), ElementImportance.ordreStandard)
    }

    func testDecodage_tolerant() throws {
        let lu = try JSONDecoder().decode(Reglages.self, from: Data(#"{"importance":["autresBureaux"]}"#.utf8))
        XCTAssertEqual(
            lu.importance,
            [
                .fenetreAuPremierPlan, .autresBureaux, .iconesBureauCourant, .groupes, .regrouperParApp,
                .ecransAutres, .menusVisibles, .iconesVisibles, .iconesPlacees, .appsSansFenetre,
            ]
        )
        let inconnu = try JSONDecoder().decode(Reglages.self, from: Data(#"{"importance":["truc"]}"#.utf8))
        XCTAssertEqual(inconnu.importance, ElementImportance.ordreStandard)
    }

    func testElementsActifs_suiventLesModules() {
        var reglages = Reglages.standard
        XCTAssertEqual(reglages.importanceActive, [.iconesBureauCourant, .autresBureaux])
        reglages.bureauxMontres = .courant
        XCTAssertEqual(reglages.importanceActive, [.iconesBureauCourant])
        XCTAssertTrue(reglages.arbitragesImportance.isEmpty, "rien à arbitrer")
        XCTAssertEqual(reglages.importance.count, ElementImportance.allCases.count, "le rang est gardé")
    }

    func testDeplacer_parmiLesActifs() {
        var reglages = Reglages.standard
        // Les groupes et « Regrouper par app » (inactifs) gardent leur rang.
        let echange: [ElementImportance] = [
            .fenetreAuPremierPlan, .autresBureaux, .groupes, .regrouperParApp, .iconesBureauCourant,
            .ecransAutres, .menusVisibles, .iconesVisibles, .iconesPlacees, .appsSansFenetre,
        ]
        reglages.deplacerImportance(.autresBureaux, vers: -1)
        XCTAssertEqual(reglages.importance, echange)
        XCTAssertTrue(reglages.plusImportant(.autresBureaux, que: .iconesBureauCourant))
        reglages.deplacerImportance(.autresBureaux, vers: -1)
        XCTAssertEqual(reglages.importance, echange, "déjà en tête")
        reglages.deplacerImportance(.autresBureaux, vers: 1)
        XCTAssertEqual(reglages.importance, ElementImportance.ordreStandard)
        XCTAssertFalse(reglages.plusImportant(.autresBureaux, que: .iconesBureauCourant))
    }

    func testGroupesEtRegrouper_actifsAvecRegrouper_unePhraseParPaire() {
        var reglages = Reglages.standard
        XCTAssertFalse(reglages.importanceActive.contains(.groupes))
        reglages.regrouperParApp = true
        XCTAssertEqual(reglages.importanceActive, [.iconesBureauCourant, .groupes, .regrouperParApp, .autresBureaux])
        XCTAssertEqual(reglages.arbitragesImportance.count, 1)
        XCTAssertTrue(reglages.arbitragesImportance[0].hasPrefix("Groupes avant Une icône par app"))
        reglages.deplacerImportance(.regrouperParApp, vers: -1)
        XCTAssertTrue(reglages.plusImportant(.regrouperParApp, que: .groupes))
        XCTAssertTrue(reglages.arbitragesImportance[0].hasPrefix("Une icône par app avant Groupes"))
        reglages.contenu = .bureauxSeuls
        XCTAssertEqual(reglages.importanceActive, [.autresBureaux], "sans icônes, seules les pastilles")
        XCTAssertTrue(reglages.arbitragesImportance.isEmpty, "rien à arbitrer")
    }

    func testFenetreAuPremierPlan_activeAvecLeRepere_protegeeParDefaut() {
        var reglages = Reglages.standard
        XCTAssertFalse(reglages.importanceActive.contains(.fenetreAuPremierPlan))
        XCTAssertFalse(reglages.focusProtege)
        reglages.repereFocus = .point
        XCTAssertEqual(reglages.importanceActive.first, .fenetreAuPremierPlan)
        XCTAssertTrue(reglages.focusProtege, "par défaut, juste après la pastille du bureau courant")
        XCTAssertTrue(reglages.arbitragesImportance.contains { $0.hasPrefix("Fenêtre au premier plan avant") })
        reglages.deplacerImportance(.fenetreAuPremierPlan, vers: 1)
        XCTAssertFalse(reglages.focusProtege)
        XCTAssertTrue(reglages.arbitragesImportance.contains { $0.hasPrefix("Icônes du bureau courant avant") })
    }

    /// Cas de l'écran PETIT : pastilles des autres bureaux avant les apps sans fenêtre, mais presque vides.
    /// Avant, elles prenaient toute la place (114 pt pour deux icônes) et l'étagère disparaissait ;
    /// maintenant elles gardent la place de leur contenu et l'étagère prend le reste.
    func testPetitEcran_lEtagerePasseAvantLeVideDesPastilles() throws {
        let parametres = ParametresMiseEnPage.standard
        let place = PlaceBarre(largeurEcran: 1920, finMenus: 758, debutIcones: 700)
        let logos = [2, 2, 1]
        let base = try XCTUnwrap(parametres.disposer(logos: logos, place: place))
        let avec = try XCTUnwrap(parametres.ajouterEtagere(base, logos: 9, place: place), "l'étagère est là")
        XCTAssertEqual(avec.pastilles.count, 4)
    }
}
