import XCTest
@testable import TopDock

/// Glissements d'un appui avalé : avalés et rendus avec le relâchement ; les autres passent.
final class InterceptionGesteTests: XCTestCase {
    private let zones = ZonesClic(cadres: [CGRect(x: 0, y: 0, width: 100, height: 24)], fenetres: [42])

    private final class Recus: @unchecked Sendable {
        private let verrou = NSLock()
        private var _clics: [ClicIntercepte] = []
        var clics: [ClicIntercepte] {
            verrou.withLock { _clics }
        }

        func ajouter(_ clic: ClicIntercepte) {
            verrou.withLock { _clics.append(clic) }
        }
    }

    func testEvenementGlisse() {
        XCTAssertEqual(EvenementClic(.leftMouseDragged), .glisse)
        XCTAssertNil(EvenementClic(.rightMouseDragged))
    }

    func testGlissementDUnAppuiAvale_avaleEtRendu() {
        let recus = Recus()
        let etat = EtatInterception { recus.ajouter($0) }
        etat.zones = zones
        XCTAssertTrue(etat.traiter(.leftMouseDown, en: CGPoint(x: 10, y: 5), fenetre: 42))
        // La souris sort de la zone : le glissement reste avalé (aucune app ne le voit sans appui).
        XCTAssertTrue(etat.traiter(.leftMouseDragged, en: CGPoint(x: 300, y: 200), fenetre: 7))
        XCTAssertTrue(etat.traiter(.leftMouseUp, en: CGPoint(x: 300, y: 200), fenetre: 7))
        XCTAssertEqual(recus.clics.map(\.phase), [.appui, .glisse, .relache])
        XCTAssertEqual(recus.clics.last?.point, CGPoint(x: 300, y: 200))
    }

    func testGlissementSansAppuiAvale_laissePasser() {
        let recus = Recus()
        let etat = EtatInterception(
            decrire: { _, _, _ in .autre("Finder, couche 0") },
            rappel: { recus.ajouter($0) }
        )
        etat.zones = zones
        // Glissement d'une fenêtre ailleurs (sélection de texte, fenêtre tenue) : jamais touché.
        XCTAssertFalse(etat.traiter(.leftMouseDragged, en: CGPoint(x: 10, y: 5), fenetre: 42))
        XCTAssertFalse(etat.traiter(.leftMouseDown, en: CGPoint(x: 10, y: 5), fenetre: 7), "autre fenêtre")
        XCTAssertFalse(etat.traiter(.leftMouseDragged, en: CGPoint(x: 10, y: 5), fenetre: 7))
        XCTAssertFalse(etat.traiter(.leftMouseUp, en: CGPoint(x: 10, y: 5), fenetre: 7))
        XCTAssertTrue(recus.clics.isEmpty)
    }

    func testRelachementManque_leGlissementSuivantPasse() {
        var filtre = FiltreClics()
        filtre.zones = zones
        XCTAssertTrue(filtre.avaler(.appui(.gauche), en: CGPoint(x: 10, y: 5), fenetre: 42) { _ in .notre })
        // Menu ouvert, barres cachées : plus de zone, plus rien d'attendu.
        filtre.zones = .aucune
        XCTAssertFalse(filtre.avaler(.glisse, en: CGPoint(x: 10, y: 5), fenetre: 42) { _ in .notre })
    }

    func testFileClics_seulLeDernierGlissementCompte() {
        let file = FileClics()
        let appui = ClicIntercepte(bouton: .gauche, point: .zero)
        XCTAssertTrue(file.ajouter(appui), "premier envoi à prévoir")
        XCTAssertFalse(file.ajouter(ClicIntercepte(bouton: .gauche, point: CGPoint(x: 1, y: 0), phase: .glisse)))
        XCTAssertFalse(file.ajouter(ClicIntercepte(bouton: .gauche, point: CGPoint(x: 2, y: 0), phase: .glisse)))
        XCTAssertFalse(file.ajouter(ClicIntercepte(bouton: .gauche, point: CGPoint(x: 3, y: 0), phase: .relache)))
        XCTAssertEqual(file.vider(), [
            appui,
            ClicIntercepte(bouton: .gauche, point: CGPoint(x: 2, y: 0), phase: .glisse),
            ClicIntercepte(bouton: .gauche, point: CGPoint(x: 3, y: 0), phase: .relache),
        ])
        XCTAssertTrue(file.ajouter(appui), "file vidée : un nouvel envoi")
    }
}
