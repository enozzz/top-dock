import XCTest
@testable import TopDock

/// Bouton « + » sur les barres : apparition au survol, aucune place hors survol, pastille sous la
/// souris immobile, clic qui crée un bureau.
@MainActor
final class BoutonAjoutBarresTests: XCTestCase {
    private struct Banc {
        let mt: Montage
        let gestion: GestionBureauxFactice
        let attente: AttenteFactice
    }

    private func monter(interception: InterceptionFactice? = nil) -> Banc {
        let gestion = GestionBureauxFactice()
        let attente = AttenteFactice()
        let montage = Montage(interception: interception, attente: attente, gestionBureaux: gestion)
        gestion.espaces = montage.espaces
        montage.barres.operationsBureaux.signaler = { XCTFail("échec signalé : \($0.texte)") }
        montage.barres.operationsBureaux.annoncer = { _ in }
        addTeardownBlock { @MainActor in montage.barres.masquer() }
        return Banc(mt: montage, gestion: gestion, attente: attente)
    }

    /// Bord gauche de la pastille `index` de l'écran A, à l'écran.
    private func bordGauche(_ mt: Montage, _ index: Int) throws -> CGFloat {
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let disposition = try XCTUnwrap(barre.disposition)
        return barre.cadre.minX + disposition.pastilles[index].x
    }

    /// Survol de la pastille `index` de A, puis la pause qui fait apparaître le « + ».
    private func survoler(_ banc: Banc, _ index: Int) async throws {
        try banc.mt.sourisSurLaBarre("A")
        banc.mt.barres.entrer(identifiant: "A", index: index)
        await banc.attente.avancer(.milliseconds(300))
        banc.mt.barres.finirGlissement("A")
    }

    func testHorsSurvol_aucunBoutonNiPlace() throws {
        let banc = monter()
        let sansBouton = Montage()
        addTeardownBlock { @MainActor in sansBouton.barres.masquer() }
        let barre = try XCTUnwrap(banc.mt.barres.barres["A"])
        XCTAssertNil(barre.disposition?.boutonAjout)
        XCTAssertEqual(barre.cadre, sansBouton.barres.barres["A"]?.cadre, "même place qu'une barre sans bouton")
        XCTAssertFalse(barre.panel.vue.boutonAjout.visible)
        XCTAssertEqual(barre.panel.vue.zonesClic.count, 3, "seulement les pastilles")
    }

    func testSurvol_leBoutonApparaitApresUnePauseSansBougerLaPastille() async throws {
        let banc = monter()
        let mt = banc.mt
        for index in 0 ..< 3 {
            let avant = try bordGauche(mt, index)
            try mt.sourisSurLaBarre("A")
            mt.barres.entrer(identifiant: "A", index: index)
            XCTAssertNil(mt.barres.barres["A"]?.disposition?.boutonAjout, "pas de glissement au simple passage")
            await banc.attente.avancer(.milliseconds(300))
            XCTAssertEqual(try bordGauche(mt, index), avant, "pastille \(index) immobile")
            let barre = try XCTUnwrap(mt.barres.barres["A"])
            let bouton = try XCTUnwrap(barre.disposition?.boutonAjout)
            let derniere = try XCTUnwrap(barre.disposition?.pastilles.last)
            XCTAssertGreaterThan(bouton.x, derniere.x + derniere.largeur)
            XCTAssertTrue(barre.panel.vue.boutonAjout.visible)
            XCTAssertEqual(barre.panel.vue.boutonAjout.fond.opacity, 1)

            mt.sourisAilleurs()
            mt.barres.quitterPastille()
            let apres = try XCTUnwrap(mt.barres.barres["A"])
            XCTAssertNil(apres.disposition?.boutonAjout, "plus de bouton à la sortie")
            XCTAssertFalse(apres.panel.vue.boutonAjout.visible)
            XCTAssertEqual(apres.panel.vue.boutonAjout.fond.opacity, 0, "disparu en fondu")
            mt.barres.barres["A"]?.ignorerJusqua = .distantPast
        }
    }

    func testBarresMasqueesPendantLaPause_apparitionAnnulee() throws {
        let banc = monter()
        try banc.mt.sourisSurLaBarre("A")
        banc.mt.barres.entrer(identifiant: "A", index: 1)
        XCTAssertNotNil(banc.mt.barres.outilsBureaux.apparitionAjout)
        banc.mt.barres.masquer()
        XCTAssertNil(banc.mt.barres.outilsBureaux.apparitionAjout)
    }

    func testSortieAvantLaPause_pasDeBouton() async throws {
        let banc = monter()
        try banc.mt.sourisSurLaBarre("A")
        banc.mt.barres.entrer(identifiant: "A", index: 1)
        banc.mt.sourisAilleurs()
        banc.mt.barres.quitterPastille()
        XCTAssertNil(banc.mt.barres.outilsBureaux.apparitionAjout, "annulée à la fin du survol")
        await banc.attente.avancer(.milliseconds(400))
        XCTAssertNil(banc.mt.barres.barres["A"]?.disposition?.boutonAjout)
    }

    func testLogosCoupes_leBoutonVientAvecLExtension() throws {
        let banc = monter()
        let mt = banc.mt
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 820, debutIcones: 820)
        mt.index.fenetresParBureau = [2: (0 ..< 12).map { Fenetre(id: CGWindowID($0), pid: 1, bundle: "app") }]
        mt.barres.rafraichir(force: true)
        mt.barres.barres["A"]?.ignorerJusqua = .distantPast
        let avant = try bordGauche(mt, 1)
        // La souris sur cette pastille : c'est elle que le survol garde en place.
        mt.ecrans.souris = try CGPoint(x: avant + 4, y: XCTUnwrap(mt.barres.barres["A"]?.panel.frame.midY))
        mt.barres.entrer(identifiant: "A", index: 1)
        XCTAssertNotNil(mt.barres.barres["A"]?.disposition?.boutonAjout, "un seul glissement")
        XCTAssertEqual(try bordGauche(mt, 1), avant)
    }

    func testSansExtensionAuSurvol_leBoutonApparaitQuandMeme() async throws {
        let banc = monter()
        banc.mt.barres.reglages.extensionAuSurvol = false
        let avant = try XCTUnwrap(banc.mt.barres.barres["A"]?.disposition)
        try await survoler(banc, 1)
        let etendue = try XCTUnwrap(banc.mt.barres.barres["A"]?.disposition)
        XCTAssertEqual(etendue.pastilles, avant.pastilles)
        XCTAssertNotNil(etendue.boutonAjout)
    }

    func testSansAccessibilite_pasDeBouton() async throws {
        let banc = monter()
        banc.gestion.autorise = false
        try await survoler(banc, 1)
        XCTAssertNil(banc.mt.barres.barres["A"]?.disposition?.boutonAjout)
    }

    func testVoieIndisponible_pasDeBouton() async throws {
        let banc = monter()
        banc.gestion.voie = .indisponible
        try await survoler(banc, 1)
        XCTAssertNil(banc.mt.barres.barres["A"]?.disposition?.boutonAjout)
    }

    func testSurvolSurLeBouton_pasDePastilleSousLaSouris() async throws {
        let banc = monter()
        // « Réduire les animations » : pas de glissement des calques, les zones sont celles de l'arrivée.
        banc.mt.apparence.animationsReduites = true
        banc.mt.barres.rafraichir()
        try await survoler(banc, 2)
        let vue = try XCTUnwrap(banc.mt.barres.barres["A"]?.panel.vue)
        let zone = try XCTUnwrap(vue.boutonAjout.zone(hauteur: vue.hauteurBarre))
        XCTAssertNil(vue.pastille(a: NSPoint(x: zone.midX, y: 10)), "le bouton n'est pas la dernière pastille")
        XCTAssertEqual(vue.pastille(a: NSPoint(x: zone.minX - 1, y: 10)), 2)
    }

    func testClicSurLeBouton_creeUnBureauEtRevientAuBureauDeDepart() async throws {
        let banc = monter()
        let mt = banc.mt
        var annonces: [String] = []
        mt.barres.operationsBureaux.annoncer = { annonces.append($0) }
        try await survoler(banc, 2)
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let zone = try XCTUnwrap(vue.boutonAjout.zone(hauteur: vue.hauteurBarre))
        vue.cliquer(a: NSPoint(x: zone.midX, y: 0))
        XCTAssertNil(mt.barres.survol, "le survol s'arrête")
        XCTAssertEqual(mt.demandes, [3, 1], "retour au bureau de départ")
        XCTAssertTrue(mt.barres.ignorerJusquaSortie)
        mt.barres.cliquerAjout(identifiant: "A")

        await attendreQue("bureau créé") { mt.barres.barres["A"]?.contenus.count == 4 }
        XCTAssertEqual(banc.gestion.creations, ["A"], "un seul bureau pour deux clics")
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.last?.bureau, 100)
        XCTAssertEqual(annonces, ["Bureau 4 créé"])
    }

    func testSeizeBureaux_boutonGriseEtLimiteExpliquee() async throws {
        let banc = monter()
        let mt = banc.mt
        mt.espaces.ecrans = [Fabrique.bureaux("A", Array(1 ... 16), actif: 1), Fabrique.bureaux("B", [7, 8], actif: 7)]
        mt.barres.rafraichir(force: true)
        var signalements: [Signalement] = []
        mt.barres.outilsBureaux.afficherSignalement = { signalements.append($0) }
        mt.barres.barres["A"]?.ignorerJusqua = .distantPast
        try await survoler(banc, 0)
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        XCTAssertTrue(vue.boutonAjout.grise)
        mt.barres.cliquerAjout(identifiant: "A")
        XCTAssertTrue(banc.gestion.creations.isEmpty)
        XCTAssertTrue(mt.barres.outilsBureaux.bulle.texte.contains("16"))
        XCTAssertTrue(signalements.isEmpty, "la limite est montrée directement")
    }

    func testBoutonDansLesZonesDeLInterception() async throws {
        let interception = InterceptionFactice()
        let banc = monter(interception: interception)
        let mt = banc.mt
        mt.barres.publierZones()
        XCTAssertEqual(interception.zones.cadres.count, 5)
        try await survoler(banc, 0)
        XCTAssertEqual(interception.zones.cadres.count, 6, "trois pastilles et le bouton sur A, deux pastilles sur B")
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let zoneVue = try XCTUnwrap(barre.panel.vue.boutonAjout.zone(hauteur: barre.panel.vue.hauteurBarre))
        let origine = mt.barres.origineHaut(barre)
        let zone = zoneVue.offsetBy(dx: origine.x, dy: origine.y)
        XCTAssertTrue(interception.zones.cadres.contains(zone))
        XCTAssertTrue(interception.simuler(.appui(.gauche), en: CGPoint(x: zone.midX, y: 0)), "bord haut compris")
        XCTAssertTrue(interception.simuler(.relache(.gauche), en: CGPoint(x: zone.midX, y: 0)))
        await attendreQue("bureau créé") { banc.gestion.creations == ["A"] }
    }

    func testNouvellePastille_apparaitEnFondu() async throws {
        let banc = monter()
        let mt = banc.mt
        mt.barres.creerBureau(identifiant: "A")
        await attendreQue("bureau créé") { mt.barres.barres["A"]?.contenus.count == 4 }
        let fond = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue.calques(du: 100)?.fond)
        XCTAssertNotNil(fond.animation(forKey: "opacity"), "fondu d'arrivée")
        XCTAssertEqual(fond.opacity, 1)
    }

    /// Demandée par le « + », la pastille du bureau créé naît de lui : elle part de sa
    /// taille, son signe au milieu, et s'élargit jusqu'à sa place pendant que le signe s'efface et que son numéro
    /// apparaît.
    func testClicSurLePlus_laNouvellePastilleNaitDuPlus() async throws {
        let banc = monter()
        let mt = banc.mt
        try await survoler(banc, 2)
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let zone = try XCTUnwrap(vue.boutonAjout.zone(hauteur: vue.hauteurBarre))
        vue.cliquer(a: NSPoint(x: zone.midX, y: 0))
        await attendreQue("bureau créé") { mt.barres.barres["A"]?.contenus.count == 4 }
        let calques = try XCTUnwrap(vue.calques(du: 100))
        let largeurPlus = mt.barres.parametresMiseEnPage(de: "A").largeurBoutonAjout
        // Glissements additifs : chacun part de l'écart entre le départ et l'arrivée.
        let ecart = (calques.fond.animationKeys() ?? []).filter { $0.hasPrefix("glissement.bounds.size") }
            .compactMap { (calques.fond.animation(forKey: $0) as? CABasicAnimation)?.fromValue as? NSValue }
            .map(\.sizeValue.width).reduce(0, +)
        XCTAssertLessThan(ecart, 0, "elle s'élargit")
        XCTAssertEqual(calques.fond.frame.width + ecart, largeurPlus, accuracy: 0.5, "partie de la taille du « + »")
        let fondu = try XCTUnwrap(calques.fond.animation(forKey: "opacity") as? CABasicAnimation, "fondu court")
        XCTAssertEqual(fondu.fromValue as? Float, 0)
        XCTAssertEqual(fondu.duration, BoutonAjout.dureeApparition)
        let signe = (calques.fond.sublayers ?? []).filter { $0.name == BoutonAjout.nomSigneNaissance }
        XCTAssertEqual(signe.count, 2, "le signe du « + » dans la pastille")
        XCTAssertTrue(signe.allSatisfy { $0.opacity == 0 && $0.animation(forKey: "opacity") != nil }, "il s'efface")
        XCTAssertEqual(calques.numero.opacity, 1)
        let numero = try XCTUnwrap(
            calques.numero.animation(forKey: "opacity") as? CABasicAnimation,
            "le numéro apparaît"
        )
        XCTAssertEqual(numero.fromValue as? Float, 0)
        XCTAssertEqual(numero.toValue as? Float, 1)
    }

    /// Le numéro va jusqu'à l'opacité que la barre lui a donnée (mode fondu : effacé près d'un bord), jamais plus.
    func testNaissance_leNumeroGardeSonOpacite() throws {
        let banc = monter()
        let vue = try XCTUnwrap(banc.mt.barres.barres["A"]?.panel.vue)
        let calques = try XCTUnwrap(vue.calques(du: 3))
        changerCalques(anime: false) { calques.numero.opacity = 0.25 }
        XCTAssertTrue(vue.boutonAjout.transformer(en: calques, largeur: 26))
        XCTAssertEqual(calques.numero.opacity, 0.25)
        let numero = try XCTUnwrap(calques.numero.animation(forKey: "opacity") as? CABasicAnimation)
        XCTAssertEqual(numero.toValue as? Float, 0.25)
    }

    /// Le « + » qui suit les bureaux d'un autre écran est dans la barre d'où vient la demande : la pastille ne naît
    /// pas d'un « + » dans la barre de l'autre écran, qui n'en montrait aucun ; elle y apparaît en fondu.
    func testPlusDUnAutreEcran_pasDeNaissanceDansSaBarre() async throws {
        let banc = monter()
        let mt = banc.mt
        mt.barres.creerBureau(
            identifiant: "B",
            depuis: SourceCreation(ecran: "A", numeroEcran: 2),
            depuisLePlus: true
        )
        await attendreQue("bureau créé") { mt.barres.barres["B"]?.contenus.contains { $0.bureau == 100 } == true }
        let calques = try XCTUnwrap(mt.barres.barres["B"]?.panel.vue.calques(du: 100))
        XCTAssertFalse((calques.fond.sublayers ?? []).contains { $0.name == BoutonAjout.nomSigneNaissance })
        XCTAssertFalse((calques.fond.animationKeys() ?? []).contains { $0.hasPrefix("glissement.") }, "sans glisser")
        XCTAssertNotNil(calques.fond.animation(forKey: "opacity"), "fondu d'arrivée")
    }

    /// « Réduire les animations » : la pastille demandée par le « + » apparaît en fondu, sans glisser.
    func testClicSurLePlus_animationsReduites_fonduSeul() async throws {
        let banc = monter()
        let mt = banc.mt
        mt.apparence.animationsReduites = true
        mt.barres.rafraichir(force: true)
        try await survoler(banc, 2)
        mt.barres.cliquerAjout(identifiant: "A")
        await attendreQue("bureau créé") { mt.barres.barres["A"]?.contenus.count == 4 }
        let calques = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue.calques(du: 100))
        XCTAssertNotNil(calques.fond.animation(forKey: "opacity"), "fondu d'arrivée")
        XCTAssertFalse((calques.fond.animationKeys() ?? []).contains { $0.hasPrefix("glissement.") }, "sans glisser")
        XCTAssertFalse((calques.fond.sublayers ?? []).contains { $0.name == BoutonAjout.nomSigneNaissance })
    }

    func testBureauxVidesCaches_leBureauCreeYEmmene() async {
        let banc = monter()
        let mt = banc.mt
        var reglages = mt.barres.reglages
        reglages.cacherBureauxVides = true
        mt.barres.reglages = reglages
        mt.barres.creerBureau(identifiant: "A")
        await attendreQue("bureau créé") { mt.barres.barres["A"]?.contenus.contains { $0.bureau == 100 } == true }
        XCTAssertEqual(mt.bascule.demandes.last?.0, 100, "vide, il ne serait pas montré sans y aller")
    }

    func testBureauxVidesCaches_leBureauCourantSeul_restePlace() async {
        let banc = monter()
        let mt = banc.mt
        var reglages = mt.barres.reglages
        reglages.cacherBureauxVides = true
        reglages.bureauxMontres = .courant
        mt.barres.reglages = reglages
        mt.barres.creerBureau(identifiant: "A")
        await attendreQue("bureau créé") { banc.gestion.creations == ["A"] }
        XCTAssertNil(mt.bascule.demandes.last { $0.0 == 100 }, "aucune pastille d'autre bureau de toute façon")
    }

    /// Coût sur le fil principal d'un glissement qui montre ou retire le « + » (le travail du serveur
    /// de rendu n'est pas compté) : sous le budget d'une image.
    func testGlissementDuBouton_sousHuitMillisecondes() throws {
        let banc = monter()
        let barre = try XCTUnwrap(banc.mt.barres.barres["A"])
        let disposition = try XCTUnwrap(barre.disposition)
        let parametres = banc.mt.miseEnPage.parametres
        let avecBouton = try XCTUnwrap(parametres.etendre(
            disposition,
            logos: barre.contenus.map(\.fenetres.count),
            ancre: 0,
            largeurEcran: barre.ecran.cadre.width,
            boutonAjout: barre.contenus.count - 1,
            logosEntiers: false
        ))
        var pire = Duration.zero
        for tour in 0 ..< 200 {
            let debut = ContinuousClock.now
            barre.panel.vue.appliquer(
                tour.isMultiple(of: 2) ? avecBouton : disposition,
                contenus: barre.contenus,
                parametres: parametres,
                decalage: 0,
                anime: true
            )
            pire = max(pire, ContinuousClock.now - debut)
        }
        XCTAssertLessThan(pire, .milliseconds(8), "glissement du « + » : \(pire) au pire")
    }
}
