import XCTest
@testable import TopDock

/// Une barre que le serveur de fenêtres ne garde que sur un bureau de son écran (bureau 9 du petit écran,
/// où la barre n'apparaissait jamais) est réparée, avec retenue : manque vu deux fois, réapplication du
/// comportement, puis recréation, délais qui doublent, limite et réarmement.
@MainActor
final class RattachementBarresTests: XCTestCase {
    private var maintenant = Date(timeIntervalSinceReferenceDate: 1000)

    private func monter(interception: InterceptionFactice? = nil) -> Montage {
        let montage = Montage(interception: interception)
        montage.barres.horloge = { [unowned self] in maintenant }
        // Souris loin des barres (une barre n'est jamais recréée sous la souris).
        montage.sourisAilleurs()
        addTeardownBlock { @MainActor in montage.barres.masquer() }
        return montage
    }

    private func panel(_ mt: Montage, _ identifiant: String) throws -> BarrePanel {
        try XCTUnwrap(mt.barres.barres[identifiant]?.panel)
    }

    private func casser(_ mt: Montage, _ identifiant: String = "A", sur bureaux: [UInt64] = [1]) throws {
        try mt.espaces.placer(fenetre: panel(mt, identifiant).windowNumber, sur: bureaux)
    }

    /// Deux rafraîchissements à plus d'une seconde d'écart : un manque vu deux fois.
    private func rafraichirDeuxFois(_ mt: Montage) {
        mt.barres.rafraichir()
        avancer(1.1)
        mt.barres.rafraichir()
    }

    private func avancer(_ secondes: TimeInterval) {
        maintenant = maintenant.addingTimeInterval(secondes)
    }

    func testBarreSurTousLesBureaux_rienAReparer() throws {
        let mt = monter()
        try casser(mt, sur: [1, 2, 3])
        rafraichirDeuxFois(mt)
        XCTAssertEqual(mt.rattachement.fenetres, [])
    }

    func testLectureVide_pasDeReparationALAveugle() {
        let mt = monter()
        rafraichirDeuxFois(mt)
        XCTAssertEqual(mt.rattachement.fenetres, [])
    }

    func testManqueVuDeuxFois_comportementReapplique() throws {
        let mt = monter()
        let ancien = try panel(mt, "A")
        try casser(mt)
        mt.rattachement.repare = { [espaces = mt.espaces] fenetre in
            espaces.placer(fenetre: fenetre.windowNumber, sur: [1, 2, 3])
        }
        mt.barres.rafraichir()
        XCTAssertEqual(mt.rattachement.fenetres, [], "vu une fois : on attend")
        mt.barres.rafraichir()
        XCTAssertEqual(mt.rattachement.fenetres, [], "vu deux fois dans la même seconde : on attend encore")
        avancer(1.1)
        mt.barres.rafraichir()
        XCTAssertEqual(mt.rattachement.fenetres, [ancien.windowNumber])
        XCTAssertTrue(try panel(mt, "A") === ancien, "réparée sans nouvelle fenêtre")

        avancer(2.1)
        rafraichirDeuxFois(mt)
        XCTAssertEqual(mt.rattachement.fenetres.count, 1, "rien de plus une fois réparée")
        XCTAssertEqual(mt.barres.barres["A"]?.reparation.tentatives, 0)
    }

    func testReapplicationSansEffet_fenetreRecreeeASaPlaceApresDeuxSecondes() async throws {
        let mt = monter()
        let ancien = try panel(mt, "A")
        let cadre = ancien.frame
        let disposition = mt.barres.barres["A"]?.disposition
        try casser(mt)
        rafraichirDeuxFois(mt)
        XCTAssertEqual(mt.rattachement.fenetres.count, 1)

        // Pas de nouvelle vérification avant 2 s.
        avancer(1)
        rafraichirDeuxFois(mt)
        XCTAssertTrue(try panel(mt, "A") === ancien)

        avancer(1.1)
        rafraichirDeuxFois(mt)
        let nouveau = try panel(mt, "A")
        XCTAssertFalse(nouveau === ancien)
        XCTAssertTrue(nouveau.isVisible)
        XCTAssertEqual(nouveau.frame, cadre, "créée directement à sa place")
        XCTAssertEqual(nouveau.alphaValue, 1, "sans fondu")
        XCTAssertEqual(mt.barres.barres["A"]?.disposition, disposition)
        XCTAssertEqual(mt.barres.remplacementsDeFenetre, 1)
        XCTAssertTrue(ancien.isVisible, "l'ancienne reste jusqu'au tour suivant : pas de clignotement")
        await attendreQue("ancienne fenêtre retirée") { !ancien.isVisible }
        XCTAssertFalse(ancien.isVisible)
    }

    func testTroisRafraichissementsDansLaMemeMilliseconde_uneSeuleRecreation() throws {
        let mt = monter()
        try casser(mt)
        rafraichirDeuxFois(mt)
        avancer(2.1)
        for _ in 0 ..< 3 {
            try casser(mt)
            mt.barres.rafraichir()
            mt.barres.rafraichir()
            mt.barres.rafraichir()
            avancer(1.1)
        }
        XCTAssertEqual(mt.barres.remplacementsDeFenetre, 1)
    }

    func testFenetreRecreee_transmiseALInterception() throws {
        let interception = InterceptionFactice()
        let mt = monter(interception: interception)
        let ancien = try panel(mt, "A")
        try casser(mt)
        rafraichirDeuxFois(mt)
        avancer(2.1)
        rafraichirDeuxFois(mt)
        let nouveau = try panel(mt, "A")
        XCTAssertFalse(nouveau === ancien)
        XCTAssertTrue(interception.zones.fenetres.contains(nouveau.windowNumber))
        XCTAssertFalse(interception.zones.fenetres.contains(ancien.windowNumber))
    }

    func testJamaisRecreeeSousLaSouris() throws {
        let mt = monter()
        let ancien = try panel(mt, "A")
        try casser(mt)
        rafraichirDeuxFois(mt)
        avancer(2.1)
        try mt.sourisSurLaBarre("A")
        mt.barres.ignorerJusquaSortie = true
        rafraichirDeuxFois(mt)
        XCTAssertTrue(try panel(mt, "A") === ancien)
        XCTAssertEqual(mt.barres.barres["A"]?.reparation.tentatives, 1, "attente non comptée")
        mt.sourisAilleurs()
        mt.barres.rafraichir()
        XCTAssertFalse(try panel(mt, "A") === ancien, "recréée une fois la souris partie")
    }

    func testSurvolLongEtBarreBCassee_recreeeALaSortie() throws {
        let mt = monter()
        let ancienB = try panel(mt, "B")
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        XCTAssertTrue(mt.barres.enSurvol)
        try casser(mt, "B", sur: [7])
        for _ in 0 ..< 20 {
            mt.barres.rafraichir()
            avancer(1)
        }
        XCTAssertEqual(mt.rattachement.fenetres, [ancienB.windowNumber], "réappliqué pendant le survol")
        XCTAssertTrue(try panel(mt, "B") === ancienB, "pas de recréation pendant le survol")
        XCTAssertEqual(mt.barres.barres["B"]?.reparation.tentatives, 1, "la limite n'est pas brûlée")

        mt.sourisAilleurs()
        mt.barres.sortir()
        XCTAssertFalse(try panel(mt, "B") === ancienB, "recréée à la sortie")
        XCTAssertEqual(mt.barres.remplacementsDeFenetre, 1)
    }

    func testFenetreQuiNeSeLaissePasRattacher_limitePuisRearmement() throws {
        let mt = monter()
        for _ in 0 ..< 12 {
            try casser(mt)
            rafraichirDeuxFois(mt)
            avancer(20)
        }
        XCTAssertEqual(mt.rattachement.fenetres.count, 1, "réappliqué une seule fois")
        XCTAssertEqual(mt.barres.remplacementsDeFenetre, BarresController.tentativesMax - 1)
        XCTAssertTrue(mt.barres.lignesRattachement().contains { $0.contains("limite des réparations atteinte") })

        // Écrans changés (ou réveil) : la réparation reprend.
        mt.barres.rearmerRattachements()
        try casser(mt)
        rafraichirDeuxFois(mt)
        XCTAssertEqual(mt.rattachement.fenetres.count, 2)
    }

    func testBureauAjoute_rearme() throws {
        let mt = monter()
        for _ in 0 ..< 12 {
            try casser(mt)
            rafraichirDeuxFois(mt)
            avancer(20)
        }
        XCTAssertEqual(mt.barres.barres["A"]?.reparation.limiteAtteinte, true)
        mt.espaces.ecrans = [Fabrique.bureaux("A", [1, 2, 3, 4], actif: 1), Fabrique.bureaux("B", [7, 8], actif: 7)]
        try casser(mt)
        rafraichirDeuxFois(mt)
        XCTAssertEqual(mt.rattachement.fenetres.count, 2)
    }

    func testBarreCachee_pasVerifiee() throws {
        let mt = monter()
        let ancien = try panel(mt, "A")
        mt.espaces.ecrans = [
            BureauxEcran(
                identifiant: "A",
                tous: [Bureau(id: 1, genre: .utilisateur), Bureau(id: 9, genre: .pleinEcran)],
                actif: 9
            ),
            Fabrique.bureaux("B", [7, 8], actif: 7),
        ]
        mt.espaces.placer(fenetre: ancien.windowNumber, sur: [9])
        rafraichirDeuxFois(mt)
        XCTAssertEqual(mt.rattachement.fenetres, [])
    }

    func testDiagnostic_bureauxDeChaqueBarre() throws {
        let mt = monter()
        let numero = try panel(mt, "A").windowNumber
        mt.espaces.placer(fenetre: numero, sur: [1, 2, 3])
        let lignes = mt.barres.lignesRattachement()
        XCTAssertTrue(lignes.contains("Barre A : fenêtre \(numero), bureaux [1, 2, 3] pour [1, 2, 3], rattachée"))
    }
}
