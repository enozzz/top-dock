import XCTest
@testable import TopDock

@MainActor
final class FocaliseurTests: XCTestCase {
    private let ecran = Fabrique.ecran("A")

    private func focaliseur(
        espaces: EspacesFactices,
        fenetres: FenetresFactices,
        actions: ActionsFactices,
        autorise: Bool = true,
        miennes: Set<CGWindowID> = [5]
    ) -> Focaliseur {
        let accessibilite = AccessibiliteFactice()
        accessibilite.autorise = autorise
        return Focaliseur(
            espaces: espaces,
            fenetres: fenetres,
            actions: actions,
            accessibilite: accessibilite,
            monPid: 99,
            mesFenetres: { miennes }
        )
    }

    private func donnees(bureauTopDock: UInt64? = nil) -> (EspacesFactices, FenetresFactices) {
        var bureaux: [CGWindowID: [UInt64]] = [10: [1], 20: [2], 30: [2]]
        bureaux[5] = bureauTopDock.map { [$0] }
        let espaces = EspacesFactices(
            ecrans: [Fabrique.bureaux("A", [1, 2], actif: 2)],
            bureauxDesFenetres: bureaux
        )
        let fenetres = FenetresFactices()
        fenetres.affichage = [
            Fabrique.description(5, pid: 99),
            Fabrique.description(10, pid: 1),
            Fabrique.description(20, pid: 2),
            Fabrique.description(30, pid: 3),
        ]
        fenetres.bundles = [1: "un", 2: "deux", 3: "trois", 99: "topdock"]
        return (espaces, fenetres)
    }

    func testDonneLeFocusALaFenetreLaPlusEnAvantDuBureauChoisi() {
        let (espaces, fenetres) = donnees()
        let actions = ActionsFactices()
        focaliseur(espaces: espaces, fenetres: fenetres, actions: actions).donner(
            ecran: ecran,
            bureau: 2,
            jeton: actions.jetonPremierPlan
        )
        XCTAssertEqual(actions.premierPlan.map(\.id), [20], "jamais une fenêtre d'un autre bureau")
    }

    func testPreferencesDevantSurLeBureauChoisi_gardentLeFocus() {
        let (espaces, fenetres) = donnees(bureauTopDock: 2)
        let actions = ActionsFactices()
        focaliseur(espaces: espaces, fenetres: fenetres, actions: actions).donner(
            ecran: ecran,
            bureau: 2,
            jeton: actions.jetonPremierPlan
        )
        XCTAssertEqual(actions.premierPlan.map(\.id), [5], "Top Dock compte : la fenêtre derrière ne passe pas devant")
    }

    func testPanneauDeTopDock_jamaisChoisi() {
        // Panneau de renommage redescendu en couche 0, sur tous les bureaux, devant sur cet écran.
        let (espaces, fenetres) = donnees(bureauTopDock: 2)
        let actions = ActionsFactices()
        focaliseur(espaces: espaces, fenetres: fenetres, actions: actions, miennes: []).donner(
            ecran: ecran,
            bureau: 2,
            jeton: actions.jetonPremierPlan
        )
        XCTAssertEqual(actions.premierPlan.map(\.id), [20])
    }

    func testRienSiUneFenetreDeCetEcranALeDejaLeFocus() {
        let (espaces, fenetres) = donnees()
        let actions = ActionsFactices()
        actions.fenetreAvecFocus = FenetreAvecFocus(id: 30, cadre: CGRect(x: 200, y: 200, width: 400, height: 300))
        focaliseur(espaces: espaces, fenetres: fenetres, actions: actions).donner(
            ecran: ecran,
            bureau: 2,
            jeton: actions.jetonPremierPlan
        )
        XCTAssertTrue(actions.premierPlan.isEmpty)
    }

    func testFocusRestéSurUnAutreBureauDuMemeEcran_onLeDonneQuandMeme() {
        let (espaces, fenetres) = donnees()
        let actions = ActionsFactices()
        // La fenêtre 10 a le focus, sur cet écran, mais elle est sur le bureau 1.
        actions.fenetreAvecFocus = FenetreAvecFocus(id: 10, cadre: CGRect(x: 200, y: 200, width: 400, height: 300))
        focaliseur(espaces: espaces, fenetres: fenetres, actions: actions).donner(
            ecran: ecran,
            bureau: 2,
            jeton: actions.jetonPremierPlan
        )
        XCTAssertEqual(actions.premierPlan.map(\.id), [20])
    }

    func testRienTantQueLeBureauNEstPasArrive() {
        let (espaces, fenetres) = donnees()
        let actions = ActionsFactices()
        focaliseur(espaces: espaces, fenetres: fenetres, actions: actions).donner(
            ecran: ecran,
            bureau: 1,
            jeton: actions.jetonPremierPlan
        )
        XCTAssertTrue(actions.premierPlan.isEmpty)
    }

    func testRienSansAccessibilite() {
        let (espaces, fenetres) = donnees()
        let actions = ActionsFactices()
        focaliseur(espaces: espaces, fenetres: fenetres, actions: actions, autorise: false)
            .donner(ecran: ecran, bureau: 2, jeton: actions.jetonPremierPlan)
        XCTAssertTrue(actions.premierPlan.isEmpty)
    }
}
