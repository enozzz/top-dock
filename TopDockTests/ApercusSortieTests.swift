import XCTest
@testable import TopDock

/// Aperçus des fenêtres : sortie, clics, interception, mode réduit, budget.
@MainActor
final class ApercusSortieTests: XCTestCase {
    private func monter(
        interception: InterceptionFactice? = nil,
        attente: AttenteFactice? = nil
    ) -> MontageApercus {
        let montage = MontageApercus(interception: interception, attente: attente)
        addTeardownBlock { @MainActor in montage.barres.masquer() }
        return montage
    }

    // MARK: - Sortie

    func testSouris_surLePanneau_leSurvolContinue() throws {
        let mt = monter()
        try mt.survolerLogo()
        try mt.sourisSurLePanneau()
        mt.barres.quitterPastille()
        mt.barres.verifierSouris()
        XCTAssertNotNil(mt.barres.survol, "les miniatures comptent comme la barre")
        XCTAssertEqual(mt.apercus?.ouvert, true)
        XCTAssertFalse(mt.barres.sourisSurUneBarre(), "la règle des barres seules ne change pas")
        XCTAssertTrue(mt.barres.sourisSurBarreOuApercus())
    }

    func testSortieDuPanneau_refermeEtRevientAuBureauDeDepart() throws {
        let mt = monter()
        try mt.survolerLogo()
        try mt.sourisSurLePanneau()
        mt.barres.quitterPastille()
        mt.quitterLogo()
        mt.sourisAilleurs()
        mt.apercus?.quitterPanneau()
        mt.attendre(self, "fermés") { mt.apercus?.ouvert == false }
        XCTAssertEqual(mt.apercus?.panel.isVisible, false)
        XCTAssertEqual(mt.apercus?.panel.vue.nombreCalques, 0, "calques des miniatures retirés")
        XCTAssertNil(mt.barres.survol)
        XCTAssertEqual(mt.bascule.demandes.map(\.0), [2, 1], "retour au bureau de départ")
    }

    func testLogoQuitte_versAilleurs_refermeApresLaGrace() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente: attente)
        try mt.survolerLogo()
        try mt.sourisSurLaBarre()
        mt.quitterLogo()
        XCTAssertEqual(mt.apercus?.ouvert, true, "pas tout de suite : la souris peut aller au panneau")
        await attente.avancer(.milliseconds(240))
        XCTAssertEqual(mt.apercus?.ouvert, true, "pas avant 0,25 s")
        await attente.avancer(.milliseconds(20))
        XCTAssertEqual(mt.apercus?.ouvert, false)
        XCTAssertNotNil(mt.barres.survol, "souris encore sur la barre : le survol continue")
    }

    /// Entre la barre de menus et le panneau, sous la pastille tenue, la souris peut rester le temps qu'il faut :
    /// rien ne se referme (ailleurs dans le passage, Top Dock se referme si elle y reste, `SortiePassageTests`) ;
    /// partie ailleurs, le filet referme les aperçus et ramène le bureau de départ.
    func testPassageSousLaPastilleTenue_laSourisYReste_lesApercusRestent() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente: attente)
        let horloge = mt.horloge
        mt.barres.horloge = { horloge.maintenant }
        try mt.survolerLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let panneau = apercus.panel.corps
        mt.ecrans.souris = CGPoint(x: panneau.midX, y: (panneau.maxY + barre.cadre.minY) / 2)
        XCTAssertEqual(mt.barres.lieuPassage(mt.ecrans.souris), .ailleurs, "sous la pastille tenue")
        mt.barres.quitterPastille()
        mt.quitterLogo()
        XCTAssertTrue(mt.barres.sourisSurApercus(), "entre la barre de menus et le panneau")
        await attente.avancer(.milliseconds(400))
        mt.horloge.avancer(60)
        await attente.avancer(.milliseconds(400))
        XCTAssertTrue(apercus.ouvert, "la souris peut rester dans le passage")
        XCTAssertNotNil(mt.barres.survol)
        mt.sourisAilleurs()
        await attente.avancer(.milliseconds(300))
        XCTAssertFalse(apercus.ouvert, "partie ailleurs : refermés")
        XCTAssertEqual(mt.bascule.demandes.map(\.0), [2, 1], "retour au bureau de départ")
    }

    func testFiletDeLaSouris_fermeLesAperçusOrphelins() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente: attente)
        mt.regler { $0.survol = .clicSeulement }
        try mt.sourisSurLaBarre()
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: 10)
        XCTAssertEqual(mt.apercus?.ouvert, true)
        XCTAssertNil(mt.barres.survol)
        // La souris part sans qu'aucune sortie ne soit vue.
        mt.sourisAilleurs()
        await attente.avancer(.milliseconds(260))
        XCTAssertEqual(mt.apercus?.ouvert, false, "le filet tourne aussi pour les aperçus")
    }

    // MARK: - Clics

    func testClicSurUneMiniature_metLaFenetreAuPremierPlan() async throws {
        let mt = monter()
        try mt.survolerLogo()
        mt.apercus?.cliquer(1)
        XCTAssertEqual(mt.apercus?.ouvert, false)
        await attendreQue("premier plan") { mt.actions.premierPlan.map(\.id) == [11] }
        XCTAssertEqual(mt.actions.premierPlan.map(\.id), [11])
        XCTAssertEqual(mt.bascule.demandes.last?.0, 2, "le bureau de la fenêtre est validé")
        XCTAssertNil(mt.barres.survol)
    }

    func testClic_pastilleRetrouveeAuMomentDuClic() async throws {
        let mt = monter()
        try mt.survolerLogo()
        // Un bureau ajouté devant : la pastille du bureau 2 a changé de rang.
        mt.espaces.ecrans = [Fabrique.bureaux("A", [9, 1, 2, 3], actif: 1), Fabrique.bureaux("B", [7, 8], actif: 7)]
        mt.barres.rafraichir(force: true)
        mt.apercus?.cliquer(0)
        await attendreQue("premier plan") { !mt.actions.premierPlan.isEmpty }
        XCTAssertEqual(mt.bascule.demandes.last?.0, 2)
        XCTAssertEqual(mt.actions.premierPlan.map(\.id), [10])
    }

    func testClic_bureauDisparu_rienNeSePasse() async throws {
        let mt = monter()
        mt.regler { $0.survol = .clicSeulement }
        try mt.sourisSurLaBarre()
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: 10)
        let apercus = try XCTUnwrap(mt.apercus)
        // Le bureau 2 est supprimé entre l'ouverture et le clic (sans redisposition).
        mt.barres.barres["A"]?.contenus.removeAll { $0.bureau == 2 }
        mt.espaces.ecrans = [Fabrique.bureaux("A", [1, 3], actif: 1), Fabrique.bureaux("B", [7, 8], actif: 7)]
        apercus.cliquer(0)
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertTrue(mt.actions.premierPlan.isEmpty)
        XCTAssertTrue(mt.bascule.demandes.isEmpty)
    }

    func testClicSurLaBarre_ouMenu_refermeLesAperçus() throws {
        let mt = monter()
        try mt.survolerLogo()
        mt.barres.cliquer(identifiant: "A", index: 0)
        XCTAssertEqual(mt.apercus?.ouvert, false)
        try mt.survolerLogo()
        mt.barres.ignorerJusquaSortie = false
        try mt.survolerLogo()
        mt.barres.ouvrirMenuContextuel = { _, _, _ in }
        let panel = try XCTUnwrap(mt.barres.barres["A"]?.panel)
        let evenement = try XCTUnwrap(BarresController.evenementClicDroit(NSPoint(x: 5, y: 5), panel: panel))
        mt.barres.ouvrirMenu(identifiant: "A", index: 1, fenetre: 10, evenement: evenement)
        XCTAssertEqual(mt.apercus?.ouvert, false)
    }

    func testClicDroitSurUneMiniature_menuDuLogoDeCetteFenetre() throws {
        let mt = monter()
        try mt.survolerLogo()
        var menus: [String] = []
        mt.barres.ouvrirMenuContextuel = { menu, _, _ in
            menus.append(menu.items.filter { !$0.isSeparatorItem }.map(\.title).joined(separator: "|"))
        }
        let cellule = try XCTUnwrap(mt.apercus?.panel.vue.disposition?.cellules[1])
        mt.apercus?.panel.vue.cliquerDroit(a: NSPoint(x: cellule.midX, y: cellule.midY))
        XCTAssertEqual(menus.count, 1)
        XCTAssertEqual(mt.apercus?.ouvert, false)
    }

    func testApresUnClic_pasDAperçusAvantLaSortie() throws {
        let mt = monter()
        try mt.sourisSurLaBarre()
        mt.barres.cliquer(identifiant: "A", index: 1)
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: 10)
        XCTAssertEqual(mt.apercus?.ouvert, false)
    }

    // MARK: - Interception

    func testInterception_accepteLePanneauEtSesClics() async throws {
        let interception = InterceptionFactice()
        let mt = monter(interception: interception)
        try mt.survolerLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        await attendreQue("panneau dans les zones") { interception.zones.fenetres.contains(apercus.panel.windowNumber) }
        XCTAssertTrue(interception.zones.fenetres.contains(apercus.panel.windowNumber))
        let zone = try XCTUnwrap(apercus.zoneClic?.cadre)
        XCTAssertTrue(interception.zones.cadres.contains(zone))
        let cellule = try XCTUnwrap(apercus.panel.vue.disposition?.cellules[1])
        let point = CGPoint(x: zone.minX + cellule.midX, y: zone.minY + cellule.midY)
        XCTAssertTrue(interception.simuler(.appui(.gauche), en: point, fenetre: apercus.panel.windowNumber))
        XCTAssertTrue(interception.simuler(.relache(.gauche), en: point))
        await attendreQue("premier plan") { !mt.actions.premierPlan.isEmpty }
        XCTAssertEqual(mt.actions.premierPlan.map(\.id), [11])
        XCTAssertFalse(interception.zones.fenetres.contains(apercus.panel.windowNumber), "panneau fermé")
    }

    // MARK: - Mode réduit et réglage

    func testModeReduit_pasDAperçusNiDeCapture() async throws {
        let mt = monter()
        mt.autorise = false
        try mt.survolerLogo()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(mt.apercus?.ouvert, false)
        XCTAssertTrue(mt.captureur.appels.isEmpty)
    }

    func testRefusDeMacOS_fermeLePanneau() throws {
        let mt = monter()
        mt.captureur.refus = true
        try mt.survolerLogo()
        mt.attendre(self, "fermés") { mt.apercus?.ouvert == false }
        XCTAssertTrue(mt.barres.lignesDiagnostic()
            .contains { $0.hasPrefix("Captures des aperçus : SUSPENDUES") })
        mt.apercus?.fermer()
        try mt.survolerLogo(11)
        XCTAssertEqual(mt.apercus?.ouvert, false, "mode réduit après le refus")
        // Le refus date : les prochains aperçus réessaieront, le diagnostic ne les dit plus suspendus.
        mt.horloge.avancer(CapturesEnCache.dureeRefus)
        XCTAssertFalse(mt.barres.lignesDiagnostic().contains { $0.hasPrefix("Captures des aperçus") })
    }

    // MARK: - Performance

    func testOuverture_sousHuitMillisecondes() throws {
        let mt = monter()
        let ids = (100 ..< 112).map { CGWindowID($0) }
        mt.index.fenetresParBureau[2] = ids.map { Fenetre(id: $0, pid: 1, bundle: "app") }
        mt.fenetres.descriptions = ids.map { Fabrique.description($0, pid: 1) }
        mt.barres.rafraichir(force: true)
        let logo = try mt.logo()
        let apercus = try XCTUnwrap(mt.apercus)
        // Première ouverture : création du panneau et du verre.
        apercus.ouvrir(logo)
        apercus.fermer()
        // Médiane du temps processeur du fil, et minimum du temps mural : un Mac chargé ne fait pas échouer
        // le test, un blocage systématique (attente, verrou) le fait échouer.
        var processeur: [Double] = []
        var mural = Double.infinity
        for _ in 0 ..< 11 {
            let debut = Self.tempsProcesseurDuFil()
            let debutMural = ContinuousClock.now
            apercus.ouvrir(logo)
            let duree = ContinuousClock.now - debutMural
            processeur.append(Self.tempsProcesseurDuFil() - debut)
            mural = min(mural, Double(duree.components.seconds) * 1000 + Double(duree.components.attoseconds) / 1e15)
            apercus.fermer()
        }
        let mediane = processeur.sorted()[processeur.count / 2]
        XCTAssertLessThan(mediane, 8, "ouverture de 12 miniatures : \(mediane) ms de processeur (médiane)")
        XCTAssertLessThan(mural, 8, "ouverture de 12 miniatures : \(mural) ms au mieux (temps mural)")
    }

    /// Temps processeur consommé par le fil appelant, en millisecondes.
    private static func tempsProcesseurDuFil() -> Double {
        var temps = timespec()
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &temps)
        return Double(temps.tv_sec) * 1000 + Double(temps.tv_nsec) / 1e6
    }
}
