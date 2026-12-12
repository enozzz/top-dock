import XCTest
@testable import TopDock

/// Passage entre la barre et ses aperçus ouverts : un appui y atteint ce qui est sous Top Dock et referme
/// son interface, l'écran restant sur le bureau affiché.
@MainActor
final class PassageApercusTests: XCTestCase {
    /// Aperçus ouverts sous la pastille du bureau 2, montré par le survol.
    private func monter() throws -> (MontageApercus, InterceptionFactice) {
        let interception = InterceptionFactice()
        let mt = MontageApercus(interception: interception)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        try mt.survolerLogo()
        mt.barres.publierZones()
        XCTAssertEqual(mt.apercus?.ouvert, true)
        XCTAssertEqual(mt.bascule.demandes.map(\.0), [2], "le survol montre le bureau 2")
        return (mt, interception)
    }

    /// Un point du passage, au milieu de sa hauteur : dans une zone (la pastille étendue) ou non.
    private func point(_ zones: ZonesClic, dansUneZone: Bool) throws -> CGPoint {
        let passage = try XCTUnwrap(zones.passages.first, "un passage sous la barre")
        let points = stride(from: passage.minX + 1, to: passage.maxX, by: 2).map { CGPoint(x: $0, y: passage.midY) }
        return try XCTUnwrap(points.first { zones.contient($0) == dansUneZone })
    }

    func testAppuiDansLePassage_laissePasse_refermeEtGardeLeBureau() throws {
        let (mt, interception) = try monter()
        let point = try point(interception.zones, dansUneZone: false)
        XCTAssertFalse(interception.simuler(.appui(.gauche), en: point, fenetre: 4242), "ce qui est dessous le reçoit")
        XCTAssertFalse(interception.simuler(.relache(.gauche), en: point, fenetre: 4242))
        XCTAssertEqual(mt.apercus?.ouvert, false, "aperçus refermés")
        XCTAssertNil(mt.barres.survol)
        XCTAssertEqual(mt.bascule.demandes.map(\.0), [2], "pas de retour au bureau de départ")
        XCTAssertEqual(mt.barres.bureauAffiche("A", actif: 1), 2, "le bureau affiché est retenu")
        XCTAssertTrue(mt.actions.premierPlan.isEmpty, "le focus va à ce que l'appui touche")
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertNil(barre.panel.vue.pastilleTenue, "la pastille remonte")
        XCTAssertFalse(barre.panel.vue.loupeActive)
        XCTAssertFalse(barre.loupeOuverte)
        mt.barres.publierZones()
        XCTAssertTrue(interception.zones.passages.isEmpty, "plus de passage sans aperçus")
    }

    /// La pastille étendue qui traverse le passage reste une pastille : son clic y va.
    func testAppuiSurLaPastilleTenue_clicDeLaPastille() throws {
        let (mt, interception) = try monter()
        let point = try point(interception.zones, dansUneZone: true)
        XCTAssertTrue(interception.simuler(.appui(.gauche), en: point), "avalé, comme sur la pastille")
        XCTAssertEqual(mt.apercus?.ouvert, false)
        XCTAssertEqual(mt.bascule.demandes.last?.0, 2)
    }

    /// Constaté : la souris descend de la pastille tenue dans le passage, juste à côté. Seule la
    /// pastille sous la souris descend : sa voisine reste dans la bande de la barre, et sous elle la souris
    /// n'est sur aucune pastille. Rien n'y est survolé (le bureau affiché reste) ni cliqué (l'appui va à ce qui est
    /// dessous) ; la loupe se referme, les aperçus et la pastille tenue restent (jusqu'à la sortie par le passage,
    /// si la souris y reste : `SortiePassageTests`).
    func testACoteDeLaPastilleTenueDansLePassage_niSurvoleNiClique() throws {
        let (mt, _) = try monter()
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let couche = try XCTUnwrap(vue.contenu.layer)
        let tenue = try XCTUnwrap(vue.pastilleTenue)
        let calquesTenus = try XCTUnwrap(vue.pastilles[vue.ordre[tenue]])
        // Loupe au bord droit de la pastille tenue, dans la bande de la barre.
        let fond = calquesTenus.fond.bounds
        vue.suivre(point: couche.convert(CGPoint(x: fond.maxX - 2, y: fond.midY), from: calquesTenus.fond))
        XCTAssertTrue(vue.loupeActive)
        let voisine = try XCTUnwrap(vue.ordre[safe: tenue + 1].flatMap { vue.pastilles[$0] })
        XCTAssertEqual(voisine.etendue?.descente ?? 0, 0, "la voisine ne descend pas")
        let formeTenue = couche.convert(calquesTenus.cadreForme, from: calquesTenus.fond)
        let dessous = CGPoint(x: formeTenue.maxX + 4, y: vue.hauteurBarre + 6)
        XCTAssertFalse(formeTenue.contains(dessous))
        let demandes = mt.bascule.demandes.map(\.0)
        vue.suivre(point: dessous)
        XCTAssertEqual(mt.bascule.demandes.map(\.0), demandes, "la voisine n'est pas survolée")
        XCTAssertEqual(mt.barres.survol?.vu, 2)
        XCTAssertEqual(mt.apercus?.ouvert, true, "les aperçus restent")
        XCTAssertEqual(vue.pastilleTenue, tenue)
        XCTAssertFalse(vue.loupeActive, "la loupe se referme")
        XCTAssertNil(voisine.etendue)
        XCTAssertNil(vue.pastille(a: dessous), "un clic n'y vise aucune pastille")
        XCTAssertFalse(vue.zonesClic.contains { $0.contains(dessous) }, "ni ne s'y arrête")
    }

    /// Constaté : sortie de la pastille tenue par le côté, dans le passage, la vue ne reçoit plus la
    /// souris (la fenêtre y est transparente) et la loupe restait figée, la pastille agrandie avalant l'appui. Le
    /// filet la referme ; les aperçus, la pastille tenue et le bureau restent, et l'appui passe dessous.
    func testSortieParLeCoteSansMouvementVu_leFiletRefermeLaLoupe() throws {
        let (mt, interception) = try monter()
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let vue = barre.panel.vue
        let couche = try XCTUnwrap(vue.contenu.layer)
        let tenue = try XCTUnwrap(vue.pastilleTenue)
        let calques = try XCTUnwrap(vue.pastilles[vue.ordre[tenue]])
        let fond = calques.fond.bounds
        vue.suivre(point: couche.convert(CGPoint(x: fond.maxX - 2, y: fond.midY), from: calques.fond))
        let forme = couche.convert(calques.cadreForme, from: calques.fond)
        let corps = CGPoint(x: forme.maxX - 3, y: vue.hauteurBarre + 4)
        XCTAssertTrue(forme.contains(corps))
        vue.suivre(point: corps)
        XCTAssertTrue(vue.loupeActive)
        let demandes = mt.bascule.demandes.map(\.0)
        // La souris part sur le côté : la vue n'en voit rien.
        let dessous = CGPoint(x: forme.maxX + 20, y: (vue.hauteurBarre + forme.maxY) / 2)
        let ecran = barre.panel.convertPoint(toScreen: vue.convert(dessous, to: nil))
        XCTAssertTrue(BarresController.contient(barre.panel.frame, ecran), "dans le cadre de la fenêtre")
        mt.ecrans.souris = ecran
        XCTAssertTrue(vue.loupeActive, "figée")
        mt.barres.fermerLoupesOubliees()
        XCTAssertFalse(vue.loupeActive, "le filet la referme")
        XCTAssertEqual(mt.apercus?.ouvert, true, "les aperçus restent")
        XCTAssertEqual(vue.pastilleTenue, tenue)
        XCTAssertEqual(mt.bascule.demandes.map(\.0), demandes, "le bureau affiché reste")
        mt.barres.publierZones()
        let origine = mt.barres.origineHaut(barre)
        let haut = CGPoint(x: origine.x + dessous.x, y: origine.y + dessous.y)
        XCTAssertTrue(interception.zones.traverse(haut), "l'appui y passe à ce qui est dessous")
    }

    /// Constaté : la souris sur le bas de la pastille tenue, sous la bande de la barre, la pastille clignotait. La
    /// loupe qui s'ouvre sur elle monte en douceur (`LissageLoupe`), et la pastille tenue suivait cette montée :
    /// elle remontait presque jusqu'à la barre, quittait la souris, la loupe se refermait, elle redescendait sous
    /// la souris, et ainsi de suite, jusqu'à 25 fois par seconde. Elle reste descendue, et survolée.
    func testSurvolDuBasDeLaPastilleTenue_elleResteDescendue() throws {
        let (mt, _) = try monter()
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        vue.loupeLissee = true
        vue.ressorts.animationsReduites = false
        let couche = try XCTUnwrap(vue.contenu.layer)
        let tenue = try XCTUnwrap(vue.pastilleTenue)
        let calques = try XCTUnwrap(vue.pastilles[vue.ordre[tenue]])
        XCTAssertFalse(vue.loupeActive)
        let forme = { couche.convert(calques.cadreForme, from: calques.fond) }
        let repos = forme()
        let bas = CGPoint(x: repos.midX, y: repos.maxY - 3)
        XCTAssertGreaterThan(bas.y, vue.hauteurBarre, "sous la bande de la barre")
        for mouvement in 1 ... 4 {
            vue.suivre(point: bas)
            XCTAssertEqual(vue.survolee, tenue, "mouvement \(mouvement) : toujours survolée")
            XCTAssertTrue(vue.loupeActive, "mouvement \(mouvement) : la loupe reste ouverte")
            XCTAssertGreaterThanOrEqual(forme().maxY, repos.maxY, "mouvement \(mouvement) : elle ne remonte pas")
        }
    }

    /// Menu contextuel ouvert : aucune zone, aucun passage (l'appui ferme le menu, comme ailleurs).
    func testMenuOuvert_aucunPassage() throws {
        let (mt, interception) = try monter()
        let point = try point(interception.zones, dansUneZone: false)
        mt.barres.menuOuvert = true
        mt.barres.publierZones()
        XCTAssertFalse(interception.simuler(.appui(.gauche), en: point, fenetre: 4242))
        XCTAssertEqual(mt.apercus?.ouvert, true, "rien n'est refermé par le passage")
    }
}

extension InterceptionFactice {
    /// Événement laissé passer : un appui dans un passage est signalé, comme le fait l'interception réelle.
    func passer(_ evenement: EvenementClic, en point: CGPoint) -> Bool {
        if case let .appui(bouton) = evenement, zones.traverse(point) {
            clic?(ClicIntercepte(bouton: bouton, point: point, phase: .passage))
        }
        return false
    }
}
