import XCTest
@testable import TopDock

/// Après la fermeture d'un bureau (Mission Control ouvert puis refermé), l'autre fenêtre
/// de l'app au premier plan prenait le focus. La fenêtre qui l'avait le reprend.
@MainActor
final class FocusOperationTests: XCTestCase {
    private struct Banc {
        let mt: Montage
        let gestion: GestionBureauxFactice
        let attente: AttenteFactice
    }

    private let principale = Fenetre(id: 10, pid: 4, bundle: "app.a")
    private let autre = Fenetre(id: 11, pid: 4, bundle: "app.a")
    private let ailleurs = Fenetre(id: 20, pid: 5, bundle: "app.b")

    /// Bureaux 1, 2, 3 sur A (1 affiché) ; l'app A a deux fenêtres sur le bureau 1, la principale a le focus.
    private func monter() -> Banc {
        let gestion = GestionBureauxFactice()
        let attente = AttenteFactice()
        let mt = Montage(attente: attente, gestionBureaux: gestion)
        gestion.espaces = mt.espaces
        mt.barres.operationsBureaux.signaler = { XCTFail("échec signalé : \($0.texte)") }
        mt.barres.operationsBureaux.annoncer = { _ in }
        // Instant fixe : les vrais clics et touches pendant le test ne comptent pas.
        mt.barres.outilsBureaux.dernierAppui = { 0 }
        mt.index.fenetresParBureau = [1: [principale, autre], 2: [ailleurs]]
        mt.actions.fenetreAvecFocus = focus(principale)
        mt.barres.rafraichir(force: true)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return Banc(mt: mt, gestion: gestion, attente: attente)
    }

    private func focus(_ fenetre: Fenetre) -> FenetreAvecFocus {
        FenetreAvecFocus(id: fenetre.id, cadre: .zero)
    }

    /// Ferme le bureau 3 ; pendant que Mission Control est ouvert, macOS donne le focus à `pendant`.
    private func fermer(_ banc: Banc, focusPendant pendant: Fenetre?) async throws {
        let actions = banc.mt.actions
        let focusPendant = pendant.map(focus)
        banc.gestion.pendantFermeture = { actions.fenetreAvecFocus = focusPendant }
        let tache = try XCTUnwrap(banc.mt.barres.fermerBureau(identifiant: "A", bureau: 3))
        await tache.value
        XCTAssertEqual(banc.gestion.fermetures.count, 1, "bureau fermé")
    }

    func testFocusPrisParLAutreFenetreDeLApp_rendu() async throws {
        let banc = monter()
        try await fermer(banc, focusPendant: autre)
        XCTAssertEqual(banc.mt.actions.premierPlan, [], "rien avant la première relecture")
        await banc.attente.avancer(.milliseconds(150))
        XCTAssertEqual(banc.mt.actions.premierPlan.map(\.id), [principale.id], "la fenêtre d'avant reprend le focus")
        await banc.attente.avancer(.milliseconds(400))
        XCTAssertEqual(banc.mt.actions.premierPlan.map(\.id), [principale.id], "une seule fois")
        XCTAssertEqual(banc.mt.actions.lecturesFocus, 2, "avant l'opération, puis à la première relecture")
    }

    /// macOS peut le donner un peu après la fermeture de Mission Control : la seconde relecture le voit.
    func testFocusPrisEnRetard_renduALaSecondeRelecture() async throws {
        let banc = monter()
        try await fermer(banc, focusPendant: principale)
        await banc.attente.avancer(.milliseconds(150))
        XCTAssertEqual(banc.mt.actions.premierPlan, [])
        banc.mt.actions.fenetreAvecFocus = focus(autre)
        await banc.attente.avancer(.milliseconds(300))
        XCTAssertEqual(banc.mt.actions.premierPlan.map(\.id), [principale.id])
    }

    func testFocusGarde_rienAFaire() async throws {
        let banc = monter()
        try await fermer(banc, focusPendant: principale)
        await banc.attente.avancer(.milliseconds(500))
        XCTAssertEqual(banc.mt.actions.premierPlan, [])
        XCTAssertEqual(banc.mt.actions.lecturesFocus, 3, "avant, puis aux deux relectures")
    }

    func testFocusPartiVersUneAutreApp_laisse() async throws {
        let banc = monter()
        try await fermer(banc, focusPendant: ailleurs)
        await banc.attente.avancer(.milliseconds(500))
        XCTAssertEqual(banc.mt.actions.premierPlan, [], "une autre app : ce n'est pas l'app d'avant qui l'a pris")
    }

    /// Un clic (ou un survol vers un autre bureau) entre-temps change le jeton : plus rien n'est rendu.
    func testClicEntreTemps_rienNEstRendu() async throws {
        let banc = monter()
        try await fermer(banc, focusPendant: autre)
        banc.mt.actions.annulerPremiersPlansEnAttente()
        await banc.attente.avancer(.milliseconds(500))
        XCTAssertEqual(banc.mt.actions.premierPlan, [])
        XCTAssertEqual(banc.mt.actions.lecturesFocus, 1, "plus relu")
    }

    /// La fenêtre d'avant n'est plus sur un bureau affiché : la rendre changerait de bureau.
    func testFenetreDAvantPlusAffichee_rienNEstRendu() async throws {
        let banc = monter()
        let index = banc.mt.index
        let principale = principale
        let autre = autre
        let actions = banc.mt.actions
        banc.gestion.pendantFermeture = {
            index.fenetresParBureau = [1: [autre], 2: [principale]]
            actions.fenetreAvecFocus = FenetreAvecFocus(id: autre.id, cadre: .zero)
        }
        let tache = try XCTUnwrap(banc.mt.barres.fermerBureau(identifiant: "A", bureau: 3))
        await tache.value
        await banc.attente.avancer(.milliseconds(500))
        XCTAssertEqual(banc.mt.actions.premierPlan, [])
    }

    /// « Fermer N bureaux » (sélection) : même règle, le focus d'avant est rendu une fois tout fermé.
    func testFermerPlusieursBureaux_focusRenduALaFin() async {
        let banc = monter()
        let actions = banc.mt.actions
        let focusAutre = focus(autre)
        banc.gestion.pendantFermeture = { actions.fenetreAvecFocus = focusAutre }
        banc.mt.barres.fermerBureauxSelection([.init(id: 2, ecran: "A"), .init(id: 3, ecran: "A")])
        await banc.mt.barres.geste.operation?.value
        XCTAssertEqual(banc.gestion.fermetures.count, 2, "deux bureaux fermés")
        await banc.attente.avancer(.milliseconds(150))
        XCTAssertEqual(actions.premierPlan.map(\.id), [principale.id])
    }

    /// Survol qui montre un autre bureau : le focus est lu une fois l'écran revenu au bureau de départ et macOS le lui
    /// ayant rendu, puis rendu comme sans survol.
    func testFermerPendantLaVisiteDUnAutreBureau_focusLuAuRetour() async throws {
        let banc = monter()
        let mt = banc.mt
        var reglages = mt.barres.reglages
        reglages.survol = .basculeInstantanee
        mt.barres.reglages = reglages
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1, differee: true)
        mt.espaces.afficher(2, ecran: "A")
        XCTAssertTrue(mt.barres.enVisite)
        let actions = mt.actions
        let focusAutre = focus(autre)
        banc.gestion.pendantFermeture = { actions.fenetreAvecFocus = focusAutre }
        let tache = try XCTUnwrap(mt.barres.fermerBureau(identifiant: "A", bureau: 3))
        await banc.attente.avancer(.milliseconds(100))
        XCTAssertEqual(actions.lecturesFocus, 0, "pas lu tant que l'écran n'est pas revenu")
        mt.espaces.afficher(1, ecran: "A")
        await banc.attente.avancer(.milliseconds(200))
        await tache.value
        XCTAssertEqual(actions.lecturesFocus, 1, "lu une fois revenu")
        await banc.attente.avancer(.milliseconds(150))
        XCTAssertEqual(actions.premierPlan.map(\.id), [principale.id])
    }

    /// L'écran ne revient pas au bureau de départ : rien n'est lu ni rendu.
    func testVisiteSansRetour_focusPasLu() async throws {
        let banc = monter()
        let mt = banc.mt
        var reglages = mt.barres.reglages
        reglages.survol = .basculeInstantanee
        mt.barres.reglages = reglages
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1, differee: true)
        mt.espaces.afficher(2, ecran: "A")
        let tache = try XCTUnwrap(mt.barres.fermerBureau(identifiant: "A", bureau: 3))
        await banc.attente.avancer(.milliseconds(1500))
        await tache.value
        await banc.attente.avancer(.milliseconds(500))
        XCTAssertEqual(mt.actions.lecturesFocus, 0)
        XCTAssertEqual(mt.actions.premierPlan, [])
    }

    /// Fermer le bureau affiché : l'écran change de bureau, le focus le suit. Rien n'est lu.
    func testFermerLeBureauAffiche_focusPasLu() async throws {
        let banc = monter()
        let mt = banc.mt
        let tache = try XCTUnwrap(mt.barres.fermerBureau(identifiant: "A", bureau: 1))
        XCTAssertEqual(mt.bascule.demandes.last?.0, 2, "l'écran quitte le bureau à fermer")
        mt.espaces.afficher(2, ecran: "A")
        await tache.value
        XCTAssertEqual(banc.gestion.fermetures.count, 1, "bureau fermé")
        await banc.attente.avancer(.milliseconds(500))
        XCTAssertEqual(mt.actions.lecturesFocus, 0)
    }

    /// « Focus entre écrans » (ou toute demande de Top Dock) met une fenêtre devant entre-temps : elle reste devant.
    func testFenetreMiseDevantEntreTemps_rienNEstRendu() async throws {
        let banc = monter()
        try await fermer(banc, focusPendant: autre)
        banc.mt.actions.mettreAuPremierPlan(autre, jeton: banc.mt.actions.jetonPremierPlan)
        await banc.attente.avancer(.milliseconds(500))
        XCTAssertEqual(banc.mt.actions.premierPlan.map(\.id), [autre.id], "seule la demande d'entre-temps")
    }

    /// Un appui de souris ou de touche après le début de l'opération : c'est peut-être l'utilisateur qui a choisi
    /// l'autre
    /// fenêtre. Rien n'est rendu.
    func testAppuiEntreTemps_rienNEstRendu() async throws {
        let banc = monter()
        try await fermer(banc, focusPendant: autre)
        banc.mt.barres.outilsBureaux.dernierAppui = { 1 }
        await banc.attente.avancer(.milliseconds(500))
        XCTAssertEqual(banc.mt.actions.premierPlan, [])
    }

    /// La fenêtre arrivée du bureau fermé (macOS déplace ses fenêtres sur un voisin) prend le focus : la fenêtre
    /// d'avant le reprend aussi.
    func testFenetreDuBureauFerme_rendu() async throws {
        let banc = monter()
        let venue = Fenetre(id: 12, pid: 4, bundle: "app.a")
        banc.mt.index.fenetresParBureau[3] = [venue]
        banc.mt.barres.rafraichir(force: true)
        let index = banc.mt.index
        let principale = principale
        let autre = autre
        let actions = banc.mt.actions
        banc.gestion.pendantFermeture = {
            index.fenetresParBureau = [1: [principale, autre, venue]]
            actions.fenetreAvecFocus = FenetreAvecFocus(id: venue.id, cadre: .zero)
        }
        let tache = try XCTUnwrap(banc.mt.barres.fermerBureau(identifiant: "A", bureau: 3))
        await tache.value
        await banc.attente.avancer(.milliseconds(150))
        XCTAssertEqual(actions.premierPlan.map(\.id), [principale.id])
    }

    /// Créer un bureau passe aussi par Mission Control : même règle.
    func testCreerUnBureau_focusRendu() async {
        let banc = monter()
        let actions = banc.mt.actions
        let focusAutre = focus(autre)
        banc.gestion.pendantCreation = { actions.fenetreAvecFocus = focusAutre }
        banc.mt.barres.creerBureau(identifiant: "A")
        for tache in banc.mt.barres.taches.values {
            await tache.value
        }
        XCTAssertEqual(banc.gestion.creations, ["A"])
        await banc.attente.avancer(.milliseconds(150))
        XCTAssertEqual(actions.premierPlan.map(\.id), [principale.id])
    }

    /// « Cacher les bureaux vides » : l'écran va sur le bureau créé, le focus le suit. Rien n'est rendu.
    func testCreerUnBureauCache_onYVa_rienNEstRendu() async {
        let banc = monter()
        var reglages = banc.mt.barres.reglages
        reglages.cacherBureauxVides = true
        banc.mt.barres.reglages = reglages
        let actions = banc.mt.actions
        let focusAutre = focus(autre)
        banc.gestion.pendantCreation = { actions.fenetreAvecFocus = focusAutre }
        banc.mt.barres.creerBureau(identifiant: "A")
        for tache in banc.mt.barres.taches.values {
            await tache.value
        }
        XCTAssertEqual(banc.mt.bascule.demandes.last?.0, 100, "on y va")
        await banc.attente.avancer(.milliseconds(500))
        XCTAssertEqual(actions.premierPlan, [])
    }
}
