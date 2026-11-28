import XCTest
@testable import TopDock

@MainActor
private final class SourisFactice: SourisMouvements {
    var rappel: (@MainActor (CGPoint) -> Void)?
    var boutonsEnfonces = false
    func demarrer(_ deplacee: @escaping @MainActor (CGPoint) -> Void) {
        rappel = deplacee
    }

    func arreter() {
        rappel = nil
    }

    func aller(_ x: CGFloat, _ y: CGFloat = 100) {
        rappel?(CGPoint(x: x, y: y))
    }
}

/// Module « Focus entre écrans » : la souris qui passe sur un autre écran y emmène le focus.
@MainActor
final class FocusEntreEcransTests: XCTestCase {
    private let souris = SourisFactice()
    private var focus: [CGWindowID] = []
    private var clavierAilleurs = false
    private var journal: [String] = []
    private var maintenant = Date(timeIntervalSince1970: 1000)
    private var differes: [() -> Void] = []
    private let gauche = CGRect(x: 0, y: 0, width: 1000, height: 800)
    private let droite = CGRect(x: 1000, y: 0, width: 1000, height: 800)

    private func fenetre(_ id: CGWindowID, x: CGFloat, pid: pid_t = 5, largeur: CGFloat = 400) -> DescriptionFenetre {
        DescriptionFenetre(
            id: id,
            pid: pid,
            couche: 0,
            cadre: CGRect(x: x, y: 100, width: largeur, height: 300),
            opacite: 1
        )
    }

    private func monter(_ fenetres: [DescriptionFenetre], miennes: Set<CGWindowID> = [1]) -> FocusEntreEcrans {
        let ecrans = [gauche, droite]
        let module = FocusEntreEcrans(.init(
            souris: souris,
            ecrans: { ecrans },
            fenetres: { fenetres },
            bundle: { _ in "app" },
            focaliser: { [unowned self] in focus.append($0.id) },
            clavierAilleurs: { [unowned self] in clavierAilleurs },
            monPid: 99,
            mesFenetres: { miennes },
            noter: { [unowned self] in journal.append($0) },
            horloge: { [unowned self] in maintenant },
            apres: { [unowned self] _, action in differes.append(action) }
        ))
        module.activer(true)
        return module
    }

    func testChangementDEcran_laFenetreDevantDeCetEcran() {
        // De la plus en avant à la plus en arrière : une fenêtre de l'écran de gauche, puis celles de droite.
        let fenetres = [fenetre(2, x: 100), fenetre(3, x: 1300), fenetre(4, x: 1100)]
        let module = monter(fenetres)
        souris.aller(500)
        souris.aller(600)
        XCTAssertTrue(focus.isEmpty, "même écran : rien")
        souris.aller(1500)
        XCTAssertEqual(focus, [3], "la plus en avant de l'écran de droite")
        souris.aller(1600)
        XCTAssertEqual(focus, [3])
        XCTAssertEqual(module.ligne(), "Focus entre écrans : actif, 2 écrans, dernier focus fenêtre 3")
    }

    func testJournal_ordreAvantEtApresLeFocus() {
        var fenetres = [fenetre(2, x: 100, pid: 7), fenetre(3, x: 1300, pid: 8), fenetre(4, x: 300, pid: 8)]
        let module = FocusEntreEcrans(.init(
            souris: souris,
            ecrans: { [unowned self] in [gauche, droite] },
            fenetres: { fenetres },
            bundle: { _ in "app" },
            focaliser: { _ in },
            monPid: 99,
            mesFenetres: { [] },
            noter: { [unowned self] in journal.append($0) },
            horloge: { [unowned self] in maintenant },
            apres: { [unowned self] _, action in differes.append(action) }
        ))
        module.activer(true)
        souris.aller(500)
        souris.aller(1500)
        // La fenêtre de gauche de la même app remonte avec celle qui reçoit le focus.
        fenetres = [fenetre(4, x: 300, pid: 8), fenetre(3, x: 1300, pid: 8), fenetre(2, x: 100, pid: 7)]
        differes.forEach { $0() }
        XCTAssertEqual(journal, [
            "focus entre écrans : fenêtre 3 de app, avant 2/7 3/8 4/8",
            "focus entre écrans : fenêtre 3 de app, après 4/8 3/8 2/7",
        ])
    }

    func testJournal_passageSuivant_seuleLaDerniereRelectureCompte() {
        let module = monter([fenetre(2, x: 100), fenetre(3, x: 1300)])
        souris.aller(500)
        souris.aller(1500)
        souris.aller(500)
        differes.forEach { $0() }
        XCTAssertTrue(module.actif)
        XCTAssertEqual(journal.count, 3, "deux focus, une seule relecture")
        XCTAssertTrue(journal.last?.contains("fenêtre 2 de app, après") == true)
    }

    func testClavierSurUnAutreMac_aucunFocusDonne() {
        let module = monter([fenetre(2, x: 100), fenetre(3, x: 1300)])
        souris.aller(500)
        clavierAilleurs = true
        souris.aller(1500)
        XCTAssertTrue(focus.isEmpty, "l'app passerait devant, les touches iraient toujours sur l'autre Mac")
        clavierAilleurs = false
        souris.aller(500)
        XCTAssertEqual(focus, [2], "le clavier revenu, la règle reprend")
        XCTAssertTrue(module.actif)
    }

    func testPreferencesDevant_gardentLeFocusEnRevenantSurLeurEcran() {
        // Les Préférences (Top Dock, couche 0) devant une fenêtre d'une autre app, écran de droite : la
        // souris part sur l'écran de gauche, puis revient.
        let module = monter([fenetre(1, x: 1200, pid: 99), fenetre(2, x: 100), fenetre(3, x: 1300)])
        souris.aller(1500)
        souris.aller(500)
        XCTAssertEqual(focus, [2])
        souris.aller(1500)
        XCTAssertEqual(focus, [2, 1], "elles, pas l'app derrière")
        XCTAssertEqual(module.ligne(), "Focus entre écrans : actif, 2 écrans, dernier focus fenêtre 1")
    }

    func testPreferencesPosees_surLAutreEcran_gardentLeFocus() {
        // Fenêtre traînée sur l'écran de droite : le module n'a rien lu pendant le glissement, il voit
        // le changement d'écran au premier mouvement après le relâchement.
        let module = monter([fenetre(1, x: 1200, pid: 99), fenetre(3, x: 1300)])
        souris.aller(500)
        souris.aller(1250)
        XCTAssertEqual(focus, [1])
        XCTAssertTrue(module.actif)
    }

    func testFenetreAChevalSousLaSouris_resteDevant() {
        // Centre à x 900 (écran de gauche), bord droit à 1150 : la souris est dessus, sur l'écran de droite.
        let chevauche = DescriptionFenetre(
            id: 1,
            pid: 99,
            couche: 0,
            cadre: CGRect(x: 650, y: 100, width: 500, height: 400),
            opacite: 1
        )
        let module = monter([chevauche, fenetre(3, x: 1300)])
        souris.aller(500)
        souris.aller(1100)
        XCTAssertEqual(focus, [1], "pas la fenêtre de droite, qui passerait devant elle")
        XCTAssertTrue(module.actif)
    }

    func testDebordDeLEcranQuitte_neComptePas() {
        // Fenêtre de l'écran de gauche qui déborde de 20 pt à droite, plus en avant : la souris passe dessus
        // juste après le bord.
        let debord = fenetre(2, x: 620, largeur: 400)
        let module = monter([debord, fenetre(3, x: 1300)])
        souris.aller(500)
        souris.aller(1010)
        XCTAssertEqual(focus, [3])
        XCTAssertTrue(module.actif)
    }

    func testPanneauDeTopDockDevant_ignore() {
        // Panneau de renommage redescendu en couche 0 : il n'est pas dans `mesFenetres`.
        let module = monter([fenetre(1, x: 1200, pid: 99), fenetre(3, x: 1300)], miennes: [])
        souris.aller(500)
        souris.aller(1500)
        XCTAssertEqual(focus, [3])
        XCTAssertTrue(module.actif)
    }

    func testBarreDeTopDock_ignoree() {
        // Une barre de Top Dock (niveau de la barre d'état, couche 25) devant tout sur l'écran de droite.
        let barre = DescriptionFenetre(
            id: 1,
            pid: 99,
            couche: 25,
            cadre: CGRect(x: 1100, y: 0, width: 700, height: 300),
            opacite: 1
        )
        let module = monter([barre, fenetre(3, x: 1300)])
        souris.aller(500)
        souris.aller(1500)
        XCTAssertEqual(focus, [3])
        XCTAssertTrue(module.actif)
    }

    func testBoutonEnfonce_rienPuisSuitLEcran() {
        let module = monter([fenetre(2, x: 100), fenetre(3, x: 1300)])
        souris.aller(500)
        souris.boutonsEnfonces = true
        souris.aller(1500)
        souris.boutonsEnfonces = false
        souris.aller(1510)
        XCTAssertTrue(focus.isEmpty, "fenêtre traînée : pas de focus, l'écran est suivi")
        XCTAssertTrue(module.actif)
    }

    func testPauseApresUnChangementDEcrans_etCoupe() {
        let module = monter([fenetre(2, x: 100), fenetre(3, x: 1300)])
        souris.aller(500)
        module.stabiliser()
        souris.aller(1500)
        XCTAssertTrue(focus.isEmpty, "pause de 2 s")
        maintenant.addTimeInterval(2.1)
        souris.aller(1500)
        souris.aller(500)
        XCTAssertEqual(focus, [2])
        module.activer(false)
        XCTAssertNil(souris.rappel, "plus rien n'écoute la souris")
        XCTAssertEqual(module.ligne(), "Focus entre écrans : coupé")
    }

    func testDelai_leFocusAttendEtSAnnuleSiOnRepart() {
        let module = monter([fenetre(2, x: 100), fenetre(3, x: 1300)])
        module.delai = 0.2
        souris.aller(500)
        souris.aller(1500)
        souris.aller(500)
        differes.forEach { $0() }
        XCTAssertEqual(focus, [2], "seul le dernier écran reçoit le focus")
    }

    func testFenetreDevant_ignoreLesPetitesEtLesInvisibles() {
        let petite = DescriptionFenetre(
            id: 7,
            pid: 5,
            couche: 0,
            cadre: CGRect(x: 1100, y: 10, width: 40, height: 40),
            opacite: 1
        )
        let menu = DescriptionFenetre(
            id: 8,
            pid: 5,
            couche: 25,
            cadre: CGRect(x: 1000, y: 0, width: 900, height: 30),
            opacite: 1
        )
        let devant = FocusEntreEcrans.fenetreDevant(
            [petite, menu, fenetre(3, x: 1300)],
            sur: droite,
            souris: CGPoint(x: 1800, y: 700)
        )
        XCTAssertEqual(devant?.id, 3)
    }
}
