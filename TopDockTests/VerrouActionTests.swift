import XCTest
@testable import TopDock

/// Verrou après une action : seul l'élément sous la souris est ignoré, jusqu'à un vrai mouvement.
@MainActor
final class VerrouActionTests: XCTestCase {
    private let verrou = VerrouAction(souris: CGPoint(x: 100, y: 10), ecran: "A", bureau: 1, logo: 10)

    func testPastille_memeSourisOuMemePastille_refusee() {
        XCTAssertFalse(
            verrou.pastilleLibre(ecran: "A", bureau: 2, souris: CGPoint(x: 103, y: 10)),
            "la barre a glissé sous une souris presque immobile"
        )
        XCTAssertFalse(
            verrou.pastilleLibre(ecran: "A", bureau: 1, souris: CGPoint(x: 140, y: 10)),
            "toujours la pastille de l'action"
        )
    }

    func testPastille_autreApresUnMouvement_acceptee() {
        XCTAssertTrue(verrou.pastilleLibre(ecran: "A", bureau: 2, souris: CGPoint(x: 106, y: 10)))
        XCTAssertTrue(verrou.pastilleLibre(ecran: "B", bureau: 1, souris: CGPoint(x: 100, y: 30)))
    }

    func testLogo_celuiDeLActionRefuseJusquaCeQueLaSourisLeQuitte() {
        var verrou = verrou
        XCTAssertFalse(verrou.logoLibre(10, souris: CGPoint(x: 120, y: 10)), "même logo, même en bougeant")
        XCTAssertFalse(verrou.logoLibre(11, souris: CGPoint(x: 102, y: 10)), "autre logo sous une souris immobile")
        XCTAssertTrue(verrou.logoLibre(11, souris: CGPoint(x: 110, y: 10)), "autre logo atteint en bougeant")
        XCTAssertTrue(verrou.logoLibre(10, souris: CGPoint(x: 100, y: 10)), "de retour sur lui : libre")
    }

    func testLogo_quitteVersLeVide_libereLeRetour() {
        var verrou = verrou
        XCTAssertFalse(verrou.logoLibre(nil, souris: CGPoint(x: 100, y: 20)), "aucun logo : rien à ouvrir")
        XCTAssertTrue(verrou.logoLibre(10, souris: CGPoint(x: 100, y: 12)))
    }
}

/// Après un clic, la barre reprend sans qu'il faille en sortir.
@MainActor
final class BarresVerrouActionTests: BancGeste {
    /// Souris (coordonnées d'AppKit) à l'abscisse du milieu de la pastille `index` de A.
    private func sourisSur(_ mt: Montage, pastille index: Int) throws {
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let zone = barre.panel.vue.zonesPastilles[index]
        mt.ecrans.souris = CGPoint(x: barre.panel.frame.minX + zone.midX, y: barre.panel.frame.midY)
    }

    func testApresUnClic_autrePastilleAtteinteEnBougeant_previsualisee() throws {
        let mt = monter()
        try sourisSur(mt, pastille: 0)
        let depart = try milieu(mt, "A", 0)
        glisser([depart])
        relacher(depart)
        XCTAssertEqual(mt.demandes, [1], "clic sur la pastille 1")
        XCTAssertTrue(mt.barres.ignorerJusquaSortie)

        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertEqual(mt.demandes, [1], "souris immobile : la pastille qui glisse dessous ne compte pas")

        try sourisSur(mt, pastille: 2)
        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertEqual(mt.demandes, [1, 3], "autre pastille atteinte en bougeant : prévisualisée")
        XCTAssertFalse(mt.barres.ignorerJusquaSortie)
    }

    func testApresUnClic_logoAtteintEnBougeant_aperçusPermis() throws {
        let mt = monter()
        try sourisSur(mt, pastille: 0)
        mt.barres.cliquer(identifiant: "A", index: 0, focus: false)
        let sousLaSouris = mt.barres.verrouAction?.logo
        let autre: CGWindowID = sousLaSouris == 12 ? 10 : 12
        XCTAssertTrue(mt.barres.apercusVerrouilles(fenetre: autre), "souris immobile")
        mt.ecrans.souris.x += 20
        XCTAssertFalse(mt.barres.apercusVerrouilles(fenetre: autre), "un autre logo, atteint en bougeant")
        XCTAssertTrue(mt.barres.ignorerJusquaSortie, "le survol des pastilles attend toujours")
    }
}
