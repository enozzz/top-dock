import CoreGraphics
import XCTest
@testable import TopDock

/// Ce que la barre peut recouvrir (fonctions pures) : juste ce qu'il faut, le côté le moins important d'abord,
/// jamais au-delà de la limite, jamais un côté non mesuré.
final class RecouvrementTests: XCTestCase {
    private let parametres = ParametresMiseEnPage.standard
    private let stricte = PlaceBarre(largeurEcran: 1920, finMenus: 800, debutIcones: 400)

    private func demande(_ voulue: CGFloat, limite: CGFloat = 100) -> DemandeRecouvrement {
        DemandeRecouvrement(voulue: voulue, limite: limite)
    }

    /// Place entre les bords à la marge de 60 : 1920 - 800 - 400 - 120 = 600 pt.
    private func recouvrant(
        gauche: DemandeRecouvrement? = nil,
        droite: DemandeRecouvrement? = nil,
        cede: CoteBarre = .gauche
    ) -> PlaceBarre {
        stricte.recouvrant(gauche: gauche, droite: droite, cedeEnPremier: cede, marges: (60, 60))
    }

    func testAssezDePlace_rienNestRecouvert() {
        XCTAssertEqual(recouvrant(gauche: demande(600), droite: demande(600)), stricte)
    }

    func testRecouvreJusteCeQuIlFaut() {
        let place = recouvrant(gauche: demande(650))
        XCTAssertEqual(place.finMenus, 750)
        XCTAssertEqual(place.debutIcones, 400)
        XCTAssertEqual(place.recouvert(.gauche, par: stricte), 50)
    }

    func testLeCoteLeMoinsImportantCedeDAbord_lAutrePourLeReste() {
        let place = recouvrant(gauche: demande(1400, limite: 700), droite: demande(1400, limite: 200), cede: .gauche)
        XCTAssertEqual(place.finMenus, 700, "la limite de gauche arrête ce côté")
        XCTAssertEqual(place.debutIcones, 200, "le reste vient de droite, jusqu'à sa limite")

        let inverse = recouvrant(gauche: demande(700), droite: demande(700), cede: .droite)
        XCTAssertEqual(inverse.debutIcones, 300)
        XCTAssertEqual(inverse.finMenus, 800)
    }

    func testLaMargeDeDernierRecoursPasseAvant() {
        let tient = stricte.recouvrant(gauche: demande(650), droite: nil, cedeEnPremier: .gauche, marges: (60, 30))
        XCTAssertEqual(tient, stricte, "650 pt tiennent avec 30 pt de marge")
        let manque = stricte.recouvrant(gauche: demande(700), droite: nil, cedeEnPremier: .gauche, marges: (60, 30))
        XCTAssertEqual(manque.finMenus, 700, "sinon, la marge normale reste : 700 pt entre elles")
    }

    func testChaqueCoteNeDemandeQueSaPropreLargeur() {
        // Plus de choses passent avant les menus qu'avant les icônes : la droite n'a pas à céder.
        let place = recouvrant(gauche: demande(800), droite: demande(650), cede: .gauche)
        XCTAssertEqual(place.finMenus, 600)
        XCTAssertEqual(place.debutIcones, 400)
    }

    func testJamaisAuDelaDeLaLimite() {
        let place = recouvrant(gauche: demande(5000, limite: 300))
        XCTAssertEqual(place.finMenus, 300)
        let dejaSous = stricte.recouvrant(
            gauche: demande(5000, limite: 900),
            droite: nil,
            cedeEnPremier: .gauche,
            marges: (60, 60)
        )
        XCTAssertEqual(dejaSous.finMenus, 800, "une limite au-delà des menus ne les rallonge pas")
    }

    func testCoteNonMesure_pasRecouvert() {
        var prudente = stricte
        prudente.iconesMesurees = false
        let place = prudente.recouvrant(gauche: nil, droite: demande(1000), cedeEnPremier: .droite, marges: (60, 60))
        XCTAssertEqual(place.debutIcones, 400)
        prudente.menusMesures = false
        XCTAssertEqual(
            prudente.recouvrant(gauche: demande(1000), droite: nil, cedeEnPremier: .gauche, marges: (60, 60)).finMenus,
            800
        )
    }

    func testEncoche_rienAuDelaDeLaZone() {
        var place = PlaceBarre(largeurEcran: 1800, finMenus: 500, debutIcones: 300)
        place.zone = 1000 ... 1800
        let recouverte = place.recouvrant(gauche: demande(2000), droite: nil, cedeEnPremier: .gauche, marges: (60, 60))
        XCTAssertEqual(recouverte.finMenus, 500, "la barre est à droite de l'encoche : les menus ne gênent pas")

        place = PlaceBarre(largeurEcran: 1800, finMenus: 1200, debutIcones: 300)
        place.zone = 1000 ... 1800
        let debordante = place.recouvrant(gauche: demande(2000), droite: nil, cedeEnPremier: .gauche, marges: (60, 60))
        XCTAssertEqual(debordante.bordGauche(marge: 60), 1000, "seulement jusqu'à l'encoche")
    }

    func testLargeurVoulue_selonCeQuiCompte() {
        let logos = [5, 2, 3]
        func voulue(_ icones: Bool, _ autres: Bool, egale: Bool = true, plus: CGFloat = 0) -> CGFloat {
            parametres.largeurVoulue(
                logos: logos,
                besoins: BesoinsBarre(iconesActif: icones, autres: autres, confort: egale, supplement: plus)
            )
        }
        let bord = 2 * ParametresMiseEnPage.bordInterieur
        XCTAssertEqual(voulue(false, false), bord + parametres.largeurMinPastille, "la pastille courante, au moins")
        XCTAssertEqual(voulue(true, false), bord + parametres.largeurPourLogos(5))
        let suivantes = parametres.largeurPourLogos(3) + parametres.largeurPourLogos(2)
        XCTAssertEqual(
            voulue(true, true),
            bord + 2 * parametres.ecartPastilles + parametres.largeurPourLogos(5) + suivantes,
            "chaque pastille à sa largeur"
        )
        XCTAssertEqual(
            voulue(false, true, egale: false, plus: 10),
            bord + 2 * parametres.ecartPastilles + parametres.largeurMinPastille + suivantes + 10
        )
    }

    // MARK: - Ordre d'importance

    func testOrdreEnregistreSansLesCotes_apresLesPastillesDesAutresEcrans() {
        let lu: [ElementImportance] = [.ecransAutres, .autresBureaux, .iconesBureauCourant, .groupes]
        let complet = ElementImportance.complet(lu)
        let rang = complet.firstIndex(of: .ecransAutres) ?? -1
        XCTAssertEqual(complet[rang + 1], .menusVisibles)
        XCTAssertEqual(complet[rang + 2], .iconesVisibles)
        XCTAssertEqual(Set(complet).count, ElementImportance.allCases.count)
    }

    func testCotesActifsSeulementAvecLeurOption() {
        var reglages = Reglages.standard
        XCTAssertFalse(reglages.importanceActive.contains(.menusVisibles))
        reglages.zones.recouvrirMenus = true
        XCTAssertTrue(reglages.importanceActive.contains(.menusVisibles))
        XCTAssertFalse(reglages.importanceActive.contains(.iconesVisibles))
    }

    func testAvantCote_etCoteCedant() {
        var reglages = Reglages.standard
        XCTAssertEqual(reglages.avantCote(.menusVisibles), [.iconesBureauCourant, .autresBureaux, .ecransAutres])
        XCTAssertEqual(reglages.coteCedantEnPremier, .droite, "par défaut, les menus passent avant les icônes")
        reglages.zones.recouvrirMenus = true
        reglages.zones.recouvrirIcones = true
        reglages.deplacerImportance(.menusVisibles, vers: 1)
        XCTAssertEqual(reglages.coteCedantEnPremier, .gauche)
        reglages.importance = [.menusVisibles, .iconesBureauCourant]
        XCTAssertEqual(reglages.avantCote(.menusVisibles), [], "en tête : seule la pastille courante compte")
    }

    func testPhrases_parCoteActif() {
        var reglages = Reglages.standard
        reglages.zones.recouvrirIcones = true
        let phrases = reglages.arbitragesImportance
        XCTAssertTrue(phrases
            .contains { $0.contains("icônes de la barre de menus") && $0.contains("Icônes du bureau courant") })
        XCTAssertFalse(phrases.contains { $0.contains("sur les menus") })
    }

    func testReglages_decodageTolerant_etBornes() throws {
        let lus = try JSONDecoder().decode(ReglagesZones.self, from: Data(#"{"limiteMenus":"x"}"#.utf8))
        XCTAssertEqual(lus, ReglagesZones())
        var zones = ReglagesZones()
        zones.limiteIcones = 5000
        zones.limiteMenus = .nan
        XCTAssertEqual(zones.bornees().limiteIcones, ReglagesZones.bornesLimite.upperBound)
        XCTAssertEqual(zones.bornees().limiteMenus, ReglagesZones().limiteMenus)
    }
}
