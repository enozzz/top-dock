import AppKit
import SwiftUI
import XCTest
@testable import TopDock

/// Taille des fenêtres SwiftUI (Réglages, autorisations) : tout leur contenu doit être accessible.
@MainActor
final class FenetresPreferencesTests: XCTestCase {
    private func modele() -> ModelePreferences {
        ModelePreferences(
            reglages: .standard,
            ecrans: [EcranNomme(id: "A", nom: "Écran intégré"), EcranNomme(id: "B", nom: "Écran externe")],
            lireEtatLancement: { .inactif },
            ouvrirReglagesLancement: {},
            changement: { _ in }
        )
    }

    /// Sans cadre gardé : les tests n'écrivent rien dans les préférences de l'app.
    private func reglages() throws -> NSWindow {
        try XCTUnwrap(PreferencesWindowController(modele: modele(), nomSauvegarde: nil).window)
    }

    func testReglages_contenuPlusHautQueLaBarreDeTitre() throws {
        _ = try ecranOuSaut()
        let fenetre = try reglages()
        let contenu = try XCTUnwrap(fenetre.contentView)
        XCTAssertGreaterThan(contenu.frame.height, 300, "dès la création")
        contenu.layoutSubtreeIfNeeded()
        fenetre.layoutIfNeeded()
        XCTAssertGreaterThan(contenu.frame.height, 300, "le formulaire, pas seulement la barre de titre")
        XCTAssertEqual(fenetre.title, "Préférences de Top Dock")
    }

    func testReglages_largeurFixeHauteurReglable() throws {
        let fenetre = try reglages()
        XCTAssertTrue(fenetre.styleMask.contains(.resizable))
        XCTAssertFalse(fenetre.styleMask.contains(.miniaturizable))
        XCTAssertEqual(fenetre.contentMinSize.width, PreferencesWindowController.largeur)
        XCTAssertEqual(fenetre.contentMaxSize.width, PreferencesWindowController.largeur, "largeur fixe")
        XCTAssertGreaterThan(fenetre.contentMaxSize.height, 2000, "hauteur libre")
        XCTAssertEqual(fenetre.contentMinSize.height, PreferencesWindowController.hauteurMinimale)
        XCTAssertEqual(fenetre.contentRect(forFrameRect: fenetre.frame).width, PreferencesWindowController.largeur)
    }

    /// Une fois affichée (SwiftUI a calculé ses tailles), la fenêtre garde sa hauteur.
    func testReglages_garderSaTailleUneFoisAffichee() throws {
        _ = try ecranOuSaut()
        let fenetre = try reglages()
        let avant = fenetre.frame.size
        fenetre.orderFront(nil)
        defer { fenetre.close() }
        let affichee = expectation(description: "fenêtre affichée et mise en page")
        attendre(affichee) { fenetre.isVisible && fenetre.contentView?.needsLayout == false }
        wait(for: [affichee], timeout: 2)
        XCTAssertEqual(fenetre.frame.height, avant.height, accuracy: 1)
        XCTAssertGreaterThan(fenetre.contentView?.frame.height ?? 0, 300)
    }

    func testReglages_tientDansLEcran() throws {
        let visible = try ecranOuSaut().visibleFrame
        XCTAssertLessThanOrEqual(try reglages().frame.height, visible.height)
    }

    func testHauteurInitiale_reduiteSurUnPetitEcranSansPasserSousLeMinimum() throws {
        let fenetre = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
            styleMask: [.titled],
            backing: .buffered,
            defer: true
        )
        XCTAssertEqual(FenetreSwiftUI.hauteurInitiale(680, minimum: 320, ecran: nil, fenetre: fenetre), 680)
        let ecran = try ecranOuSaut()
        let hauteur = FenetreSwiftUI.hauteurInitiale(100_000, minimum: 320, ecran: ecran, fenetre: fenetre)
        XCTAssertLessThan(hauteur, ecran.visibleFrame.height)
        XCTAssertGreaterThanOrEqual(hauteur, 320)
    }

    func testAutorisations_contenuPlusHautQueLaBarreDeTitre() throws {
        let vue = AutorisationsVue(
            accordee: { _ in false },
            demander: { _ in },
            fermer: {},
            ecranAccordeAuLancement: false,
            relancer: {},
            afficherAuDemarrage: true,
            changerAffichageAuDemarrage: { _ in }
        )
        // Comme `Coordinateur.ouvrirAutorisations` : taille connue dès la création, avant `center()`.
        let fenetre = FenetreSwiftUI.creer(vue, titre: "Autorisations", taille: .ajustee(largeur: 520))
        let contenu = try XCTUnwrap(fenetre.contentView)
        XCTAssertGreaterThan(contenu.frame.height, 200, "taille calculée sans attendre un tour de boucle")
        XCTAssertEqual(contenu.frame.width, 520, accuracy: 1)
        XCTAssertFalse(fenetre.styleMask.contains(.resizable))
    }

    func testCurseurs_valeursLuesParVoiceOver() {
        XCTAssertEqual(FormatValeur.points.voix(120), "120 points")
        XCTAssertEqual(FormatValeur.points.texte(120), "120 pt")
        XCTAssertEqual(FormatValeur.fois.voix(1.5), "1,5 fois")
        XCTAssertEqual(FormatValeur.pourcentage.voix(0.82), "82 pour cent")
        XCTAssertEqual(FormatValeur.secondes.texte(0.3), "0,3 s")
        XCTAssertEqual(FormatValeur.secondes.texte(0.25), "0,25 s")
        XCTAssertEqual(FormatValeur.secondes.voix(0.3), "0,3 seconde")
        XCTAssertEqual(FormatValeur.secondes.voix(1), "1 seconde")
        XCTAssertEqual(FormatValeur.fois.texte(2), "× 2,0", "les autres formats ne changent pas")
    }

    func testApercusInactifs_raisonEtBoutonDesAutorisations() {
        var ouvertes = 0
        var autorise = false
        let sansEcran = ModelePreferences(
            reglages: .standard,
            ecrans: [],
            lireEtatLancement: { .inactif },
            ouvrirReglagesLancement: {},
            changement: { _ in },
            lireEcranAutorise: { autorise },
            ouvrirAutorisations: { ouvertes += 1 }
        )
        XCTAssertEqual(sansEcran.raisonApercusInactifs, "Inactifs : l'autorisation Enregistrement de l'écran manque.")
        sansEcran.ouvrirAutorisations()
        XCTAssertEqual(ouvertes, 1)
        // Accordée dans les Réglages Système, puis retour sur la fenêtre.
        autorise = true
        sansEcran.actualiser()
        XCTAssertTrue(sansEcran.ecranAutorise)
        XCTAssertNil(sansEcran.raisonApercusInactifs)
        let modele = modele()
        XCTAssertNil(modele.raisonApercusInactifs)
        modele.reglages.logosAffiches = false
        XCTAssertEqual(modele.raisonApercusInactifs, "Inactifs : les icônes des fenêtres sont masquées.")
        modele.reglages.apercus = false
        XCTAssertNil(modele.raisonApercusInactifs, "désactivés : rien à expliquer")
    }

    // MARK: - Outils

    private func ecranOuSaut() throws -> NSScreen {
        guard let ecran = NSScreen.main else { throw XCTSkip("aucun écran") }
        return ecran
    }
}
