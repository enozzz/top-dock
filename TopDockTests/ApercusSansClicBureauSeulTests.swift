import XCTest
@testable import TopDock

// MARK: - Sans clic : seulement les bureaux

@MainActor
extension ApercusFondBureauTests {
    func testBureauSeul_pauseSurUneFenetre_retientLeBureau() throws {
        let mt = try monterSeul {
            $0.modeSansClic = true
            $0.sansClicBureau = true
            $0.sansClicBureauSeul = true
            $0.dureeSansClic = 0.1
        }
        mt.quitterLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        try vue.entrer(point: fond(mt))
        // Lue après l'entrée : les fenêtres ont pu s'écarter.
        let cellule = try XCTUnwrap(vue.disposition?.cellules.last)
        vue.suivre(point: NSPoint(x: cellule.midX, y: cellule.midY))
        XCTAssertNotNil(vue.survolee, "la souris est bien sur une fenêtre")
        mt.attendre(self, "bureau retenu") { vue.bureauArmeVisible == 2 }
        XCTAssertNil(vue.miniatureArmee, "aucune fenêtre retenue")
        XCTAssertNil(apercus.enAttenteSansClic)
        let panneau = apercus.panel.corps
        mt.ecrans.souris = CGPoint(x: panneau.midX, y: panneau.minY - 20)
        vue.sortir()
        XCTAssertEqual(mt.bascule.demandes.last?.0, 2, "le bureau, pas la fenêtre")
        XCTAssertFalse(apercus.ouvert)
    }

    func testBureauSeul_duFondAUneFenetre_laPauseContinue() throws {
        let mt = try monterSeul {
            $0.modeSansClic = true
            $0.sansClicBureau = true
            $0.sansClicBureauSeul = true
            $0.dureeSansClic = 30
        }
        mt.quitterLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        try vue.entrer(point: fond(mt))
        let pause = try XCTUnwrap(apercus.tacheSansClic)
        let cellule = try XCTUnwrap(vue.disposition?.cellules.last)
        vue.suivre(point: NSPoint(x: cellule.midX, y: cellule.midY))
        XCTAssertEqual(apercus.bureauEnAttente?.bureau, 2)
        XCTAssertEqual(apercus.tacheSansClic, pause, "même bureau : la pause n'est pas relancée")
        try vue.suivre(point: fond(mt))
        XCTAssertEqual(apercus.tacheSansClic, pause)
    }

    func testBureauSeul_coteACote_uneFenetreViseSonBureau() throws {
        let mt = try monterCases {
            $0.modeSansClic = true
            $0.sansClicBureau = true
            $0.sansClicBureauSeul = true
            $0.dureeSansClic = 0.1
        }
        mt.quitterLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        let disposition = try XCTUnwrap(vue.disposition)
        let groupe = try XCTUnwrap(disposition.groupesInclus.first { $0.bureau == 2 })
        let rang = try XCTUnwrap(groupe.rangs.first)
        let cellule = disposition.cellules[rang]
        try vue.entrer(point: fond(mt, bureau: 2))
        vue.suivre(point: NSPoint(x: cellule.midX, y: cellule.midY))
        XCTAssertEqual(vue.survolee.flatMap(vue.bureau(deRang:)), 2)
        mt.attendre(self, "bureau retenu") { vue.bureauArmeVisible == 2 }
        XCTAssertNil(vue.miniatureArmee)
    }

    func testBureauSeul_arriveeSurUnBureau_laPauseDUneFenetreSArrete() throws {
        let mt = try monterSeul {
            $0.modeSansClic = true
            $0.sansClicBureau = true
            $0.dureeSansClic = 30
        }
        mt.quitterLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        let cellule = try XCTUnwrap(vue.disposition?.cellules.last)
        let point = NSPoint(x: cellule.midX, y: cellule.midY)
        vue.entrer(point: point)
        // Sans l'option, une pause de fenêtre : comme une fenêtre hors des bureaux d'une rangée mêlée.
        XCTAssertNotNil(apercus.enAttenteSansClic)
        apercus.sansClic?.bureauSeul = true
        apercus.suivreSansClic(vue.survolee)
        XCTAssertNil(apercus.enAttenteSansClic)
        XCTAssertNil(apercus.tacheSansClic)
    }

    func testBureauSeul_ilFautRetenirUnBureau() {
        var reglages = Reglages.standard
        reglages.modeSansClic = true
        reglages.sansClicBureauSeul = true
        XCTAssertEqual(reglages.optionsSansClic?.bureauSeul, false, "sans « Retenir aussi un bureau » : sans effet")
        reglages.sansClicBureau = true
        XCTAssertEqual(reglages.optionsSansClic?.bureauSeul, true)
    }

    func testBureauSeul_horsDUnApercuDeBureau_lesFenetresSeRetiennent() throws {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.regler {
            $0.modeSansClic = true
            $0.sansClicBureau = true
            $0.sansClicBureauSeul = true
            $0.dureeSansClic = 0.05
        }
        try mt.survolerLogo(10)
        mt.quitterLogo()
        let vue = try XCTUnwrap(mt.apercus).panel.vue
        let cellule = try XCTUnwrap(vue.disposition?.cellules.first)
        vue.entrer(point: NSPoint(x: cellule.midX, y: cellule.midY))
        mt.attendre(self, "fenêtre retenue") { vue.miniatureArmee != nil }
    }
}
