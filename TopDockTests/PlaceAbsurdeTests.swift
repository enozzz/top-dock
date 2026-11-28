import XCTest
@testable import TopDock

/// Garde-fous : une place mesurée absurde (NaN, infinie, négative, plus large que l'écran) ne donne
/// jamais une disposition aux cadres non finis (Core Animation lève une exception sur une position NaN)
/// ni une barre hors de l'écran.
@MainActor
final class PlaceAbsurdeTests: XCTestCase {
    private let parametres = ParametresMiseEnPage.standard
    private let grand = Fabrique.ecran("GRAND", x: 0, largeur: 2560)

    private func cadresFinis(_ disposition: DispositionBarre) -> Bool {
        let valeurs = [disposition.x, disposition.largeur] + disposition.pastilles.flatMap { pastille in
            [pastille.x, pastille.largeur] + pastille.logos.positions
        }
        return valeurs.allSatisfy(\.isFinite)
    }

    func testPlaceNonFinie_pasDeDisposition() {
        let absurdes: [CGFloat] = [.nan, .infinity, -.infinity]
        for valeur in absurdes {
            for place in [
                PlaceBarre(largeurEcran: 2560, finMenus: valeur, debutIcones: 600),
                PlaceBarre(largeurEcran: 2560, finMenus: 400, debutIcones: valeur),
                PlaceBarre(largeurEcran: valeur, finMenus: 400, debutIcones: 600),
            ] {
                if let disposition = parametres.disposer(logos: [2, 0, 1], place: place) {
                    XCTAssertTrue(cadresFinis(disposition), "\(place) → \(disposition)")
                    XCTAssertGreaterThanOrEqual(disposition.x, 0, "\(place)")
                }
            }
        }
    }

    func testPlaceNegativeOuTropLarge_barreDansLEcran() {
        for place in [
            PlaceBarre(largeurEcran: 2560, finMenus: -500, debutIcones: 600),
            PlaceBarre(largeurEcran: 2560, finMenus: 400, debutIcones: -900),
            PlaceBarre(largeurEcran: 2560, finMenus: 3000, debutIcones: 600),
            PlaceBarre(largeurEcran: 2560, finMenus: 400, debutIcones: 5000),
        ] {
            guard let disposition = parametres.disposer(logos: [2, 0, 1], place: place) else { continue }
            XCTAssertGreaterThanOrEqual(disposition.x, max(0, place.finMenus), "\(place)")
            XCTAssertLessThanOrEqual(disposition.x + disposition.largeur, 2560, "\(place)")
        }
    }

    /// Un cadre de menu infini ou NaN, donné par une app, n'est pas un vrai menu.
    func testCadresDeMenusNonFinis_rejetes() {
        let pomme = CGRect(x: 10, y: 0, width: 34, height: 24)
        let infini = CGRect(x: 44, y: 0, width: CGFloat.infinity, height: 24)
        let nan = CGRect(x: CGFloat.nan, y: 0, width: 60, height: 24)
        let hauteurNan = CGRect(x: 44, y: CGFloat.nan, width: 60, height: 24)
        XCTAssertEqual(MiseEnPage.cadresValides([pomme, infini]), [pomme])
        XCTAssertEqual(MiseEnPage.cadresValides([nan, pomme]), [pomme])
        XCTAssertEqual(MiseEnPage.cadresValides([pomme, hauteurNan]), [pomme])
    }

    /// La place lue par les barres reste finie et dans l'écran, même avec des menus aux cadres absurdes.
    func testPlaceDeLApp_toujoursFinieEtDansLEcran() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.appDevant = AppInfo(pid: 1, nom: "Mos")
        accessibilite.menus[1] = [
            CGRect(x: 10, y: 0, width: 34, height: 24),
            CGRect(x: 44, y: 0, width: CGFloat.infinity, height: 24),
        ]
        accessibilite.icones = 1900 ... 2560
        let service = MiseEnPage(
            accessibilite: accessibilite,
            fenetres: FenetresFactices(),
            ecrans: EcransFactices(ecrans: [grand]),
            evenements: Evenements()
        )
        service.mesurerTout()
        let place = service.place(pour: grand)
        XCTAssertTrue(place.finMenus.isFinite)
        XCTAssertLessThanOrEqual(place.finMenus, 2560)
        XCTAssertNotNil(parametres.disposer(logos: [1, 1], place: place))
    }
}
