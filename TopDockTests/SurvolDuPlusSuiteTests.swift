import XCTest
@testable import TopDock

/// Suites du survol du « + » : le clic, le délai avant d'afficher le bureau, la
/// sortie, le « + » effacé et le bord droit au bout de la rangée.
extension SurvolDuPlusTests {
    /// Depuis le centre de la pastille du bureau 3, la souris va point par point jusqu'au « + » ; rend son abscisse.
    private func allerSurLePlus(_ mt: Montage) throws -> CGFloat {
        let vue = try vue(mt)
        var x = try centre(mt, bureau: 3)
        while !vue.surLePlus(NSPoint(x: x, y: vue.hauteurBarre / 2)), x < vue.bounds.width {
            x += 1
            try souris(mt, a: x)
        }
        XCTAssertTrue(vue.surLePlus(NSPoint(x: x, y: vue.hauteurBarre / 2)), "la souris est sur le « + »")
        return x
    }

    /// Centre de la pastille de rang `rang` dans la vue de A.
    private func centre(_ mt: Montage, rang: Int) throws -> CGFloat {
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let pastille = try XCTUnwrap(barre.disposition?.pastilles[safe: rang])
        return barre.panel.vue.rangee.frame.minX + pastille.x + pastille.largeur / 2
    }

    /// Survol qui montre le bureau, après 0,3 s tant qu'aucun bureau n'a été montré ; survol commencé sur
    /// l'étagère, puis la pastille du bureau 3 : son bureau attend le délai.
    private func monterAvecDelai() async throws -> (Montage, AttenteFactice) {
        let (mt, attente) = monter()
        var reglages = mt.barres.reglages
        reglages.survol = .basculeInstantanee
        reglages.delaiSurvolPastille = 0.3
        mt.barres.reglages = reglages
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        let etagere = try XCTUnwrap(mt.barres.barres["A"]?.contenus.lastIndex { $0.etagere })
        try souris(mt, a: centre(mt, rang: etagere))
        await attente.avancer(.milliseconds(100))
        mt.barres.finirGlissement("A")
        try souris(mt, a: centre(mt, bureau: 3))
        mt.barres.finirGlissement("A")
        try souris(mt, a: centre(mt, bureau: 3))
        XCTAssertEqual(mt.demandes, [], "le bureau 3 attend le délai")
        XCTAssertTrue(try vue(mt).boutonAjout.visible, "le « + » suit les bureaux sans attendre")
        return (mt, attente)
    }

    /// Clic sur le « + » : le survol finit pour créer le bureau, et la pastille quittée pour le « + » ne reste pas
    /// teinte (avant, la sortie vers le « + » l'effaçait).
    func testClicSurLePlus_plusRienDeTeint() async throws {
        let (mt, attente) = monter()
        try await survolerJusquAuPlus(mt, attente)
        let vue = try vue(mt)
        let x = try allerSurLePlus(mt)
        XCTAssertEqual(mt.barres.pastilleSurvolee?.bureau, 3)
        vue.cliquer(a: NSPoint(x: x, y: vue.hauteurBarre / 2))
        XCTAssertNil(mt.barres.pastilleSurvolee, "plus rien de teint")
        XCTAssertNil(vue.survolee)
        XCTAssertNil(vue.boutonAjout.gardee)
        XCTAssertNotEqual(vue.dernierEtat?.vu, 3, "la pastille 3 n'est plus vue")
        await attendreQue("bureau demandé à Mission Control") { gestion.creations.count == 1 }
    }

    /// Délai avant d'afficher le bureau : la souris quitte la pastille pour le « + » avant la fin du délai, le
    /// bureau ne s'affiche pas sous le « + » ; revenue sur la pastille, il s'affiche après tout le délai.
    func testDelai_surLePlus_leBureauAttendLeRetourSurSaPastille() async throws {
        let (mt, attente) = try await monterAvecDelai()
        let vue = try vue(mt)
        let troisieme = try rang(mt, bureau: 3)
        var x = try allerSurLePlus(mt)
        XCTAssertEqual(vue.boutonAjout.gardee, troisieme)
        await attente.avancer(.milliseconds(310))
        XCTAssertEqual(mt.demandes, [], "rien sous le « + »")
        while vue.surLePlus(NSPoint(x: x, y: vue.hauteurBarre / 2)), x > 0 {
            x -= 1
            try souris(mt, a: x)
        }
        XCTAssertEqual(vue.survolee, troisieme, "revenue sur la pastille")
        XCTAssertNil(vue.boutonAjout.gardee)
        XCTAssertEqual(mt.demandes, [], "le délai repart")
        await attente.avancer(.milliseconds(310))
        await attendreQue("bureau 3 montré après le délai") { mt.demandes == [3] }
    }

    /// Délai avant d'afficher le bureau, entrée suspendue sur le « + » : une disposition qui reprend les rangs des
    /// pastilles (`suivreRangs`) ne la relance pas sous le « + » ; elle repart au retour sur la pastille.
    func testDelai_dispositionSurLePlus_lEntreeResteSuspendue() async throws {
        let (mt, attente) = try await monterAvecDelai()
        let vue = try vue(mt)
        let troisieme = try rang(mt, bureau: 3)
        var x = try allerSurLePlus(mt)
        vue.suivreRangs(depuis: vue.ordre)
        XCTAssertEqual(vue.boutonAjout.gardee, troisieme, "toujours gardée, au même rang")
        await attente.avancer(.milliseconds(310))
        XCTAssertEqual(mt.demandes, [], "rien sous le « + »")
        while vue.surLePlus(NSPoint(x: x, y: vue.hauteurBarre / 2)), x > 0 {
            x -= 1
            try souris(mt, a: x)
        }
        await attente.avancer(.milliseconds(310))
        await attendreQue("bureau 3 montré après le délai") { mt.demandes == [3] }
    }

    /// Délai avant d'afficher le bureau : de la pastille droit à l'étagère, le bureau quitté ne s'affiche pas.
    func testDelai_deLaPastilleALEtagere_rien() async throws {
        let (mt, attente) = try await monterAvecDelai()
        let etagere = try XCTUnwrap(mt.barres.barres["A"]?.contenus.lastIndex { $0.etagere })
        try souris(mt, a: centre(mt, rang: etagere))
        XCTAssertEqual(try vue(mt).survolee, etagere)
        await attente.avancer(.milliseconds(310))
        XCTAssertEqual(mt.demandes, [], "le bureau 3 ne s'affiche pas sous l'étagère")
    }

    /// Du « + » au bout de la rangée, la souris sort de la barre par le côté ou par le bas : la pastille gardée
    /// cesse d'être survolée et teinte.
    func testSortieDepuisLePlus_plusRienDeSurvole() async throws {
        for parLeBas in [false, true] {
            let (mt, attente) = monter(etagere: false, autreEcran: false)
            try await survolerJusquAuPlus(mt, attente)
            let vue = try vue(mt)
            var x = try allerSurLePlus(mt)
            XCTAssertNotNil(vue.boutonAjout.gardee)
            let y: CGFloat
            if parLeBas {
                // Sous la pastille descendue : à sa hauteur, le bas de la bande compte encore pour elle.
                y = vue.bounds.height + 10
            } else {
                while vue.surLePlus(NSPoint(x: x, y: vue.hauteurBarre / 2)), x < vue.bounds.width {
                    x += 1
                }
                y = vue.hauteurBarre / 2
            }
            let barre = try XCTUnwrap(mt.barres.barres["A"])
            mt.ecrans.souris = CGPoint(x: barre.panel.frame.minX + x, y: barre.cadre.minY - 10)
            vue.suivre(point: NSPoint(x: x, y: y))
            XCTAssertNil(vue.survolee, "sortie \(parLeBas ? "par le bas" : "par le côté")")
            XCTAssertNil(vue.boutonAjout.gardee)
            XCTAssertNil(mt.barres.pastilleSurvolee)
            mt.barres.masquer()
        }
    }

    /// « + » effacé (souris un instant hors de la barre affichée) : la souris qui revient dessus le ramène, même
    /// avec une pastille gardée (sinon il resterait effacé et ignorerait les clics).
    func testPlusEfface_laSourisQuiRevientLeRamene() async throws {
        let (mt, attente) = monter()
        try await survolerJusquAuPlus(mt, attente)
        let vue = try vue(mt)
        let x = try allerSurLePlus(mt)
        XCTAssertNotNil(vue.boutonAjout.gardee)
        vue.boutonAjout.estompe = true
        try souris(mt, a: x + 1)
        XCTAssertTrue(vue.surLePlus(NSPoint(x: x + 1, y: vue.hauteurBarre / 2)))
        XCTAssertNotNil(vue.boutonAjout.gardee, "toujours une pastille gardée")
        XCTAssertFalse(vue.boutonAjout.estompe, "le « + » revient")
    }

    /// Le bord droit de la barre déborde de 6 pt sur la fin du « + » au bout de la rangée : un appui relâché sans
    /// bouger y crée quand même un bureau (avant, l'appui allait au bord et le clic était perdu).
    func testClicAuBoutDuPlus_dansLeBordDroit_creeUnBureau() async throws {
        let (mt, attente) = monter(etagere: false, autreEcran: false, interception: InterceptionFactice())
        try await survolerJusquAuPlus(mt, attente)
        let vue = try vue(mt)
        var x = try allerSurLePlus(mt)
        while x < vue.bounds.width, vue.surLePlus(NSPoint(x: x + 0.5, y: vue.hauteurBarre / 2)), vue.poignee == nil {
            x += 0.5
            try souris(mt, a: x)
        }
        XCTAssertNotNil(vue.poignee, "le bord droit couvre la fin du « + »")
        XCTAssertTrue(vue.surLePlus(NSPoint(x: x, y: vue.hauteurBarre / 2)))
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let origine = mt.barres.origineHaut(barre)
        let point = CGPoint(x: origine.x + x, y: origine.y + vue.hauteurBarre / 2)
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: point))
        XCTAssertNotNil(mt.barres.etatZones.tirage, "l'appui va d'abord au bord")
        mt.barres.recevoir(ClicIntercepte(bouton: .gauche, point: point, phase: .relache))
        await attendreQue("bureau demandé à Mission Control") { gestion.creations.count == 1 }
    }

    /// Le « + » au bout de la rangée, poussé par la loupe au-delà de la fin de la rangée affichée (barre collée à
    /// la limite de sa place, loupe adoucie en retard sur la souris) : sa zone le suit.
    func testPlusAuBoutPousseParLaLoupe_saZoneLeSuit() async throws {
        let (mt, attente) = monter(etagere: false, autreEcran: false)
        try await survolerJusquAuPlus(mt, attente)
        let vue = try vue(mt)
        let bouton = vue.boutonAjout
        XCTAssertTrue(bouton.dernier)
        let fin = try XCTUnwrap(bouton.zone(hauteur: vue.hauteurBarre)).maxX
        bouton.suivreVague(bouton.decalageVague + 12, anime: false)
        let cadre = bouton.cadreDansRangee(affiche: false).offsetBy(dx: vue.rangee.frame.minX, dy: 0)
        XCTAssertGreaterThan(cadre.maxX, fin, "le « + » dépasse la fin de la rangée")
        XCTAssertTrue(vue.surLePlus(NSPoint(x: cadre.maxX - 1, y: vue.hauteurBarre / 2)), "sa zone le suit")
    }
}
