import XCTest
@testable import TopDock

/// Une fenêtre arrivée sur un autre écran est ramenée dans sa zone utile : sans le Dock ni la barre de
/// menus, plus petite si elle n'y tient pas, déplacée juste assez pour y entrer.
final class CadreDansEcranTests: XCTestCase {
    /// Écran de 1920 × 1080 dont la barre de menus réserve 30 pt et le Dock 70 pt en bas.
    private let zone = CGRect(x: 0, y: 30, width: 1920, height: 980)

    // MARK: - Zone utile

    func testZone_sansLaBarreDeMenusNiLeDock() {
        let ecran = Ecran(
            identifiant: "A",
            cadre: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            cadreHaut: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            hauteurBarreMenus: 30
        )
        let visible = CGRect(x: 0, y: 70, width: 1920, height: 980)
        XCTAssertEqual(CadreDansEcran.zone(ecran, visible: visible), zone)
    }

    /// Barre de menus masquée automatiquement : le cadre visible la compte, la fenêtre reste sous elle.
    func testZone_barreDeMenusMasquee_resteSousElle() {
        let ecran = Fabrique.ecran("A")
        let zone = CadreDansEcran.zone(ecran, visible: ecran.cadre)
        XCTAssertEqual(zone, CGRect(x: 0, y: 24, width: 1920, height: 1056))
    }

    /// Écran plus petit à droite d'un écran de 2560 × 1440, bas alignés : coordonnées du haut.
    func testZone_ecranSecondaire_enCoordonneesDuHaut() {
        let ecran = Ecran(
            identifiant: "B",
            cadre: CGRect(x: 2560, y: 0, width: 1920, height: 1080),
            cadreHaut: CGRect(x: 2560, y: 360, width: 1920, height: 1080),
            hauteurBarreMenus: 25
        )
        let visible = CGRect(x: 2560, y: 0, width: 1920, height: 1055)
        XCTAssertEqual(CadreDansEcran.zone(ecran, visible: visible), CGRect(x: 2560, y: 385, width: 1920, height: 1055))
    }

    /// Dock à gauche.
    func testZone_dockSurLeCote() {
        let ecran = Fabrique.ecran("A")
        let visible = CGRect(x: 80, y: 0, width: 1840, height: 1056)
        XCTAssertEqual(CadreDansEcran.zone(ecran, visible: visible), CGRect(x: 80, y: 24, width: 1840, height: 1056))
    }

    // MARK: - Ajuster

    /// Venue d'un écran plus haut, elle dépasse par le haut : rapetissée et descendue sous la barre de menus.
    func testTropHauteDepassantParLeHaut_rapetisseeSousLaBarreDeMenus() {
        let cadre = CGRect(x: 100, y: -200, width: 1600, height: 1300)
        XCTAssertEqual(CadreDansEcran.ajuster(cadre, dans: zone), CGRect(x: 100, y: 30, width: 1600, height: 980))
    }

    func testAssezPetiteMaisDepassantParLeHaut_seulementDescendue() {
        let cadre = CGRect(x: 100, y: -40, width: 800, height: 600)
        XCTAssertEqual(CadreDansEcran.ajuster(cadre, dans: zone), CGRect(x: 100, y: 30, width: 800, height: 600))
    }

    func testDepassantParLeBas_remonteeAuDessusDuDock() {
        let cadre = CGRect(x: 100, y: 700, width: 800, height: 600)
        XCTAssertEqual(CadreDansEcran.ajuster(cadre, dans: zone), CGRect(x: 100, y: 410, width: 800, height: 600))
    }

    func testTropLarge_retrecieAuBordGauche() {
        let cadre = CGRect(x: 1000, y: 100, width: 2400, height: 600)
        XCTAssertEqual(CadreDansEcran.ajuster(cadre, dans: zone), CGRect(x: 0, y: 100, width: 1920, height: 600))
    }

    func testDepassantADroite_ramenee() {
        let cadre = CGRect(x: 1000, y: 100, width: 1200, height: 600)
        XCTAssertEqual(CadreDansEcran.ajuster(cadre, dans: zone), CGRect(x: 720, y: 100, width: 1200, height: 600))
    }

    func testDejaDedans_rienAFaire() {
        XCTAssertNil(CadreDansEcran.ajuster(CGRect(x: 100, y: 100, width: 800, height: 600), dans: zone))
        XCTAssertNil(CadreDansEcran.ajuster(zone, dans: zone), "agrandie sur toute la zone")
    }

    /// Un demi-point de trop (arrondis de l'accessibilité) : la fenêtre n'est pas touchée.
    func testArrondis_rienAFaire() {
        let cadre = CGRect(x: -0.5, y: 29.5, width: 1920.5, height: 980.5)
        XCTAssertNil(CadreDansEcran.ajuster(cadre, dans: zone))
    }

    /// Restée hors de l'écran : centrée dedans.
    func testHorsDeLaZone_centree() {
        let cadre = CGRect(x: 5000, y: 100, width: 800, height: 600)
        XCTAssertEqual(CadreDansEcran.ajuster(cadre, dans: zone), CGRect(x: 560, y: 220, width: 800, height: 600))
    }

    func testZoneVide_rienAFaire() {
        XCTAssertNil(CadreDansEcran.ajuster(CGRect(x: 0, y: 0, width: 800, height: 600), dans: .zero))
    }

    // MARK: - Placer

    /// Taille refusée par son app : plus grande que la zone, sa barre de titre y reste.
    func testPlacer_plusGrandeQueLaZone_coinHautGaucheDedans() {
        let cadre = CGRect(x: 100, y: -50, width: 2000, height: 1200)
        XCTAssertEqual(CadreDansEcran.placer(cadre, dans: zone), CGRect(x: 0, y: 30, width: 2000, height: 1200))
    }

    // MARK: - Écran cible

    /// Écran de 1920 × 1080 à droite d'un écran de 2560 × 1440 (coordonnées du haut).
    private let cible = EcranCible(
        zone: CGRect(x: 2560, y: 24, width: 1920, height: 1056),
        cadre: CGRect(x: 2560, y: 0, width: 1920, height: 1080),
        autres: [CGRect(x: 0, y: 0, width: 2560, height: 1440)]
    )

    func testEcranCible_toutEntiereSurUnAutreEcran_ailleurs() {
        XCTAssertTrue(cible.ailleurs(CGRect(x: 500, y: 100, width: 1600, height: 1300)))
    }

    /// À cheval sur les deux écrans, son centre sur l'autre : elle touche la cible, à ramener.
    func testEcranCible_aChevalCentreSurLAutre_pasAilleurs() {
        XCTAssertFalse(cible.ailleurs(CGRect(x: 1500, y: 100, width: 1600, height: 1300)))
    }

    /// Écran cible sous un autre : une fenêtre haute qui déborde surtout vers le haut reste à ramener.
    func testEcranCible_ecranDessousDebordementVersLeHaut_pasAilleurs() {
        let dessous = EcranCible(
            zone: CGRect(x: 0, y: 1464, width: 1920, height: 1056),
            cadre: CGRect(x: 0, y: 1440, width: 1920, height: 1080),
            autres: [CGRect(x: 0, y: 0, width: 2560, height: 1440)]
        )
        XCTAssertFalse(dessous.ailleurs(CGRect(x: 100, y: 500, width: 1600, height: 1400)))
    }

    /// Hors de tous les écrans : pas sur un autre, elle sera centrée sur la cible.
    func testEcranCible_horsDeTousLesEcrans_pasAilleurs() {
        XCTAssertFalse(cible.ailleurs(CGRect(x: 9000, y: 100, width: 800, height: 600)))
    }

    // MARK: - Journal

    func testTexteCadre_desNombresSeulement() {
        let texte = BarresController.texteCadreFenetre(CGRect(x: 100, y: -200, width: 1600, height: 1300))
        XCTAssertEqual(texte, "1600×1300 en 100,-200")
    }
}
