import XCTest
@testable import TopDock

/// Ranger un bureau en glissant sa pastille avec ⌘ : rang visé, places des pastilles qui s'écartent, rang dans
/// l'ordre complet de l'écran (plein écran et bureaux cachés compris), et le décideur du geste.
final class RangementPastillesTests: XCTestCase {
    /// Trois pastilles de 40 pt, 6 pt entre elles, à partir de 10.
    private let repos = [
        RangementPastilles.Place(bureau: 1, x: 10, largeur: 40),
        RangementPastilles.Place(bureau: 2, x: 56, largeur: 40),
        RangementPastilles.Place(bureau: 3, x: 102, largeur: 40),
    ]

    // MARK: - Rang visé

    func testRangVise_laPlaceLaPlusProche() {
        // Places de 1 : 10, 56, 102.
        XCTAssertEqual(RangementPastilles.rangVise(x: 30, repos: repos, pris: 1), 0, "à sa place")
        XCTAssertEqual(RangementPastilles.rangVise(x: 34, repos: repos, pris: 1), 1, "passé le milieu")
        XCTAssertEqual(RangementPastilles.rangVise(x: 102, repos: repos, pris: 1), 2, "au bout")
        XCTAssertEqual(RangementPastilles.rangVise(x: 10, repos: repos, pris: 3), 0, "tout à gauche")
    }

    /// Un tremblement autour du milieu de deux places ne fait pas aller et venir les voisines.
    func testRangVise_hysteresis() {
        // Pour 1 : écarts à 34 de 24 (rang 0) et 22 (rang 1), gardé à 4 pt près.
        XCTAssertEqual(RangementPastilles.rangVise(x: 34, repos: repos, pris: 1, actuel: 0), 0)
        XCTAssertEqual(RangementPastilles.rangVise(x: 36, repos: repos, pris: 1, actuel: 0), 1, "plus de 4 pt")
        XCTAssertEqual(RangementPastilles.rangVise(x: 31, repos: repos, pris: 1, actuel: 1), 1)
        XCTAssertEqual(RangementPastilles.rangVise(x: 30, repos: repos, pris: 1, actuel: 1), 0)
        XCTAssertEqual(RangementPastilles.rangVise(x: 34, repos: repos, pris: 1, actuel: 7), 1, "rang hors limites")
    }

    // MARK: - Zone de pose

    func testDansLaZone() {
        let ecran = CGRect(x: 0, y: 0, width: 1000, height: 800)
        XCTAssertTrue(RangementPastilles.dansLaZone(CGPoint(x: 500, y: 30), ecran: ecran, bas: 34))
        XCTAssertTrue(RangementPastilles.dansLaZone(CGPoint(x: 990, y: 10), ecran: ecran, bas: 34), "à droite")
        XCTAssertFalse(RangementPastilles.dansLaZone(CGPoint(x: 500, y: 35), ecran: ecran, bas: 34), "trop bas")
        XCTAssertFalse(RangementPastilles.dansLaZone(CGPoint(x: 1000, y: 10), ecran: ecran, bas: 34), "autre écran")
        XCTAssertFalse(RangementPastilles.dansLaZone(CGPoint(x: 500, y: -1), ecran: ecran, bas: 34), "au-dessus")
    }

    /// Une pastille large atteint le bout de la rangée, même si la dernière est étroite.
    func testRangVise_pastilleLarge_atteintLeBout() {
        let inegales = [
            RangementPastilles.Place(bureau: 1, x: 0, largeur: 96),
            RangementPastilles.Place(bureau: 2, x: 100, largeur: 50),
            RangementPastilles.Place(bureau: 3, x: 154, largeur: 30),
        ]
        // Course de 1 jusqu'à 184 − 96 = 88 : sa place au bout.
        XCTAssertEqual(RangementPastilles.places(repos: inegales, pris: 1, rang: 2)[1], 88)
        XCTAssertEqual(RangementPastilles.rangVise(x: 88, repos: inegales, pris: 1), 2)
        XCTAssertEqual(RangementPastilles.rangVise(x: 40, repos: inegales, pris: 1), 1)
    }

    // MARK: - Places

    func testPlaces_lesAutresSEcartentAvecLeMemeEcart() {
        let places = RangementPastilles.places(repos: repos, pris: 1, rang: 2)
        XCTAssertEqual(places, [2: 10, 3: 56, 1: 102])
    }

    func testPlaces_largeursDifferentes() {
        let inegales = [
            RangementPastilles.Place(bureau: 1, x: 0, largeur: 30),
            RangementPastilles.Place(bureau: 2, x: 34, largeur: 60),
            RangementPastilles.Place(bureau: 3, x: 98, largeur: 20),
        ]
        let places = RangementPastilles.places(repos: inegales, pris: 3, rang: 0)
        XCTAssertEqual(places, [3: 0, 1: 24, 2: 58], "même bord gauche, même écart (4 pt), largeurs gardées")
    }

    func testPlaces_aSaPlace_rienNeBouge() {
        let places = RangementPastilles.places(repos: repos, pris: 2, rang: 1)
        XCTAssertEqual(places, [1: 10, 2: 56, 3: 102])
    }

    // MARK: - Rang complet

    func testRangComplet_toutVisible() {
        let tous: [UInt64] = [1, 2, 3]
        XCTAssertEqual(RangementPastilles.rangComplet(bureau: 1, visibles: tous, rangVisible: 2, tous: tous), 2)
        XCTAssertEqual(RangementPastilles.rangComplet(bureau: 3, visibles: tous, rangVisible: 0, tous: tous), 0)
        XCTAssertNil(
            RangementPastilles.rangComplet(bureau: 2, visibles: tous, rangVisible: 1, tous: tous),
            "à sa place"
        )
    }

    /// Un bureau plein écran (9) entre 1 et 2, sans pastille : le bureau suit sa voisine de gauche.
    func testRangComplet_pleinEcranCompte() {
        let tous: [UInt64] = [1, 9, 2, 3]
        let visibles: [UInt64] = [1, 2, 3]
        // 3 entre 1 et 2 : juste après 1, avant le plein écran.
        XCTAssertEqual(RangementPastilles.rangComplet(bureau: 3, visibles: visibles, rangVisible: 1, tous: tous), 1)
        // 1 tout à droite : après 3.
        XCTAssertEqual(RangementPastilles.rangComplet(bureau: 1, visibles: visibles, rangVisible: 2, tous: tous), 3)
        // 2 tout à gauche : avant 1, donc au rang 0.
        XCTAssertEqual(RangementPastilles.rangComplet(bureau: 2, visibles: visibles, rangVisible: 0, tous: tous), 0)
    }

    /// Des bureaux cachés (vides, « Cacher les bureaux vides ») comptent aussi, sans bouger.
    func testRangComplet_bureauxCachesComptent() {
        let tous: [UInt64] = [1, 4, 2, 5, 3]
        let visibles: [UInt64] = [1, 2, 3]
        // 1 après 2 : [4, 2, 1, 5, 3].
        XCTAssertEqual(RangementPastilles.rangComplet(bureau: 1, visibles: visibles, rangVisible: 1, tous: tous), 2)
        // 3 après 1 : [1, 3, 4, 2, 5].
        XCTAssertEqual(RangementPastilles.rangComplet(bureau: 3, visibles: visibles, rangVisible: 1, tous: tous), 1)
    }

    /// Voisine de gauche absente des bureaux lus : placé juste avant celle de droite ; aucune des deux : `nil`.
    func testRangComplet_voisineDeDroite_puisAucune() {
        XCTAssertEqual(RangementPastilles.rangComplet(bureau: 3, visibles: [1, 2, 3], rangVisible: 1, tous: [2, 3]), 0)
        XCTAssertNil(RangementPastilles.rangComplet(bureau: 2, visibles: [1, 2, 3], rangVisible: 2, tous: [2]))
    }

    /// Pastille à sa place : rien, pas même par rapport à un bureau caché voisin.
    func testRangComplet_aSaPlace_nil() {
        XCTAssertNil(RangementPastilles.rangComplet(bureau: 1, visibles: [1, 2], rangVisible: 0, tous: [1, 4, 2]))
        XCTAssertNil(
            RangementPastilles.rangComplet(bureau: 7, visibles: [1, 2], rangVisible: 1, tous: [1, 2]),
            "absent"
        )
    }

    // MARK: - Décideur

    private let prise = PriseGeste.pastille(ecran: "A", index: 1, bureau: 2)
    private let depart = CGPoint(x: 100, y: 10)

    func testDecideur_commandeSousLeSeuil_resteUnClic() {
        var decideur = DecideurGeste()
        decideur.appuyer(prise, en: depart, rangeable: true)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 108, y: 10)), .rien)
        XCTAssertFalse(decideur.rangePastille)
        XCTAssertEqual(decideur.relacher(en: CGPoint(x: 108, y: 10)), .clicSiSurPlace(
            prise,
            depart: depart,
            point: CGPoint(x: 108, y: 10)
        ))
    }

    func testDecideur_commandeAuSeuil_laPastilleSeRange() {
        var decideur = DecideurGeste()
        decideur.appuyer(prise, en: depart, rangeable: true)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 110, y: 10)), .rangerPastille(prise, depart: depart))
        XCTAssertTrue(decideur.rangePastille)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 140, y: 30)), .suivreRangement(CGPoint(x: 140, y: 30)))
        XCTAssertEqual(
            decideur.relacher(en: CGPoint(x: 140, y: 30)),
            .poserPastille(prise, depart: depart, point: CGPoint(x: 140, y: 30))
        )
    }

    func testDecideur_clicVif_seuilPlusLoin() {
        var decideur = DecideurGeste()
        decideur.appuyer(prise, en: depart, rangeable: true)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 112, y: 10), rapide: true), .rien)
        XCTAssertEqual(
            decideur.bouger(en: CGPoint(x: 116, y: 10), rapide: true),
            .rangerPastille(prise, depart: depart)
        )
    }

    func testDecideur_verticalSeul_neRangePas() {
        var decideur = DecideurGeste()
        decideur.appuyer(prise, en: depart, rangeable: true)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 102, y: 40)), .rien)
        XCTAssertFalse(decideur.rangePastille)
    }

    private let logo = PriseGeste.logo(
        ecran: "A",
        index: 1,
        bureau: 2,
        fenetre: Fenetre(id: 10, pid: 4, bundle: "a")
    )

    /// Sans ⌘ (ou dans la sélection), un logo glisse.
    func testDecideur_logoNonRangeable_glisse() {
        var decideur = DecideurGeste()
        decideur.appuyer(logo, en: depart)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 120, y: 10)), .commencer(logo, depart: depart))
    }

    /// Un logo pris avec ⌘ ne glisse pas : emmené de côté, c'est sa pastille qui se range.
    func testDecideur_logoRangeable_rangeSaPastille() {
        var decideur = DecideurGeste()
        decideur.appuyer(logo, en: depart, rangeable: true)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 106, y: 10)), .rien, "pas de glisser du logo")
        XCTAssertTrue(decideur.pastilleBougee)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 112, y: 10)), .rangerPastille(prise, depart: depart))
        XCTAssertEqual(decideur.prise, prise, "la pastille, pas le logo")
    }

    /// Un logo pris avec ⌘ et emmené vers le bas seulement reste un ⌘ + clic s'il est relâché sur place.
    func testDecideur_logoRangeable_verticalPuisRelache_clicSiSurPlace() {
        var decideur = DecideurGeste()
        decideur.appuyer(logo, en: depart, rangeable: true)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 101, y: 20)), .rien)
        XCTAssertEqual(
            decideur.relacher(en: CGPoint(x: 101, y: 20)),
            .clicSiSurPlace(logo, depart: depart, point: CGPoint(x: 101, y: 20))
        )
    }

    /// Une pastille déjà bougée (au-delà de 4 pt, pas encore de côté) se range dès qu'elle passe le seuil de côté.
    func testDecideur_pastilleBougee_puisDeCote_seRange() {
        var decideur = DecideurGeste()
        decideur.appuyer(prise, en: depart, rangeable: true)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 104, y: 16)), .rien)
        XCTAssertTrue(decideur.pastilleBougee)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 110, y: 16)), .rangerPastille(prise, depart: depart))
    }

    func testDecideur_barreMobile_lEmporte() {
        var decideur = DecideurGeste()
        decideur.appuyer(prise, en: depart, barreMobile: true, rangeable: true)
        XCTAssertFalse(decideur.pastilleRangeable)
        XCTAssertEqual(decideur.bouger(en: CGPoint(x: 120, y: 10)), .deplacerBarre(prise, depart: depart))
    }

    func testDecideur_echap_annuleLeRangement() {
        var decideur = DecideurGeste()
        decideur.appuyer(prise, en: depart, rangeable: true)
        _ = decideur.bouger(en: CGPoint(x: 130, y: 10))
        decideur.annuler()
        XCTAssertFalse(decideur.rangePastille)
        XCTAssertEqual(decideur.relacher(en: CGPoint(x: 130, y: 10)), .rien)
    }
}
