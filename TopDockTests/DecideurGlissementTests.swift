import XCTest
@testable import TopDock

/// Quand basculer pendant le glissement d'une fenêtre sur les pastilles (horloge factice).
final class DecideurGlissementTests: XCTestCase {
    private let t0 = Date(timeIntervalSinceReferenceDate: 1000)
    private let deux = DecideurGlissement.Cible(ecran: "A", index: 1, bureau: 2)
    private let trois = DecideurGlissement.Cible(ecran: "A", index: 2, bureau: 3)

    private func a(_ secondes: TimeInterval) -> Date {
        t0.addingTimeInterval(secondes)
    }

    func testDelaiAvantLaBascule() {
        var decideur = DecideurGlissement()
        let entree = decideur.survoler(deux, a: t0)
        XCTAssertNil(entree.basculer, "pas tout de suite")
        XCTAssertEqual(entree.echeance, a(0.25))
        XCTAssertEqual(decideur.surlignee, deux, "en évidence dès l'entrée")
        XCTAssertNil(decideur.echeance(a: a(0.2)).basculer)
        XCTAssertEqual(decideur.echeance(a: a(0.25)).basculer, deux)
    }

    func testPassageRapide_pasDeBascule() {
        var decideur = DecideurGlissement()
        _ = decideur.survoler(deux, a: t0)
        let suivante = decideur.survoler(trois, a: a(0.1))
        XCTAssertEqual(suivante.echeance, a(0.35), "le délai repart sur la nouvelle pastille")
        XCTAssertNil(decideur.echeance(a: a(0.25)).basculer, "la pastille 2 n'est plus sous la souris")
        _ = decideur.survoler(nil, a: a(0.2))
        XCTAssertNil(decideur.surlignee)
        XCTAssertNil(decideur.echeance(a: a(0.5)).basculer, "sortie avant le délai")
        XCTAssertTrue(decideur.enCours, "le glissement continue, bouton enfoncé")
    }

    func testMouvementsSurLaMemePastille_leDelaiNeRepartPas() {
        var decideur = DecideurGlissement()
        _ = decideur.survoler(deux, a: t0)
        _ = decideur.survoler(deux, a: a(0.1))
        // Son rang change (pastilles redisposées) : c'est toujours elle.
        let deplacee = DecideurGlissement.Cible(ecran: "A", index: 0, bureau: 2)
        XCTAssertNil(decideur.survoler(deplacee, a: a(0.2)).basculer)
        XCTAssertEqual(decideur.survoler(deplacee, a: a(0.26)).basculer, deplacee, "une étape après le délai suffit")
    }

    func testUneSeuleBasculeParPastille_puisUneAutre() {
        var decideur = DecideurGlissement()
        _ = decideur.survoler(deux, a: t0)
        XCTAssertEqual(decideur.echeance(a: a(0.3)).basculer, deux)
        XCTAssertEqual(decideur.survoler(deux, a: a(0.6)), .rien, "déjà basculé")
        XCTAssertEqual(decideur.echeance(a: a(1)), .rien)
        _ = decideur.survoler(trois, a: a(1))
        XCTAssertEqual(decideur.echeance(a: a(1.25)).basculer, trois)
        _ = decideur.survoler(deux, a: a(1.5))
        XCTAssertEqual(decideur.echeance(a: a(1.75)).basculer, deux, "retour vers la première")
    }

    func testRessortieSansRelachement_pasDeRetour() {
        var decideur = DecideurGlissement()
        _ = decideur.survoler(deux, a: t0)
        _ = decideur.echeance(a: a(0.3))
        XCTAssertEqual(decideur.survoler(nil, a: a(0.5)), .rien, "aucune bascule vers le bureau de départ")
        XCTAssertEqual(decideur.basculee, deux)
    }

    func testAutreEcran_autrePastille() {
        var decideur = DecideurGlissement()
        let surB = DecideurGlissement.Cible(ecran: "B", index: 1, bureau: 2)
        _ = decideur.survoler(deux, a: t0)
        XCTAssertEqual(
            decideur.survoler(surB, a: a(0.2)).echeance,
            a(0.45),
            "même bureau sur un autre écran : autre pastille"
        )
    }

    func testTerminer_toutEstOublie() {
        var decideur = DecideurGlissement(delai: 0.4)
        _ = decideur.survoler(deux, a: t0)
        decideur.terminer()
        XCTAssertFalse(decideur.enCours)
        XCTAssertNil(decideur.surlignee)
        XCTAssertEqual(decideur.echeance(a: a(1)), .rien)
        XCTAssertEqual(decideur.delai, 0.4)
    }

    func testBordHaut_demiSeconde_plusBas_unQuart() {
        var decideur = DecideurGlissement()
        XCTAssertEqual(decideur.survoler(deux, bordHaut: true, a: t0).echeance, a(0.5))
        XCTAssertNil(decideur.echeance(a: a(0.3)).basculer, "le temps de relâcher pour Rectangle")
        // Descendue dans la bande sur la même pastille : le délai ordinaire, compté depuis l'entrée.
        XCTAssertEqual(decideur.survoler(deux, bordHaut: false, a: a(0.3)).basculer, deux)
    }

    /// La pastille traversée pour gagner le bord haut entamait le délai du
    /// bord, et 0,35 s tenue au bord suffisait à basculer.
    func testBordHaut_leDelaiPartDeLArriveeAuBord() {
        var decideur = DecideurGlissement()
        XCTAssertEqual(decideur.survoler(deux, a: t0).echeance, a(0.25))
        let auBord = decideur.survoler(deux, bordHaut: true, a: a(0.2))
        XCTAssertNil(auBord.basculer)
        XCTAssertEqual(auBord.echeance, a(0.7), "0,5 s depuis l'arrivée au bord")
        XCTAssertNil(decideur.echeance(a: a(0.25)).basculer, "l'échéance de 0,25 s, déjà prévue, ne bascule pas")
        XCTAssertNil(decideur.survoler(deux, bordHaut: true, a: a(0.55)).basculer, "tenue 0,35 s au bord")
        XCTAssertEqual(decideur.survoler(deux, bordHaut: true, a: a(0.6)).echeance, a(0.7), "le délai ne repart pas")
        XCTAssertEqual(decideur.echeance(a: a(0.7)).basculer, deux)
    }

    func testBordHaut_autrePastilleLeLongDuBord_delaiDepuisLEntree() {
        var decideur = DecideurGlissement()
        _ = decideur.survoler(deux, bordHaut: true, a: t0)
        XCTAssertEqual(decideur.survoler(trois, bordHaut: true, a: a(0.3)).echeance, a(0.8))
        // Ressortie du bord puis retour : le délai du bord repart.
        _ = decideur.survoler(trois, bordHaut: false, a: a(0.4))
        XCTAssertEqual(decideur.survoler(trois, bordHaut: true, a: a(0.45)).echeance, a(0.95))
    }
}
