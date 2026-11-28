import AppKit
import XCTest
@testable import TopDock

/// Service Apparence : observations idempotentes, accessibilité gardée en cache.
@MainActor
final class ApparenceTests: XCTestCase {
    /// Réglages d'accessibilité lus par le service.
    private final class Lecture {
        var valeur = AccessibiliteAffichage.standard
    }

    func testDemarrer_deuxFois_uneSeulePublicationParChangement() {
        let evenements = Evenements()
        var publications = 0
        evenements.abonner {
            if $0 == .apparence {
                publications += 1
            }
        }
        let apparence = Apparence(evenements: evenements)
        apparence.demarrer()
        apparence.demarrer()
        defer { apparence.arreter() }
        let precedente = NSApp.appearance
        defer { NSApp.appearance = precedente }
        let sombre = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        NSApp.appearance = NSAppearance(named: sombre ? .aqua : .darkAqua)
        XCTAssertEqual(publications, 1, "une seule observation malgré deux démarrages")
    }

    /// « Réduire les animations » coché : `.apparence` est publié tout de suite.
    func testReduireLesAnimations_publieApparence() {
        let evenements = Evenements()
        var publications = 0
        evenements.abonner {
            if $0 == .apparence {
                publications += 1
            }
        }
        let lu = Lecture()
        let apparence = Apparence(evenements: evenements, lire: { lu.valeur })
        lu.valeur.animationsReduites = true
        apparence.accessibiliteChangee()
        XCTAssertEqual(publications, 1)
        XCTAssertTrue(apparence.accessibilite.animationsReduites)
        XCTAssertFalse(apparence.accessibilite.opaque, "le fond ne change pas pour autant")
    }

    func testAccessibilite_notificationSansChangement_neRepubliePas() {
        let evenements = Evenements()
        var publications = 0
        evenements.abonner {
            if $0 == .apparence {
                publications += 1
            }
        }
        // Sans `demarrer` : seule la relecture de l'accessibilité est essayée (AppKit peut aussi
        // signaler un changement d'apparence sur cette notification).
        let apparence = Apparence(evenements: evenements)
        apparence.accessibiliteChangee()
        XCTAssertEqual(publications, 0, "réglages relus, inchangés : rien à redessiner")
        XCTAssertEqual(apparence.couleurs.accessibilite, apparence.accessibilite)
    }

    // MARK: - Bulle de la loupe

    func testCouleursBulle_contrasteEtTransparence() {
        let normale = CouleursBulle(sombre: true, accessibilite: .standard)
        XCTAssertNil(normale.bordure)
        XCTAssertLessThan(normale.fond.alpha, 1)
        let opaque = CouleursBulle(sombre: false, accessibilite: AccessibiliteAffichage(transparenceReduite: true))
        XCTAssertEqual(opaque.fond.alpha, 1)
        XCTAssertNil(opaque.bordure)
        let contraste = CouleursBulle(sombre: false, accessibilite: AccessibiliteAffichage(contrasteAugmente: true))
        XCTAssertEqual(contraste.fond.alpha, 1)
        XCTAssertNotNil(contraste.bordure)
    }

    /// L'accessibilité change : la bulle de la loupe est recolorée sans attendre un nouveau titre.
    func testBulleDeLaLoupe_recoloreeQuandLAccessibiliteChange() throws {
        let mt = Montage()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        vue.colorerBulle()
        XCTAssertEqual(vue.bulle.borderWidth, 0)
        let contraste = AccessibiliteAffichage(contrasteAugmente: true)
        mt.apparence.couleurs = Couleurs.palette(sombre: true, accessibilite: contraste)
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(vue.bulle.borderWidth, 1)
    }

    /// La bulle s'adapte à son texte, dans chaque langue, avec ou sans bouton ; seul l'écran la limite.
    func testBulleMessage_largeurAdapteeAuTexte() {
        let mt = Montage()
        let bulle = mt.barres.outilsBureaux.bulle
        addTeardownBlock { @MainActor in bulle.retirer() }
        let barre = NSRect(x: 800, y: 1400, width: 600, height: 40)
        let ecran = NSRect(x: 0, y: 0, width: 2560, height: 1440)
        let messages = [
            "Bord retenu pour toutes les apps",
            "Bord retenu pour Safari",
            "Rand für alle Apps gespeichert",
            "Borde conservado para todas las apps",
            String(repeating: "Rand für eine App mit sehr langem Namen gespeichert ", count: 2),
        ]
        for texte in messages {
            for reglages in [false, true] {
                bulle.montrer(Signalement(ecran: "A", texte: texte, reglages: reglages), sous: barre, dans: ecran)
                XCTAssertFalse(bulle.texteCoupe, "texte coupé : \(texte)")
            }
        }
        // Plus long que l'écran : la bulle s'arrête à ses marges.
        let etroit = NSRect(x: 0, y: 0, width: 300, height: 800)
        bulle.montrer(Signalement(ecran: "A", texte: messages[4], reglages: false), sous: barre, dans: etroit)
        XCTAssertEqual(bulle.largeur, 300 - 2 * BulleMessage.margeEcran)
    }

    /// La bulle des messages suit « Réduire la transparence » et « Augmenter le contraste ».
    func testBulleMessage_fondOpaqueAvecLAccessibilite() {
        let mt = Montage()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        let reglee = AccessibiliteAffichage(contrasteAugmente: true)
        mt.apparence.couleurs = Couleurs.palette(sombre: true, accessibilite: reglee)
        mt.barres.montrerBulle(Signalement(ecran: "A", texte: "Essai", reglages: false))
        XCTAssertEqual(mt.barres.outilsBureaux.bulle.accessibilite, reglee)
        XCTAssertEqual(mt.barres.outilsBureaux.bulle.bordure, 1, "bordure en contraste élevé")
        // Couleur résolue dans l'apparence de la bulle : blanche sur sombre, noire sur clair.
        let bulle = mt.barres.outilsBureaux.bulle
        bulle.choisirApparence(NSAppearance(named: .darkAqua))
        bulle.accessibilite = reglee
        let sombre = bulle.couleurBordure
            .flatMap { NSColor(cgColor: $0)?.usingColorSpace(.genericGray)?.whiteComponent }
        bulle.choisirApparence(NSAppearance(named: .aqua))
        bulle.accessibilite = reglee
        let claire = bulle.couleurBordure
            .flatMap { NSColor(cgColor: $0)?.usingColorSpace(.genericGray)?.whiteComponent }
        XCTAssertGreaterThan(sombre ?? 0, 0.5)
        XCTAssertLessThan(claire ?? 1, 0.5)
        // L'accessibilité change pendant que la bulle est là : elle suit `.apparence`.
        mt.apparence.couleurs = Couleurs.palette(sombre: true)
        mt.barres.apparenceChangee()
        XCTAssertEqual(mt.barres.outilsBureaux.bulle.accessibilite, .standard)
        XCTAssertEqual(mt.barres.outilsBureaux.bulle.bordure, 0)
        mt.barres.outilsBureaux.bulle.retirer()
    }
}
