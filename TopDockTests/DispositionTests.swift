import XCTest
@testable import TopDock

final class DispositionTests: XCTestCase {
    private let parametres = ParametresMiseEnPage.standard
    private let grandEcran = PlaceBarre(largeurEcran: 2560, finMenus: 400, debutIcones: 600)

    func testLargeurPourLogos() {
        XCTAssertEqual(parametres.largeurPourLogos(0), 30)
        XCTAssertEqual(parametres.largeurPourLogos(1), 50)
        XCTAssertEqual(parametres.largeurPourLogos(3), 24 + 66 + 6)
    }

    func testBeaucoupDePlace_laLargeurDeSesLogos_etCentree() throws {
        let disposition = try XCTUnwrap(parametres.disposer(logos: [2, 0, 1], place: grandEcran))
        XCTAssertEqual(disposition.pastilles.map(\.largeur), [73, 50, 50])
        let attendue: CGFloat = 187 // 3 + 73 + 50 + 50 + 2 × 4 + 3
        XCTAssertEqual(disposition.largeur, attendue)
        XCTAssertEqual(disposition.x, ((2560 - disposition.largeur) / 2).rounded(.down))
        XCTAssertEqual(disposition.marge, 60)
    }

    func testUnePastilleChargee_plafonnee_sesLogosChevauches() throws {
        let place = PlaceBarre(largeurEcran: 1920, finMenus: 700, debutIcones: 700)
        let disposition = try XCTUnwrap(parametres.disposer(logos: [1, 12, 1, 1], place: place))
        let chargee = disposition.pastilles[1]
        XCTAssertEqual(chargee.largeur, parametres.largeurMaxPastille)
        XCTAssertEqual(chargee.logos.positions.count, 12)
        XCTAssertEqual(chargee.logos.reste, 0)
        XCTAssertEqual(disposition.pastilles[0].largeur, disposition.pastilles[2].largeur)
    }

    func testDecaleVersLeCoteQuiADeLaPlace() throws {
        let place = PlaceBarre(largeurEcran: 1920, finMenus: 900, debutIcones: 200)
        let disposition = try XCTUnwrap(parametres.disposer(logos: [0, 0], place: place))
        XCTAssertGreaterThanOrEqual(disposition.x, 900 + 60)
    }

    func testMargeReduiteEnDernierRecours() throws {
        let place = PlaceBarre(largeurEcran: 1000, finMenus: 400, debutIcones: 400)
        // 200 pt entre menus et icônes : 80 avec 60 pt de marge, 140 avec 30 pt.
        let disposition = try XCTUnwrap(parametres.disposer(logos: [0, 0, 0], place: place))
        XCTAssertEqual(disposition.marge, 30)
        XCTAssertGreaterThanOrEqual(disposition.pastilles[1].largeur, 26)
    }

    func testLaPlusLongueRetrecit_laPastilleVideGardeSonContenu() throws {
        let place = PlaceBarre(largeurEcran: 1000, finMenus: 400, debutIcones: 400)
        let disposition = try XCTUnwrap(parametres.disposer(logos: [0, 10], place: place))
        XCTAssertEqual(disposition.marge, 30)
        XCTAssertEqual(disposition.pastilles[0].largeur, 30)
        XCTAssertLessThan(disposition.pastilles[1].largeur, parametres.largeurPourLogos(10))
    }

    func testPasDeBarreSiRienNeRentre() {
        let place = PlaceBarre(largeurEcran: 1000, finMenus: 480, debutIcones: 480)
        XCTAssertNil(parametres.disposer(logos: [0, 0, 0], place: place))
    }

    func testAucunBureau_pasDeBarre() {
        XCTAssertNil(parametres.disposer(logos: [], place: grandEcran))
    }

    func testPlaceNegative_pasDeBarre() {
        let place = PlaceBarre(largeurEcran: 1000, finMenus: 700, debutIcones: 600)
        XCTAssertNil(parametres.disposer(logos: [0, 1], place: place))
    }

    func testChaquePastilleASaLargeur() throws {
        let place = PlaceBarre(largeurEcran: 1920, finMenus: 700, debutIcones: 700)
        let disposition = try XCTUnwrap(parametres.disposer(logos: [3, 0, 12], place: place))
        XCTAssertEqual(disposition.pastilles.map(\.largeur), [96, 50, 240])
        XCTAssertLessThanOrEqual(disposition.x + disposition.largeur, 1920 - 700 - disposition.marge)
    }

    func testCentLogos_laPastillePlafonnee_lesAutresNeBougentPas() throws {
        let place = PlaceBarre(largeurEcran: 2560, finMenus: 300, debutIcones: 300)
        let disposition = try XCTUnwrap(parametres.disposer(logos: [1, 100, 2], place: place))
        XCTAssertEqual(disposition.pastilles.map(\.largeur), [50, 240, 73])
        let chargee = disposition.pastilles[1]
        XCTAssertGreaterThan(chargee.logos.reste, 0, "au-delà du chevauchement, « +n »")
        XCTAssertNotNil(chargee.logos.positionReste)
    }

    func testMargeReduite_sansRetrecirLaPastilleActive() throws {
        // Avec 60 pt de marge, les autres devraient descendre sous 26 pt ; avec 30 pt elles tiennent.
        let necessaire = parametres.largeurPourLogos(8)
        let libre = necessaire + 2 * 26 + 6 + 8 + 30
        let place = PlaceBarre(largeurEcran: 2000, finMenus: 500, debutIcones: 2000 - 500 - 60 - libre)
        let disposition = try XCTUnwrap(parametres.disposer(logos: [0, 8, 0], place: place))
        XCTAssertEqual(disposition.marge, 30)
        XCTAssertEqual(disposition.pastilles[1].largeur, necessaire)
        XCTAssertGreaterThanOrEqual(disposition.pastilles[0].largeur, 26)
        XCTAssertEqual(disposition.pastilles[1].logos.reste, 0)
    }

    func testUnSeulBureau_commeLesAutres() throws {
        let large = try XCTUnwrap(parametres.disposer(logos: [0], place: grandEcran))
        XCTAssertEqual(large.pastilles[0].largeur, 50)
        let charge = try XCTUnwrap(parametres.disposer(logos: [12], place: grandEcran))
        XCTAssertEqual(charge.pastilles[0].largeur, parametres.largeurMaxPastille)
        let petite = PlaceBarre(largeurEcran: 1000, finMenus: 400, debutIcones: 400)
        let serree = try XCTUnwrap(parametres.disposer(logos: [0], place: petite))
        XCTAssertEqual(serree.pastilles[0].largeur, 50)
        XCTAssertEqual(serree.marge, 60)
    }

    func testAbscisseArrondieDansLaPlace() throws {
        // Menus fractionnaires et barre calée à gauche : l'abscisse est arrondie vers l'intérieur.
        let place = PlaceBarre(largeurEcran: 1920, finMenus: 1300.4, debutIcones: 100)
        let disposition = try XCTUnwrap(parametres.disposer(logos: [0, 0, 0], place: place))
        XCTAssertEqual(disposition.x, 1361)
    }

    func testLogosQuiSeChevauchentPuisPlusN() {
        let parametres = parametres
        let chevauches = parametres.disposerLogos(6, largeurPastille: 100)
        XCTAssertEqual(chevauches.positions.count, 6)
        XCTAssertEqual(chevauches.reste, 0)
        let pas = chevauches.positions[1] - chevauches.positions[0]
        XCTAssertLessThan(pas, parametres.tailleLogo)
        XCTAssertGreaterThanOrEqual(pas, parametres.tailleLogo * 0.45)

        let plusN = parametres.disposerLogos(30, largeurPastille: 100)
        XCTAssertGreaterThan(plusN.reste, 0)
        XCTAssertEqual(plusN.positions.count + plusN.reste, 30)
        XCTAssertNotNil(plusN.positionReste)
    }
}

final class SondeIconesTests: XCTestCase {
    /// Icônes entre x = 1500 et 1920.
    private func estIcone(_ x: CGFloat) -> Bool {
        x >= 1500 && x < 1920
    }

    func testPremierSondageDepuisLaDroite() throws {
        let gauche = try XCTUnwrap(MiseEnPage.bordGaucheIcones(connu: 0, droite: 1920, milieu: 960, estIcone: estIcone))
        XCTAssertEqual(gauche, 1500, accuracy: 16)
    }

    func testIconesPlusLarges() throws {
        let gauche = try XCTUnwrap(MiseEnPage.bordGaucheIcones(
            connu: 300,
            droite: 1920,
            milieu: 960,
            estIcone: estIcone
        ))
        XCTAssertEqual(gauche, 1500, accuracy: 16)
    }

    func testIconesPlusEtroites() throws {
        let gauche = try XCTUnwrap(MiseEnPage.bordGaucheIcones(
            connu: 500,
            droite: 1920,
            milieu: 960,
            estIcone: estIcone
        ))
        XCTAssertEqual(gauche, 1500, accuracy: 12)
    }

    /// Bord connu à 1500 (largeur notée : 1920 - 1500 + 10).
    private let connu: CGFloat = 430

    func testElargissementAvecBordConnu_aQuatrePointsPres() throws {
        for elargissement in [4, 5, 10, 15, 20, 37] as [CGFloat] {
            let bord = 1500 - elargissement
            var sondes = 0
            let gauche = try XCTUnwrap(MiseEnPage.bordGaucheIcones(connu: connu, droite: 1920, milieu: 960) { x in
                sondes += 1
                return x >= bord && x < 1920
            })
            XCTAssertGreaterThanOrEqual(gauche, bord, "\(elargissement) pt")
            XCTAssertLessThan(gauche - bord, 4, "\(elargissement) pt")
            XCTAssertLessThanOrEqual(sondes, 10, "budget : \(sondes) sondes pour \(elargissement) pt")
        }
    }

    func testRetrecissementAvecBordConnu_aQuatrePointsPres() throws {
        for retrecissement in [5, 10, 15, 60] as [CGFloat] {
            let bord = 1500 + retrecissement
            let gauche = try XCTUnwrap(MiseEnPage.bordGaucheIcones(connu: connu, droite: 1920, milieu: 960) { x in
                x >= bord && x < 1920
            })
            XCTAssertGreaterThanOrEqual(gauche, bord, "\(retrecissement) pt")
            XCTAssertLessThan(gauche - bord, 4, "\(retrecissement) pt")
        }
    }

    func testBordInchange_peuDeSondes() throws {
        var sondes = 0
        let gauche = try XCTUnwrap(MiseEnPage.bordGaucheIcones(connu: connu, droite: 1920, milieu: 960) { x in
            sondes += 1
            return x >= 1500 && x < 1920
        })
        XCTAssertEqual(gauche, 1500)
        XCTAssertLessThanOrEqual(sondes, 6)
    }

    func testTrouEntreLesIcones_sondeLeFranchit() throws {
        // Séparateur d'Ice : trou de 40 pt entre 1600 et 1640.
        let avecTrou: (CGFloat) -> Bool = { x in (x >= 1440 && x < 1600) || (x >= 1640 && x < 1920) }
        let premier = try XCTUnwrap(MiseEnPage.bordGaucheIcones(
            connu: 0,
            droite: 1920,
            milieu: 960,
            estIcone: avecTrou
        ))
        XCTAssertEqual(premier, 1440, accuracy: 4)
        // Icônes ajoutées au-delà du trou, bord connu à 1640.
        let elargi = try XCTUnwrap(MiseEnPage.bordGaucheIcones(
            connu: 1920 - 1640 + 10,
            droite: 1920,
            milieu: 960,
            estIcone: avecTrou
        ))
        XCTAssertEqual(elargi, 1440, accuracy: 4)
    }

    func testAucuneIcone_balayageBorne() {
        var sondes = 0
        let gauche = MiseEnPage.bordGaucheIcones(connu: 0, droite: 1920, milieu: 960) { _ in
            sondes += 1
            return false
        }
        XCTAssertNil(gauche)
        XCTAssertLessThanOrEqual(sondes, 61, "de la droite au milieu par pas de 16 pt")
    }
}

final class ExtensionTests: XCTestCase {
    private let parametres = ParametresMiseEnPage.standard

    func testRienACouper_pasDExtension() throws {
        let place = PlaceBarre(largeurEcran: 2560, finMenus: 400, debutIcones: 600)
        let disposition = try XCTUnwrap(parametres.disposer(logos: [1, 2], place: place))
        XCTAssertNil(parametres.etendre(disposition, logos: [1, 2], ancre: 1, largeurEcran: 2560))
    }

    func testToutDevientVisibleEtLaPastilleSousLaSourisNeBougePas() throws {
        let place = PlaceBarre(largeurEcran: 1920, finMenus: 700, debutIcones: 700)
        let logos = [9, 1, 12, 4]
        let disposition = try XCTUnwrap(parametres.disposer(logos: logos, place: place))
        let etendue = try XCTUnwrap(parametres.etendre(disposition, logos: logos, ancre: 1, largeurEcran: 1920))
        for (pastille, nombre) in zip(etendue.pastilles, logos) {
            XCTAssertEqual(pastille.logos.positions.count, nombre)
            XCTAssertEqual(pastille.logos.reste, 0)
        }
        XCTAssertEqual(etendue.x + etendue.pastilles[1].x, disposition.x + disposition.pastilles[1].x)
        XCTAssertGreaterThan(etendue.largeur, disposition.largeur)
    }
}
