import XCTest
@testable import TopDock

/// Générateur pseudo-aléatoire reproductible (SplitMix64) : les tests de propriété sont déterministes.
struct GenerateurReproductible: RandomNumberGenerator {
    private var etat: UInt64

    init(graine: UInt64) {
        etat = graine
    }

    mutating func next() -> UInt64 {
        etat &+= 0x9E37_79B9_7F4A_7C15
        var melange = etat
        melange = (melange ^ (melange >> 30)) &* 0xBF58_476D_1CE4_E5B9
        melange = (melange ^ (melange >> 27)) &* 0x94D0_49BB_1331_11EB
        return melange ^ (melange >> 31)
    }
}

/// Propriétés de la disposition sur des places et des logos tirés au hasard.
final class DispositionProprietesTests: XCTestCase {
    private let parametres = ParametresMiseEnPage.standard

    private func placeAuHasard(_ generateur: inout GenerateurReproductible) -> PlaceBarre {
        let largeurEcran: CGFloat = [1280, 1440, 1920, 2560, 3008].randomElement(using: &generateur) ?? 1920
        // Valeurs fractionnaires comme celles de l'accessibilité.
        let finMenus = CGFloat(Double.random(in: 0 ... Double(largeurEcran) * 0.7, using: &generateur))
        let debutIcones = CGFloat(Double.random(in: 0 ... Double(largeurEcran) * 0.5, using: &generateur))
        return PlaceBarre(largeurEcran: largeurEcran, finMenus: finMenus, debutIcones: debutIcones)
    }

    private func logosAuHasard(_ generateur: inout GenerateurReproductible) -> [Int] {
        let nombre = Int.random(in: 0 ... 16, using: &generateur)
        return (0 ..< nombre).map { _ in
            // Surtout peu de logos, parfois beaucoup.
            Bool.random(using: &generateur) ? Int.random(in: 0 ... 3, using: &generateur)
                : Int.random(in: 0 ... 40, using: &generateur)
        }
    }

    func testLaRangeeResteDansLaPlaceLibre() {
        var generateur = GenerateurReproductible(graine: 1)
        var affichees = 0
        for essai in 0 ..< 5000 {
            let place = placeAuHasard(&generateur)
            let logos = logosAuHasard(&generateur)
            let contexte = "essai \(essai) : \(place), logos \(logos)"
            guard let disposition = parametres.disposer(logos: logos, place: place) else {
                // Pas de barre seulement si les pastilles minimales ne tiennent pas avec la marge réduite.
                let gauche = (place.finMenus + parametres.margeReduite).rounded(.up)
                let droite = (place.largeurEcran - place.debutIcones - parametres.margeReduite).rounded(.down)
                let minimum = CGFloat(logos.count) * parametres.largeurMinPastille
                    + 2 * ParametresMiseEnPage.bordInterieur
                    + CGFloat(max(0, logos.count - 1)) * parametres.ecartPastilles
                XCTAssertTrue(logos.isEmpty || droite - gauche < minimum, contexte)
                continue
            }
            affichees += 1
            let gauche = place.finMenus + disposition.marge
            let droite = place.largeurEcran - place.debutIcones - disposition.marge
            XCTAssertGreaterThanOrEqual(disposition.x, gauche, contexte)
            XCTAssertLessThanOrEqual(disposition.x + disposition.largeur, droite, contexte)
            XCTAssertEqual(disposition.x, disposition.x.rounded(), contexte)

            var parNombre: [Int: CGFloat] = [:]
            for (pastille, nombre) in zip(disposition.pastilles, logos) {
                XCTAssertEqual(parNombre[nombre] ?? pastille.largeur, pastille.largeur, "même contenu — \(contexte)")
                parNombre[nombre] = pastille.largeur
                XCTAssertGreaterThanOrEqual(pastille.largeur, parametres.largeurMinPastille, contexte)
                XCTAssertLessThanOrEqual(pastille.largeur, parametres.largeurMaxPastille, contexte)
            }
        }
        XCTAssertGreaterThan(affichees, 1000, "assez de cas affichés pour que le test ait un sens")
    }

    func testReproductionDuRapport_laPastilleActivePeuChargeeNeFaitPasDeborder() throws {
        let place = PlaceBarre(largeurEcran: 1920, finMenus: 700, debutIcones: 300)
        let disposition = try XCTUnwrap(parametres.disposer(logos: [1, 0, 0, 0, 0], place: place))
        XCTAssertLessThanOrEqual(disposition.x + disposition.largeur, 1920 - 300 - disposition.marge)
        XCTAssertEqual(Set(disposition.pastilles.map(\.largeur)).count, 1, "toutes égales")

        let etroite = PlaceBarre(largeurEcran: 1000, finMenus: 400, debutIcones: 315)
        let serree = try XCTUnwrap(parametres.disposer(logos: [0, 0, 0], place: etroite))
        XCTAssertLessThanOrEqual(serree.x + serree.largeur, 1000 - 315 - serree.marge)
    }

    func testExtensionToujoursDansLEcranEtAncreFixe() {
        var generateur = GenerateurReproductible(graine: 2)
        var etendues = 0
        for essai in 0 ..< 3000 {
            let place = placeAuHasard(&generateur)
            let logos = logosAuHasard(&generateur)
            guard !logos.isEmpty else { continue }
            let actif = Int.random(in: 0 ..< logos.count, using: &generateur)
            guard let disposition = parametres.disposer(logos: logos, place: place) else { continue }
            // Ancre au début, à la fin et au hasard.
            for ancre in Set([0, logos.count - 1, Int.random(in: 0 ..< logos.count, using: &generateur)]) {
                let contexte = "essai \(essai) : \(place), logos \(logos), ancre \(ancre)"
                guard let etendue = parametres.etendre(
                    disposition,
                    logos: logos,
                    ancre: ancre,
                    largeurEcran: place.largeurEcran
                ) else {
                    continue
                }
                etendues += 1
                XCTAssertGreaterThanOrEqual(etendue.x, 0, contexte)
                XCTAssertLessThanOrEqual(etendue.x + etendue.largeur, place.largeurEcran, contexte)
                let avant = disposition.pastilles[ancre]
                let apres = etendue.pastilles[ancre]
                XCTAssertEqual(etendue.x + apres.x, disposition.x + avant.x, "bord gauche fixe — \(contexte)")
                // La zone de l'ancre (qui contient la souris) ne fait que grandir : la souris y reste.
                XCTAssertGreaterThanOrEqual(apres.largeur, avant.largeur, contexte)
                for (pastille, ancienne) in zip(etendue.pastilles, disposition.pastilles) {
                    XCTAssertGreaterThanOrEqual(pastille.largeur, ancienne.largeur, contexte)
                }
            }
        }
        XCTAssertGreaterThan(etendues, 100)
    }

    func testExtensionBorneeParLEcran() throws {
        // Barre presque pleine sur un petit écran : les logos ne peuvent pas tous s'afficher.
        let place = PlaceBarre(largeurEcran: 1280, finMenus: 100, debutIcones: 100)
        let logos = [30, 30, 2, 30, 30]
        let disposition = try XCTUnwrap(parametres.disposer(logos: logos, place: place))
        for ancre in [0, 2, 4] {
            let etendue = try XCTUnwrap(parametres.etendre(disposition, logos: logos, ancre: ancre, largeurEcran: 1280))
            XCTAssertGreaterThanOrEqual(etendue.x, 0)
            XCTAssertLessThanOrEqual(etendue.x + etendue.largeur, 1280)
            XCTAssertGreaterThan(etendue.largeur, disposition.largeur)
        }
    }

    func testLogosEtPlusNToujoursDansLaPastille() {
        let parametres = parametres
        for largeur in 26 ... 300 {
            for nombre in 0 ... 40 {
                let pastille = CGFloat(largeur)
                let logos = parametres.disposerLogos(nombre, largeurPastille: pastille)
                let contexte = "largeur \(largeur), \(nombre) logos"
                let debut = ParametresMiseEnPage.placeNumero
                let fin = pastille - ParametresMiseEnPage.finPastille
                XCTAssertEqual(logos.positions.count + logos.reste, nombre, contexte)
                for position in logos.positions {
                    XCTAssertGreaterThanOrEqual(position, debut, contexte)
                    XCTAssertLessThanOrEqual(position + parametres.tailleLogo, fin + 0.001, contexte)
                }
                if let reste = logos.positionReste {
                    XCTAssertGreaterThan(logos.reste, 0, contexte)
                    XCTAssertGreaterThanOrEqual(reste, debut, contexte)
                    XCTAssertLessThanOrEqual(reste + ParametresMiseEnPage.largeurPlusN, fin + 0.001, contexte)
                    if let dernier = logos.positions.last {
                        XCTAssertGreaterThanOrEqual(reste, dernier + parametres.tailleLogo, contexte)
                    }
                } else if logos.reste > 0 {
                    XCTAssertTrue(logos.positions.isEmpty, "« +n » omis seulement sans place — \(contexte)")
                }
                if let premiere = logos.positions.first {
                    XCTAssertEqual(premiere, premiere.rounded(.down), "logos sur un point entier — \(contexte)")
                }
            }
        }
    }
}
