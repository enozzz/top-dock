import CoreGraphics
import XCTest
@testable import TopDock

/// Position de la barre dans sa place : le point choisi va sur sa cible, sans jamais sortir de la place.
final class PositionBarreTests: XCTestCase {
    private let parametres = ParametresMiseEnPage.standard
    private let place = PlaceBarre(largeurEcran: 2000, finMenus: 300, debutIcones: 300)
    private let etendues = EtenduesBarre(
        tout: 0 ... 400,
        bureaux: 4 ... 300,
        bureauCourant: 100 ... 200,
        iconesCourantes: 120 ... 180,
        etagere: 310 ... 396
    )

    private func abscisse(_ position: PositionBarre, largeur: CGFloat = 400, place: PlaceBarre? = nil) -> CGFloat {
        let disposition = DispositionBarre(x: 111, largeur: largeur, pastilles: [], marge: 60)
        return parametres.positionner(
            disposition,
            position: position,
            etendues: etendues,
            place: place ?? self.place
        ).x
    }

    func testAutomatique_laisseLaBarreOuElleEst() {
        XCTAssertEqual(abscisse(PositionBarre()), 111)
    }

    func testPlace_gaucheCentreDroite() {
        XCTAssertEqual(abscisse(PositionBarre(cible: .placeGauche, alignement: .gauche)), 360)
        XCTAssertEqual(abscisse(PositionBarre(cible: .placeCentre, alignement: .centre)), 800)
        XCTAssertEqual(abscisse(PositionBarre(cible: .placeDroite, alignement: .droite)), 1240)
    }

    func testPlace_suitLesMenusEtLesIcones() {
        var etroite = place
        etroite.finMenus = 540
        etroite.debutIcones = 740
        XCTAssertEqual(abscisse(PositionBarre(cible: .placeGauche, alignement: .gauche), place: etroite), 600)
        XCTAssertEqual(abscisse(PositionBarre(cible: .placeDroite, alignement: .droite), place: etroite), 800)
    }

    func testCentreEcran_pointDUneReference() {
        // Le milieu du bureau courant (150 dans la barre) sur le milieu de l'écran.
        XCTAssertEqual(abscisse(PositionBarre(cible: .centreEcran, reference: .bureauCourant)), 850)
    }

    func testIconesCourantes_bordGauche() {
        let position = PositionBarre(cible: .centreEcran, reference: .iconesCourantes, alignement: .gauche)
        XCTAssertEqual(abscisse(position), 880)
    }

    func testManuelle_absolueDepuisChaqueBord_etRelative() {
        var position = PositionBarre(cible: .manuelle, alignement: .gauche, valeur: 500)
        XCTAssertEqual(abscisse(position), 500)
        position.depuis = .droite
        XCTAssertEqual(abscisse(position), 1270, "1500 serait trop loin : arrêtée à sa place, marge réduite comprise")
        position.valeur = 900
        XCTAssertEqual(abscisse(position), 1100)
        position = PositionBarre(cible: .manuelle, alignement: .centre, valeur: 0.25, unite: .pourcentage)
        XCTAssertEqual(abscisse(position, largeur: 400), 330, "300 serait sur les menus")
        position.valeur = 0.5
        XCTAssertEqual(abscisse(position), 800)
    }

    /// Une abscisse manuelle va jusqu'à la marge réduite, les autres cibles restent à la marge de la barre.
    func testManuelle_jusquALaMargeReduite_lesAutresCiblesALaMargeDeLaBarre() {
        let contre = PositionBarre(cible: .manuelle, alignement: .gauche, valeur: 0)
        XCTAssertEqual(abscisse(contre), place.bordGauche(marge: parametres.margeReduite))
        XCTAssertEqual(abscisse(PositionBarre(cible: .placeGauche, alignement: .gauche)), place.bordGauche(marge: 60))
    }

    func testManuelle_depuisLeCentre_negatifAGauche() {
        var position = PositionBarre(cible: .manuelle, alignement: .centre, valeur: -100, depuis: .centre)
        XCTAssertEqual(abscisse(position), 700)
        position.valeur = 0.1
        position.unite = .pourcentage
        XCTAssertEqual(abscisse(position), 1000)
    }

    /// Barre déplacée à la main : la position choisie qui met son point à l'abscisse voulue, comptée comme avant.
    func testManuelle_aUneAbscisse_depuisChaqueOrigineEtDansChaqueUnite() throws {
        for unite in PositionBarre.Unite.allCases {
            for depuis in PositionBarre.Origine.allCases {
                let position = PositionBarre(cible: .placeDroite, unite: unite, depuis: depuis)
                    .manuelle(a: 777.5, largeurEcran: 2000)
                XCTAssertEqual(position.cible, .manuelle)
                XCTAssertEqual(position.unite, unite)
                XCTAssertEqual(position.depuis, depuis)
                let x = try XCTUnwrap(position.abscisse(place: place, marge: 60))
                XCTAssertEqual(x, 777.5, accuracy: 0.001, "\(unite) depuis \(depuis)")
            }
        }
    }

    func testPourDeplacement_depuisLAutomatique_leMilieuDeToute_sinonLeMemePoint() {
        let automatique = PositionBarre(reference: .bureaux, alignement: .gauche).pourDeplacement
        XCTAssertEqual(automatique.reference, .tout)
        XCTAssertEqual(automatique.alignement, .centre)
        let choisie = PositionBarre(cible: .centreEcran, reference: .bureaux, alignement: .droite)
        XCTAssertEqual(choisie.pourDeplacement, choisie)
    }

    /// La position d'une barre lâchée la remet au point près là où on l'a lâchée, même son point à une demi-unité.
    func testManuelle_laBarreRevientOuOnLaLachee() {
        let position = PositionBarre(cible: .centreEcran, reference: .bureaux, alignement: .centre, depuis: .centre)
        // Bureaux de 4 à 301 : leur milieu est à 152,5 pt du bord gauche de la barre.
        let etendues = EtenduesBarre(tout: 0 ... 400, bureaux: 4 ... 301)
        let lachee = position.manuelle(a: 523 + 152.5, largeurEcran: 2000)
        let disposition = DispositionBarre(x: 111, largeur: 400, pastilles: [], marge: 60)
        XCTAssertEqual(parametres.positionner(disposition, position: lachee, etendues: etendues, place: place).x, 523)
    }

    func testRecomptee_laBarreNeBougePas() {
        let depart = PositionBarre(valeur: 800)
        XCTAssertEqual(depart.recomptee(depuis: .centre, largeur: 2000).valeur, -200)
        XCTAssertEqual(depart.recomptee(depuis: .droite, largeur: 2000).valeur, 1200)
        let depuisCentre = PositionBarre(valeur: -300, depuis: .centre)
        XCTAssertEqual(depuisCentre.recomptee(depuis: .gauche, largeur: 2000).valeur, 700)
    }

    func testJamaisHorsDeSaPlace_memeSurUnEcranAEncoche() {
        var encoche = place
        encoche.zone = 1100 ... 2000
        XCTAssertEqual(abscisse(PositionBarre(cible: .centreEcran, alignement: .centre), place: encoche), 1100)
    }

    func testGrandit_autourDuPointChoisi() {
        let gauche = PositionBarre(cible: .manuelle, alignement: .gauche, valeur: 500)
        XCTAssertEqual(abscisse(gauche, largeur: 300), abscisse(gauche, largeur: 600), "le bord gauche ne bouge pas")
    }

    func testReferenceAbsente_laPlusProcheQuiExiste() {
        let vide = EtenduesBarre(tout: 0 ... 400, bureaux: 4 ... 300, bureauCourant: 100 ... 200)
        XCTAssertEqual(vide.etendue(.iconesCourantes), 100 ... 200, "pas d'icône : le bureau courant")
        XCTAssertEqual(vide.etendue(.etagere), 0 ... 400, "pas d'étagère : tout")
        XCTAssertEqual(EtenduesBarre(tout: 0 ... 400).etendue(.iconesCourantes), 0 ... 400)
    }

    func testEtendues_uneVraieDisposition() throws {
        let place = PlaceBarre(largeurEcran: 2000, finMenus: 100, debutIcones: 100)
        let disposition = try XCTUnwrap(parametres.disposer(logos: [1, 3, 2], place: place))
        let etendues = parametres.etendues(disposition, actif: 1, horsBureaux: [2], etagere: 2)
        let (premiere, active) = (disposition.pastilles[0], disposition.pastilles[1])
        XCTAssertEqual(etendues.bureaux, premiere.x ... active.x + active.largeur, "l'étagère n'en est pas")
        XCTAssertEqual(etendues.bureauCourant, active.x ... active.x + active.largeur)
        let positions = active.logos.positions
        XCTAssertEqual(try XCTUnwrap(etendues.iconesCourantes).lowerBound, active.x + positions[0])
        let fin = active.x + positions[2] + parametres.tailleLogo
        XCTAssertEqual(try XCTUnwrap(etendues.iconesCourantes).upperBound, fin)
        XCTAssertEqual(etendues.etagere?.lowerBound, disposition.pastilles[2].x)
    }

    func testBornes_etConversion() {
        let loin = PositionBarre(valeur: 99999).bornee()
        XCTAssertEqual(loin.valeur, PositionBarre.bornesPoints.upperBound)
        XCTAssertEqual(PositionBarre(valeur: .nan).bornee().valeur, 0)
        XCTAssertEqual(PositionBarre(valeur: 1280).recomptee(unite: .pourcentage, largeur: 2560).valeur, 0.5)
        let moitie = PositionBarre(valeur: 0.5, unite: .pourcentage)
        XCTAssertEqual(moitie.recomptee(unite: .points, largeur: 2560).valeur, 1280)
    }

    /// Écran de 5120 points : une barre lâchée au bout y reste.
    func testAbscisseManuelle_surUnTresGrandEcran() {
        let bout = PositionBarre().manuelle(a: 4200, largeurEcran: 5120)
        XCTAssertEqual(bout.valeur, 4200)
        XCTAssertEqual(bout.bornee().valeur, 4200)
        let centre = PositionBarre(valeur: 0, depuis: .centre).manuelle(a: 5000, largeurEcran: 5120)
        XCTAssertEqual(centre.bornee().valeur, 2440)
    }

    func testDecodage_ancienFichier_etValeurIllisible() throws {
        let ancien = #"{"recouvrirMenus":true,"limiteMenus":200}"#
        let zones = try JSONDecoder().decode(ReglagesZones.self, from: Data(ancien.utf8))
        XCTAssertEqual(zones.position, PositionBarre(), "rien à migrer : automatique")
        XCTAssertTrue(zones.recouvrirMenus)
        let inconnu = #"{"cible":"demain","reference":"bureaux","valeur":12}"#
        let position = try JSONDecoder().decode(PositionBarre.self, from: Data(inconnu.utf8))
        XCTAssertEqual(position.cible, .automatique)
        XCTAssertEqual(position.reference, .bureaux)
        XCTAssertEqual(position.valeur, 12)
    }

    func testSurcharges_chaqueBlocRemplaceLeGeneral() {
        var generaux = Reglages.standard
        generaux.zones.recouvrirMenus = true
        generaux.zones.parties = PlacesParties(bureaux: 400)
        var surcharges = SurchargesEcran()
        XCTAssertTrue(surcharges.vide)
        surcharges.position = PositionBarre(cible: .centreEcran)
        surcharges.parties = PlacesParties()
        surcharges.marges = MargesBarre(normale: 20, reduite: 10)
        XCTAssertFalse(surcharges.vide)
        XCTAssertTrue(surcharges.changeDisposition)
        let vus = surcharges.appliquer(sur: generaux)
        XCTAssertEqual(vus.zones.position.cible, .centreEcran)
        XCTAssertTrue(vus.zones.recouvrirMenus, "ce bloc suit le général")
        XCTAssertTrue(vus.zones.parties.vides, "des places propres remplacent celles de tous les écrans")
        XCTAssertEqual(vus.parametres.margeNormale, 20)
    }

    func testSurcharges_bornees() {
        var surcharges = SurchargesEcran()
        surcharges.marges = MargesBarre(normale: 40, reduite: 300)
        var recouvrement = RecouvrementZones()
        recouvrement.limiteMenus = 5000
        surcharges.recouvrement = recouvrement
        let bornees = surcharges.bornees()
        XCTAssertLessThanOrEqual(try XCTUnwrap(bornees.marges).reduite, 40)
        XCTAssertEqual(bornees.recouvrement?.limiteMenus, ReglagesZones.bornesLimite.upperBound)
    }
}
