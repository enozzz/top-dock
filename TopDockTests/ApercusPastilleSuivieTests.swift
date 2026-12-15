import XCTest
@testable import TopDock

/// Bureau de la pastille en miniature, aperçus ouverts : la souris qui passe d'une pastille à sa voisine le long de
/// la barre emmène les aperçus aussitôt (la pastille d'arrivée descend, la quittée remonte), sans l'attente de la
/// visée, comme la rangée glisse avec des bureaux côte à côte. Vers le panneau, en biais, la visée reste.
@MainActor
final class ApercusPastilleSuivieTests: XCTestCase {
    private func monter(_ attente: AttenteFactice) -> MontageApercus {
        let mt = MontageApercus(attente: attente)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        // Heure figée : les bureaux gardés pour le survol ne vieillissent pas, même sur une machine chargée.
        let fige = Date()
        mt.barres.horloge = { fige }
        mt.regler {
            $0.survol = .clicSeulement
            $0.apercusCourant.mode = .bureau
            $0.apercusAutres.mode = .bureau
            $0.apercusCourant.tailleReelle = false
            $0.apercusAutres.tailleReelle = false
        }
        return mt
    }

    /// Souris à `point` de la vue de la barre A, 8 ms après le mouvement précédent : la vue, le suivi des logos et la
    /// position de la souris.
    private func bouger(_ mt: MontageApercus, _ point: NSPoint) throws {
        let panel = try XCTUnwrap(mt.barres.barres["A"]?.panel)
        mt.ecrans.souris = panel.convertPoint(toScreen: panel.vue.convert(point, to: nil))
        panel.vue.suivre(point: point)
        instant += 0.008
        panel.suiviLogos.suivre(point: point, vue: panel.vue, instant: instant)
    }

    /// Abscisses de la vue où la pastille `index` est sous la souris, à la hauteur `y`.
    func abscisses(_ vue: BarreVue, pastille index: Int, y: CGFloat) -> [CGFloat] {
        stride(from: CGFloat(0), to: vue.bounds.width, by: 1).filter { vue.pastille(a: NSPoint(x: $0, y: y)) == index }
    }

    /// Aperçus ouverts sur le bureau 2 (pastille 1), la souris au milieu de sa pastille.
    func ouvrirSurLaPastille1(_ mt: MontageApercus, _ attente: AttenteFactice) async throws -> NSPoint {
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let y = vue.hauteurBarre / 2
        let xs = abscisses(vue, pastille: 1, y: y)
        let depart = try NSPoint(x: XCTUnwrap(xs.first) + CGFloat(xs.count) / 2, y: y)
        try bouger(mt, depart)
        await attente.avancer(.milliseconds(150))
        XCTAssertEqual(mt.apercus?.ouverts?.contenu.bureau, 2)
        XCTAssertEqual(vue.pastilleTenue, 1)
        return depart
    }

    func testLeLongDeLaBarre_laVoisineMontreSonBureauAussitot() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente)
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let suivi = try XCTUnwrap(mt.barres.barres["A"]?.panel.suiviLogos)
        var point = try await ouvrirSurLaPastille1(mt, attente)
        // Le long de la bande de la barre, vers la droite, jusqu'à l'entrée sur la pastille 2.
        var pas = 0
        while suivi.pastille != 2, pas < 400 {
            point.x += 3
            try bouger(mt, point)
            pas += 1
        }
        XCTAssertEqual(suivi.pastille, 2)
        XCTAssertEqual(mt.apercus?.ouverts?.contenu.bureau, 3, "aussitôt, sans attendre la visée")
        XCTAssertFalse(mt.apercus?.changementEnAttente ?? true)
        XCTAssertEqual(vue.pastilleTenue, 2, "la pastille d'arrivée descend, la quittée remonte")
        XCTAssertFalse(mt.attentes.contains(Apercus.visee))
    }

    func testEnBiaisVersLePanneau_laViseeGardeLeBureau() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente)
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let suivi = try XCTUnwrap(mt.barres.barres["A"]?.panel.suiviLogos)
        _ = try await ouvrirSurLaPastille1(mt, attente)
        // Depuis le haut de la pastille 1, près de son bord droit, la souris descend en biais vers le panneau et
        // passe sur la pastille 2 dans la bande de la barre.
        let xs = abscisses(vue, pastille: 1, y: 1)
        var point = try NSPoint(x: XCTUnwrap(xs.last) - 2, y: 1)
        try bouger(mt, point)
        var pas = 0
        while suivi.pastille != 2, pas < 40, point.y < vue.hauteurBarre {
            point.x += 1
            point.y += 1
            try bouger(mt, point)
            pas += 1
        }
        guard suivi.pastille == 2 else {
            return XCTFail("la pastille 2 n'est pas atteinte dans la bande de la barre")
        }
        let panneau = try XCTUnwrap(mt.apercus?.panel.corps)
        XCTAssertTrue(suivi.trajet.versLePanneau(panneau), "la souris va vers le panneau")
        XCTAssertEqual(mt.apercus?.ouverts?.contenu.bureau, 2, "visée : pas tout de suite")
        XCTAssertTrue(mt.apercus?.changementEnAttente ?? false)
        // Arrivée sur le panneau : le passage sur la pastille 2 en route ne compte pas.
        mt.apercus?.panel.vue.entree?()
        await attente.avancer(.milliseconds(200))
        XCTAssertEqual(mt.apercus?.ouverts?.contenu.bureau, 2)
    }

    func testArreteeSurLaVoisineApresUnBiais_laViseePuisSonBureau() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente)
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let suivi = try XCTUnwrap(mt.barres.barres["A"]?.panel.suiviLogos)
        _ = try await ouvrirSurLaPastille1(mt, attente)
        let xs = abscisses(vue, pastille: 1, y: 1)
        var point = try NSPoint(x: XCTUnwrap(xs.last) - 2, y: 1)
        try bouger(mt, point)
        var pas = 0
        while suivi.pastille != 2, pas < 40, point.y < vue.hauteurBarre {
            point.x += 1
            point.y += 1
            try bouger(mt, point)
            pas += 1
        }
        guard suivi.pastille == 2 else {
            return XCTFail("la pastille 2 n'est pas atteinte dans la bande de la barre")
        }
        XCTAssertEqual(mt.apercus?.ouverts?.contenu.bureau, 2)
        // Elle s'arrête là, sans aller au panneau : la pastille où elle est l'emporte après la visée.
        await attente.avancer(Apercus.visee + .milliseconds(10))
        XCTAssertEqual(mt.apercus?.ouverts?.contenu.bureau, 3)
        XCTAssertEqual(vue.pastilleTenue, 2)
    }

    /// Bureaux côte à côte : la souris qui descend en biais vers les aperçus en passant sur la pastille voisine ne
    /// fait glisser ni la rangée ni les aperçus vers son bureau ; arrivée sur le panneau, rien n'a bougé.
    func testCoteACote_enBiaisVersLePanneau_laRangeeResteSurSonBureau() async throws {
        let attente = AttenteFactice()
        let mt = monterCoteACote(attente)
        _ = try await ouvrirSurLaPastille1(mt, attente)
        let apercus = try XCTUnwrap(mt.apercus)
        let (retenue, _) = try descendreEnBiaisSurLaPastille2(mt)
        XCTAssertEqual(apercus.origineVisee, retenue, "la rangée ne suit pas la souris qui va vers les aperçus")
        XCTAssertEqual(apercus.ouverts?.contenu.bureau, 2, "visée : pas tout de suite")
        XCTAssertTrue(apercus.changementEnAttente)
        // Arrivée sur le panneau : le passage sur la pastille 2 en route ne compte pas, et la rangée reste où elle
        // est affichée.
        let affichee = apercus.origineRangee
        apercus.panel.vue.entree?()
        await attente.avancer(.milliseconds(200))
        XCTAssertEqual(apercus.ouverts?.contenu.bureau, 2)
        XCTAssertEqual(apercus.origineRangee, affichee)
        XCTAssertEqual(apercus.origineVisee, affichee)
    }

    /// Bureaux côte à côte : arrêtée sur la voisine après le biais, la souris y emmène les aperçus après la visée,
    /// et la rangée la rejoint.
    func testCoteACote_arreteeSurLaVoisineApresUnBiais_laRangeeLaSuit() async throws {
        let attente = AttenteFactice()
        let mt = monterCoteACote(attente)
        _ = try await ouvrirSurLaPastille1(mt, attente)
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let (_, point) = try descendreEnBiaisSurLaPastille2(mt)
        await attente.avancer(Apercus.visee + Apercus.relance + .milliseconds(10))
        XCTAssertEqual(apercus.ouverts?.contenu.bureau, 3)
        XCTAssertEqual(vue.pastilleTenue, 2)
        let rangee = try XCTUnwrap(apercus.suiviRangee)
        XCTAssertEqual(apercus.origineVisee, try XCTUnwrap(rangee.origine(curseur: ecranX(mt, point))), accuracy: 0.5)
    }

    /// Bureaux côte à côte : en descendant vers les aperçus à travers les logos de sa pastille, la rangée ne bouge
    /// pas (un logo traversé la ramenait au milieu de la pastille) ; arrêtée dans la barre, elle la rejoint après la
    /// visée.
    func testCoteACote_logosTraversesEnDescendant_laRangeeAttendLArret() async throws {
        let attente = AttenteFactice()
        let mt = monterCoteACote(attente)
        _ = try await ouvrirSurLaPastille1(mt, attente)
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let suivi = try XCTUnwrap(mt.barres.barres["A"]?.panel.suiviLogos)
        let xs = abscisses(vue, pastille: 1, y: 1)
        var point = try NSPoint(x: XCTUnwrap(xs.first) + 1, y: 1)
        try glisser(mt, point)
        var retenue: CGFloat?
        var logos = Set<CGWindowID>()
        while point.y < vue.hauteurBarre - 1, suivi.pastille == 1 {
            point.x += 4
            point.y += 1
            try glisser(mt, point)
            guard suivi.trajet.versLePanneau(apercus.panel.corps) else { continue }
            if let fenetre = suivi.logo?.fenetre {
                logos.insert(fenetre)
            }
            if let retenue {
                XCTAssertEqual(apercus.origineVisee, retenue, "en x \(point.x)")
            } else {
                retenue = apercus.origineVisee
            }
        }
        XCTAssertNotNil(retenue, "la souris va vers le panneau")
        XCTAssertEqual(suivi.pastille, 1)
        XCTAssertGreaterThan(logos.count, 1, "des logos traversés en route")
        await attente.avancer(Apercus.visee + Apercus.relance + .milliseconds(10))
        let rangee = try XCTUnwrap(apercus.suiviRangee)
        XCTAssertEqual(apercus.origineVisee, try XCTUnwrap(rangee.origine(curseur: ecranX(mt, point))), accuracy: 0.5)
        XCTAssertEqual(apercus.ouverts?.contenu.bureau, 2)
    }

    /// Bureaux côte à côte : le long de la barre, la rangée suit toujours la souris d'une pastille à l'autre.
    func testCoteACote_leLongDeLaBarre_laRangeeSuitLaSouris() async throws {
        let attente = AttenteFactice()
        let mt = monterCoteACote(attente)
        var point = try await ouvrirSurLaPastille1(mt, attente)
        let apercus = try XCTUnwrap(mt.apercus)
        let suivi = try XCTUnwrap(mt.barres.barres["A"]?.panel.suiviLogos)
        let depart = apercus.origineVisee
        var pas = 0
        while suivi.pastille != 2, pas < 400 {
            point.x += 3
            try glisser(mt, point)
            pas += 1
        }
        XCTAssertEqual(apercus.ouverts?.contenu.bureau, 3, "aussitôt")
        let rangee = try XCTUnwrap(apercus.suiviRangee)
        let panel = try XCTUnwrap(mt.barres.barres["A"]?.panel)
        let ecran = panel.convertPoint(toScreen: panel.vue.convert(point, to: nil))
        XCTAssertEqual(apercus.origineVisee, try XCTUnwrap(rangee.origine(curseur: ecran.x)), accuracy: 0.5)
        XCTAssertNotEqual(apercus.origineVisee, depart)
    }

    func monterCoteACote(_ attente: AttenteFactice) -> MontageApercus {
        let mt = monter(attente)
        mt.regler {
            $0.apercusCourant.ou = .bureauxDeLEcran
            $0.apercusAutres.ou = .bureauxDeLEcran
        }
        return mt
    }

    /// Depuis le haut de la pastille 1, près de son bord droit, la souris descend en biais vers le panneau jusqu'à la
    /// pastille 2, dans la bande de la barre. Rend la cible de la rangée dès que la souris va vers le panneau, et le
    /// dernier point.
    private func descendreEnBiaisSurLaPastille2(_ mt: MontageApercus) throws -> (CGFloat, NSPoint) {
        let apercus = try XCTUnwrap(mt.apercus)
        XCTAssertNotNil(apercus.suiviRangee, "bureaux côte à côte")
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let suivi = try XCTUnwrap(mt.barres.barres["A"]?.panel.suiviLogos)
        let xs = abscisses(vue, pastille: 1, y: 1)
        var point = try NSPoint(x: XCTUnwrap(xs.last) - 2, y: 1)
        try glisser(mt, point)
        var retenue: CGFloat?
        var pas = 0
        while suivi.pastille != 2, pas < 40, point.y < vue.hauteurBarre {
            point.x += 1
            point.y += 1
            try glisser(mt, point)
            if retenue == nil, suivi.trajet.versLePanneau(apercus.panel.corps) {
                retenue = apercus.origineVisee
            }
            pas += 1
        }
        XCTAssertEqual(suivi.pastille, 2, "la pastille 2 atteinte dans la bande de la barre")
        return try (XCTUnwrap(retenue, "la souris va vers le panneau"), point)
    }

    func ecranX(_ mt: MontageApercus, _ point: NSPoint) throws -> CGFloat {
        let panel = try XCTUnwrap(mt.barres.barres["A"]?.panel)
        return panel.convertPoint(toScreen: panel.vue.convert(point, to: nil)).x
    }

    /// Instant du dernier mouvement envoyé par `glisser` (depuis le démarrage, comme les événements).
    private var instant = ProcessInfo.processInfo.systemUptime + 1

    /// Comme `bouger`, par un mouvement reçu par le suivi des logos `pas` secondes après le précédent (8 ms : une
    /// souris à 120 images par seconde) : la rangée des aperçus suit aussi la souris.
    func glisser(_ mt: MontageApercus, _ point: NSPoint, pas: TimeInterval = 0.008) throws {
        let panel = try XCTUnwrap(mt.barres.barres["A"]?.panel)
        let dansLaFenetre = panel.vue.convert(point, to: nil)
        let ecran = panel.convertPoint(toScreen: dansLaFenetre)
        mt.ecrans.souris = ecran
        panel.vue.suivre(point: point)
        instant += pas
        let mouvement = try XCTUnwrap(NSEvent.mouseEvent(
            with: .mouseMoved, location: dansLaFenetre, modifierFlags: [], timestamp: instant,
            windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0
        ))
        panel.suiviLogos.recevoir(mouvement, ecran: ecran, vue: panel.vue)
    }

    /// Bureaux côte à côte : les bureaux sont lus une fois pour le survol, ni à chaque logo traversé ni à chaque
    /// pastille (pendant la loupe, une lecture attend le serveur de fenêtres) ; hors des pastilles, oubliés.
    func testCoteACote_bureauxLusUneFoisPendantLeSurvol() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente)
        mt.regler {
            $0.apercusCourant.ou = .bureauxDeLEcran
            $0.apercusAutres.ou = .bureauxDeLEcran
        }
        let suivi = try XCTUnwrap(mt.barres.barres["A"]?.panel.suiviLogos)
        var point = try await ouvrirSurLaPastille1(mt, attente)
        XCTAssertFalse(mt.apercus?.ouverts?.ailleurs.isEmpty ?? true, "d'autres bureaux à côté")
        let lectures = mt.espaces.lectures
        var pas = 0
        while suivi.pastille != 2, pas < 400 {
            point.x += 3
            try bouger(mt, point)
            pas += 1
        }
        XCTAssertEqual(suivi.pastille, 2)
        XCTAssertEqual(mt.apercus?.ouverts?.contenu.bureau, 3)
        XCTAssertEqual(mt.espaces.lectures, lectures, "aucune lecture des bureaux en route")
        // Sortie de la barre par la gauche, puis retour : relus.
        try bouger(mt, NSPoint(x: -500, y: point.y))
        XCTAssertNil(suivi.pastille)
        try bouger(mt, point)
        XCTAssertGreaterThan(mt.espaces.lectures, lectures)
    }

    /// Un bureau ajouté pendant le survol : la redisposition qui le signale remplace les bureaux gardés.
    func testBureauAjoutePendantLeSurvol_vuAussitot() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente)
        _ = try await ouvrirSurLaPastille1(mt, attente)
        mt.espaces.ecrans = [Fabrique.bureaux("A", [1, 2, 3, 4], actif: 1), Fabrique.bureaux("B", [7, 8], actif: 7)]
        mt.barres.rafraichir(force: true, deFond: true)
        XCTAssertEqual(mt.barres.espacesDuSurvol().pour("A")?.numerotes.map(\.id), [1, 2, 3, 4])
    }
}
