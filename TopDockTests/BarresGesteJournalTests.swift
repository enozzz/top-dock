import XCTest
@testable import TopDock

/// Ligne « Geste (barre) » de `--diagnostic`, et filet d'un relâchement manqué quand macOS dit le bouton
/// relevé alors que les glissements arrivent (événements imités avalés).
@MainActor
final class BarresGesteJournalTests: BancGeste {
    private func ligneGeste(_ mt: Montage) -> String? {
        mt.barres.lignesDiagnostic().first { $0.hasPrefix("Geste (barre) : ") }
    }

    func testAucunAppui() {
        let mt = monter()
        XCTAssertEqual(ligneGeste(mt), "Geste (barre) : aucun appui gauche avalé depuis le lancement")
    }

    func testBoutonDitReleveMaisGlissementsRecus_leLogoEstLache() async throws {
        let mt = monter()
        mt.barres.geste.etatBoutons = { "NSEvent relevé" }
        bouton = false
        let depart = try logo(mt, "A", f10, bureau: 1)
        let arrivee = vers(depart, dy: 80)
        XCTAssertTrue(interception.simuler(.appui(.gauche), en: depart))
        horloge.date = horloge.date.addingTimeInterval(0.5)
        // Un glissement par tour du filet, comme un glissement de 400 ms à 60 Hz.
        for point in [vers(depart, dx: 2), vers(depart, dx: 6), vers(depart, dx: 60), arrivee] {
            await attente.avancer(EtatGeste.periodeFilet)
            _ = interception.simuler(.glisse, en: point)
            XCTAssertTrue(mt.barres.geste.decideur.attendRelachement, "geste gardé")
        }
        XCTAssertTrue(mt.barres.gesteEnCours)
        relacher(arrivee)
        await finRangement(mt)
        XCTAssertTrue(rangement.demandes.isEmpty, "lâché hors des cibles : le logo revient")
        let ligne = try XCTUnwrap(ligneGeste(mt))
        XCTAssertTrue(ligne.hasPrefix("Geste (barre) : appui retenu : logo de la fenêtre 10 (bureau 1) en x "), ligne)
        XCTAssertTrue(
            ligne.contains("bouton relevé selon macOS (NSEvent relevé) mais glissements reçus : gardé"),
            ligne
        )
        XCTAssertTrue(ligne.contains("seuil franchi à 6.0 pt"), ligne)
        XCTAssertTrue(ligne.contains("après 4 glissements"), ligne)
        XCTAssertTrue(ligne.hasSuffix(": dépôt"), ligne)
    }

    func testBoutonReleveSansGlissement_oublieAvecSaRaison() async throws {
        let mt = monter()
        mt.barres.geste.etatBoutons = { "NSEvent relevé, session relevé, HID relevé" }
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dx: 8)])
        bouton = false
        await attente.avancer(EtatGeste.periodeFilet)
        XCTAssertTrue(mt.barres.gesteEnCours, "un glissement vient d'arriver : gardé un tour")
        await attente.avancer(EtatGeste.periodeFilet)
        XCTAssertTrue(mt.barres.gesteEnCours, "un seul tour sans preuve : pas encore oublié")
        await attente.avancer(EtatGeste.periodeFilet)
        XCTAssertFalse(mt.barres.gesteEnCours)
        let ligne = try XCTUnwrap(ligneGeste(mt))
        XCTAssertTrue(
            ligne.hasSuffix(
                "oublié : bouton relevé selon macOS (NSEvent relevé, session relevé, HID relevé), relâchement pas vu"
            ),
            ligne
        )
    }

    /// Limite connue : une tenue imitée immobile (aucun glissement, pas d'état HID) est oubliée au
    /// troisième tour.
    func testTenueImiteeImmobile_oublieeApresDeuxPeriodes() async throws {
        let mt = monter()
        bouton = false
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dx: 3), vers(depart, dx: 8)])
        XCTAssertTrue(mt.barres.gesteEnCours)
        await attente.avancer(EtatGeste.periodeFilet)
        XCTAssertTrue(mt.barres.gesteEnCours, "glissements reçus avant ce tour : gardé")
        await attente.avancer(EtatGeste.periodeFilet)
        XCTAssertTrue(mt.barres.gesteEnCours, "un tour sans preuve : confirmation attendue")
        await attente.avancer(EtatGeste.periodeFilet)
        XCTAssertFalse(mt.barres.gesteEnCours, "deux tours sans preuve : oublié")
        XCTAssertNil(mt.barres.geste.fantome)
    }

    func testBoutonReleveApresLAppuiSeul_appuiRecuPasGlissements() async throws {
        let mt = monter()
        mt.barres.geste.etatBoutons = { "NSEvent relevé" }
        bouton = false
        _ = try interception.simuler(.appui(.gauche), en: pastille(mt, "A", 1))
        await attente.avancer(EtatGeste.periodeFilet)
        XCTAssertTrue(mt.barres.geste.decideur.attendRelachement)
        var ligne = try XCTUnwrap(ligneGeste(mt))
        XCTAssertTrue(ligne.hasSuffix("bouton relevé selon macOS (NSEvent relevé), appui reçu : gardé"), ligne)
        XCTAssertFalse(ligne.contains("glissements reçus"), ligne)
        await attente.avancer(EtatGeste.periodeFilet)
        XCTAssertTrue(mt.barres.geste.decideur.attendRelachement, "confirmation attendue")
        await attente.avancer(EtatGeste.periodeFilet)
        XCTAssertFalse(mt.barres.geste.decideur.attendRelachement)
        ligne = try XCTUnwrap(ligneGeste(mt))
        XCTAssertTrue(ligne.hasSuffix("oublié : bouton relevé selon macOS (NSEvent relevé), relâchement pas vu"), ligne)
    }

    func testEchapPendantLeGlissementDUnLogo() throws {
        let mt = monter()
        let depart = try logo(mt, "A", f10, bureau: 1)
        let arrivee = vers(depart, dx: 40)
        glisser([depart, vers(depart, dx: 8), arrivee])
        echap.appuyer()
        relacher(arrivee)
        let ligne = try XCTUnwrap(ligneGeste(mt))
        XCTAssertTrue(ligne.hasPrefix("Geste (barre) : appui retenu : logo de la fenêtre 10 (bureau 1) en x "), ligne)
        XCTAssertTrue(ligne.contains("seuil franchi à 8.0 pt → Échap : glissement annulé → relâché en x "), ligne)
        XCTAssertTrue(ligne.hasSuffix(": rien (annulé)"), ligne)
    }

    /// Une pastille bougée ne se glisse pas : le journal le dit au relâchement.
    func testPastilleBougee_relachementNote() throws {
        let mt = monter()
        let depart = try pastille(mt, "A", 0)
        glisser([depart, vers(depart, dx: 8)])
        relacher(vers(depart, dx: 8))
        let ligne = try XCTUnwrap(ligneGeste(mt))
        XCTAssertTrue(ligne.hasSuffix(": pastille bougée (clic si relâchée sur elle-même)"), ligne)
    }

    func testClicSimple() throws {
        let mt = monter()
        let point = try pastille(mt, "A", 1)
        _ = interception.simuler(.appui(.gauche), en: point)
        relacher(point)
        let ligne = try XCTUnwrap(ligneGeste(mt))
        XCTAssertTrue(ligne.contains("après 0 glissements (0.0 pt au plus) : clic"), ligne)
    }

    func testReglageCoupe_appuiPasRetenu() throws {
        let mt = monter()
        var reglages = mt.barres.reglages
        reglages.glisserDeposer = false
        mt.barres.reglages = reglages
        let point = try pastille(mt, "A", 1)
        _ = interception.simuler(.appui(.gauche), en: point)
        let ligne = try XCTUnwrap(ligneGeste(mt))
        XCTAssertTrue(ligne.hasSuffix("pas retenu : réglage coupé"), ligne)
    }

    func testNouvelAppuiSansRelachement_oublieAvecSaRaison() throws {
        let mt = monter()
        let point = try pastille(mt, "A", 1)
        _ = interception.simuler(.appui(.gauche), en: point)
        _ = interception.simuler(.appui(.gauche), en: point)
        let ligne = try XCTUnwrap(ligneGeste(mt))
        XCTAssertTrue(ligne.hasPrefix("Geste (barre) : appui retenu : pastille du bureau 2"), ligne)
        XCTAssertTrue(ligne.hasSuffix(" → appui précédent oublié : son relâchement n'a pas été vu"), ligne)
    }
}
