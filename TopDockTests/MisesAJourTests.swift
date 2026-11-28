import AppKit
import XCTest
@testable import TopDock

/// Mises à jour sans Sparkle : le choix et les recherches demandées sont notés.
@MainActor
final class MisesAJourFactices: GestionMisesAJour {
    var verificationAutomatique: Bool
    var miseAJourEnAttente: String?
    private(set) var recherches = 0

    init(verificationAutomatique: Bool = true) {
        self.verificationAutomatique = verificationAutomatique
    }

    func rechercher() {
        recherches += 1
    }
}

/// Mises à jour : rien tant que Sparkle n'est pas configuré, menu et réglage branchés sinon.
@MainActor
final class MisesAJourTests: XCTestCase {
    private func modele(_ misesAJour: GestionMisesAJour?) -> ModelePreferences {
        ModelePreferences(
            reglages: .standard,
            ecrans: [],
            lireEtatLancement: { .inactif },
            ouvrirReglagesLancement: {},
            changement: { _ in },
            misesAJour: misesAJour
        )
    }

    func testSansSparkle_niMenuNiReglage() {
        let menu = MenuBarreController(ouvrirPreferences: {}, basculerPause: {}).menu
        XCTAssertFalse(menu.items.contains { $0.title == "Rechercher les mises à jour…" })
        XCTAssertFalse(modele(nil).misesAJourDisponibles)
    }

    func testMenu_rechercheDemandee() throws {
        let misesAJour = MisesAJourFactices()
        let controleur = MenuBarreController(
            ouvrirPreferences: {},
            basculerPause: {},
            rechercherMisesAJour: { misesAJour.rechercher() }
        )
        let element = try XCTUnwrap(controleur.menu.items.first { $0.title == "Rechercher les mises à jour…" })
        let action = try XCTUnwrap(element.action)
        NSApp.sendAction(action, to: element.target, from: element)
        XCTAssertEqual(misesAJour.recherches, 1)
    }

    func testReglage_transmisASparkleEtRelu() {
        let misesAJour = MisesAJourFactices(verificationAutomatique: true)
        let modele = modele(misesAJour)
        XCTAssertTrue(modele.misesAJourDisponibles)
        XCTAssertTrue(modele.verificationAutomatique, "état lu chez Sparkle")

        modele.verificationAutomatique = false
        XCTAssertFalse(misesAJour.verificationAutomatique, "désactivée aussitôt")

        // Changé ailleurs (fenêtre de Sparkle) : relu au retour sur la fenêtre.
        misesAJour.verificationAutomatique = true
        modele.actualiser()
        XCTAssertTrue(modele.verificationAutomatique)

        modele.rechercherMisesAJour()
        XCTAssertEqual(misesAJour.recherches, 1)
    }

    func testSparkleConfigure_seulementAvecAdresseEtCle() {
        XCTAssertNil(MisesAJourSparkle(bundle: Bundle(for: Self.self)), "paquet des tests : ni adresse ni clé")
    }

    // MARK: Rappels discrets

    func testRappels_sansFocusUneVersionAttendDansLeMenu() {
        let rappels = RappelsMisesAJour()
        XCTAssertFalse(rappels.sparkleAffiche(auPremierPlan: false), "pas de fenêtre qui vole le focus")
        XCTAssertTrue(rappels.sparkleAffiche(auPremierPlan: true))
        rappels.annoncee("0.2.0", parSparkle: false)
        XCTAssertEqual(rappels.enAttente, "0.2.0")
        rappels.oubliee()
        XCTAssertNil(rappels.enAttente, "vue par l'utilisateur")
        rappels.annoncee("0.2.0", parSparkle: true)
        XCTAssertNil(rappels.enAttente, "Sparkle l'affiche lui-même : pas de rappel")
    }

    func testMenu_versionEnAttenteAnnoncee() throws {
        let misesAJour = MisesAJourFactices()
        let controleur = MenuBarreController(
            ouvrirPreferences: {},
            basculerPause: {},
            rechercherMisesAJour: { misesAJour.rechercher() }
        )
        controleur.miseAJourEnAttente = { misesAJour.miseAJourEnAttente }
        let menu = controleur.menu
        controleur.menuNeedsUpdate(menu)
        XCTAssertTrue(menu.items.contains { $0.title == "Rechercher les mises à jour…" })

        misesAJour.miseAJourEnAttente = "0.2.0"
        controleur.menuNeedsUpdate(menu)
        let element = try XCTUnwrap(menu.items.first { $0.title == "Installer Top Dock 0.2.0…" })
        XCTAssertNotNil(element.image, "repère visible dans le menu")
        try NSApp.sendAction(XCTUnwrap(element.action), to: element.target, from: element)
        XCTAssertEqual(misesAJour.recherches, 1, "Sparkle montre la mise à jour en attente")

        misesAJour.miseAJourEnAttente = nil
        controleur.menuNeedsUpdate(menu)
        XCTAssertTrue(menu.items.contains { $0.title == "Rechercher les mises à jour…" })
    }
}
