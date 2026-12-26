import AppKit
import XCTest
@testable import TopDock

/// Écoute des mouvements de la souris : fermée tant qu'un menu de l'app est ouvert, rouverte à sa fermeture.
@MainActor
final class SourisSystemeTests: XCTestCase {
    /// Écoutes ouvertes et fermées, sans macOS.
    @MainActor
    private final class Registre {
        var prochain = 0
        var ouvertes: Set<Int> = []
        var ouvertures = 0

        var moniteurs: SourisSysteme.Moniteurs {
            SourisSysteme.Moniteurs(
                poser: { [self] _ in
                    prochain += 1
                    ouvertures += 1
                    ouvertes.insert(prochain)
                    return prochain
                },
                retirer: { [self] moniteur in
                    guard let numero = moniteur as? Int else { return }
                    ouvertes.remove(numero)
                }
            )
        }
    }

    private let registre = Registre()
    private let centre = NotificationCenter()

    private func souris() -> SourisSysteme {
        SourisSysteme(moniteurs: registre.moniteurs, centre: centre)
    }

    private func ouvrir(_ menu: NSMenu) {
        centre.post(name: NSMenu.didBeginTrackingNotification, object: menu)
    }

    private func fermer(_ menu: NSMenu) {
        centre.post(name: NSMenu.didEndTrackingNotification, object: menu)
    }

    private func menuAvecSousMenu() -> (NSMenu, NSMenu) {
        let parent = NSMenu()
        let sousMenu = NSMenu()
        let element = NSMenuItem(title: "Déplacer vers", action: nil, keyEquivalent: "")
        element.submenu = sousMenu
        parent.addItem(element)
        return (parent, sousMenu)
    }

    func testMenuOuvertFermeLEcouteJusquaSaFermeture() {
        let souris = souris()
        souris.demarrer { _ in }
        XCTAssertEqual(registre.ouvertes.count, 1)

        let menu = NSMenu()
        ouvrir(menu)
        XCTAssertTrue(registre.ouvertes.isEmpty, "le menu doit recevoir lui-même les mouvements de la souris")

        fermer(menu)
        XCTAssertEqual(registre.ouvertes.count, 1)
        XCTAssertEqual(registre.ouvertures, 2)
        withExtendedLifetime(souris) {}
    }

    func testSousMenuFermeNeRouvrePasLEcouteAvantSonParent() {
        let souris = souris()
        souris.demarrer { _ in }
        let (parent, sousMenu) = menuAvecSousMenu()

        ouvrir(parent)
        ouvrir(sousMenu)
        fermer(sousMenu)
        XCTAssertTrue(registre.ouvertes.isEmpty, "le menu parent est toujours ouvert")
        fermer(parent)
        XCTAssertEqual(registre.ouvertes.count, 1)
        withExtendedLifetime(souris) {}
    }

    func testFinDuParentRouvreLEcouteMemeSansLaFinDuSousMenu() {
        let souris = souris()
        souris.demarrer { _ in }
        let (parent, sousMenu) = menuAvecSousMenu()

        ouvrir(parent)
        ouvrir(sousMenu)
        fermer(parent)
        XCTAssertEqual(registre.ouvertes.count, 1)
        withExtendedLifetime(souris) {}
    }

    func testDemarreePendantUnMenuAttendSaFermeture() {
        let souris = souris()
        let menu = NSMenu()
        ouvrir(menu)
        souris.demarrer { _ in }
        XCTAssertTrue(registre.ouvertes.isEmpty)
        fermer(menu)
        XCTAssertEqual(registre.ouvertes.count, 1)
    }

    func testDemarreeDeuxFoisPendantUnMenuNOuvreQuUneEcoute() {
        let souris = souris()
        let menu = NSMenu()
        ouvrir(menu)
        souris.demarrer { _ in }
        souris.demarrer { _ in }
        fermer(menu)
        XCTAssertEqual(registre.ouvertes.count, 1)
        XCTAssertEqual(registre.ouvertures, 1)
    }

    func testArreteePendantUnMenuNeRouvreRienASaFermeture() {
        let souris = souris()
        souris.demarrer { _ in }
        let menu = NSMenu()
        ouvrir(menu)
        souris.arreter()
        fermer(menu)
        XCTAssertTrue(registre.ouvertes.isEmpty)
        XCTAssertEqual(registre.ouvertures, 1)
    }

    func testFinSansDebutNeDoublePasLEcoute() {
        let souris = souris()
        souris.demarrer { _ in }
        fermer(NSMenu())
        XCTAssertEqual(registre.ouvertes.count, 1)
        XCTAssertEqual(registre.ouvertures, 1)
    }

    func testLiberationFermeLEcouteEtNEcoutePlusLesMenus() {
        var souris: SourisSysteme? = souris()
        souris?.demarrer { _ in }
        souris = nil
        XCTAssertTrue(registre.ouvertes.isEmpty)

        let menu = NSMenu()
        ouvrir(menu)
        fermer(menu)
        XCTAssertEqual(registre.ouvertures, 1, "plus rien n'est rouvert après la libération")
    }

    func testMenuOuvertSansSourisDemarreeNOuvreRien() {
        withExtendedLifetime(souris()) {
            let menu = NSMenu()
            ouvrir(menu)
            fermer(menu)
        }
        XCTAssertEqual(registre.ouvertures, 0)
    }
}

/// Positions rendues au fil principal par l'écoute de macOS : une seule à la fois, la plus récente.
@MainActor
final class EcouteSourisTests: XCTestCase {
    private final class Recues {
        var points: [CGPoint] = []
    }

    /// Laisse passer ce qui attend sur la file principale.
    private func viderFilePrincipale() {
        let attente = expectation(description: "file principale")
        DispatchQueue.main.async { attente.fulfill() }
        wait(for: [attente], timeout: 1)
    }

    func testPositionsRapprocheesLivreesUneFoisLaPlusRecente() {
        let recues = Recues()
        let ecoute = EcouteSouris { recues.points.append($0) }
        ecoute.recevoir(.mouseMoved, CGPoint(x: 1, y: 1))
        ecoute.recevoir(.mouseMoved, CGPoint(x: 2, y: 2))
        ecoute.recevoir(.mouseMoved, CGPoint(x: 3, y: 3))
        viderFilePrincipale()
        XCTAssertEqual(recues.points, [CGPoint(x: 3, y: 3)])

        ecoute.recevoir(.mouseMoved, CGPoint(x: 4, y: 4))
        viderFilePrincipale()
        XCTAssertEqual(recues.points, [CGPoint(x: 3, y: 3), CGPoint(x: 4, y: 4)])
    }

    func testFermeeNeLivrePlusRienMemeEnAttente() {
        let recues = Recues()
        let ecoute = EcouteSouris { recues.points.append($0) }
        ecoute.recevoir(.mouseMoved, CGPoint(x: 1, y: 1))
        ecoute.fermer()
        ecoute.recevoir(.mouseMoved, CGPoint(x: 2, y: 2))
        viderFilePrincipale()
        XCTAssertTrue(recues.points.isEmpty)
    }

    func testAutresEvenementsIgnores() {
        let recues = Recues()
        let ecoute = EcouteSouris { recues.points.append($0) }
        ecoute.recevoir(.tapDisabledByTimeout, CGPoint(x: 1, y: 1))
        ecoute.recevoir(.leftMouseDown, CGPoint(x: 1, y: 1))
        viderFilePrincipale()
        XCTAssertTrue(recues.points.isEmpty)
    }
}

/// Source des mouvements de la souris partagée par l'app : une écoute pour tous les abonnés.
@MainActor
final class SourceSourisTests: XCTestCase {
    /// Écoutes ouvertes par la source, sans tap : les positions leur sont données à la main.
    private final class Ouvertures {
        var taps: [EcouteSouris] = []
        var replis = 0
        var replisRetires = 0
        var tapRefuse = false

        var ouverture: SourceSouris.Ouverture {
            SourceSouris.Ouverture(
                tap: { [self] livrer in
                    guard !tapRefuse else { return nil }
                    let ecoute = EcouteSouris(livrer)
                    taps.append(ecoute)
                    return ecoute
                },
                repli: { [self] _ in
                    replis += 1
                    return [replis]
                },
                retirerRepli: { [self] _ in replisRetires += 1 }
            )
        }
    }

    private final class Recues {
        var points: [String] = []
        /// Abonné que la livraison du premier retire.
        var aRetirer = 0
    }

    private let ouvertures = Ouvertures()

    private func viderFilePrincipale() {
        let attente = expectation(description: "file principale")
        DispatchQueue.main.async { attente.fulfill() }
        wait(for: [attente], timeout: 1)
    }

    func testUneSeuleEcoutePourTousLesAbonnesFermeeApresLeDernier() {
        let source = SourceSouris(ouverture: ouvertures.ouverture)
        let recues = Recues()
        let premier = source.abonner { _ in recues.points.append("focus") }
        let second = source.abonner { _ in recues.points.append("zones") }
        XCTAssertEqual(ouvertures.taps.count, 1)
        XCTAssertEqual(source.mode, .tap)

        ouvertures.taps[0].recevoir(.mouseMoved, CGPoint(x: 1, y: 1))
        viderFilePrincipale()
        XCTAssertEqual(recues.points, ["focus", "zones"], "chaque abonné, dans l'ordre de son abonnement")

        source.desabonner(premier)
        XCTAssertEqual(source.mode, .tap)
        source.desabonner(second)
        XCTAssertEqual(source.mode, .fermee)
        ouvertures.taps[0].recevoir(.mouseMoved, CGPoint(x: 2, y: 2))
        viderFilePrincipale()
        XCTAssertEqual(recues.points, ["focus", "zones"], "l'écoute fermée ne livre plus rien")

        _ = source.abonner { _ in }
        XCTAssertEqual(ouvertures.taps.count, 2, "rouverte au premier abonné suivant")
    }

    func testDesabonnePendantLaLivraisonNeRecoitPlusRien() {
        let source = SourceSouris(ouverture: ouvertures.ouverture)
        let recues = Recues()
        _ = source.abonner { _ in
            recues.points.append("loupe")
            source.desabonner(recues.aRetirer)
        }
        recues.aRetirer = source.abonner { _ in recues.points.append("passage") }

        ouvertures.taps[0].recevoir(.mouseMoved, CGPoint(x: 1, y: 1))
        viderFilePrincipale()
        XCTAssertEqual(recues.points, ["loupe"])
    }

    func testTapRefuseRepliSurLesMoniteursDAppKitNoteAuJournal() {
        ouvertures.tapRefuse = true
        let source = SourceSouris(ouverture: ouvertures.ouverture)
        var notes: [String] = []
        source.noter = { notes.append($0) }
        let numero = source.abonner { _ in }
        XCTAssertEqual(source.mode, .repli)
        XCTAssertEqual(ouvertures.replis, 1)
        XCTAssertEqual(notes.count, 1)
        XCTAssertEqual(source.ligneDiagnostic, "Écoute de la souris : repli AppKit (tap refusé), 1 abonnés")

        source.desabonner(numero)
        XCTAssertEqual(ouvertures.replisRetires, 1)
        XCTAssertEqual(source.ligneDiagnostic, "Écoute de la souris : fermée, 0 abonnés")
    }

    func testSourisSystemeSAbonneEtSeDesabonnePendantUnMenu() {
        let source = SourceSouris(ouverture: ouvertures.ouverture)
        let centre = NotificationCenter()
        let souris = SourisSysteme(moniteurs: .abonnement(source), centre: centre)
        souris.demarrer { _ in }
        XCTAssertEqual(source.mode, .tap)

        let menu = NSMenu()
        centre.post(name: NSMenu.didBeginTrackingNotification, object: menu)
        XCTAssertEqual(source.mode, .fermee)
        centre.post(name: NSMenu.didEndTrackingNotification, object: menu)
        XCTAssertEqual(source.mode, .tap)
        souris.arreter()
        XCTAssertEqual(source.mode, .fermee)
    }
}
