import XCTest
@testable import TopDock

@MainActor
final class IndexFenetresTests: XCTestCase {
    func testNeGardeQueLesVraiesFenetresDApp() {
        let petites = CGRect(x: 0, y: 0, width: 79, height: 600)
        let descriptions = [
            Fabrique.description(1),
            Fabrique.description(2, couche: 25),
            Fabrique.description(3, cadre: petites),
            Fabrique.description(4, cadre: CGRect(x: 0, y: 0, width: 800, height: 59)),
            Fabrique.description(5, opacite: 0),
            Fabrique.description(6, cadre: CGRect(x: 0, y: 0, width: 80, height: 60)),
        ]
        XCTAssertEqual(descriptions.filter(\.estFenetreDApp).map(\.id), [1, 6])
    }

    func testLitUneDescriptionCGWindowList() throws {
        let info: [String: Any] = [
            kCGWindowNumber as String: NSNumber(value: 42),
            kCGWindowOwnerPID as String: NSNumber(value: 314),
            kCGWindowLayer as String: NSNumber(value: 0),
            kCGWindowAlpha as String: NSNumber(value: 1.0),
            kCGWindowBounds as String: ["X": 0, "Y": 25, "Width": 1200, "Height": 700] as NSDictionary,
        ]
        let lue = try XCTUnwrap(FenetresCGWindowList.description(info))
        XCTAssertEqual(lue, Fabrique.description(42, pid: 314, cadre: CGRect(x: 0, y: 25, width: 1200, height: 700)))
    }

    func testDescriptionIncompleteIgnoree() {
        XCTAssertNil(FenetresCGWindowList.description([kCGWindowNumber as String: NSNumber(value: 1)]))
    }

    func testRecenceMetLaPlusRecenteAGauche() {
        var recence = Recence()
        let fenetres = [10, 20, 30].map { Fenetre(id: $0, pid: 1, bundle: "app") }
        recence.noter(20)
        recence.noter(10)
        XCTAssertEqual(recence.ordonner(fenetres).map(\.id), [10, 20, 30])
    }

    func testOrdreAfficheAuDemarrage() {
        var recence = Recence()
        recence.noterOrdreAffiche([Fabrique.description(3), Fabrique.description(1), Fabrique.description(2)])
        let fenetres = [1, 2, 3].map { Fenetre(id: $0, pid: 1, bundle: "app") }
        XCTAssertEqual(recence.ordonner(fenetres).map(\.id), [3, 1, 2])
    }

    // MARK: - Service

    private func index(
        espaces: EspacesFactices,
        fenetres: FenetresFactices,
        evenements: Evenements = Evenements()
    ) -> IndexFenetres {
        IndexFenetres(
            espaces: espaces,
            systeme: fenetres,
            evenements: evenements,
            monBundle: "io.github.enozzz.topdock"
        )
    }

    func testLitLesFenetresDeTousLesBureauxMemeNonAffiches() async {
        let espaces = EspacesFactices(
            ecrans: [Fabrique.bureaux("A", [1, 2], actif: 1)],
            fenetres: [1: [10, 11], 2: [20]]
        )
        let fenetres = FenetresFactices()
        fenetres.descriptions = [
            Fabrique.description(10, pid: 100),
            Fabrique.description(11, pid: 101, couche: 3),
            Fabrique.description(20, pid: 200),
        ]
        fenetres.bundles = [100: "com.apple.Safari", 101: "com.apple.dock", 200: "com.apple.Notes"]
        let evenements = Evenements()
        var recus: [Evenement] = []
        evenements.abonner { recus.append($0) }
        let service = index(espaces: espaces, fenetres: fenetres, evenements: evenements)

        service.rafraichir()
        await service.attendreLecture()

        XCTAssertEqual(service.fenetresParBureau[1]?.map(\.bundle), ["com.apple.Safari"])
        XCTAssertEqual(service.fenetresParBureau[2]?.map(\.bundle), ["com.apple.Notes"])
        XCTAssertEqual(recus, [.fenetres])
    }

    func testTopDockEstExcluEtRienNeChangeSansEvenement() async {
        let espaces = EspacesFactices(ecrans: [Fabrique.bureaux("A", [1], actif: 1)], fenetres: [1: [10, 11]])
        let fenetres = FenetresFactices()
        fenetres.descriptions = [Fabrique.description(10, pid: 100), Fabrique.description(11, pid: 101)]
        fenetres.bundles = [100: "io.github.enozzz.topdock", 101: "com.apple.Notes"]
        let evenements = Evenements()
        var recus = 0
        evenements.abonner { _ in recus += 1 }
        let service = index(espaces: espaces, fenetres: fenetres, evenements: evenements)

        service.rafraichir()
        await service.attendreLecture()
        service.rafraichir()
        await service.attendreLecture()

        XCTAssertEqual(service.fenetresParBureau[1]?.map(\.bundle), ["com.apple.Notes"])
        XCTAssertEqual(recus, 1)
    }

    func testLesReglagesDeTopDockOntUnLogo() async {
        let espaces = EspacesFactices(ecrans: [Fabrique.bureaux("A", [1], actif: 1)], fenetres: [1: [10, 11, 12]])
        let fenetres = FenetresFactices()
        fenetres.descriptions = [
            Fabrique.description(10, pid: 100),
            Fabrique.description(11, pid: 100),
            Fabrique.description(12, pid: 101),
        ]
        fenetres.bundles = [100: "io.github.enozzz.topdock", 101: "com.apple.Notes"]
        let service = index(espaces: espaces, fenetres: fenetres)
        service.mesFenetres = { [11] }

        service.rafraichir()
        await service.attendreLecture()

        XCTAssertEqual(service.fenetresParBureau[1]?.map(\.id).sorted(), [11, 12])
    }

    func testSeulesLesVraiesFenetresDeTopDockComptent() {
        let reglages = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 200),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        let panneau = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 200),
            styleMask: [.titled, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        let sansTitre = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 200),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        let cachee = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 200),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        for fenetre in [reglages, panneau, sansTitre, cachee] {
            fenetre.isReleasedWhenClosed = false
        }
        for fenetre in [reglages, panneau, sansTitre] {
            fenetre.orderBack(nil)
        }
        defer {
            for fenetre in [reglages, panneau, sansTitre, cachee] {
                fenetre.orderOut(nil)
            }
        }

        let gardees = IndexFenetres.fenetresDeTopDock([reglages, panneau, sansTitre, cachee])

        XCTAssertEqual(gardees, [CGWindowID(reglages.windowNumber)])
    }

    func testUneSeuleLectureALaFois() async {
        let espaces = EspacesFactices(ecrans: [Fabrique.bureaux("A", [1], actif: 1)], fenetres: [1: [10]])
        let fenetres = FenetresFactices()
        fenetres.descriptions = [Fabrique.description(10, pid: 100)]
        fenetres.bundles = [100: "com.apple.Notes"]
        let service = index(espaces: espaces, fenetres: fenetres)
        service.rafraichir()
        service.rafraichir()
        await service.attendreLecture()
        XCTAssertEqual(service.fenetresParBureau[1]?.count, 1)
    }

    func testArreterPendantUneLecture_rienNEstPublie() async throws {
        let espaces = EspacesFactices(ecrans: [Fabrique.bureaux("A", [1], actif: 1)], fenetres: [1: [10]])
        let fenetres = FenetresFactices()
        fenetres.descriptions = [Fabrique.description(10, pid: 100)]
        fenetres.bundles = [100: "com.apple.Notes"]
        let evenements = Evenements()
        var recus = 0
        evenements.abonner { _ in recus += 1 }
        let service = index(espaces: espaces, fenetres: fenetres, evenements: evenements)
        service.rafraichir()
        service.arreter()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(recus, 0)
        XCTAssertTrue(service.fenetresParBureau.isEmpty)
    }

    func testRafraichissementDemandePendantUneLecture_uneSecondeLecture() async {
        let espaces = EspacesFactices(ecrans: [Fabrique.bureaux("A", [1], actif: 1)], fenetres: [1: [10]])
        let fenetres = FenetresFactices()
        fenetres.descriptions = [Fabrique.description(10, pid: 100)]
        fenetres.bundles = [100: "com.apple.Notes"]
        let service = index(espaces: espaces, fenetres: fenetres)
        service.rafraichir()
        service.rafraichir()
        await service.attendreLecture()
        XCTAssertEqual(fenetres.lectures, 2)
    }

    func testRecenceAvecLAppDevantInjectee() async {
        let espaces = EspacesFactices(ecrans: [Fabrique.bureaux("A", [1], actif: 1)], fenetres: [1: [10, 20]])
        let fenetres = FenetresFactices()
        fenetres.descriptions = [Fabrique.description(10, pid: 100), Fabrique.description(20, pid: 200)]
        fenetres.bundles = [100: "un", 200: "deux"]
        fenetres.affichage = [Fabrique.description(20, pid: 200), Fabrique.description(10, pid: 100)]
        fenetres.pidAppDevant = 200
        let service = index(espaces: espaces, fenetres: fenetres)
        service.rafraichir()
        await service.attendreLecture()
        XCTAssertEqual(service.fenetresParBureau[1]?.map(\.id), [20, 10])
    }

    func testRecenceOublieLesFenetresDisparues() {
        var recence = Recence()
        recence.noter(1)
        recence.noter(2)
        recence.garder([2])
        XCTAssertEqual(recence.nombre, 1)
    }
}
