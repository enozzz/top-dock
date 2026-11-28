import XCTest
@testable import TopDock

/// Filet du relâchement manqué avec une vraie souris : l'appui réel est avalé par l'interception, si
/// bien que NSEvent dit le bouton relevé pendant tout le geste ; seul l'état HID dit la vérité (essai
/// réel : logo glissé sur une pastille, pause au-dessus, geste oublié, rien ne part).
@MainActor
final class BarresGesteBoutonHIDTests: BancGeste {
    private func ligneGeste(_ mt: Montage) -> String? {
        mt.barres.lignesDiagnostic().first { $0.hasPrefix("Geste (barre) : ") }
    }

    func testHIDEnfonceNSEventReleve_sourisImmobile1s_leGesteResteEtLeLogoEstLache() async throws {
        let mt = monter()
        mt.barres.geste.etatBoutons = { "NSEvent relevé, session relevé, HID enfoncé" }
        bouton = false
        boutonHID = true
        let depart = try logo(mt, "A", f10, bureau: 1)
        let arrivee = vers(depart, dy: 80)
        glisser([depart, vers(depart, dx: 6), arrivee])
        XCTAssertTrue(mt.barres.gesteEnCours)
        // Pause sous la barre (le logo collé au bas de sa pastille) : aucun glissement pendant 1 s.
        await attente.avancer(.seconds(1))
        XCTAssertTrue(mt.barres.gesteEnCours, "HID enfoncé : le geste reste")
        XCTAssertNotNil(mt.barres.geste.fantome)
        relacher(arrivee)
        await finRangement(mt)
        XCTAssertTrue(rangement.demandes.isEmpty, "lâché hors des cibles : le logo revient")
        let ligne = try XCTUnwrap(ligneGeste(mt))
        let contredit = "bouton relevé selon NSEvent mais enfoncé selon HID "
            + "(NSEvent relevé, session relevé, HID enfoncé) : gardé"
        XCTAssertTrue(ligne.contains(contredit), ligne)
        XCTAssertFalse(ligne.contains("oublié"), ligne)
        XCTAssertTrue(ligne.hasSuffix(": dépôt"), ligne)
    }

    func testHIDEnfonce_appuiSeulImmobile1s_puisRelachement_clic() async throws {
        let mt = monter()
        bouton = false
        boutonHID = true
        let point = try pastille(mt, "A", 1)
        XCTAssertTrue(interception.simuler(.appui(.gauche), en: point))
        await attente.avancer(.seconds(1))
        XCTAssertTrue(mt.barres.geste.decideur.attendRelachement, "appui tenu : gardé")
        relacher(point)
        XCTAssertFalse(mt.barres.geste.decideur.attendRelachement)
    }

    func testHIDReleveSurDeuxTours_leGesteEstOublie() async throws {
        let mt = monter()
        mt.barres.geste.etatBoutons = { "NSEvent relevé, session relevé, HID relevé" }
        bouton = false
        boutonHID = true
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dx: 6), vers(depart, dx: 40)])
        await attente.avancer(.milliseconds(600))
        XCTAssertTrue(mt.barres.gesteEnCours)
        // Relâchement manqué (interception coupée) : l'état HID dit relevé.
        boutonHID = false
        await attente.avancer(EtatGeste.periodeFilet)
        XCTAssertTrue(mt.barres.gesteEnCours, "un seul tour relevé : confirmation attendue")
        await attente.avancer(EtatGeste.periodeFilet)
        XCTAssertFalse(mt.barres.gesteEnCours, "deux tours relevé : oublié")
        XCTAssertNil(mt.barres.geste.fantome)
        XCTAssertTrue(rangement.demandes.isEmpty, "rien ne part")
        let ligne = try XCTUnwrap(ligneGeste(mt))
        XCTAssertTrue(
            ligne.hasSuffix(
                "oublié : bouton relevé selon macOS (NSEvent relevé, session relevé, HID relevé), relâchement pas vu"
            ),
            ligne
        )
    }

    /// Un tour relevé isolé (lecture HID passagère) ne compte pas : la confirmation repart de zéro.
    func testHIDReleveUnSeulTour_puisEnfonce_leGesteReste() async throws {
        let mt = monter()
        bouton = false
        boutonHID = true
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dx: 6)])
        await attente.avancer(EtatGeste.periodeFilet * 2)
        boutonHID = false
        await attente.avancer(EtatGeste.periodeFilet)
        boutonHID = true
        await attente.avancer(EtatGeste.periodeFilet)
        boutonHID = false
        await attente.avancer(EtatGeste.periodeFilet)
        XCTAssertTrue(mt.barres.gesteEnCours)
        await attente.avancer(EtatGeste.periodeFilet)
        XCTAssertFalse(mt.barres.gesteEnCours)
    }

    /// Une vraie souris immobile au-dessus de la poubelle, sans aucun glissement : gardé, armée à l'instant
    /// prévu (une seule tâche), puis fermé.
    func testHIDEnfonce_logoTenuImmobileSurLaPoubelle_fenetreFermee() async throws {
        let mt = monter()
        bouton = false
        boutonHID = true
        let depart = try logo(mt, "A", f20, bureau: 2)
        glisser([depart, vers(depart, dy: 6)])
        // Sur la poubelle, le curseur arrêté dessus : elle s'arme (voie rapide).
        let dessous = try cible(mt, .poubelle)
        _ = interception.simuler(.glisse, en: dessous)
        // Plus aucun événement : la tâche d'armement s'en charge à l'instant prévu.
        horloge.date = horloge.date.addingTimeInterval(1)
        await attente.avancer(.seconds(1))
        XCTAssertEqual(mt.barres.geste.fantome?.surLaPoubelle, true)
        XCTAssertEqual(mt.barres.geste.cible, .cible(.poubelle), "armée sans nouveau mouvement")
        relacher(dessous)
        await finRangement(mt)
        XCTAssertEqual(rangement.demandes, [.fermer([f20], bureau: 2, ecran: "A", retour: 1)])
    }

    /// État HID resté enfoncé à tort (relâchement perdu, interception coupée) : un appui réel ailleurs
    /// prouve le relâchement et oublie le geste au lieu de le garder sans fin.
    func testHIDResteEnfonce_appuiReelAilleurs_leGesteEstOublie() async throws {
        let mt = monter()
        bouton = false
        boutonHID = true
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dx: 6), vers(depart, dx: 40)])
        await attente.avancer(.seconds(1))
        XCTAssertTrue(mt.barres.gesteEnCours, "HID enfoncé : gardé")
        echap.appuiReel()
        XCTAssertFalse(mt.barres.gesteEnCours)
        XCTAssertNil(mt.barres.geste.fantome)
        XCTAssertTrue(rangement.demandes.isEmpty, "rien ne part")
        let ligne = try XCTUnwrap(ligneGeste(mt))
        XCTAssertTrue(ligne.hasSuffix("oublié : appui ailleurs : le relâchement précédent a eu lieu"), ligne)
    }
}
