import XCTest
@testable import TopDock

/// Portée des aperçus : fenêtres de la même app sur les autres bureaux de l'écran, puis des autres écrans.
@MainActor
final class PorteeApercusTests: XCTestCase {
    private func monter(_ portee: Reglages.OuApercus, quoi: Reglages.QuoiApercus = .memeApp) -> Montage {
        let mt = Montage()
        mt.index.fenetresParBureau = [
            1: [Fenetre(id: 10, pid: 4, bundle: "app.a"), Fenetre(id: 11, pid: 5, bundle: "app.b")],
            3: [Fenetre(id: 30, pid: 4, bundle: "app.a")],
            8: [Fenetre(id: 80, pid: 4, bundle: "app.a")],
        ]
        var reglages = mt.barres.reglages
        reglages.apercusOu = portee
        reglages.porteeBureaux = .unifie
        reglages.apercusQuoi = quoi
        mt.barres.reglages = reglages
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return mt
    }

    private func ailleurs(_ mt: Montage) throws -> [FenetreAilleurs] {
        let contenu = try XCTUnwrap(mt.barres.barres["A"]?.contenus.first)
        let fenetre = try XCTUnwrap(contenu.fenetres.first { $0.id == 10 })
        let profil = mt.barres.reglages.apercusCourant
        return mt.barres.fenetresAilleurs(fenetre, contenu: contenu, ecran: "A", profil: profil)
    }

    func testCeBureau_rienDAilleurs() throws {
        XCTAssertTrue(try ailleurs(monter(.bureau)).isEmpty)
    }

    func testCetEcran_lesAutresBureaux() throws {
        let trouvees = try ailleurs(monter(.bureauxDeLEcran))
        XCTAssertEqual(trouvees.map(\.fenetre.id), [30])
        XCTAssertEqual(trouvees.first?.libelle, "Bureau 3")
        XCTAssertEqual(trouvees.first?.bureau, 3)
    }

    func testTousLesEcrans_avecLeNumeroDEcran() throws {
        let trouvees = try ailleurs(monter(.tousLesBureaux))
        XCTAssertEqual(trouvees.map(\.fenetre.id), [30, 80])
        XCTAssertEqual(trouvees.last?.libelle, "Écran 2 · Bureau 2")
        XCTAssertEqual(trouvees.last?.ecran, "B")
    }

    func testClicAilleurs_vaSurSonBureau() {
        let mt = monter(.tousLesBureaux)
        mt.barres.rejoindreEtAfficher(Fenetre(id: 80, pid: 4, bundle: "app.a"), bureau: 8)
        XCTAssertEqual(mt.bascule.demandes.last?.0, 8)
        XCTAssertEqual(mt.bascule.demandes.last?.1, "B")
    }

    func testToutesLesFenetres_etBureauxAffiches() throws {
        XCTAssertEqual(try ailleurs(monter(.tousLesBureaux, quoi: .toutes)).map(\.fenetre.id), [30, 80])
        // Bureaux affichés : le 7 sur l'écran B (80 est sur le 8) ; rien sur A hors du bureau 1.
        XCTAssertTrue(try ailleurs(monter(.bureauxAffiches)).isEmpty)
        XCTAssertFalse(try ailleurs(monter(.tousLesBureaux, quoi: .fenetre)).isEmpty, "les bureaux en miniature")
    }

    func testAncienReglage_reprisDansOu() throws {
        let ancien = Data(#"{"porteeApercus":"ecran"}"#.utf8)
        let lu = try JSONDecoder().decode(Reglages.self, from: ancien)
        XCTAssertEqual(lu.apercusOu, .bureauxDeLEcran)
        XCTAssertEqual(lu.apercusQuoi, .memeApp)
    }

    func testChoix_quoi() {
        let a1 = Fenetre(id: 1, pid: 4, bundle: "app.a")
        let a2 = Fenetre(id: 2, pid: 4, bundle: "app.a")
        let b1 = Fenetre(id: 3, pid: 5, bundle: "app.b")
        let contenu = ContenuPastille(bureau: 1, numero: 1, fenetres: [b1, a1, a2])
        XCTAssertEqual(ChoixApercus.fenetres(de: a1, dans: contenu, quoi: .fenetre), [a1])
        XCTAssertEqual(ChoixApercus.fenetres(de: a1, dans: contenu, quoi: .memeApp), [a1, a2])
        XCTAssertEqual(ChoixApercus.fenetres(de: a1, dans: contenu, quoi: .toutes), [b1, a1, a2], "ordre des logos")
        XCTAssertEqual(
            ChoixApercus.fenetres(de: a2, dans: contenu, quoi: .toutes),
            [b1, a1, a2],
            "quel que soit le logo"
        )
    }
}

/// Aperçus pris sur plusieurs bureaux : dans l'ordre réel des bureaux, celles du logo à leur place.
@MainActor
final class OrdreBureauxApercusTests: XCTestCase {
    private func fenetre(_ id: CGWindowID) -> Fenetre {
        Fenetre(id: id, pid: 1, bundle: "a")
    }

    func testFenetresDuLogoParmiCellesDAilleurs() {
        let ici = [fenetre(20), fenetre(21)]
        let ailleurs = [fenetre(10), fenetre(30), fenetre(31)]
        XCTAssertEqual(
            ChoixApercus.dansLOrdreDesBureaux(ici: ici, ailleurs: ailleurs, avant: 1).map(\.id),
            [10, 20, 21, 30, 31]
        )
        XCTAssertEqual(
            ChoixApercus.dansLOrdreDesBureaux(ici: ici, ailleurs: ailleurs, avant: 0).map(\.id),
            [20, 21, 10, 30, 31]
        )
        XCTAssertEqual(
            ChoixApercus.dansLOrdreDesBureaux(ici: ici, ailleurs: ailleurs, avant: 9).map(\.id),
            [10, 30, 31, 20, 21]
        )
    }

    func testSurvolDuBureau2_bureau1AGauche() throws {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.regler {
            $0.apercusOu = .bureauxDeLEcran
            $0.apercusQuoi = .toutes
        }
        mt.index.fenetresParBureau[1] = [Fenetre(id: 5, pid: 1, bundle: "app")]
        mt.fenetres.descriptions.append(Fabrique.description(5, pid: 1))
        mt.barres.rafraichir(force: true)
        // Le logo survolé est sur le bureau 2 : le bureau 1 vient d'abord, puis le 2, puis le 3.
        try mt.survolerLogo(10)
        let ids = try XCTUnwrap(mt.apercus?.fenetres.map(\.id))
        let premier = try XCTUnwrap(ids.firstIndex(of: 5))
        let duLogo = try XCTUnwrap(ids.firstIndex(of: 10))
        let troisieme = try XCTUnwrap(ids.firstIndex(of: 30))
        XCTAssertLessThan(premier, duLogo, "bureau 1 à gauche")
        XCTAssertLessThan(duLogo, troisieme, "puis le 2, puis le 3")
    }
}
