import XCTest
@testable import TopDock

// MARK: - Suivi de la rangée : seulement dans la bande de la barre

@MainActor
extension ApercusFondBureauTests {
    /// Bureaux côte à côte, clic seulement : en allant du logo vers les aperçus en biais, la
    /// souris passait dans la pastille tenue, élargie par la loupe au-delà de sa place au repos, et la rangée
    /// filait sous elle jusqu'au dernier bureau. Sous la bande de la barre, la rangée ne suit plus la souris.
    func testSousLaBande_laRangeeNeSuitPlusLaSouris() throws {
        let mt = try monterCases()
        let apercus = try XCTUnwrap(mt.apercus)
        XCTAssertNotNil(apercus.rangee, "bureaux côte à côte")
        let panel = try XCTUnwrap(mt.barres.barres["A"]?.panel)
        let vue = panel.vue
        let pastille = try XCTUnwrap(vue.cadrePastille(bureau: 2))
        let bande = vue.hauteurBarre / 2
        bouger(panel, NSPoint(x: pastille.minX + 2, y: bande))
        let avant = apercus.origineVisee
        bouger(panel, NSPoint(x: pastille.maxX - 2, y: bande))
        XCTAssertNotEqual(apercus.origineVisee, avant, "dans la bande, la rangée suit la souris")
        let suivie = apercus.origineVisee
        // Plus bas, vers les aperçus, en biais : la rangée reste où elle va.
        for pas in 1 ... 10 {
            bouger(panel, NSPoint(x: pastille.maxX + CGFloat(pas) * 12, y: vue.hauteurBarre + CGFloat(pas) * 3))
        }
        XCTAssertEqual(apercus.origineVisee, suivie, "sous la bande, elle ne suit plus")
        // De retour dans la bande, elle suit de nouveau.
        bouger(panel, NSPoint(x: pastille.minX + 2, y: bande))
        XCTAssertNotEqual(apercus.origineVisee, suivie)
    }

    /// Sur la partie descendue de la pastille tenue (sous la bande de la barre), un geste de côté fait défiler
    /// ses aperçus comme dans la bande ; en descendant vers les aperçus, rien.
    func testSurLaPastilleTenueSousLaBande_unGesteDeCoteFaitDefiler() throws {
        let (mt, tenue) = try ouvrirLoupeSurLaTenue()
        let apercus = try XCTUnwrap(mt.apercus)
        let panel = try XCTUnwrap(mt.barres.barres["A"]?.panel)
        let vue = panel.vue
        let y = try forme(vue, tenue).maxY - 3
        XCTAssertGreaterThan(y, vue.hauteurBarre, "sous la bande")
        let place = try placeTenue(vue, tenue)
        bouger(panel, NSPoint(x: place.minX + place.width * 0.3, y: y))
        bouger(panel, NSPoint(x: place.minX + place.width * 0.5, y: y))
        let arrivee = NSPoint(x: place.minX + place.width * 0.6, y: y)
        bouger(panel, arrivee)
        let suivi = try XCTUnwrap(apercus.suiviRangee)
        let attendue = try XCTUnwrap(suivi.origine(curseur: ecranX(panel, arrivee)))
        XCTAssertEqual(apercus.origineVisee, attendue, accuracy: 0.5, "la rangée suit la souris de côté")
        // En descendant à 45°, la rangée reste où elle va.
        let suivie = apercus.origineVisee
        for pas in 1 ... 3 {
            bouger(panel, NSPoint(x: arrivee.x + CGFloat(pas) * 4, y: arrivee.y + CGFloat(pas) * 4))
        }
        XCTAssertEqual(apercus.origineVisee, suivie, "vers les aperçus, elle ne suit pas")
    }

    /// Étirée par la loupe, la pastille tenue dépasse sa place : de côté au-delà, la rangée s'arrête au bout de
    /// ses aperçus, sans passer à ceux de la voisine ; sans geste de côté, rien.
    func testSurLaPastilleTenueEtiree_bornee() throws {
        let (mt, tenue) = try ouvrirLoupeSurLaTenue()
        let panel = try XCTUnwrap(mt.barres.barres["A"]?.panel)
        let vue = panel.vue
        let etiree = try forme(vue, tenue)
        let place = try placeTenue(vue, tenue)
        let audela = NSPoint(x: min(etiree.maxX - 1, place.maxX + 12), y: etiree.maxY - 3)
        XCTAssertGreaterThan(audela.x, place.maxX, "la loupe étire la pastille au-delà de sa place")
        XCTAssertEqual(vue.pastilleEtendue(sous: audela), tenue)
        var deCote = TrajetSouris()
        deCote.noter(CGPoint(x: 500, y: 900))
        deCote.noter(CGPoint(x: 510, y: 900))
        let bornee = SuiviLogos.abscisseSuivie(audela, ecran: ecranX(panel, audela), vue: vue, trajet: deCote)
        XCTAssertEqual(try XCTUnwrap(bornee), ecranX(panel, NSPoint(x: place.maxX, y: 0)), accuracy: 0.01)
        var descente = TrajetSouris()
        descente.noter(CGPoint(x: 500, y: 900))
        descente.noter(CGPoint(x: 510, y: 890))
        XCTAssertNil(SuiviLogos.abscisseSuivie(audela, ecran: ecranX(panel, audela), vue: vue, trajet: descente))
    }

    /// Survol qui montre le bureau (la loupe s'ouvre), aperçus ouverts, souris passée de la bande au bas de la
    /// pastille tenue.
    private func ouvrirLoupeSurLaTenue() throws -> (MontageApercus, Int) {
        let mt = try monterCases { $0.survol = .basculeInstantanee }
        try mt.survolerLogo()
        let panel = try XCTUnwrap(mt.barres.barres["A"]?.panel)
        let vue = panel.vue
        let tenue = try XCTUnwrap(vue.pastilleTenue, "pastille tenue par les aperçus")
        let place = try placeTenue(vue, tenue)
        vue.suivre(point: NSPoint(x: place.maxX - 8, y: vue.hauteurBarre / 2))
        vue.suivre(point: NSPoint(x: place.maxX - 6, y: vue.hauteurBarre + 4))
        XCTAssertTrue(vue.loupeActive)
        return (mt, tenue)
    }

    private func placeTenue(_ vue: BarreVue, _ tenue: Int) throws -> CGRect {
        try XCTUnwrap(vue.ordre[safe: tenue].flatMap { vue.cadrePastille(bureau: $0) })
    }

    private func forme(_ vue: BarreVue, _ index: Int) throws -> CGRect {
        let calques = try XCTUnwrap(vue.ordre[safe: index].flatMap { vue.calques(du: $0) })
        return try XCTUnwrap(vue.contenu.layer).convert(calques.cadreForme, from: calques.fond)
    }

    private func ecranX(_ panel: BarrePanel, _ point: NSPoint) -> CGFloat {
        panel.convertPoint(toScreen: panel.vue.convert(point, to: nil)).x
    }

    /// Bureaux côte à côte : la souris venue vite d'une pastille, en biais, passe dans la bande sur la pastille
    /// voisine et arrive sur les aperçus avant la rangée. L'aperçu sous elle à l'arrivée y reste : la rangée
    /// s'arrête, le voisin ne glisse pas sous elle.
    func testArriveeSurLesApercus_laRangeeEnRouteSArrete() throws {
        let mt = try monterCases()
        let apercus = try XCTUnwrap(mt.apercus)
        let panel = try XCTUnwrap(mt.barres.barres["A"]?.panel)
        let arrivee = try arriverEnRoute(mt, panel)
        XCTAssertNil(apercus.horlogeSuivi, "arrêtée à l'arrivée")
        XCTAssertEqual(apercus.origineVisee, arrivee)
        // Quelques images plus tard, elle n'a pas bougé.
        for _ in 0 ..< 5 {
            apercus.avancerSuivi(0.016)
        }
        XCTAssertEqual(apercus.origineRangee, arrivee, "rien ne glisse sous la souris")
        // De retour sur la barre, la rangée suit de nouveau la souris.
        mt.sourisAilleurs()
        apercus.panel.vue.sortir()
        let pastille = try XCTUnwrap(panel.vue.cadrePastille(bureau: 2))
        bouger(panel, NSPoint(x: pastille.midX, y: panel.vue.hauteurBarre / 2))
        XCTAssertNotNil(apercus.horlogeSuivi, "la rangée repart vers la pastille")
        XCTAssertNotEqual(apercus.origineVisee, arrivee)
    }

    /// Sur les aperçus, un aperçu coupé par le bord glisse pour entrer en entier : passer d'une miniature à
    /// l'autre pendant ce glissement ne l'arrête pas (seule l'arrivée arrête la rangée).
    func testSurLesApercus_unApercuCoupeContinueDEntrer() throws {
        let mt = try monterCases()
        let apercus = try XCTUnwrap(mt.apercus)
        let panel = try XCTUnwrap(mt.barres.barres["A"]?.panel)
        let arrivee = try arriverEnRoute(mt, panel)
        let cible = arrivee - 120
        apercus.viser(cible, cause: .apercuCoupe)
        XCTAssertNotNil(apercus.horlogeSuivi)
        apercus.survolerMiniature(0)
        apercus.survolerMiniature(nil)
        XCTAssertNotNil(apercus.horlogeSuivi, "l'aperçu coupé continue d'entrer")
        XCTAssertEqual(apercus.origineVisee, cible)
        apercus.avancerSuivi(10)
        XCTAssertEqual(apercus.origineRangee, cible, "entré en entier")
    }

    /// La rangée part vers la pastille voisine (souris passée dans la bande), puis la souris arrive sur les
    /// aperçus avant elle. Rend la position de la rangée à l'arrivée.
    private func arriverEnRoute(_ mt: MontageApercus, _ panel: BarrePanel) throws -> CGFloat {
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = panel.vue
        let pastille = try XCTUnwrap(vue.cadrePastille(bureau: 2))
        let voisine = try XCTUnwrap(vue.cadrePastille(bureau: 3))
        let bande = vue.hauteurBarre / 2
        bouger(panel, NSPoint(x: pastille.midX, y: bande))
        // La rangée arrivée sous cette pastille.
        apercus.avancerSuivi(10)
        bouger(panel, NSPoint(x: voisine.midX, y: bande))
        XCTAssertNotNil(apercus.horlogeSuivi, "la rangée part vers la pastille voisine")
        XCTAssertNotEqual(apercus.origineVisee, apercus.origineRangee)
        apercus.avancerSuivi(0.01)
        let arrivee = apercus.origineRangee
        try mt.sourisSurLePanneau()
        let point = NSPoint(x: apercus.panel.vue.bounds.midX, y: apercus.panel.vue.bounds.midY)
        apercus.panel.vue.entrer(point: point)
        return arrivee
    }

    /// Un vrai mouvement de la souris dans la fenêtre de la barre jusqu'à `point` (coordonnées de la vue), à une
    /// vitesse posée
    /// (400 pt/s) : lancée, la souris ne serait plus suivie au-dessus de la case des aperçus ouverts.
    private func bouger(_ panel: BarrePanel, _ point: NSPoint) {
        let distance = MouvementsBande.dernier.map { hypot(point.x - $0.x, point.y - $0.y) } ?? 0
        MouvementsBande.instant += max(0.008, Double(distance / MouvementsBande.vitesse))
        MouvementsBande.dernier = point
        let dansLaFenetre = panel.vue.convert(point, to: nil)
        guard let mouvement = NSEvent.mouseEvent(
            with: .mouseMoved, location: dansLaFenetre, modifierFlags: [], timestamp: MouvementsBande.instant,
            windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0
        ) else {
            return XCTFail("mouvement de la souris")
        }
        panel.sendEvent(mouvement)
    }
}

/// Horloge des mouvements de la souris envoyés par ces essais (depuis le démarrage, comme les événements).
@MainActor
private enum MouvementsBande {
    static let vitesse: CGFloat = 400
    static var instant = ProcessInfo.processInfo.systemUptime + 1
    static var dernier: NSPoint?
}
