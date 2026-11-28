import XCTest
@testable import TopDock

/// Notifications de VoiceOver : seulement après une lecture et VoiceOver allumé, au plus un envoi par
/// tour, rien quand rien n'a changé, et rien d'une barre retirée.
@MainActor
final class AccessibiliteNotificationsTests: XCTestCase {
    private typealias Recues = () -> [(element: Any, notification: NSAccessibility.Notification)]

    private func vue(_ mt: Montage, _ ecran: String = "A") throws -> BarreVue {
        try XCTUnwrap(mt.barres.barres[ecran]?.panel.vue)
    }

    private func ecouter(_ vue: BarreVue) -> Recues {
        var recues: [(element: Any, notification: NSAccessibility.Notification)] = []
        vue.accessibilite.voiceOverActif = { true }
        vue.accessibilite.poster = { recues.append(($0, $1)) }
        return { recues }
    }

    func testAucuneNotificationAvantQuUnClientLiseLaBarre() throws {
        let mt = montageAccessible(self)
        let vue = try vue(mt)
        let recues = ecouter(vue)
        mt.index.fenetresParBureau[3] = [Fenetre(id: 30, pid: 3, bundle: "trois")]
        mt.barres.rafraichir(force: true)
        XCTAssertNil(vue.accessibilite.envoi, "rien de prévu")
        XCTAssertTrue(recues().isEmpty)
        XCTAssertTrue(vue.accessibilite.pastilles.isEmpty, "aucun élément construit")
    }

    func testAucuneNotificationQuandRienNaChange() async throws {
        let mt = montageAccessible(self)
        let vue = try vue(mt)
        let recues = ecouter(vue)
        _ = vue.accessibilityChildren()
        mt.barres.rafraichir(force: true)
        await vue.accessibilite.envoi?.value
        XCTAssertTrue(recues().isEmpty)
        // Une fenêtre arrive puis repart dans le même tour : l'envoi prévu compare, et ne dit rien.
        mt.index.fenetresParBureau[3] = [Fenetre(id: 30, pid: 3, bundle: "trois")]
        mt.barres.rafraichir(force: true)
        mt.index.fenetresParBureau[3] = nil
        mt.barres.rafraichir(force: true)
        let envoi = try XCTUnwrap(vue.accessibilite.envoi, "un envoi prévu, qui compare")
        await envoi.value
        XCTAssertTrue(recues().isEmpty)
    }

    func testUneSeuleNotificationParRafraichissement() async throws {
        let mt = montageAccessible(self)
        let vue = try vue(mt)
        let recues = ecouter(vue)
        _ = vue.accessibilityChildren()
        mt.index.fenetresParBureau[3] = [Fenetre(id: 30, pid: 3, bundle: "trois")]
        mt.barres.rafraichir(force: true)
        mt.index.fenetresParBureau[1] = [Fenetre(id: 40, pid: 4, bundle: "quatre")]
        mt.barres.rafraichir(force: true)
        await vue.accessibilite.envoi?.value
        XCTAssertEqual(recues().map(\.notification), [.layoutChanged])
        XCTAssertTrue(recues().first?.element as? BarreVue === vue)
        XCTAssertEqual(vue.enfantsAccessibles.map { $0.accessibilityLabel() ?? "" }, [
            "Bureau 1, affiché, 1 fenêtre : App 4", "App 4",
            "Bureau 2, 3 fenêtres : App 1, App 2", "App 1, fenêtre 1 sur 2", "App 1, fenêtre 2 sur 2", "App 2",
            "Bureau 3, 1 fenêtre : App 3", "App 3",
        ])
    }

    func testBureauAfficheChange_lAncienneEtLaNouvellePastille() async throws {
        let mt = montageAccessible(self)
        let vue = try vue(mt)
        let recues = ecouter(vue)
        let un = try vue.pastilleAccessible(1)
        let deux = try vue.pastilleAccessible(2)
        mt.espaces.afficher(2, ecran: "A")
        mt.barres.rafraichir(force: true)
        await vue.accessibilite.envoi?.value
        XCTAssertEqual(
            recues().map(\.notification),
            [.titleChanged, .valueChanged, .titleChanged, .valueChanged],
            "« affiché » est dans le libellé ; dans le même tour"
        )
        XCTAssertTrue(recues().prefix(2).allSatisfy { $0.element as? ElementPastille === un }, "l'ancienne")
        XCTAssertTrue(recues().suffix(2).allSatisfy { $0.element as? ElementPastille === deux }, "la nouvelle")
    }

    func testEtatDeReference_calculeSeulementALaPremiereDemande() {
        let accessibilite = AccessibiliteBarre()
        var calculs = 0
        func etat() -> EtatAccessible {
            calculs += 1
            return EtatAccessible(contenus: [], zones: [], ajoutVisible: false, affiche: nil)
        }
        accessibilite.demander(etat())
        accessibilite.demander(etat())
        accessibilite.demander(etat())
        XCTAssertEqual(calculs, 1)
        XCTAssertTrue(accessibilite.demandee)
    }

    func testVoiceOverEteint_rienNEstCalcule() throws {
        let mt = montageAccessible(self)
        let vue = try vue(mt)
        let recues = ecouter(vue)
        vue.accessibilite.voiceOverActif = { false }
        _ = vue.accessibilityChildren()
        mt.index.fenetresParBureau[3] = [Fenetre(id: 30, pid: 3, bundle: "trois")]
        mt.barres.rafraichir(force: true)
        XCTAssertNil(vue.accessibilite.envoi)
        XCTAssertTrue(recues().isEmpty)
    }

    func testBarreRecreee_leClientSuitLaNouvelle() async throws {
        let mt = montageAccessible(self)
        let ancienne = try vue(mt)
        let recues = ecouter(ancienne)
        _ = ancienne.accessibilityChildren()
        mt.barres.remplacerPanneau("A", espaces: mt.espaces.lire())
        let nouvelle = try vue(mt)
        XCTAssertFalse(nouvelle === ancienne)
        XCTAssertTrue(nouvelle.accessibilite.demandee, "lecture reprise")
        await nouvelle.accessibilite.envoi?.value
        XCTAssertEqual(recues().map(\.notification), [.uiElementDestroyed, .layoutChanged])
        XCTAssertTrue(recues().first?.element as? BarreVue === ancienne)
        XCTAssertTrue(recues().last?.element as? BarreVue === nouvelle)

        // Plus rien de l'ancienne.
        ancienne.contenusAccessibles([])
        ancienne.afficheAccessible(3)
        XCTAssertNil(ancienne.accessibilite.envoi)
        XCTAssertEqual(recues().count, 2)
    }

    /// App en plein écran sur le bureau : la barre se cache, VoiceOver l'oublie ; elle revient, sa
    /// disposition est signalée.
    func testBarreCachee_destructionPuisRetour() async throws {
        let mt = montageAccessible(self)
        let vue = try vue(mt)
        let recues = ecouter(vue)
        _ = vue.accessibilityChildren()
        let normal = mt.espaces.ecrans
        mt.espaces.ecrans = [
            BureauxEcran(
                identifiant: "A",
                tous: [
                    Bureau(id: 1, genre: .utilisateur),
                    Bureau(id: 2, genre: .utilisateur),
                    Bureau(id: 9, genre: .pleinEcran),
                ],
                actif: 9
            ),
        ] + normal.filter { $0.identifiant != "A" }
        mt.barres.rafraichir()
        XCTAssertEqual(mt.barres.barres["A"]?.visible, false)
        XCTAssertEqual(recues().map(\.notification), [.uiElementDestroyed])
        mt.espaces.ecrans = normal
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(mt.barres.barres["A"]?.visible, true)
        await vue.accessibilite.envoi?.value
        XCTAssertEqual(recues().map(\.notification).last, .layoutChanged)
    }

    func testEcranRetire_destructionPuisPlusRien() async throws {
        let mt = montageAccessible(self)
        let vue = try vue(mt)
        let recues = ecouter(vue)
        _ = vue.accessibilityChildren()
        mt.ecrans.ecrans = [mt.ecranB]
        mt.barres.rafraichir(force: true)
        XCTAssertNil(mt.barres.barres["A"])
        XCTAssertEqual(recues().map(\.notification), [.uiElementDestroyed])
        vue.contenusAccessibles([])
        XCTAssertNil(vue.accessibilite.envoi, "aucun envoi après un retrait")
        for _ in 0 ..< 5 {
            await Task.yield()
        }
        XCTAssertEqual(recues().count, 1)
    }

    func testChangement_purs() {
        let contenus = [ContenuPastille(bureau: 1, numero: 1, fenetres: [])]
        let etat = EtatAccessible(contenus: contenus, zones: [.zero], ajoutVisible: false, affiche: 1)
        XCTAssertNil(etat.changement(depuis: etat))
        XCTAssertEqual(etat.changement(depuis: nil), .disposition)
        var autre = etat
        autre.affiche = 2
        XCTAssertEqual(autre.changement(depuis: etat), .affichage([1, 2]))
        autre.affiche = nil
        XCTAssertEqual(autre.changement(depuis: etat), .affichage([1]), "plein écran : l'ancien seulement")
        autre.ajoutVisible = true
        XCTAssertEqual(autre.changement(depuis: etat), .disposition)
        var deplace = etat
        deplace.zones = [CGRect(x: 1, y: 0, width: 10, height: 24)]
        XCTAssertEqual(deplace.changement(depuis: etat), .disposition)
    }
}
