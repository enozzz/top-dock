import CoreGraphics
import XCTest
@testable import TopDock

/// Place posée de chaque partie de la barre, trait tiré entre deux parties et largeur minimale des pastilles :
/// calculs purs.
@MainActor
final class PlacesPartiesTests: XCTestCase {
    private let parametres = ParametresMiseEnPage.standard
    private let large = PlaceBarre(largeurEcran: 2560, finMenus: 400, debutIcones: 600)

    private func somme(_ largeurs: [CGFloat]) -> CGFloat {
        largeurs.reduce(0, +)
    }

    // MARK: Place posée

    func testLargeursRemplies_plusLarge_lesPlusEtroitesMontentDAbord() {
        let logos = [5, 1, 0]
        let confort = logos.map(parametres.largeurConfort)
        let ecarts = 2 * parametres.ecartPastilles
        let place = somme(confort) + ecarts + 30
        let largeurs = parametres.largeursRemplies(.bureaux, logos: logos, place: place)
        XCTAssertEqual(somme(largeurs), place - ecarts, "la somme est exacte")
        for (largeur, voulue) in zip(largeurs, confort) {
            XCTAssertGreaterThanOrEqual(largeur, voulue, "aucune ne rétrécit")
        }
        XCTAssertEqual(largeurs[0], confort[0], "la plus longue ne bouge pas : la minimale monte pour les autres")
        XCTAssertEqual(largeurs[1], largeurs[2], accuracy: 1)
    }

    func testLargeursRemplies_plusEtroite_lesPlusLonguesSeSerrent() {
        let logos = [8, 1]
        let confort = logos.map(parametres.largeurConfort)
        let place = somme(confort) + parametres.ecartPastilles - 40
        let largeurs = parametres.largeursRemplies(.bureaux, logos: logos, place: place)
        XCTAssertEqual(somme(largeurs), place - parametres.ecartPastilles)
        XCTAssertEqual(largeurs[1], confort[1], "la courte ne bouge pas")
        XCTAssertEqual(largeurs[0], confort[0] - 40)
    }

    func testLargeursRemplies_borneesParCeQuElleesPeuventPrendre() {
        let logos = [3, 1]
        let bornes = parametres.bornesPartie(.bureaux, logos: logos)
        let ecart = parametres.ecartPastilles
        let pleine = parametres.largeursRemplies(.bureaux, logos: logos, place: 5000)
        XCTAssertEqual(somme(pleine), bornes.upperBound - ecart)
        XCTAssertEqual(
            parametres.largeursRemplies(.bureaux, logos: logos, place: 5000),
            [parametres.largeurMaxPastille, parametres.largeurMaxPastille]
        )
        XCTAssertEqual(
            parametres.largeursRemplies(.bureaux, logos: logos, place: 0),
            [parametres.largeurBase, parametres.largeurBase],
            "jamais sous la largeur de base"
        )
        XCTAssertEqual(parametres.largeursRemplies(.bureaux, logos: [], place: 300), [])
    }

    func testBornesPartie_pastillesEtEtagere() {
        let bureaux = parametres.bornesPartie(.bureaux, logos: [2, 0, 4])
        let ecarts = 2 * parametres.ecartPastilles
        XCTAssertEqual(bureaux.lowerBound, 3 * parametres.largeurBase + ecarts)
        XCTAssertEqual(bureaux.upperBound, 3 * parametres.largeurMaxPastille + ecarts)
        let etagere = parametres.bornesPartie(.etagere, logos: [5])
        XCTAssertEqual(etagere.lowerBound, ParametresMiseEnPage.largeurEtagereMin, "son « +n » seul")
        let petite = parametres.bornesPartie(.etagere, logos: [1])
        XCTAssertEqual(petite.lowerBound, min(parametres.largeurEtagere(1), ParametresMiseEnPage.largeurEtagereMin))
    }

    func testPastillesVidesCoupees_unePastilleVideGardeSonNumero() {
        var sans = parametres
        sans.pastillesConfort = false
        let vide = sans.limitesPastille(0, partie: .bureaux)
        XCTAssertEqual(vide.repos, sans.largeurContenu(0), "son contenu, comme `sansConfort`")
        XCTAssertEqual(vide.haut, vide.repos, "une place posée ne l'élargit pas")
        XCTAssertEqual(sans.limitesPastille(2, partie: .bureaux).haut, sans.largeurMaxPastille)
        let largeurs = sans.largeursRemplies(.bureaux, logos: [0, 2], place: 600)
        XCTAssertEqual(largeurs[0], vide.repos)
        XCTAssertGreaterThan(largeurs[1], sans.largeurContenu(2), "la place va à celle qui a des logos")
        XCTAssertEqual(
            sans.limitesPastille(0, partie: .ecrans).repos,
            sans.largeurConfort(0),
            "les autres écrans gardent leur confort"
        )
    }

    func testEtagereSansPlusN_borneeASesAppsEntieres() {
        var entiere = parametres
        entiere.etagerePlusN = false
        XCTAssertEqual(entiere.bornesPartie(.etagere, logos: [5]).lowerBound, entiere.largeurEtagere(5))
    }

    func testBureauxCourantSeul_placePoseeIgnoree() {
        var reglages = Reglages()
        reglages.zones.parties = PlacesParties(bureaux: 300, etagere: 120)
        XCTAssertEqual(reglages.parametres.placesParties.bureaux, 300)
        reglages.bureauxMontres = .courant
        XCTAssertNil(reglages.parametres.placesParties.bureaux, "la pastille suit le bureau affiché")
        XCTAssertEqual(reglages.parametres.placesParties.etagere, 120)
    }

    func testDisposer_placeDesBureauxPosee_tenueAuPointPres() throws {
        var poses = parametres
        poses.placesParties.bureaux = 400
        let disposition = try XCTUnwrap(poses.disposer(logos: [3, 1, 0], place: large))
        let premiere = try XCTUnwrap(disposition.pastilles.first)
        let derniere = try XCTUnwrap(disposition.pastilles.last)
        XCTAssertEqual(derniere.x + derniere.largeur - premiere.x, 400)
        let auto = try XCTUnwrap(parametres.disposer(logos: [3, 1, 0], place: large))
        XCTAssertNotEqual(auto.largeur, disposition.largeur)
    }

    func testDisposer_placePoseeTropLarge_cedeQuandLaPlaceManque() throws {
        var poses = parametres
        poses.placesParties.bureaux = 700
        let etroite = PlaceBarre(largeurEcran: 1000, finMenus: 300, debutIcones: 300)
        let disposition = try XCTUnwrap(poses.disposer(logos: [3, 1, 0], place: etroite))
        XCTAssertTrue(etroite.contient(gauche: disposition.x, droite: disposition.x + disposition.largeur))
    }

    func testEtagerePosee_unMaximum_logosContreSonTrait() throws {
        var poses = parametres
        poses.placesParties.etagere = 200
        let base = try XCTUnwrap(poses.disposer(logos: [2], place: large))
        let avec = try XCTUnwrap(poses.ajouterEtagere(base, logos: 2, place: large))
        let etagere = try XCTUnwrap(avec.pastilles.last)
        XCTAssertEqual(etagere.largeur, poses.largeurEtagere(2), "plus large que ses apps : elle s'y resserre")
        XCTAssertEqual(poses.excedentEtagere(2), 200 - poses.largeurEtagere(2))
        let premier = try XCTUnwrap(etagere.logos.positions.first)
        XCTAssertEqual(premier, ParametresMiseEnPage.finPastille, accuracy: 1, "à gauche, pas centrés")
        // Pendant le tirage de son trait, sa place telle quelle.
        poses.etagereTiree = 200
        let tiree = try XCTUnwrap(poses.ajouterEtagere(base, logos: 2, place: large))
        XCTAssertEqual(tiree.pastilles.last?.largeur, 200)
        XCTAssertEqual(poses.excedentEtagere(2), 0)
    }

    func testPastillesDesAutresEcrans_placePosee() throws {
        var poses = parametres
        poses.placesParties.ecrans = 300
        let base = try XCTUnwrap(poses.disposer(logos: [1], place: large))
        let avec = poses.ajouterPastilles(base, logos: [2, 1], place: large)
        XCTAssertEqual(avec.ajoutees, 2)
        let ajoutees = Array(avec.disposition.pastilles.suffix(2))
        let fin = try XCTUnwrap(ajoutees.last.map { $0.x + $0.largeur })
        XCTAssertEqual(fin - ajoutees[0].x, 300)
    }

    // MARK: Largeur minimale

    func testLargeurMinimale_baseDeChaquePastille_maisCedeQuandLaPlaceManque() throws {
        var minimum = parametres
        minimum.largeurMinVoulue = 90
        let disposition = try XCTUnwrap(minimum.disposer(logos: [0, 1, 0], place: large))
        XCTAssertEqual(disposition.pastilles.map(\.largeur), [90, 90, 90])
        let juste = PlaceBarre(largeurEcran: 300, finMenus: 0, debutIcones: 0)
        let serree = try XCTUnwrap(minimum.disposer(logos: [0, 1, 0], place: juste))
        XCTAssertLessThan(serree.pastilles[0].largeur, 90)
        minimum.largeurMinVoulue = 1000
        XCTAssertEqual(minimum.largeurBase, minimum.largeurMaxPastille, "jamais plus que la maximale")
    }

    func testLargeurMinimale_resteSansPastillesVides() {
        var minimum = parametres
        minimum.largeurMinVoulue = 90
        let disposition = DispositionBarre(
            x: 0,
            largeur: 400,
            pastilles: [DispositionPastille(x: 4, largeur: 200, logos: DispositionLogos(positions: [], reste: 0))],
            marge: 0
        )
        let resserree = minimum.sansConfort(disposition, logos: [0], place: large)
        XCTAssertEqual(resserree.pastilles.first?.largeur, 90)
    }

    func testReglages_largeurMinimale_borneeParLaMaximale_etAncienFichier() throws {
        var reglages = Reglages()
        reglages.largeurMaxPastille = 120
        reglages.largeurMinPastille = 300
        XCTAssertEqual(reglages.bornes().largeurMinPastille, 120)
        reglages.largeurMinPastille = .nan
        XCTAssertEqual(reglages.bornes().largeurMinPastille, 0)
        let ancien = try JSONDecoder().decode(Reglages.self, from: Data(#"{"largeurMaxPastille":180}"#.utf8))
        XCTAssertEqual(ancien.largeurMinPastille, 0, "automatique")
        XCTAssertTrue(ancien.zones.parties.vides)
    }

    func testPlacesParties_decodageTolerant_etBornes() throws {
        let lues = try JSONDecoder().decode(
            PlacesParties.self,
            from: Data(#"{"bureaux":412.4,"etagere":"large","ecrans":99999}"#.utf8)
        )
        XCTAssertEqual(lues.bureaux, 412.4)
        XCTAssertNil(lues.etagere, "illisible : automatique")
        XCTAssertEqual(lues.bornees(), PlacesParties(bureaux: 412, ecrans: PlacesParties.bornes.upperBound))
        XCTAssertNil(PlacesParties(bureaux: .infinity).bornees().bureaux)
    }

    func testSurcharges_placesPropresAUnEcran() {
        var reglages = Reglages()
        reglages.zones.parties = PlacesParties(bureaux: 300)
        var surcharges = SurchargesEcran()
        surcharges.parties = PlacesParties(etagere: 150)
        reglages.surchargesEcrans["A"] = surcharges
        XCTAssertEqual(reglages.pour(ecran: "A").zones.parties, PlacesParties(etagere: 150))
        XCTAssertEqual(reglages.pour(ecran: "B").zones.parties, PlacesParties(bureaux: 300))
    }

    // MARK: Endroit tiré

    private func tirage(
        _ effet: EffetResize,
        parties: [PartiePlacee],
        repos: [PartiePlacee],
        course: ClosedRange<CGFloat> = -100 ... 100
    ) -> TirageEndroit {
        TirageEndroit(
            ecran: "A",
            endroit: EndroitResize(poignee: .bord(.droite), limite: parties.count, x: 0, effet: effet),
            parties: parties,
            partiesRepos: repos,
            repos: 0 ... 100,
            etalee: nil,
            course: course,
            depart: 1000,
            ecart: 0 ... 0
        )
    }

    func testTirageEndroit_deplacementBorneParSaCourse_lUneGranditDeCeQueLAutrePerd() {
        let parties = [
            PartiePlacee(partie: .bureaux, debut: 4, fin: 304, logos: [1, 1]),
            PartiePlacee(partie: .etagere, debut: 312, fin: 512, logos: [3]),
        ]
        let trait = tirage(.partage(gauche: 0, droite: 1), parties: parties, repos: parties, course: -200 ... 150)
        XCTAssertEqual(trait.delta(pour: 1400), 150)
        XCTAssertEqual(trait.delta(pour: 700), -200)
        XCTAssertEqual(trait.delta(pour: 1010.4), 10)
        XCTAssertEqual(trait.places(-50), [.bureaux: 250, .etagere: 250])
    }

    func testTirageEndroit_auSurvol_laPlaceRetenuePartDuRepos() {
        // Au survol, les bureaux sont étendus (400 pt) ; au repos, ils ont 300 pt.
        let survol = [
            PartiePlacee(partie: .ecrans, debut: 4, fin: 104, logos: [0, 0]),
            PartiePlacee(partie: .bureaux, debut: 112, fin: 512, logos: [2]),
        ]
        let repos = [PartiePlacee(partie: .bureaux, debut: 4, fin: 304, logos: [2])]
        let ancienBord = tirage(.bord(partie: 1, cote: .gauche, repos: true), parties: survol, repos: repos)
        XCTAssertEqual(ancienBord.places(-30), [.bureaux: 330], "tiré vers la gauche, le bord gauche fait grandir")
        // Les autres écrans, que seul le survol montre, partent de leur place affichée.
        let nouveauBord = tirage(.bord(partie: 0, cote: .gauche, repos: false), parties: survol, repos: repos)
        XCTAssertEqual(nouveauBord.places(-20), [.ecrans: 120])
        XCTAssertEqual(nouveauBord.logos(.bureaux), [2])
        XCTAssertEqual(nouveauBord.logos(.ecrans), [0, 0])
    }

    func testParties_dUneDisposition() {
        let pastille = { (x: CGFloat, largeur: CGFloat) in
            DispositionPastille(x: x, largeur: largeur, logos: DispositionLogos(positions: [], reste: 0))
        }
        let disposition = DispositionBarre(
            x: 0,
            largeur: 300,
            pastilles: [pastille(4, 50), pastille(58, 50), pastille(112, 80)],
            marge: 0
        )
        let contenus = [
            ContenuPastille(bureau: 1, numero: 1, fenetres: []),
            ContenuPastille(bureau: 2, numero: 2, fenetres: []),
            ContenuPastille(bureau: ContenuPastille.bureauEtagere, numero: 0, fenetres: [], etagere: true),
        ]
        let parties = disposition.parties(contenus)
        XCTAssertEqual(parties.map(\.partie), [.bureaux, .etagere])
        XCTAssertEqual(parties.first?.largeur, 104)
        XCTAssertEqual(parties.first?.logos, [0, 0])
        XCTAssertEqual(disposition.parties(Array(contenus.prefix(2))), [], "contenus incomplets : rien")
    }

    /// Une place posée pour les pastilles d'un autre écran qui ne tient pas se serre, jusqu'à
    /// leur contenu ; sans assez de place pour lui, la largeur minimale.
    func testInsererPastilles_placePoseeQuiNeTientPas_seSerre() throws {
        var parametres = ParametresMiseEnPage.standard
        parametres.placesParties.ecrans = 400
        let place = PlaceBarre(largeurEcran: 2560, finMenus: 400, debutIcones: 600)
        let base = try XCTUnwrap(parametres.disposer(logos: [2, 1, 1], place: place))
        let ecart = parametres.ecartPastilles
        let fin = base.x + base.largeur
        let limite = fin + 2 * ecart + 250
        let (large, _) = parametres.insererPastilles(base, logos: [3, 3], rang: 3, limite: limite, posee: 400)
        XCTAssertEqual(large.pastilles[3].largeur + large.pastilles[4].largeur, 250, "serrée à la place qu'il y a")
        let contenu = [3, 3].map { max(parametres.minimumVoulu, parametres.largeurContenu($0)) }
        let juste = fin + 2 * ecart + contenu.reduce(0, +)
        let (serree, _) = parametres.insererPastilles(base, logos: [3, 3], rang: 3, limite: juste, posee: 400)
        XCTAssertEqual(Array(serree.pastilles.suffix(2).map(\.largeur)), contenu)
        // Plus juste encore, la place posée se serre comme au repos (les logos se chevauchent), jusqu'à la largeur
        // de base de chaque pastille ; en deçà, le numéro seul.
        let (moinsUn, _) = parametres.insererPastilles(base, logos: [3, 3], rang: 3, limite: juste - 1, posee: 400)
        XCTAssertEqual(moinsUn.pastilles.suffix(2).map(\.largeur).reduce(0, +), contenu.reduce(0, +) - 1)
        let plancher = fin + 2 * ecart + 2 * parametres.largeurBase - 1
        let (minimale, _) = parametres.insererPastilles(base, logos: [3, 3], rang: 3, limite: plancher, posee: 400)
        XCTAssertEqual(Array(minimale.pastilles.suffix(2).map(\.largeur)), [26, 26])
    }

    /// Les bords retenus par app, d'un ancien format, sont lus et ignorés, sans rien perdre d'autre.
    func testAnciensBordsRetenus_ignoresALaLecture() throws {
        let json = #"{"bordsApps":{"com.a":{"gauche":10}},"bordsGeneraux":{"gauche":5},"#
            + #""limiteMenus":100,"parties":{"bureaux":300}}"#
        let zones = try JSONDecoder().decode(ReglagesZones.self, from: Data(json.utf8))
        XCTAssertEqual(zones.limiteMenus, 100)
        XCTAssertEqual(zones.parties.bureaux, 300)
        let ecran = #"{"bords":{"apps":{},"generaux":{"gauche":4}}}"#
        XCTAssertTrue(try JSONDecoder().decode(SurchargesEcran.self, from: Data(ecran.utf8)).vide)
    }
}
