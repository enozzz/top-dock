import CoreGraphics
import XCTest
@testable import TopDock

/// La largeur d'une pastille ne dépend que de ses logos : ni du bureau affiché, ni de la place tant qu'elle
/// suffit. Bureaux d'exemple : 8, 1, 1, 0, 1, 0, 0, 1, 0 logos.
final class LargeurPastillesTests: XCTestCase {
    private let parametres = ParametresMiseEnPage.standard
    private let logos = [8, 1, 1, 0, 1, 0, 0, 1, 0]

    private func place(gauche: CGFloat, droite: CGFloat) -> PlaceBarre {
        PlaceBarre(largeurEcran: 2560, finMenus: gauche, debutIcones: 2560 - droite)
    }

    private func largeurs(_ logos: [Int], _ place: PlaceBarre) throws -> [CGFloat] {
        try XCTUnwrap(parametres.disposer(logos: logos, place: place)).pastilles.map(\.largeur)
    }

    func testBaseCommune_etUnSupplementParLogo() throws {
        let attendues: [CGFloat] = [211, 50, 50, 50, 50, 50, 50, 50, 50]
        XCTAssertEqual(try largeurs(logos, place(gauche: 400, droite: 2300)), attendues)
    }

    func testPlusDePlace_rienNeChange() throws {
        XCTAssertEqual(
            try largeurs(logos, place(gauche: 400, droite: 2300)),
            try largeurs(logos, place(gauche: 200, droite: 2500))
        )
    }

    func testBarreCentreeSurLEcran() throws {
        let barre = try XCTUnwrap(parametres.disposer(logos: logos, place: place(gauche: 400, droite: 2300)))
        XCTAssertEqual(barre.x, ((2560 - barre.largeur) / 2).rounded(.down))
    }

    func testPlaceJuste_leVideCedeSansCacherDeLogo() throws {
        // La place de la barre avec le Finder : 618 pt, marges comprises.
        var etroite = place(gauche: 400, droite: 2300)
        etroite.zone = 1047 ... 1665
        let barre = try XCTUnwrap(parametres.disposer(logos: logos, place: etroite))
        XCTAssertTrue(barre.pastilles.allSatisfy { $0.logos.reste == 0 })
        XCTAssertEqual(barre.pastilles[0].largeur, 211)
        XCTAssertEqual(Set(barre.pastilles.dropFirst().map(\.largeur)).count, 2)
        XCTAssertEqual(barre.pastilles[1].largeur, 50, "une pastille à un logo garde sa largeur")
        XCTAssertLessThan(barre.pastilles[3].largeur, 50)
    }

    func testPlaceManquante_seulesLesPlusLonguesCedent() throws {
        let longues = [12, 12, 1, 0]
        var etroite = place(gauche: 400, droite: 2300)
        etroite.zone = 1000 ... 1400
        let barre = try XCTUnwrap(parametres.disposer(logos: longues, place: etroite))
        XCTAssertEqual(barre.pastilles[0].largeur, barre.pastilles[1].largeur)
        XCTAssertLessThan(barre.pastilles[0].largeur, 240)
        XCTAssertEqual(barre.pastilles[2].largeur, 50)
        XCTAssertEqual(barre.pastilles[3].largeur, 30, "le vide a cédé avant les logos")
        XCTAssertLessThanOrEqual(barre.largeur, 400)
    }

    func testLargeurMaximale_valablePourToutes() throws {
        let barre = try XCTUnwrap(parametres.disposer(logos: [30, 0], place: place(gauche: 200, droite: 2500)))
        XCTAssertEqual(barre.pastilles[0].largeur, 240)
        XCTAssertGreaterThan(barre.pastilles[0].logos.positions.count, 0)
    }

    func testLargeurVoulue_neDependPasDeLOrdreDesBureaux() {
        let besoins = BesoinsBarre(iconesActif: true, autres: true)
        XCTAssertEqual(
            parametres.largeurVoulue(logos: [8, 1, 0], besoins: besoins),
            parametres.largeurVoulue(logos: [0, 8, 1], besoins: besoins)
        )
    }

    @MainActor
    func testChangerDeBureau_laBarreNeBougePas() throws {
        let mt = Montage()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.index.fenetresParBureau = [
            1: (0 ..< 8).map { Fenetre(id: CGWindowID(100 + $0), pid: 1, bundle: "app\($0)") },
            2: [Fenetre(id: 200, pid: 2, bundle: "autre")],
        ]
        mt.barres.rafraichir(force: true)
        let avant = try XCTUnwrap(mt.barres.barres["A"]?.disposition)
        for bureau: UInt64 in [2, 3, 1] {
            mt.espaces.afficher(bureau, ecran: "A")
            mt.barres.rafraichir(force: true)
            XCTAssertEqual(mt.barres.barres["A"]?.disposition, avant, "bureau \(bureau)")
        }
    }

    func testMenusEtIcones_desLimites_laBarreNeSautePas() throws {
        let large = place(gauche: 488, droite: 2119)
        let autre = place(gauche: 236, droite: 1963)
        let premiere = try XCTUnwrap(parametres.disposer(logos: logos, place: large))
        let seconde = try XCTUnwrap(parametres.disposer(logos: logos, place: autre))
        XCTAssertEqual(premiere, seconde)
    }
}
