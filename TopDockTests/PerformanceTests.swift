import XCTest
@testable import TopDock

/// Budgets : aucun calcul de plus de 8 ms pendant une animation.
final class PerformanceTests: XCTestCase {
    private let parametres = ParametresMiseEnPage.standard
    private let place = PlaceBarre(largeurEcran: 2560, finMenus: 900, debutIcones: 700)
    /// Cas chargé : 16 bureaux, beaucoup de fenêtres.
    private let logos = [12, 3, 25, 0, 7, 9, 1, 30, 4, 4, 6, 2, 18, 5, 0, 11]

    /// Temps processeur du fil courant, en millisecondes : une préemption par une autre app (tests en
    /// parallèle, machine chargée) ne compte pas, seul le calcul compte.
    private static func tempsProcesseur() -> Double {
        var temps = timespec()
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &temps)
        return Double(temps.tv_sec) * 1000 + Double(temps.tv_nsec) / 1e6
    }

    /// Durées d'un appel en temps processeur du fil, en millisecondes : moyenne et pire cas. Le budget
    /// porte sur le pire cas (une seule image ratée suffit à faire sauter une animation) ; le premier
    /// appel compte aussi.
    private func duree(_ repetitions: Int = 1000, _ calcul: () -> Void) -> (moyenne: Double, maximum: Double) {
        var total = 0.0
        var maximum = 0.0
        for _ in 0 ..< repetitions {
            let debut = Self.tempsProcesseur()
            calcul()
            let millisecondes = Self.tempsProcesseur() - debut
            total += millisecondes
            maximum = max(maximum, millisecondes)
        }
        return (total / Double(repetitions), maximum)
    }

    func testDispositionSousHuitMillisecondes() {
        let mesure = duree { _ = parametres.disposer(logos: logos, place: place) }
        XCTAssertLessThan(
            mesure.maximum,
            8,
            "disposition : \(mesure.maximum) ms au pire, \(mesure.moyenne) ms en moyenne"
        )
    }

    func testExtensionSousHuitMillisecondes() throws {
        let disposition = try XCTUnwrap(parametres.disposer(logos: logos, place: place))
        let mesure = duree { _ = parametres.etendre(disposition, logos: logos, ancre: 5, largeurEcran: 2560) }
        XCTAssertLessThan(
            mesure.maximum,
            8,
            "extension : \(mesure.maximum) ms au pire, \(mesure.moyenne) ms en moyenne"
        )
    }

    func testLoupeSousUneMilliseconde() {
        let positions = (0 ..< 30).map { CGFloat($0) * 23 }
        let mesure = duree { _ = Loupe().cadres(positions: positions, taille: 20, ecart: 3, haut: 2, pointeur: 300) }
        // En moyenne : suivie à chaque mouvement de souris. Au pire : sous le budget d'une image.
        XCTAssertLessThan(mesure.moyenne, 1, "loupe : \(mesure.moyenne) ms en moyenne")
        XCTAssertLessThan(mesure.maximum, 8, "loupe : \(mesure.maximum) ms au pire")
    }

    /// Loupe sur la pastille sous la souris (à chaque mouvement de souris), et la place à prévoir de chaque
    /// côté de la fenêtre (à l'ouverture de la loupe) : 16 bureaux chargés, la moitié d'une image au plus,
    /// puis l'un d'eux avec 100 logos (la souris dessus), sous le budget d'une image. Aussi des logos qui se
    /// chevauchent (place trop juste) et des groupes, sous le budget d'une image : les débordements y essaient la
    /// souris de proche en proche (à l'ouverture de la loupe, puis à chaque disposition nouvelle loupe ouverte,
    /// chaque pas d'un défilement compris ; jamais à un mouvement de souris).
    func testVagueEtDebordementsDeLaLoupe_sousLeBudget() {
        var charges = logos
        charges[2] = 100
        struct Cas {
            var nom: String
            var nombres: [Int]
            var pas: CGFloat = 23
            var groupes = false
            var budget: Double = 4
        }
        let cas = [
            Cas(nom: "16 bureaux", nombres: logos),
            Cas(nom: "100 logos", nombres: charges, budget: 8),
            Cas(nom: "16 bureaux serrés", nombres: logos, pas: 12, budget: 8),
            Cas(nom: "16 bureaux groupés", nombres: logos, groupes: true, budget: 8),
        ]
        for essai in cas {
            let (nom, nombres, budget) = (essai.nom, essai.nombres, essai.budget)
            let vague = VagueLoupe(loupe: Loupe(), taille: 20, ecart: 3, haut: 2)
            let pastilles = Self.rangeeVague(nombres, pas: essai.pas, groupes: essai.groupes)
            let fin = pastilles.last?.fin ?? 0
            // La souris au milieu de la pastille la plus chargée.
            let sous = nombres.indices.max { nombres[$0] < nombres[$1] }
            let pointeur = sous.map { (pastilles[$0].debut + pastilles[$0].fin) / 2 } ?? fin / 2
            let mouvement = duree {
                _ = vague.etendre(pastilles, pointeur: pointeur, sous: sous, limite: -50 ... fin + 50)
            }
            XCTAssertLessThan(mouvement.moyenne, 1, "\(nom), vague : \(mouvement.moyenne) ms en moyenne")
            XCTAssertLessThan(mouvement.maximum, 8, "\(nom), vague : \(mouvement.maximum) ms au pire")
            let debordements = duree(20) { _ = vague.debordements(pastilles) }
            XCTAssertLessThan(
                debordements.maximum,
                budget,
                "\(nom), débordements : \(debordements.maximum) ms au pire"
            )
        }
    }

    /// Une pastille par nombre de logos, bout à bout, ses logos espacés de `pas` (sous la taille : ils se
    /// chevauchent) ; `groupes` : par groupes de deux.
    private static func rangeeVague(_ nombres: [Int], pas: CGFloat = 23, groupes: Bool = false) -> [PastilleVague] {
        let taille: CGFloat = 20
        var debut: CGFloat = 0
        return nombres.map { nombre -> PastilleVague in
            let largeur = nombre == 0 ? 30 : 24 + CGFloat(nombre - 1) * pas + taille + 9
            let pastille = PastilleVague.pastille(
                debut: debut,
                largeur: largeur,
                logos: (0 ..< nombre).map { 24 + CGFloat($0) * pas },
                blocs: groupes ? (0 ..< nombre).map { $0 / 2 } : [],
                debutLogos: 24,
                taille: taille
            )
            debut += largeur + 4
            return pastille
        }
    }

    func testActifACentLogos_dispositionEtExtensionSousHuitMillisecondes() throws {
        var charges = logos
        charges[2] = 100
        let mesure = duree { _ = parametres.disposer(logos: charges, place: place) }
        XCTAssertLessThan(mesure.maximum, 8, "disposition, 100 logos : \(mesure.maximum) ms au pire")
        let disposition = try XCTUnwrap(parametres.disposer(logos: charges, place: place))
        let etendue = duree {
            _ = parametres.etendre(disposition, logos: charges, ancre: 2, largeurEcran: 2560)
        }
        XCTAssertLessThan(etendue.maximum, 8, "extension, 100 logos : \(etendue.maximum) ms au pire")
    }

    /// Sonde des icônes : quelques appels à l'accessibilité autour du bord connu (« quelques ms »).
    func testBudgetDeLaSonde() {
        struct Cas {
            let connu: CGFloat
            let bord: CGFloat
            let budget: Int
        }
        let tous = [
            Cas(connu: 430, bord: 1500, budget: 6), // inchangé : à chaque passage du filet
            Cas(connu: 430, bord: 1480, budget: 10), // une icône de plus
            Cas(connu: 430, bord: 1560, budget: 16), // une icône de moins
            Cas(connu: 0, bord: 1500, budget: 40), // premier sondage, sans bord connu
        ]
        for cas in tous {
            let (connu, bord, budget) = (cas.connu, cas.bord, cas.budget)
            var sondes = 0
            _ = MiseEnPage.bordGaucheIcones(connu: connu, droite: 1920, milieu: 960) { x in
                sondes += 1
                return x >= bord && x < 1920
            }
            XCTAssertLessThanOrEqual(sondes, budget, "bord connu \(connu), bord \(bord)")
        }
    }

    func testMesureDisposition() {
        measure {
            for _ in 0 ..< 100 {
                _ = parametres.disposer(logos: logos, place: place)
            }
        }
    }
}
