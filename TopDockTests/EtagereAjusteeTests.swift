import CoreGraphics
import XCTest
@testable import TopDock

/// Place posée de l'étagère comme un maximum : l'étagère prend la largeur de ses apps, la partie à sa gauche prend ce
/// qui reste, la barre gardant sa largeur et son bord droit ; calculs purs.
@MainActor
final class EtagereAjusteeTests: XCTestCase {
    private let parametres = ParametresMiseEnPage.standard
    private let large = BancEtagere.large

    // MARK: Calcul pur

    /// Une étagère posée bien plus large que ses trois apps laissait un vide à côté d'elles. Elle prend la largeur de
    /// ses apps, les bureaux le reste ; la barre garde sa largeur et son bord droit.
    func testPlusLargeQueSesApps_sesApps_lesBureauxPrennentLeReste_memeBordDroit() throws {
        var poses = parametres
        poses.placesParties = PlacesParties(bureaux: 400, etagere: 250)
        let ajustee = try BancEtagere.disposer(poses, bureaux: [2, 1, 3], apps: 3)
        let apres = ajustee.apres
        var exacte = poses
        exacte.etagereTiree = 250
        let tiree = try BancEtagere.disposer(exacte, bureaux: [2, 1, 3], apps: 3)
        let ancienne = tiree.avant
        XCTAssertEqual(tiree.cession, 0, "pendant le tirage de son trait, rien n'est cédé")
        XCTAssertEqual(ancienne.pastilles.last?.largeur, 250, "telle qu'elle était : un vide à côté de ses apps")

        let etagere = try XCTUnwrap(apres.pastilles.last)
        XCTAssertEqual(etagere.largeur, poses.largeurEtagere(3))
        XCTAssertEqual(etagere.logos.reste, 0)
        XCTAssertEqual(ajustee.cession, 250 - poses.largeurEtagere(3))
        XCTAssertEqual(
            BancEtagere.largeurs(apres, bureaux: 3),
            400 + ajustee.cession,
            "les bureaux prennent ce qui reste"
        )
        XCTAssertEqual(apres.largeur, ancienne.largeur, "même largeur")
        XCTAssertEqual(apres.x, ancienne.x)
        XCTAssertEqual(apres.x + apres.largeur, ancienne.x + ancienne.largeur, "même bord droit")
        XCTAssertEqual(apres.marge, ancienne.marge)
        // Partagé entre les pastilles comme une place posée (les plus étroites d'abord), au point près.
        let partie = poses.largeursRemplies(.bureaux, logos: [2, 1, 3], place: 400 + ajustee.cession)
        XCTAssertEqual(apres.pastilles.prefix(3).map(\.largeur), partie)
    }

    /// Plus étroite que ses apps : elle s'étend jusqu'à sa place posée, puis ses icônes se chevauchent, comme avant.
    func testTropPetite_sEtendJusquASaPlace_puisChevauche() throws {
        var poses = parametres
        poses.placesParties = PlacesParties(bureaux: 400, etagere: 150)
        let trois = try BancEtagere.disposer(poses, bureaux: [2, 1, 3], apps: 3).apres
        let six = try BancEtagere.disposer(poses, bureaux: [2, 1, 3], apps: 6)
        let sept = try BancEtagere.disposer(poses, bureaux: [2, 1, 3], apps: 7)
        XCTAssertEqual(six.apres.pastilles.last?.largeur, poses.largeurEtagere(6), "elle grandit vers la gauche")
        XCTAssertEqual(six.cession, 150 - poses.largeurEtagere(6))
        XCTAssertEqual(sept.apres.pastilles.last?.largeur, 150, "jusqu'à sa place")
        XCTAssertEqual(sept.cession, 0)
        XCTAssertEqual(sept.apres, sept.avant)
        let logos = try XCTUnwrap(sept.apres.pastilles.last?.logos)
        let pas = logos.positions[1] - logos.positions[0]
        XCTAssertLessThan(pas, poses.tailleLogo + poses.ecartLogos, "ses icônes se chevauchent")
        XCTAssertEqual(BancEtagere.largeurs(sept.apres, bureaux: 3), 400, "les bureaux à leur place posée")
        let bordDroit = sept.apres.x + sept.apres.largeur
        for disposition in [trois, six.apres] {
            XCTAssertEqual(disposition.x + disposition.largeur, bordDroit, "le bord droit ne bouge pas")
            XCTAssertEqual(disposition.largeur, sept.apres.largeur)
        }
        // Posée sous ses apps : elle y reste, rien n'est cédé.
        poses.placesParties.etagere = 60
        let serree = try BancEtagere.disposer(poses, bureaux: [2, 1, 3], apps: 3)
        XCTAssertEqual(serree.apres.pastilles.last?.largeur, 60)
        XCTAssertEqual(serree.cession, 0)
        XCTAssertEqual(serree.apres, serree.avant)
    }

    /// Bureaux automatiques : ils prennent aussi ce que l'étagère laisse.
    func testBureauxAutomatiques_prennentLeReste() throws {
        var poses = parametres
        poses.placesParties.etagere = 300
        let ajustee = try BancEtagere.disposer(poses, bureaux: [2, 0, 1], apps: 2)
        let auto = try XCTUnwrap(parametres.disposer(logos: [2, 0, 1], place: large))
        let place = auto.largeur - 2 * ParametresMiseEnPage.bordInterieur
        XCTAssertEqual(ajustee.cession, 300 - poses.largeurEtagere(2))
        XCTAssertEqual(BancEtagere.largeurs(ajustee.apres, bureaux: 3), place + ajustee.cession)
        XCTAssertEqual(ajustee.apres.pastilles.last?.largeur, poses.largeurEtagere(2))
        var exacte = poses
        exacte.etagereTiree = 300
        let ancienne = try BancEtagere.disposer(exacte, bureaux: [2, 0, 1], apps: 2).avant
        XCTAssertEqual(ajustee.apres.x + ajustee.apres.largeur, ancienne.x + ancienne.largeur)
    }

    /// La partie de gauche au plus large qu'elle peut prendre : elle prend quand même tout ce que l'étagère laisse,
    /// au-delà de la largeur maximale de sa pastille. Aucun vide dans l'étagère, la barre garde sa largeur et son bord
    /// droit.
    func testPartieDeGaucheAuMaximum_saPastilleLeDepasse() throws {
        var poses = parametres
        poses.placesParties = PlacesParties(bureaux: 230, etagere: 300)
        let ajustee = try BancEtagere.disposer(poses, bureaux: [1], apps: 2)
        let apres = ajustee.apres
        var exacte = poses
        exacte.etagereTiree = 300
        let avant = try BancEtagere.disposer(exacte, bureaux: [1], apps: 2).avant
        XCTAssertEqual(ajustee.cession, 300 - poses.largeurEtagere(2), "tout ce qu'elle laisse")
        XCTAssertEqual(apres.pastilles[0].largeur, 230 + ajustee.cession)
        XCTAssertGreaterThan(apres.pastilles[0].largeur, poses.largeurMaxPastille, "au-delà de sa largeur maximale")
        XCTAssertEqual(apres.pastilles.last?.largeur, poses.largeurEtagere(2), "aucun vide dans l'étagère")
        XCTAssertEqual(apres.largeur, avant.largeur, "même largeur")
        XCTAssertEqual(apres.x + apres.largeur, avant.x + avant.largeur, "même bord droit")
        XCTAssertEqual(apres.x, avant.x)
    }

    /// Les pastilles de la partie de gauche montent d'abord à leur largeur maximale comme une place posée, puis se
    /// partagent le reste en parts égales (les points d'une part entière aux premières) ; une pastille vide garde son
    /// numéro quand « Pastilles vides » est coupé.
    func testAuDelaDuMaximum_partsEgales_pastilleVideAvecSonNumero() throws {
        var poses = parametres
        poses.placesParties = PlacesParties(bureaux: 600, etagere: 400)
        let ajustee = try BancEtagere.disposer(poses, bureaux: [2, 1, 3], apps: 3)
        let maximum = poses.largeurMaxPastille
        let reste = 600 + ajustee.cession - 2 * poses.ecartPastilles - 3 * maximum
        XCTAssertEqual(ajustee.cession, 400 - poses.largeurEtagere(3))
        XCTAssertGreaterThan(reste, 2)
        let part = (reste / 3).rounded(.down)
        let points = reste - 3 * part
        XCTAssertEqual(
            ajustee.apres.pastilles.prefix(3).map(\.largeur),
            [0, 1, 2].map { maximum + part + (CGFloat($0) < points ? 1 : 0) }
        )
        XCTAssertEqual(ajustee.apres.largeur, ajustee.avant.largeur + ajustee.cession, "aucun vide")
        // « Pastilles vides » coupé : la pastille vide garde son numéro, les autres prennent tout.
        poses.pastillesConfort = false
        let videe = try BancEtagere.disposer(poses, bureaux: [2, 0, 3], apps: 3)
        let numero = poses.limitesPastille(0, partie: .bureaux).haut
        XCTAssertLessThan(numero, maximum)
        XCTAssertEqual(videe.apres.pastilles[1].largeur, numero)
        let autres = videe.apres.pastilles[0].largeur + videe.apres.pastilles[2].largeur
        XCTAssertEqual(autres, BancEtagere.largeurs(videe.apres, bureaux: 3) - numero - 2 * poses.ecartPastilles)
        XCTAssertLessThanOrEqual(abs(videe.apres.pastilles[0].largeur - videe.apres.pastilles[2].largeur), 1)
        XCTAssertEqual(videe.apres.largeur, videe.avant.largeur + videe.cession, "aucun vide")
    }

    /// Déjà au-delà de leur maximum, « Pastilles vides » coupé, la partie de gauche prend encore ce qu'on lui donne
    /// (`etirerVoisine`, comme pendant le tirage du bord droit) : `etirer` reconnaît leur répartition et la prolonge,
    /// la pastille vide gardant son numéro.
    func testAuDelaDuMaximum_pastillesVidesCoupees_laVoisineGranditEncore() throws {
        var poses = parametres
        poses.pastillesConfort = false
        poses.placesParties = PlacesParties(bureaux: 600, etagere: 400)
        let ajustee = try BancEtagere.disposer(poses, bureaux: [2, 0, 3], apps: 3)
        let parties = ajustee.apres.parties(BancEtagere.contenus(bureaux: [2, 0, 3], apps: 3))
        let numero = poses.limitesPastille(0, partie: .bureaux).haut
        XCTAssertGreaterThan(ajustee.apres.pastilles[0].largeur, poses.largeurMaxPastille)
        let etiree = poses.etirerVoisine(ajustee.apres, parties: parties, rang: 0, delta: 30)
        XCTAssertEqual(BancEtagere.largeurs(etiree, bureaux: 3), BancEtagere.largeurs(ajustee.apres, bureaux: 3) + 30)
        XCTAssertEqual(etiree.pastilles[1].largeur, numero, "la pastille vide garde son numéro")
        XCTAssertEqual(
            etiree.pastilles[0].largeur + etiree.pastilles[2].largeur,
            ajustee.apres.pastilles[0].largeur
                + ajustee.apres.pastilles[2].largeur + 30
        )
        XCTAssertEqual(etiree.pastilles.last?.largeur, poses.largeurEtagere(3), "l'étagère ne bouge pas")
        // Rendu, la même répartition qu'avant.
        XCTAssertEqual(poses.etirerVoisine(etiree, parties: etiree.parties(BancEtagere.contenus(
            bureaux: [2, 0, 3],
            apps: 3
        )), rang: 0, delta: -30).pastilles, ajustee.apres.pastilles)
    }

    /// Les bureaux d'un autre écran à gauche de l'étagère, au-delà de leur maximum : ils prennent tout ce qu'elle
    /// laisse, en parts égales, les bureaux de l'écran ne bougent pas.
    func testAutresEcransAGauche_auDelaDuMaximum() throws {
        var poses = parametres
        poses.placesParties.etagere = 800
        let ajustee = try BancEtagere.disposer(poses, bureaux: [1, 2], ecrans: [1, 0], apps: 2)
        let (avant, apres) = (ajustee.avant, ajustee.apres)
        XCTAssertEqual(ajustee.cession, 800 - poses.largeurEtagere(2))
        XCTAssertEqual(Array(apres.pastilles.prefix(2)), Array(avant.pastilles.prefix(2)))
        let ecrans = apres.pastilles[3].x + apres.pastilles[3].largeur - apres.pastilles[2].x
        let ecransAvant = avant.pastilles[3].x + avant.pastilles[3].largeur - avant.pastilles[2].x
        XCTAssertEqual(ecrans, ecransAvant + ajustee.cession, "aucun vide")
        XCTAssertGreaterThan(apres.pastilles[2].largeur, poses.largeurMaxPastille)
        XCTAssertLessThanOrEqual(abs(apres.pastilles[2].largeur - apres.pastilles[3].largeur), 1, "parts égales")
        XCTAssertEqual(apres.pastilles.last?.largeur, poses.largeurEtagere(2))
    }

    /// Une app de plus ou de moins dans l'étagère, les bureaux déjà au-delà de leur maximum : ils prennent ou rendent
    /// la différence, la barre garde sa largeur et son bord droit.
    func testAppsQuiEntrentOuSortent_auDelaDuMaximum_memeBarre() throws {
        var poses = parametres
        let maximum = poses.largeurMaxPastille
        poses.placesParties = PlacesParties(bureaux: 4 * maximum + 3 * poses.ecartPastilles, etagere: 300)
        let barres = try (1 ... 4).map { try BancEtagere.disposer(poses, bureaux: [3, 2, 2, 1], apps: $0).apres }
        for (apps, barre) in zip(1 ... 4, barres) {
            XCTAssertEqual(barre.pastilles.last?.largeur, poses.largeurEtagere(apps), "\(apps) apps")
            XCTAssertTrue(barre.pastilles.prefix(4).allSatisfy { $0.largeur > maximum }, "\(apps) apps")
            XCTAssertEqual(barre.largeur, barres[0].largeur, "\(apps) apps")
            XCTAssertEqual(barre.x + barre.largeur, barres[0].x + barres[0].largeur, "\(apps) apps")
        }
    }

    /// Sans la place de tout prendre : la partie de gauche prend ce qui tient, jusqu'à la marge réduite comme une
    /// place posée ; l'étagère reste à la largeur de ses apps.
    func testPlaceQuiManque_jusquALaMargeReduite() throws {
        var poses = parametres
        poses.placesParties.etagere = 300
        let juste = PlaceBarre(largeurEcran: 1000, finMenus: 300, debutIcones: 300)
        let ajustee = try BancEtagere.disposer(poses, bureaux: [1, 1], apps: 2, place: juste)
        let apres = ajustee.apres
        XCTAssertEqual(ajustee.avant.marge, poses.margeNormale)
        let pleine = juste.bordDroit(marge: poses.margeReduite) - juste.bordGauche(marge: poses.margeReduite)
        XCTAssertEqual(apres.largeur, pleine, "toute la place, à la marge réduite")
        XCTAssertEqual(apres.marge, poses.margeReduite)
        XCTAssertEqual(apres.x, juste.bordGauche(marge: poses.margeReduite))
        XCTAssertEqual(ajustee.cession, apres.largeur - ajustee.avant.largeur)
        XCTAssertEqual(apres.pastilles.last?.largeur, poses.largeurEtagere(2))
        // Serrée faute de place, même à la marge réduite, elle n'a rien à céder.
        let place = PlaceBarre(largeurEcran: 1000, finMenus: 355, debutIcones: 355)
        let serree = try BancEtagere.disposer(poses, bureaux: [1, 1], apps: 6, place: place)
        XCTAssertEqual(serree.avant.marge, poses.margeReduite)
        XCTAssertLessThan(try XCTUnwrap(serree.avant.pastilles.last?.largeur), poses.largeurEtagere(6))
        XCTAssertEqual(serree.cession, 0)
        XCTAssertEqual(serree.apres, serree.avant)
    }

    /// Les bureaux des autres écrans entre les deux : ce sont eux, à gauche de l'étagère, qui prennent le reste.
    func testAutresEcransAGauche_ilsPrennentLeReste() throws {
        var poses = parametres
        poses.placesParties.etagere = 200
        let ajustee = try BancEtagere.disposer(poses, bureaux: [1, 2], ecrans: [1, 0], apps: 2)
        let avant = ajustee.avant
        let apres = ajustee.apres
        XCTAssertEqual(ajustee.cession, 200 - poses.largeurEtagere(2))
        XCTAssertEqual(
            Array(apres.pastilles.prefix(2)),
            Array(avant.pastilles.prefix(2)),
            "les bureaux de l'écran restent"
        )
        let ecrans = apres.pastilles[3].x + apres.pastilles[3].largeur - apres.pastilles[2].x
        let ecransAvant = avant.pastilles[3].x + avant.pastilles[3].largeur - avant.pastilles[2].x
        XCTAssertEqual(ecrans, ecransAvant + ajustee.cession)
    }

    /// Pendant le tirage de son trait, la place juste : l'étagère prise telle quelle essaie la marge réduite avant de
    /// se serrer, comme au repos, où elle y a cédé sa place (aucun saut au premier mouvement).
    func testTraitTire_placeJuste_margeReduitePlutotQueSerree() throws {
        var poses = parametres
        let juste = PlaceBarre(largeurEcran: 1000, finMenus: 300, debutIcones: 300)
        let base = try XCTUnwrap(poses.disposer(logos: [1, 1], place: juste))
        XCTAssertEqual(base.marge, poses.margeNormale)
        let libre = { (marge: CGFloat) in
            juste.bordDroit(marge: marge) - juste.bordGauche(marge: marge) - base.largeur - poses.ecartPastilles
        }
        let place = (libre(poses.margeNormale) + libre(poses.margeReduite)) / 2
        poses.placesParties.etagere = place.rounded(.down)
        poses.etagereTiree = place.rounded(.down)
        let avec = try XCTUnwrap(poses.ajouterEtagere(base, logos: 2, place: juste))
        XCTAssertEqual(avec.marge, poses.margeReduite)
        XCTAssertEqual(avec.pastilles.last?.largeur, place.rounded(.down), "entière")
        // Automatique : elle se serre à la marge de ses bureaux, comme avant.
        var auto = parametres
        auto.placesParties.etagere = nil
        let serree = try XCTUnwrap(auto.ajouterEtagere(base, logos: 30, place: juste))
        XCTAssertEqual(serree.marge, poses.margeNormale)
    }
}

/// Barres d'essai des étagères ajustées à leurs icônes, calculées comme `completer` le fait.
enum BancEtagere {
    static let large = PlaceBarre(largeurEcran: 2560, finMenus: 400, debutIcones: 600)

    /// Contenus d'une barre : des bureaux de `bureaux` logos, ceux d'un autre écran de `ecrans` logos, puis une
    /// étagère de `apps` apps.
    static func contenus(bureaux: [Int], ecrans: [Int] = [], apps: Int) -> [ContenuPastille] {
        let fenetres = { (rang: Int, nombre: Int) in
            (0 ..< nombre).map { Fenetre(id: CGWindowID(100 * rang + $0), pid: 1, bundle: "app.\($0)") }
        }
        let propres = bureaux.enumerated().map { rang, logos in
            ContenuPastille(bureau: UInt64(rang + 1), numero: rang + 1, fenetres: fenetres(rang, logos))
        }
        let autres = ecrans.enumerated().map { rang, logos in
            var pastille = ContenuPastille(
                bureau: UInt64(50 + rang),
                numero: rang + 1,
                fenetres: fenetres(50 + rang, logos)
            )
            pastille.ecranAutre = "B"
            return pastille
        }
        let etagere = ContenuPastille(
            bureau: ContenuPastille.bureauEtagere,
            numero: 0,
            fenetres: (0 ..< apps).map { Fenetre(
                id: ContenuPastille.idEtagere("etagere.\($0)"),
                pid: 0,
                bundle: "e.\($0)"
            ) },
            etagere: true
        )
        return propres + autres + [etagere]
    }

    /// Une barre avant et après l'ajustement de son étagère, et ce que l'étagère a cédé.
    struct Ajustement {
        let avant: DispositionBarre
        let apres: DispositionBarre
        let cession: CGFloat
    }

    /// La barre telle que l'étagère seule la donnait (`avant`, l'étagère au bout, pas encore ajustée), puis ajustée.
    static func disposer(
        _ parametres: ParametresMiseEnPage,
        bureaux: [Int],
        ecrans: [Int] = [],
        apps: Int,
        place: PlaceBarre? = nil
    ) throws -> Ajustement {
        let place = place ?? large
        var base = try XCTUnwrap(parametres.disposer(logos: bureaux, place: place))
        if !ecrans.isEmpty {
            base = parametres.ajouterPastilles(base, logos: ecrans, place: place).disposition
        }
        let avant = try XCTUnwrap(parametres.ajouterEtagere(base, logos: apps, place: place))
        let parties = avant.parties(contenus(bureaux: bureaux, ecrans: ecrans, apps: apps))
        let (apres, cession) = parametres.ajusterEtagere(avant, parties: parties, place: place)
        return Ajustement(avant: avant, apres: apres, cession: cession)
    }

    static func largeurs(_ disposition: DispositionBarre, bureaux: Int) -> CGFloat {
        let premiere = disposition.pastilles[0]
        let derniere = disposition.pastilles[bureaux - 1]
        return derniere.x + derniere.largeur - premiere.x
    }
}
