import XCTest
@testable import TopDock

/// « + » propre à chaque écran : juste à droite des pastilles des bureaux de
/// l'écran survolé, jamais après l'étagère ; la souris passe aux pastilles d'un autre écran, il les suit et y crée
/// le bureau. La pastille sous la souris ne bouge pas.
@MainActor
final class PlusParEcranTests: XCTestCase {
    private struct Banc {
        let mt: Montage
        let gestion: GestionBureauxFactice
        let attente: AttenteFactice
    }

    private let source = AppsOuvertesFactices()
    private let donnees = DonneesApps()

    /// Écran A seul avec une étagère (Mail ouvert sans fenêtre).
    private func monterEtagere() -> Banc {
        let gestion = GestionBureauxFactice()
        let attente = AttenteFactice()
        let mt = Montage(attente: attente, gestionBureaux: gestion, apps: donnees, appsOuvertes: source)
        gestion.espaces = mt.espaces
        mt.index.fenetresParBureau[1] = [Fenetre(id: 10, pid: 4, bundle: "app.a")]
        source.apps = [AppOuverte(bundle: "app.a", pid: 4), AppOuverte(bundle: "com.apple.mail", pid: 6)]
        mt.barres.reglages.appsSansFenetre = .ouvertes
        return finir(mt, gestion: gestion, attente: attente)
    }

    /// A (2560 pt) avec B à sa gauche, bureaux unifiés : les pastilles de B arrivent à gauche au survol.
    private func monterDeuxEcrans() -> Banc {
        let gestion = GestionBureauxFactice()
        let attente = AttenteFactice()
        let mt = Montage(
            autresEcrans: [Fabrique.ecran("A", x: 0, largeur: 2560), Fabrique.ecran("B", x: -1920)],
            attente: attente,
            gestionBureaux: gestion
        )
        gestion.espaces = mt.espaces
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 2560, finMenus: 900, debutIcones: 900)
        mt.index.fenetresParBureau = [1: [Fenetre(id: 10, pid: 4, bundle: "app.a")]]
        var reglages = mt.barres.reglages
        reglages.porteeBureaux = .unifie
        reglages.autresEcransAuSurvol = true
        reglages.survol = .clicSeulement
        mt.barres.reglages = reglages
        return finir(mt, gestion: gestion, attente: attente)
    }

    private func finir(_ mt: Montage, gestion: GestionBureauxFactice, attente: AttenteFactice) -> Banc {
        mt.barres.operationsBureaux.signaler = { XCTFail("échec signalé : \($0.texte)") }
        mt.barres.operationsBureaux.annoncer = { _ in }
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return Banc(mt: mt, gestion: gestion, attente: attente)
    }

    /// Bord gauche de la pastille du bureau `bureau` de la barre A, à l'écran.
    private func bordGauche(_ mt: Montage, bureau: UInt64) throws -> CGFloat {
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let disposition = try XCTUnwrap(barre.disposition)
        let rang = try XCTUnwrap(barre.contenus.firstIndex { $0.bureau == bureau })
        return barre.cadre.minX + disposition.pastilles[rang].x
    }

    /// La souris au milieu de la pastille du bureau `bureau`, puis l'entrée sur elle.
    private func entrer(_ mt: Montage, bureau: UInt64) throws {
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let disposition = try XCTUnwrap(barre.disposition)
        let rang = try XCTUnwrap(barre.contenus.firstIndex { $0.bureau == bureau })
        let pastille = disposition.pastilles[rang]
        mt.ecrans.souris = CGPoint(x: barre.cadre.minX + pastille.x + pastille.largeur / 2, y: barre.panel.frame.midY)
        mt.barres.entrer(identifiant: "A", index: rang)
    }

    /// Nom du « + » de la barre A pour VoiceOver.
    private func libelleAjout(_ mt: Montage) throws -> String? {
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let ajout = vue.enfantsAccessibles.compactMap { $0 as? ElementAjout }.first { $0.garde == nil }
        return try XCTUnwrap(ajout).accessibilityLabel()
    }

    /// Bureau de la pastille que suit le « + » de la barre A.
    private func suivi(_ mt: Montage) throws -> UInt64 {
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let bouton = try XCTUnwrap(barre.disposition?.boutonAjout, "« + » affiché")
        return try XCTUnwrap(barre.contenus[safe: bouton.apres]?.bureau)
    }

    func testSurvolDeLEtagere_lePlusApresLesBureauxEtAvantLEtagere() async throws {
        let banc = monterEtagere()
        let mt = banc.mt
        let etagere = try XCTUnwrap(mt.barres.barres["A"]?.contenus.last { $0.etagere }?.bureau)
        let avant = try bordGauche(mt, bureau: etagere)
        try entrer(mt, bureau: etagere)
        XCTAssertNotNil(mt.barres.survol, "le survol commence aussi sur l'étagère")
        XCTAssertEqual(mt.demandes, [], "sans changer de bureau")
        await banc.attente.avancer(.milliseconds(300))
        mt.barres.finirGlissement("A")

        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let disposition = try XCTUnwrap(barre.disposition)
        let bouton = try XCTUnwrap(disposition.boutonAjout, "le « + » vient au survol de l'étagère")
        XCTAssertEqual(try suivi(mt), 3, "après le dernier bureau")
        let derniere = disposition.pastilles[bouton.apres]
        let rangEtagere = try XCTUnwrap(barre.contenus.firstIndex { $0.bureau == etagere })
        XCTAssertGreaterThanOrEqual(bouton.x, derniere.x + derniere.largeur, "à droite des bureaux")
        XCTAssertLessThanOrEqual(bouton.x + bouton.largeur, disposition.pastilles[rangEtagere].x, "avant l'étagère")
        XCTAssertEqual(try bordGauche(mt, bureau: etagere), avant, accuracy: 0.5, "l'étagère sous la souris reste")
        XCTAssertEqual(mt.barres.ecranDuBouton("A"), "A")

        // Retour sur un bureau de l'écran : le « + » ne bouge pas.
        try entrer(mt, bureau: 1)
        XCTAssertEqual(try suivi(mt), 3)
    }

    func testZones_lePlusAuMilieuNeCoupePasLesPastilles() async throws {
        let banc = monterEtagere()
        let mt = banc.mt
        try entrer(mt, bureau: 2)
        await banc.attente.avancer(.milliseconds(300))
        mt.barres.finirGlissement("A")
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let disposition = try XCTUnwrap(barre.disposition)
        let bouton = try XCTUnwrap(disposition.boutonAjout)
        let vue = barre.panel.vue
        // Glissements finis (0,35 s) : les zones sont celles de l'arrivée, sans les couches de présentation.
        try await Task.sleep(for: .milliseconds(400))
        let zone = try XCTUnwrap(vue.boutonAjout.zone(hauteur: vue.hauteurBarre))
        // Le « + » cliqué, rien d'autre ; de part et d'autre, la dernière pastille des bureaux puis l'étagère.
        XCTAssertNil(vue.pastille(a: NSPoint(x: zone.midX, y: vue.hauteurBarre / 2)))
        XCTAssertEqual(vue.pastille(a: NSPoint(x: zone.minX - 1, y: vue.hauteurBarre / 2)), bouton.apres)
        XCTAssertEqual(vue.pastille(a: NSPoint(x: zone.maxX + 1, y: vue.hauteurBarre / 2)), bouton.apres + 1)
        // Sa zone s'arrête au milieu de l'écart avec l'étagère, comme elle commence au milieu de celui d'avant.
        XCTAssertEqual(
            zone.maxX,
            vue.rangee.frame.minX + disposition.pastilles[bouton.apres + 1].x - (bouton.x - bouton.debutZone),
            accuracy: 0.01
        )

        // VoiceOver : le « + » après les logos de la pastille qu'il suit, avant l'étagère, comme à l'écran.
        let enfants = vue.enfantsAccessibles
        let rangAjout = try XCTUnwrap(enfants.firstIndex { $0 is ElementAjout })
        let etagere = try XCTUnwrap(barre.contenus.last?.bureau)
        let rangEtagere = try XCTUnwrap(enfants.firstIndex { ($0 as? ElementPastille)?.bureau == etagere })
        XCTAssertEqual(rangAjout + 1, rangEtagere)
        let cadre = try XCTUnwrap(enfants[rangAjout] as? ElementAjout).accessibilityFrame()
        XCTAssertEqual(cadre.minX, try vue.pastilleAccessible(3).accessibilityFrame().maxX, accuracy: 0.01)
        XCTAssertEqual(cadre.maxX, try vue.pastilleAccessible(etagere).accessibilityFrame().minX, accuracy: 0.01)
    }

    func testSurvolDesBureauxDeB_lePlusLesSuitEtYCreeLeBureau() async throws {
        let banc = monterDeuxEcrans()
        let mt = banc.mt
        try entrer(mt, bureau: 1)
        await banc.attente.avancer(.milliseconds(300))
        mt.barres.finirGlissement("A")
        let contenus = try XCTUnwrap(mt.barres.barres["A"]?.contenus)
        XCTAssertEqual(contenus.map(\.bureau), [7, 8, 1, 2, 3], "les bureaux de B arrivés à gauche")
        XCTAssertEqual(try suivi(mt), 3, "d'abord après les bureaux de A")

        let avant = try bordGauche(mt, bureau: 8)
        try entrer(mt, bureau: 8)
        mt.barres.finirGlissement("A")
        XCTAssertEqual(try suivi(mt), 8, "passé après les bureaux de B")
        XCTAssertEqual(try bordGauche(mt, bureau: 8), avant, accuracy: 0.5, "la pastille sous la souris reste")
        XCTAssertEqual(mt.barres.ecranDuBouton("A"), "B")
        XCTAssertEqual(mt.barres.barres["A"]?.disposition?.pastilles.count, 5, "un seul « + »")
        let numero = try XCTUnwrap(mt.barres.barres["A"]?.contenus.first { $0.bureau == 8 }?.numeroEcran)
        XCTAssertEqual(try libelleAjout(mt), "Nouveau bureau sur l'écran \(numero)", "VoiceOver nomme l'écran")

        mt.barres.cliquerAjout(identifiant: "A")
        await attendreQue("bureau créé sur B") { banc.gestion.creations == ["B"] }
        XCTAssertNil(mt.barres.survol, "le survol s'arrête")

        // Retour sur A au survol suivant : le « + » revient après ses bureaux.
        mt.barres.barres["A"]?.ignorerJusqua = .distantPast
        mt.barres.ignorerJusquaSortie = false
        try entrer(mt, bureau: 2)
        await banc.attente.avancer(.milliseconds(300))
        XCTAssertEqual(try suivi(mt), 3)
    }

    func testRetourSurA_lePlusQuitteBPourA() async throws {
        let banc = monterDeuxEcrans()
        let mt = banc.mt
        try entrer(mt, bureau: 1)
        await banc.attente.avancer(.milliseconds(300))
        try entrer(mt, bureau: 7)
        XCTAssertEqual(try suivi(mt), 8)
        let avant = try bordGauche(mt, bureau: 2)
        try entrer(mt, bureau: 2)
        XCTAssertEqual(try suivi(mt), 3, "revenu après les bureaux de A")
        XCTAssertEqual(try bordGauche(mt, bureau: 2), avant, accuracy: 0.5)
        XCTAssertEqual(mt.barres.ecranDuBouton("A"), "A")
        XCTAssertEqual(try libelleAjout(mt), "Nouveau bureau")
    }

    /// Pastilles de B permanentes dans la barre de A : un survol commencé sur l'une d'elles, sans changer de
    /// bureau, montre le « + » après elles.
    func testSurvolCommenceSurB_lePlusApresSesBureaux() async throws {
        let banc = monterDeuxEcrans()
        let mt = banc.mt
        mt.barres.reglages.autresEcransAuSurvol = false
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.map(\.bureau), [1, 2, 3, 7, 8], "B après A, en permanence")
        try entrer(mt, bureau: 8)
        XCTAssertNotNil(mt.barres.survol, "le survol commence sur la pastille de B")
        XCTAssertEqual(mt.demandes, [], "sans changer de bureau")
        await banc.attente.avancer(.milliseconds(300))
        XCTAssertEqual(try suivi(mt), 8, "après les bureaux de B")
        XCTAssertEqual(mt.barres.ecranDuBouton("A"), "B")
    }
}

// MARK: - Délai, fondu, messages, autres cas

extension PlusParEcranTests {
    // MARK: Délai avant d'afficher le bureau

    /// Un survol commencé sur l'étagère n'a montré aucun bureau : le premier bureau survolé attend le délai.
    func testDelai_survolCommenceSurLEtagere_lePremierBureauAttend() async throws {
        let banc = monterEtagere()
        let mt = banc.mt
        mt.barres.reglages.delaiSurvolPastille = 0.3
        let etagere = try XCTUnwrap(mt.barres.barres["A"]?.contenus.last { $0.etagere }?.bureau)
        try entrer(mt, bureau: etagere)
        try entrer(mt, bureau: 2)
        XCTAssertEqual(mt.demandes, [], "pas avant le délai")
        await banc.attente.avancer(.milliseconds(310))
        await attendreQue("bureau 2 montré après le délai") { mt.demandes == [2] }
        try entrer(mt, bureau: 3)
        XCTAssertEqual(mt.demandes, [2, 3], "d'une pastille à l'autre : aussitôt")
    }

    /// Pastilles de B permanentes dans la barre de A : la souris arrive droit sur l'une d'elles, B attend le délai.
    func testDelai_entreeDirecteSurUnePastilleDeB_attend() async throws {
        let banc = monterDeuxEcrans()
        let mt = banc.mt
        var reglages = mt.barres.reglages
        reglages.autresEcransAuSurvol = false
        reglages.survol = .basculeInstantanee
        reglages.delaiSurvolPastille = 0.3
        mt.barres.reglages = reglages
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        try entrer(mt, bureau: 8)
        XCTAssertEqual(mt.demandes, [], "pas avant le délai")
        await banc.attente.avancer(.milliseconds(310))
        await attendreQue("B montre le bureau 8 après le délai") { mt.demandes == [8] }
    }

    /// Survol commencé sur une pastille de B, délai réglé : B montre son bureau après le délai, puis un bureau de A
    /// s'affiche aussitôt (le survol a déjà montré un bureau).
    func testDelai_apresUnBureauDeBMontre_ABasculeAussitot() async throws {
        let banc = monterDeuxEcrans()
        let mt = banc.mt
        var reglages = mt.barres.reglages
        reglages.autresEcransAuSurvol = false
        reglages.survol = .basculeInstantanee
        reglages.delaiSurvolPastille = 0.3
        mt.barres.reglages = reglages
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        try entrer(mt, bureau: 8)
        await banc.attente.avancer(.milliseconds(310))
        await attendreQue("B montre le bureau 8 après le délai") { mt.demandes == [8] }
        try entrer(mt, bureau: 2)
        await attendreQue("A montre le bureau 2 sans attendre") { mt.demandes.last == 2 }
    }

    /// Survol commencé sur une pastille de B, délai réglé : la souris passe vite sur un bureau de A, le « + » quitte
    /// les bureaux de B pour ceux de A sans attendre le délai (il ne change pas de bureau).
    func testDelai_lePlusSuitLesBureauxDeASansAttendre() async throws {
        let banc = monterDeuxEcrans()
        let mt = banc.mt
        var reglages = mt.barres.reglages
        reglages.autresEcransAuSurvol = false
        reglages.survol = .basculeInstantanee
        reglages.delaiSurvolPastille = 0.3
        mt.barres.reglages = reglages
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        try entrer(mt, bureau: 8)
        await banc.attente.avancer(.milliseconds(100))
        mt.barres.finirGlissement("A")
        XCTAssertEqual(try suivi(mt), 8, "après les bureaux de B")
        XCTAssertEqual(mt.demandes, [], "B attend encore le délai")
        try entrer(mt, bureau: 2)
        XCTAssertEqual(try suivi(mt), 3, "après les bureaux de A, sans attendre")
        XCTAssertEqual(mt.demandes, [], "A attend le délai")
    }

    /// Passé des bureaux de A à ceux de B, le « + » repart d'une opacité nulle (fondu court), même si la couche de
    /// présentation dit encore l'opacité de son ancienne place.
    func testPassageDeAaB_lePlusReapparaitEnFonduDepuisZero() async throws {
        let banc = monterDeuxEcrans()
        let mt = banc.mt
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        figerFondu(vue, a: 0)
        try entrer(mt, bureau: 1)
        await banc.attente.avancer(.milliseconds(300))
        mt.barres.finirGlissement("A")
        XCTAssertEqual(try suivi(mt), 3)
        figerFondu(vue, a: 1)
        XCTAssertEqual(vue.boutonAjout.fond.presentation()?.opacity, 1, "apparu après les bureaux de A")
        try entrer(mt, bureau: 8)
        XCTAssertEqual(try suivi(mt), 8)
        let fondu = try XCTUnwrap(
            vue.boutonAjout.fond.animation(forKey: BoutonAjout.cleFondu) as? CABasicAnimation,
            "un fondu, pas un saut"
        )
        XCTAssertEqual(fondu.fromValue as? Float, 0, "venu d'ailleurs, il repart de zéro")
        XCTAssertEqual(fondu.toValue as? Float, 1)
    }

    /// Temps du fond du « + » figé à `instant` (comme dans `PlusReactifTests`).
    private func figerFondu(_ vue: BarreVue, a instant: CFTimeInterval) {
        CATransaction.flush()
        changerCalques(anime: false) {
            vue.boutonAjout.fond.speed = 0
            vue.boutonAjout.fond.timeOffset = instant
        }
        CATransaction.flush()
    }

    /// Création demandée pour B depuis la barre de A : un échec s'affiche sous la barre de A, où l'on a cliqué, et
    /// une réussite s'annonce avec l'écran du bureau.
    func testCreationSurB_messagesSousLaBarreCliquee_annonceAvecLEcran() async throws {
        let banc = monterDeuxEcrans()
        let mt = banc.mt
        var signales: [Signalement] = []
        var annonces: [String] = []
        mt.barres.operationsBureaux.signaler = { signales.append($0) }
        mt.barres.operationsBureaux.annoncer = { annonces.append($0) }
        banc.gestion.erreur = .boutonIntrouvable
        try entrer(mt, bureau: 1)
        await banc.attente.avancer(.milliseconds(300))
        try entrer(mt, bureau: 8)
        let numero = try XCTUnwrap(mt.barres.barres["A"]?.contenus.first { $0.bureau == 8 }?.numeroEcran)
        mt.barres.cliquerAjout(identifiant: "A")
        await attendreQue("échec signalé") { !signales.isEmpty }
        XCTAssertEqual(signales.map(\.ecran), ["A"], "sous la barre où l'on a cliqué")

        banc.gestion.erreur = nil
        mt.barres.barres["A"]?.ignorerJusqua = .distantPast
        mt.barres.ignorerJusquaSortie = false
        try entrer(mt, bureau: 1)
        await banc.attente.avancer(.milliseconds(300))
        try entrer(mt, bureau: 8)
        mt.barres.cliquerAjout(identifiant: "A")
        await attendreQue("bureau créé sur B") { banc.gestion.creations == ["B", "B"] && !annonces.isEmpty }
        XCTAssertEqual(annonces, ["Écran \(numero) · Bureau 3 créé"], "comme son menu, « Écran 2 · Bureau 3 »")
    }

    // MARK: Autres cas

    /// « Courant seul, les autres au survol », B à gauche : le survol commence sur l'étagère, et les bureaux de A
    /// et de B révélés avant elle décalent son rang. Le bureau de B arrivé à son ancien rang ne s'affiche pas.
    func testCourantPuisTous_entreeSurLEtagere_neMontrePasLeBureauDeBArriveASonRang() async throws {
        let gestion = GestionBureauxFactice()
        let attente = AttenteFactice()
        let mt = Montage(
            autresEcrans: [Fabrique.ecran("A", x: 0, largeur: 2560), Fabrique.ecran("B", x: -1920)],
            attente: attente,
            gestionBureaux: gestion,
            apps: donnees,
            appsOuvertes: source
        )
        gestion.espaces = mt.espaces
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 2560, finMenus: 900, debutIcones: 900)
        mt.index.fenetresParBureau = [1: [Fenetre(id: 10, pid: 4, bundle: "app.a")]]
        source.apps = [AppOuverte(bundle: "app.a", pid: 4), AppOuverte(bundle: "com.apple.mail", pid: 6)]
        var reglages = mt.barres.reglages
        reglages.appsSansFenetre = .ouvertes
        reglages.porteeBureaux = .unifie
        reglages.autresEcransAuSurvol = true
        reglages.survol = .basculeInstantanee
        reglages.bureauxMontres = .courantPuisTousAuSurvol
        reglages.delaiSurvolPastille = 0.3
        mt.barres.reglages = reglages
        let banc = finir(mt, gestion: gestion, attente: attente)
        let repos = try XCTUnwrap(mt.barres.barres["A"]?.contenus)
        XCTAssertEqual(repos.map(\.etagere), [false, true], "au repos : le bureau courant, puis l'étagère")
        let etagere = try XCTUnwrap(repos.last?.bureau)
        try entrer(mt, bureau: etagere)
        let reveles = try XCTUnwrap(mt.barres.barres["A"]?.contenus)
        XCTAssertEqual(reveles[safe: 1]?.ecranAutre, "B", "un bureau de B à l'ancien rang de l'étagère")
        XCTAssertEqual(reveles.last?.etagere, true)
        await banc.attente.avancer(.milliseconds(310))
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(mt.demandes, [], "l'étagère ne montre aucun bureau")
    }

    /// Survol commencé sur l'étagère, puis un bureau : la sortie ramène le bureau de départ.
    func testSurvolDepuisLEtagere_puisUnBureau_laSortieRameneLeDepart() async throws {
        let banc = monterEtagere()
        let mt = banc.mt
        let etagere = try XCTUnwrap(mt.barres.barres["A"]?.contenus.last { $0.etagere }?.bureau)
        try entrer(mt, bureau: etagere)
        try entrer(mt, bureau: 2)
        XCTAssertEqual(mt.demandes, [2])
        mt.sourisAilleurs()
        mt.barres.quitterPastille()
        await banc.attente.avancer(.milliseconds(300))
        await attendreQue("retour au bureau 1") { mt.demandes == [2, 1] }
    }

    /// La loupe ouverte reste ouverte sur le « + » entre les bureaux et l'étagère : la vague est continue.
    func testLoupe_resteOuverteSurLePlusDuMilieu() async throws {
        let banc = monterEtagere()
        let mt = banc.mt
        try entrer(mt, bureau: 3)
        await banc.attente.avancer(.milliseconds(300))
        mt.barres.finirGlissement("A")
        try await Task.sleep(for: .milliseconds(400))
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let vue = barre.panel.vue
        let disposition = try XCTUnwrap(barre.disposition)
        let rang = try XCTUnwrap(barre.contenus.firstIndex { $0.bureau == 3 })
        let pastille = disposition.pastilles[rang]
        vue.suivre(point: NSPoint(x: vue.rangee.frame.minX + pastille.x + pastille.largeur / 2, y: 12))
        XCTAssertTrue(vue.loupeActive)
        let zone = try XCTUnwrap(vue.boutonAjout.zone(hauteur: vue.hauteurBarre))
        XCTAssertFalse(vue.boutonAjout.dernier, "au milieu de la rangée")
        vue.suivre(point: NSPoint(x: zone.midX, y: 12))
        XCTAssertTrue(vue.loupeActive, "la vague continue sur le « + »")
    }

    /// Le grisé à 16 bureaux suit l'écran des bureaux que le « + » suit.
    func testGrise_suitLEcranDuPlus() async throws {
        let gestion = GestionBureauxFactice()
        let attente = AttenteFactice()
        let mt = Montage(
            autresEcrans: [Fabrique.ecran("A", x: 0, largeur: 2560), Fabrique.ecran("B", x: -1920)],
            bureaux: [Fabrique.bureaux("A", Array(1 ... 16), actif: 1), Fabrique.bureaux("B", [70, 80], actif: 70)],
            attente: attente,
            gestionBureaux: gestion
        )
        gestion.espaces = mt.espaces
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 2560, finMenus: 200, debutIcones: 200)
        var reglages = mt.barres.reglages
        reglages.porteeBureaux = .unifie
        reglages.autresEcransAuSurvol = true
        reglages.survol = .clicSeulement
        mt.barres.reglages = reglages
        let banc = finir(mt, gestion: gestion, attente: attente)
        try entrer(mt, bureau: 2)
        await banc.attente.avancer(.milliseconds(300))
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        XCTAssertEqual(try suivi(mt), 16)
        XCTAssertTrue(vue.boutonAjout.grise, "A a 16 bureaux")
        try entrer(mt, bureau: 80)
        XCTAssertEqual(try suivi(mt), 80)
        XCTAssertFalse(vue.boutonAjout.grise, "B en a 2")
        try entrer(mt, bureau: 3)
        XCTAssertTrue(vue.boutonAjout.grise)
    }

    /// B masqué dans les Préférences n'a pas de barre : aucun « + » ne suit ses bureaux (rien n'y serait créé).
    func testEcranMasque_pasDePlusApresSesBureaux() async throws {
        let banc = monterDeuxEcrans()
        let mt = banc.mt
        mt.barres.reglages.ecransMasques = ["B"]
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        XCTAssertNil(mt.barres.barres["B"], "pas de barre pour B")
        try entrer(mt, bureau: 1)
        await banc.attente.avancer(.milliseconds(300))
        mt.barres.finirGlissement("A")
        XCTAssertEqual(try suivi(mt), 3)
        XCTAssertTrue(
            mt.barres.barres["A"]?.contenus.contains { $0.bureau == 8 } == true,
            "les pastilles de B restent dans la barre de A"
        )
        try entrer(mt, bureau: 8)
        XCTAssertNil(mt.barres.barres["A"]?.disposition?.boutonAjout, "pas de « + » pour B")
    }
}
