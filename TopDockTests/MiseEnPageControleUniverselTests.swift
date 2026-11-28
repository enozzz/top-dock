import XCTest
@testable import TopDock

/// Contrôle universel : le clavier parti sur un autre Mac, aucun écran de ce Mac n'a le focus.
@MainActor
final class MiseEnPageControleUniverselTests: XCTestCase {
    private let grand = Fabrique.ecran("GRAND", x: 0, largeur: 2560)

    func testClavierSurUnAutreMac_aucunEcranEtMenusGardes() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 1, nom: "Safari")
        accessibilite.apps[1] = AppInfo(pid: 1, nom: "Safari")
        accessibilite.menus[1] = [
            CGRect(x: 10, y: 0, width: 34, height: 24),
            CGRect(x: 44, y: 0, width: 456, height: 24),
        ]
        let service = MiseEnPage(
            accessibilite: accessibilite,
            fenetres: FenetresFactices(),
            ecrans: EcransFactices(ecrans: [grand]),
            evenements: Evenements()
        )
        service.mesurerMenus()
        let fin = service.place(pour: grand).finMenus
        XCTAssertFalse(service.clavierAilleurs)

        // Contrôle universel au premier plan : il n'a pas de menus, ceux de Safari restent affichés.
        accessibilite.appDevant = AppInfo(pid: 2, nom: "Contrôle universel")
        accessibilite.clavierSurAutreMac = true
        XCTAssertTrue(service.mesurerMenus(), "le changement est annoncé pour recolorer les barres")
        XCTAssertTrue(service.clavierAilleurs)
        XCTAssertEqual(service.place(pour: grand).finMenus, fin)
        XCTAssertEqual(service.ecranActif, "GRAND")
        XCTAssertFalse(service.mesurerMenus(), "rien de plus tant que le clavier reste là-bas")

        accessibilite.appDevant = AppInfo(pid: 1, nom: "Safari")
        accessibilite.clavierSurAutreMac = false
        XCTAssertTrue(service.mesurerMenus(), "le retour aussi")
        XCTAssertFalse(service.clavierAilleurs)
    }

    func testClavierSurUnAutreMac_sansAccessibilite_etatSuivi() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.autorise = false
        let service = MiseEnPage(
            accessibilite: accessibilite,
            fenetres: FenetresFactices(),
            ecrans: EcransFactices(ecrans: [grand]),
            evenements: Evenements()
        )
        accessibilite.clavierSurAutreMac = true
        XCTAssertTrue(service.mesurerMenus())
        XCTAssertTrue(service.clavierAilleurs)
        accessibilite.clavierSurAutreMac = false
        XCTAssertTrue(service.mesurerMenus(), "l'état ne reste pas bloqué si l'Accessibilité est retirée")
        XCTAssertFalse(service.clavierAilleurs)
    }

    func testClavierSurUnAutreMac_lesMenusDeLAutreEcranRestentMesures() {
        let petit = Fabrique.ecran("PETIT", x: 2560, largeur: 1920)
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 1, nom: "Safari")
        accessibilite.apps[1] = AppInfo(pid: 1, nom: "Safari")
        accessibilite.apps[5] = AppInfo(pid: 5, nom: "Obsidian")
        func menus(_ largeur: CGFloat, x: CGFloat) -> [CGRect] {
            [CGRect(x: x + 10, y: 0, width: 34, height: 24), CGRect(x: x + 44, y: 0, width: largeur - 44, height: 24)]
        }
        accessibilite.menus[1] = menus(500, x: 0)
        accessibilite.menus[5] = menus(300, x: 2560)
        let fenetres = FenetresFactices()
        fenetres.affichage = [DescriptionFenetre(
            id: 1,
            pid: 5,
            couche: 0,
            cadre: CGRect(x: 2700, y: 100, width: 800, height: 600),
            opacite: 1
        )]
        let service = MiseEnPage(
            accessibilite: accessibilite,
            fenetres: fenetres,
            ecrans: EcransFactices(ecrans: [grand, petit]),
            evenements: Evenements()
        )
        service.mesurerMenus()
        let finGrand = service.place(pour: grand).finMenus
        let finPetit = service.place(pour: petit).finMenus

        accessibilite.appDevant = AppInfo(pid: 2, nom: "Contrôle universel")
        accessibilite.clavierSurAutreMac = true
        accessibilite.menus[5] = menus(700, x: 2560)
        service.mesurerMenus()
        XCTAssertEqual(service.place(pour: grand).finMenus, finGrand, "les menus de Safari restent affichés")
        XCTAssertGreaterThan(service.place(pour: petit).finMenus, finPetit, "la barre ne recouvre pas les nouveaux")
        XCTAssertEqual(service.ecranActif, "GRAND")
    }
}
