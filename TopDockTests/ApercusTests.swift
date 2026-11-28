import XCTest
@testable import TopDock

/// Aperçus des fenêtres : choix, délais, captures au survol seulement (une à la fois).
@MainActor
final class ApercusTests: XCTestCase {
    private func monter(
        interception: InterceptionFactice? = nil,
        attente: AttenteFactice? = nil
    ) -> MontageApercus {
        let montage = MontageApercus(interception: interception, attente: attente)
        addTeardownBlock { @MainActor in montage.barres.masquer() }
        return montage
    }

    // MARK: - Repos

    func testAucuneCaptureAuRepos() async throws {
        let mt = monter()
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertTrue(mt.captureur.appels.isEmpty, "aucune capture sans survol d'un logo")
        XCTAssertEqual(mt.apercus?.ouvert, false)
        try mt.sourisSurLaBarre()
        mt.barres.entrer(identifiant: "A", index: 1)
        mt.quitterLogo()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(mt.captureur.appels.isEmpty)
    }

    // MARK: - Choix des fenêtres

    func testChoix_memeAppMemeBureau_dansLOrdreDesLogos() {
        let contenu = ContenuPastille(bureau: 2, numero: 2, fenetres: [
            Fenetre(id: 10, pid: 1, bundle: "app"),
            Fenetre(id: 12, pid: 2, bundle: "autre"),
            Fenetre(id: 11, pid: 1, bundle: "app"),
        ])
        XCTAssertEqual(ChoixApercus.fenetres(de: contenu.fenetres[2], dans: contenu).map(\.id), [10, 11])
        XCTAssertEqual(ChoixApercus.fenetres(de: contenu.fenetres[1], dans: contenu).map(\.id), [12])
        let fermee = Fenetre(id: 99, pid: 5, bundle: "partie")
        XCTAssertEqual(ChoixApercus.fenetres(de: fermee, dans: contenu), [fermee])
        XCTAssertTrue(ChoixApercus.memeApp(que: fermee, dans: contenu).isEmpty)
    }

    func testPlafond_douzeMiniatures_leLogoSurvoleToujoursParmiElles() {
        let fenetres = (1 ... 40).map { Fenetre(id: CGWindowID($0), pid: 1, bundle: "app") }
        let (montrees, reste) = ChoixApercus.plafonner(fenetres, garder: fenetres[30])
        XCTAssertEqual(montrees.count, 12)
        XCTAssertEqual(reste, 28)
        XCTAssertTrue(montrees.contains(fenetres[30]))
    }

    func testSurvolDUnLogo_ouvreLesFenetresDeLAppSurCeBureau() throws {
        let mt = monter()
        try mt.survolerLogo(11)
        XCTAssertEqual(mt.apercus?.fenetres.map(\.id), [10, 11], "pas la fenêtre 30 du bureau 3, ni celle d'« autre »")
        XCTAssertEqual(mt.apercus?.panel.isVisible, true)
        XCTAssertEqual(mt.apercus?.panel.vue.nombre, 2)
        XCTAssertEqual(mt.apercus?.panel.vue.surbrillance(1) ?? 0, 0.45, accuracy: 0.01, "miniature du logo survolé")
    }

    func testQuaranteFenetres_toutesSurUneBandeQuiDefile_dansLEcran() throws {
        let mt = monter()
        let ids = (100 ..< 140).map { CGWindowID($0) }
        mt.index.fenetresParBureau[2] = ids.map { Fenetre(id: $0, pid: 1, bundle: "app") }
        mt.fenetres.descriptions = ids.map { Fabrique.description($0, pid: 1) }
        mt.barres.rafraichir(force: true)
        try mt.survolerLogo(100)
        // Plus de « +N » : toutes sur la bande, qui défile dans un panneau tenu dans l'écran.
        XCTAssertEqual(mt.apercus?.panel.vue.nombre, 40)
        XCTAssertEqual(mt.apercus?.panel.vue.textePlus, "")
        XCTAssertNotNil(mt.apercus?.panel.vue.disposition?.bande)
        let panneau = try XCTUnwrap(mt.apercus?.panel.corps)
        XCTAssertGreaterThanOrEqual(panneau.minX, mt.ecranA.cadre.minX)
        XCTAssertLessThanOrEqual(panneau.maxX, mt.ecranA.cadre.maxX)
        XCTAssertGreaterThanOrEqual(panneau.minY, mt.ecranA.cadre.minY)
    }

    // MARK: - Délais

    func testDelaiDeSurvol_avantLOuverture() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente: attente)
        mt.regler { $0.delaiApercus = 0.2 }
        try mt.survolerLogo()
        XCTAssertEqual(mt.apercus?.ouvert, false)
        XCTAssertEqual(mt.apercus?.ouvertureEnAttente, true)
        await attente.avancer(.milliseconds(190))
        XCTAssertEqual(mt.apercus?.ouvert, false, "pas avant 0,2 s")
        await attente.avancer(.milliseconds(20))
        XCTAssertEqual(mt.apercus?.ouvert, true)
        XCTAssertEqual(mt.attentes.first, .milliseconds(200))
    }

    func testLogoQuitteAvantLeDelai_rienNeSOuvre() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente: attente)
        mt.regler { $0.delaiApercus = 0.2 }
        try mt.survolerLogo()
        mt.quitterLogo()
        await attente.avancer(.milliseconds(300))
        XCTAssertEqual(mt.apercus?.ouvert, false)
        XCTAssertTrue(mt.captureur.appels.isEmpty)
    }

    func testLoupeActive_delaiCourtMaisPasNul() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente: attente)
        let apercus = try XCTUnwrap(mt.apercus)
        apercus.delai = 5
        try apercus.survoler(mt.logo(), loupe: true)
        XCTAssertFalse(apercus.ouvert, "pas zéro")
        await attente.avancer(.milliseconds(90))
        XCTAssertFalse(apercus.ouvert)
        await attente.avancer(.milliseconds(20))
        XCTAssertTrue(apercus.ouvert)
        XCTAssertEqual(mt.attentes.last, Apercus.delaiLoupe)
    }

    func testAutreApp_apresLaVisee_annuleeSiLaSourisEntreSurLePanneau() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente: attente)
        try mt.survolerLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: 12)
        XCTAssertEqual(apercus.fenetres.map(\.id), [10, 11], "visée : pas tout de suite")
        XCTAssertTrue(apercus.changementEnAttente)
        // La souris descend en diagonale et arrive sur le panneau.
        apercus.panel.vue.entree?()
        await attente.avancer(.milliseconds(200))
        XCTAssertEqual(apercus.fenetres.map(\.id), [10, 11])
        // Sur le logo d'« autre » sans aller au panneau : passage après la visée.
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: 10)
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: 12)
        await attente.avancer(.milliseconds(110))
        XCTAssertEqual(apercus.fenetres.map(\.id), [10, 11], "pas avant 0,12 s")
        await attente.avancer(.milliseconds(20))
        XCTAssertEqual(apercus.fenetres.map(\.id), [12])
        XCTAssertTrue(mt.attentes.contains(Apercus.visee))
    }

    // MARK: - Captures

    func testOuverture_capturesDesMiniaturesUneALaFois() throws {
        let mt = monter()
        mt.captureur.delai = .milliseconds(10)
        try mt.survolerLogo()
        mt.attendreCaptures(self)
        XCTAssertEqual(mt.captureur.appels.map(\.fenetre), [10, 11])
        XCTAssertEqual(mt.captureur.maxEnCours, 1)
        mt.attendre(self, "affichées") { mt.apercus?.panel.vue.capture(1) != nil }
        XCTAssertEqual(mt.apercus?.panel.vue.indiceAncienne(0), false, "bureau survolé : affiché")
    }

    func testBalayageRapide_jamaisDeuxCapturesEnMemeTemps() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente: attente)
        mt.captureur.delai = .milliseconds(15)
        try mt.survolerLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        // Survol d'une miniature pendant l'ouverture, puis passage d'une miniature à l'autre.
        apercus.survolerMiniature(0)
        await attente.avancer(.milliseconds(450))
        apercus.panel.vue.surligner(1)
        apercus.survolerMiniature(1)
        // Balayage de logos.
        for fenetre: CGWindowID in [12, 10, 12, 10] {
            mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: fenetre)
            await attente.avancer(.milliseconds(130))
        }
        await attente.avancer(.milliseconds(500))
        try await mt.finirCaptures()
        XCTAssertEqual(mt.captureur.maxEnCours, 1)
    }

    func testBureauNonAffiche_indiceDImageAncienne() throws {
        let mt = monter()
        mt.regler { $0.survol = .clicSeulement }
        try mt.sourisSurLaBarre()
        mt.barres.survolerLogo(identifiant: "A", index: 2, fenetre: 30)
        mt.attendre(self, "affichée") { mt.apercus?.panel.vue.capture(0) != nil }
        XCTAssertEqual(mt.apercus?.panel.vue.indiceAncienne(0), true)
    }

    func testReouverture_lesCapturesRecentesServent() throws {
        let mt = monter()
        try mt.survolerLogo()
        mt.attendreCaptures(self)
        mt.apercus?.fermer()
        try mt.survolerLogo()
        XCTAssertNotNil(mt.apercus?.panel.vue.capture(0), "capture du cache affichée tout de suite")
        mt.attendreCaptures(self)
        XCTAssertEqual(mt.captureur.appels.count, 2, "limite de fréquence : pas de nouvelle capture")
    }

    func testSurvolDUneMiniature_apresUnePause_captureEnTailleReelleSeulement() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente: attente)
        try mt.survolerLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        apercus.panel.vue.surligner(0)
        apercus.survolerMiniature(0)
        XCTAssertFalse(apercus.reel.isVisible, "jamais une miniature agrandie")
        await attente.avancer(.milliseconds(390))
        XCTAssertFalse(apercus.reel.isVisible, "pas avant la pause de 0,4 s")
        await attente.avancer(.milliseconds(20))
        try await mt.finirCaptures()
        await attente.laisserTourner()
        XCTAssertTrue(apercus.reel.isVisible)
        XCTAssertNil(mt.captureur.appels.last?.boite, "capture en taille réelle")
        // Coordonnées du haut (50100, 100, 800 × 500) → AppKit, écran de 1080 pt de haut.
        XCTAssertEqual(apercus.reel.frame, CGRect(x: 50100, y: 1080 - 600, width: 800, height: 500))
        XCTAssertTrue(apercus.reel.ignoresMouseEvents, "transparent aux clics")
        XCTAssertEqual(apercus.reel.indice.opacity, 0)
        // Entre deux miniatures, l'aperçu reste (`FluiditeApercusTests`) ; hors du panneau, il s'en va.
        apercus.quitterPanneau()
        XCTAssertFalse(apercus.reel.isVisible)
        XCTAssertLessThanOrEqual(apercus.reel.frame.width, 1, "cadre minuscule : mémoire libérée")
    }

    func testTailleReelleDesactivee_rienAuSurvolDUneMiniature() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente: attente)
        mt.regler {
            $0.apercusCourant.tailleReelle = false
            $0.apercusAutres.tailleReelle = false
        }
        try mt.survolerLogo()
        try await mt.finirCaptures()
        let avant = mt.captureur.appels.count
        mt.apercus?.panel.vue.surligner(0)
        mt.apercus?.survolerMiniature(0)
        await attente.avancer(.milliseconds(600))
        try await mt.finirCaptures()
        XCTAssertEqual(mt.apercus?.reel.isVisible, false)
        XCTAssertEqual(mt.captureur.appels.count, avant)
    }
}
