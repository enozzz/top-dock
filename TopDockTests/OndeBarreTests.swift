import XCTest
@testable import TopDock

/// Défilement sur une barre qui manque de place : un côté du curseur se déploie, l'autre se comprime.
final class OndeBarreTests: XCTestCase {
    private let parametres = ParametresMiseEnPage.standard
    private let minimums: [CGFloat] = [20, 20, 20, 20, 20]
    private let maximums: [CGFloat] = [100, 100, 100, 100, 100]

    private func transferer(_ largeurs: [CGFloat], coupure: Int, quantite: CGFloat, libre: CGFloat = 0) -> [CGFloat] {
        OndeBarre.transferer(
            largeurs,
            limites: (minimums, maximums),
            coupure: coupure,
            quantite: quantite,
            libre: libre
        )
    }

    func testLaCompressionPartDuBordEtLeDeploiementAussi() {
        XCTAssertEqual(transferer([40, 40, 40, 40, 40], coupure: 2, quantite: 30), [70, 40, 40, 30, 20])
    }

    func testLElementSousLeCurseurSeReduitSeulement() {
        // Le côté comprimé va jusqu'au curseur (rang 1) : le rang 0 prend tout, jusqu'à leur minimum.
        XCTAssertEqual(transferer([40, 40, 40], coupure: 1, quantite: 100), [80, 20, 20])
    }

    func testCoteDeployeEntier_leDeploiementPasseLeMilieu() {
        // Rang 0 entier : le curseur (rang 1) se déploie à son tour, depuis l'autre bord jusqu'au rang 2.
        XCTAssertEqual(transferer([100, 30, 60, 40, 40], coupure: 1, quantite: 50), [100, 80, 50, 20, 20])
    }

    func testPlaceVidePriseAvantDeComprimer() {
        XCTAssertEqual(transferer([40, 40, 40], coupure: 1, quantite: 10, libre: 15), [50, 40, 40])
        XCTAssertEqual(transferer([40, 40, 40], coupure: 1, quantite: 20, libre: 15), [60, 40, 35])
    }

    func testToutAuMinimum_rienNeBouge() {
        XCTAssertEqual(transferer([40, 20, 20], coupure: 1, quantite: 10), [40, 20, 20])
    }

    /// Une barre pleine écran, cinq pastilles coupées.
    private func barrePleine() throws -> (DispositionBarre, [Int]) {
        let logos = [8, 8, 8, 8, 8]
        var largeur: CGFloat = 0
        var pastilles: [DispositionPastille] = []
        var x = ParametresMiseEnPage.bordInterieur
        for nombre in logos {
            let pastille = DispositionPastille(
                x: x,
                largeur: 100,
                logos: parametres.disposerLogos(nombre, largeurPastille: 100)
            )
            pastilles.append(pastille)
            x += 100 + parametres.ecartPastilles
            largeur = x - parametres.ecartPastilles + ParametresMiseEnPage.bordInterieur
        }
        return (DispositionBarre(x: 0, largeur: largeur, pastilles: pastilles, marge: 60), logos)
    }

    func testDeployer_prendAuxAutres_sansSortirDeLaZone() throws {
        let (barre, logos) = try barrePleine()
        let zone: ClosedRange<CGFloat> = 0 ... barre.largeur
        let voulu = parametres.largeurPourLogos(logos[2])
        let apres = try XCTUnwrap(parametres.deployer(barre, rang: 2, logos: logos, zone: zone, prendre: true))
        XCTAssertEqual(apres.pastilles[2].largeur, voulu)
        XCTAssertLessThanOrEqual(apres.largeur, barre.largeur)
        XCTAssertLessThan(apres.pastilles[0].largeur + apres.pastilles[4].largeur, 200, "les autres cèdent")
    }

    func testDeployer_sansPrendre_seulementLaPlaceVide() throws {
        let (barre, logos) = try barrePleine()
        let pleine: ClosedRange<CGFloat> = 0 ... barre.largeur
        XCTAssertNil(parametres.deployer(barre, rang: 2, logos: logos, zone: pleine, prendre: false))
        let large: ClosedRange<CGFloat> = 0 ... barre.largeur + 10
        let apres = try XCTUnwrap(parametres.deployer(barre, rang: 2, logos: logos, zone: large, prendre: false))
        XCTAssertEqual(apres.pastilles[2].largeur, 110)
        XCTAssertEqual(apres.pastilles[0].largeur, 100)
    }

    func testDefiler_resteDansLaZone_etCompresseLaDroite() throws {
        let (barre, logos) = try barrePleine()
        let zone: ClosedRange<CGFloat> = 0 ... barre.largeur
        let apres = try XCTUnwrap(parametres.defiler(barre, logos: logos, pivot: 260, delta: 40, zone: zone))
        XCTAssertEqual(apres.x, 0)
        XCTAssertEqual(apres.largeur, barre.largeur, "la barre reste collée aux deux bords")
        XCTAssertEqual(apres.pastilles[0].largeur, 140)
        XCTAssertEqual(apres.pastilles[4].largeur, 60)
    }

    func testDefiler_versLaGauche_estLeMiroir() throws {
        let (barre, logos) = try barrePleine()
        let zone: ClosedRange<CGFloat> = 0 ... barre.largeur
        let apres = try XCTUnwrap(parametres.defiler(barre, logos: logos, pivot: 260, delta: -40, zone: zone))
        XCTAssertEqual(apres.pastilles[4].largeur, 140)
        XCTAssertEqual(apres.pastilles[0].largeur, 60)
        XCTAssertEqual(apres.largeur, barre.largeur)
    }

    func testDefiler_longtemps_rienNeSortDeLaZone() throws {
        var (barre, logos) = try barrePleine()
        let zone: ClosedRange<CGFloat> = 0 ... barre.largeur
        for _ in 0 ..< 500 {
            barre = parametres.defiler(barre, logos: logos, pivot: 260, delta: 7, zone: zone) ?? barre
            XCTAssertGreaterThanOrEqual(barre.x, zone.lowerBound)
            XCTAssertLessThanOrEqual(barre.x + barre.largeur, zone.upperBound)
            XCTAssertTrue(barre.pastilles.allSatisfy { $0.largeur >= parametres.largeurMinPastille })
        }
    }

    func testDefiler_placeVide_laBarreVaDAbordVersSonBord() throws {
        let (barre, logos) = try barrePleine()
        var decalee = barre
        decalee.x = 100
        let zone: ClosedRange<CGFloat> = 0 ... barre.largeur + 200
        let apres = try XCTUnwrap(parametres.defiler(decalee, logos: logos, pivot: 360, delta: 40, zone: zone))
        XCTAssertEqual(apres.x, 100, "le bord gauche ne bouge pas : la barre grandit vers la droite")
        XCTAssertEqual(apres.largeur, barre.largeur + 40)
    }

    func testDefiler_toutEstMontre_rien() throws {
        let logos = [1, 1]
        let place = PlaceBarre(largeurEcran: 2560, finMenus: 400, debutIcones: 600)
        var barre = try XCTUnwrap(parametres.disposer(logos: logos, place: place))
        barre = parametres.avecLargeurs(
            barre,
            largeurs: logos.map { parametres.largeurPourLogos($0) },
            logos: logos
        )
        XCTAssertNil(parametres.defiler(barre, logos: logos, pivot: 500, delta: 30, zone: 0 ... 2560))
    }

    // MARK: Bureaux révélés

    private func seule() -> DispositionBarre {
        DispositionBarre(
            x: 100,
            largeur: 100,
            pastilles: [DispositionPastille(
                x: ParametresMiseEnPage.bordInterieur,
                largeur: 94,
                logos: DispositionLogos(positions: [], reste: 0)
            )],
            marge: 60
        )
    }

    func testRevelation_lesPlusProchesDuBureauCourant() throws {
        let par = parametres.largeurMinPastille + parametres.ecartPastilles
        let tient = Int((100 / par).rounded(.down))
        let plage = try XCTUnwrap(parametres.bureauxRevelables(seule(), nombre: 12, rang: 6, zone: 0 ... 250))
        XCTAssertEqual(plage.lowerBound, 6 - min(6, tient))
        XCTAssertTrue(plage.contains(6))
        XCTAssertLessThan(plage.count, 12)
    }

    func testRevelation_aucunePlace_rien() {
        XCTAssertNil(parametres.bureauxRevelables(seule(), nombre: 3, rang: 1, zone: 100 ... 200))
    }

    private func entrees(_ presentes: [Int?], etagere: Bool = false) -> PastillesEntrantes {
        PastillesEntrantes(
            presentes: presentes,
            logos: presentes.map { _ in 0 },
            sansNumero: presentes.indices.map { etagere && $0 == presentes.count - 1 }
        )
    }

    func testPastillesCachees_entrentEnReduisantLesPlusLarges() throws {
        let zone: ClosedRange<CGFloat> = 0 ... 200
        let avec = try XCTUnwrap(parametres.avecPastilles(
            seule(),
            entrees([nil, 0, nil]),
            boutonAjout: nil,
            zone: zone
        ))
        XCTAssertEqual(avec.pastilles.count, 3)
        XCTAssertLessThanOrEqual(avec.x + avec.largeur, zone.upperBound)
    }

    func testPastillesCachees_zoneTropPetite_rien() {
        XCTAssertNil(parametres.avecPastilles(
            seule(),
            entrees([0] + Array(repeating: nil, count: 29)),
            boutonAjout: nil,
            zone: 0 ... 200
        ))
    }

    func testPastillesCachees_lEtagereEtLePlusEntrent() throws {
        let avec = try XCTUnwrap(parametres.avecPastilles(
            seule(),
            entrees([0, nil], etagere: true),
            boutonAjout: 0,
            zone: 0 ... 400
        ))
        XCTAssertEqual(avec.pastilles.last?.sansNumero, true)
        XCTAssertNotNil(avec.boutonAjout)
        XCTAssertLessThanOrEqual(avec.x + avec.largeur, 400)
    }

    /// Barre collée au bord droit, étagère dehors : le défilement la fait entrer, puis la déploie.
    func testBarreCollee_lEtagereEntrePuisSeDeploie() throws {
        var barre = seule()
        barre.x = 300
        let zone: ClosedRange<CGFloat> = 0 ... 400
        let logos = [0, 9]
        var avec = try XCTUnwrap(parametres.avecPastilles(
            barre,
            PastillesEntrantes(presentes: [0, nil], logos: logos, sansNumero: [false, true]),
            boutonAjout: nil,
            zone: zone
        ))
        XCTAssertLessThanOrEqual(avec.x + avec.largeur, 400, "rien ne sort de l'écran")
        let depart = try XCTUnwrap(avec.pastilles.last?.largeur)
        avec = try XCTUnwrap(parametres.defiler(avec, logos: logos, pivot: 320, delta: -60, zone: zone))
        XCTAssertGreaterThan(try XCTUnwrap(avec.pastilles.last?.largeur), depart)
        XCTAssertGreaterThanOrEqual(avec.x, 0)
        XCTAssertLessThanOrEqual(avec.x + avec.largeur, 400)
    }

    // MARK: Ordre d'importance

    func testExtension_lePlusImportantEstServiEntier() throws {
        let logos = [10, 10]
        var barre = DispositionBarre(x: 0, largeur: 0, pastilles: [], marge: 60)
        barre.pastilles = [50, 50].enumerated().map { rang, largeur in
            DispositionPastille(
                x: ParametresMiseEnPage.bordInterieur + CGFloat(rang) * (largeur + parametres.ecartPastilles),
                largeur: largeur,
                logos: parametres.disposerLogos(logos[rang], largeurPastille: largeur)
            )
        }
        barre = parametres.avecLargeurs(barre, largeurs: [50, 50], logos: logos)
        let voulue = parametres.largeurPourLogos(10)
        let place = (voulue - 50) * 1.5
        let fin = barre.largeur + place
        let prorata = try XCTUnwrap(parametres.etendre(barre, logos: logos, ancre: 0, largeurEcran: fin))
        XCTAssertEqual(prorata.pastilles[0].largeur, prorata.pastilles[1].largeur)
        let suiteAvant = try XCTUnwrap(parametres.etendre(
            barre,
            logos: logos,
            ancre: 0,
            largeurEcran: fin,
            priorites: [1, 0]
        ))
        XCTAssertEqual(suiteAvant.pastilles[1].largeur, voulue, "la seconde passe avant")
        XCTAssertLessThan(suiteAvant.pastilles[0].largeur, voulue)
    }

    func testPriorites_suiventLOrdreDeLEcran() {
        var courant = ContenuPastille(bureau: 1, numero: 1, fenetres: [])
        courant.etagere = false
        let autre = ContenuPastille(bureau: 2, numero: 2, fenetres: [])
        let standard = ElementImportance.ordreStandard
        let inverse = Array(standard.reversed())
        let normal = BarresController.priorites([courant, autre], courant: 1, ordre: standard)
        XCTAssertLessThan(normal[0], normal[1])
        let renverse = BarresController.priorites([courant, autre], courant: 1, ordre: inverse)
        XCTAssertGreaterThan(renverse[0], renverse[1])
    }
}
