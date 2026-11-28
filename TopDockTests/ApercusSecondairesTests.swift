import XCTest
@testable import TopDock

/// Fenêtres secondaires dans un aperçu figé sous la souris : ni estompées tant qu'elles existent, ni
/// oubliées quand elles se ferment.
@MainActor
final class ApercusSecondairesTests: XCTestCase {
    private let dialogue = Fenetre(id: 31, pid: 1, bundle: "app")

    private func monter() throws -> (MontageApercus, Apercus) {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.fenetres.descriptions.append(Fabrique.description(31, pid: 1))
        mt.index.secondaires[10] = [dialogue]
        mt.barres.rafraichir()
        try mt.survolerLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        XCTAssertEqual(apercus.fenetres.map(\.id), [10, 11, 31], "après les vraies fenêtres")
        try mt.sourisSurLePanneau()
        return (mt, apercus)
    }

    func testSecondaireVivante_sousLaSouris_resteActive() throws {
        let (mt, apercus) = try monter()
        mt.barres.rafraichir(deFond: true)
        XCTAssertTrue(apercus.panel.vue.miniaturesEstompees.isEmpty)
        apercus.cliquer(2)
        XCTAssertFalse(apercus.ouvert, "le clic atteint la fenêtre")
    }

    func testSecondaireFermee_sousLaSouris_estompee_etRetireeDuLogo() throws {
        let (mt, apercus) = try monter()
        mt.index.secondaires = [:]
        mt.barres.rafraichir(deFond: true)
        XCTAssertEqual(apercus.panel.vue.miniaturesEstompees, [2])
        XCTAssertEqual(mt.barres.barres["A"]?.contenus[1].secondaires, [:], "ni « +1 » ni entrée de menu")
    }

    func testHoteFerme_secondaireRattacheeAilleurs_pasEstompee() throws {
        let (mt, apercus) = try monter()
        mt.index.fenetresParBureau[2] = [
            Fenetre(id: 11, pid: 1, bundle: "app"),
            Fenetre(id: 12, pid: 2, bundle: "autre"),
        ]
        mt.index.secondaires = [11: [dialogue]]
        mt.barres.rafraichir(deFond: true)
        XCTAssertEqual(apercus.panel.vue.miniaturesEstompees, [0], "seule la fenêtre fermée")
    }

    func testCapturesDesSecondairesGardees_etRecenceSansEffet() throws {
        let (mt, _) = try monter()
        mt.barres.rafraichir(deFond: true)
        let gardees = try XCTUnwrap(mt.barres.capturesGardees)
        XCTAssertTrue(gardees.contains(31))
        mt.index.fenetresParBureau[2]?.reverse()
        mt.barres.rafraichir(deFond: true)
        XCTAssertEqual(mt.barres.capturesGardees, gardees)
    }
}

@MainActor
final class LogoDesReglagesAutreBureauTests: XCTestCase {
    func testFenetreDeTopDockSurUnAutreBureau_attendLaBascule() async {
        let attente = AttenteFactice()
        let mt = Montage(attente: attente)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        var reglages = mt.barres.reglages
        reglages.logosAutresBureauxActifs = true
        mt.barres.reglages = reglages
        let moi = ProcessInfo.processInfo.processIdentifier
        mt.index.fenetresParBureau[2] = [Fenetre(id: 10, pid: moi, bundle: "io.github.enozzz.topdock")]
        mt.barres.rafraichir()
        mt.barres.cliquerLogo(identifiant: "A", index: 1, fenetre: 10)
        XCTAssertTrue(mt.actions.premierPlan.isEmpty, "montrée tout de suite, elle resterait sur l'ancien bureau")
        await attente.avancer(.milliseconds(160))
        XCTAssertEqual(mt.actions.premierPlan.map(\.id), [10])
    }
}
