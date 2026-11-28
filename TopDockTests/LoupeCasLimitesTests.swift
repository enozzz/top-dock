import XCTest
@testable import TopDock

/// Cas limites de la loupe des pastilles : barre collée au bord de l'écran, verre des
/// pastilles qui suit la rangée, retour au repos, fenêtre recréée sous des aperçus ouverts.
@MainActor
final class LoupeCasLimitesTests: XCTestCase {
    // MARK: Bord de l'écran

    /// Barre collée au bord gauche de l'écran : la fenêtre ne s'élargit que de l'autre côté, et la pastille du
    /// bord, retenue par l'écran, reste entière dans la fenêtre (rien de coupé).
    func testLoupeAuBordDeLEcran_fenetreDansLEcran_pastilleEntiere() throws {
        let mt = Montage(interception: InterceptionFactice())
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 0, debutIcones: 400)
        mt.miseEnPage.parametres.margeNormale = 0
        mt.miseEnPage.parametres.margeReduite = 0
        mt.barres.reglages.zones.position = PositionBarre(cible: .placeGauche, alignement: .gauche)
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(barre.cadre.minX, mt.ecranA.cadre.minX, "collée au bord de l'écran")
        let vue = barre.panel.vue
        let couche = try XCTUnwrap(vue.contenu.layer)
        let calques = try XCTUnwrap(vue.ordre.first.flatMap { vue.pastilles[$0] })
        let centre = CGPoint(x: calques.fond.bounds.midX, y: calques.fond.bounds.midY)
        vue.suivre(point: couche.convert(centre, from: calques.fond))
        XCTAssertTrue(vue.loupeActive)
        let ouverte = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(ouverte.panel.frame.minX, mt.ecranA.cadre.minX, "pas au-delà du bord de l'écran")
        XCTAssertGreaterThan(ouverte.panel.frame.maxX, ouverte.cadre.maxX, "élargie de l'autre côté")
        let forme = couche.convert(calques.cadreForme, from: calques.fond)
        XCTAssertGreaterThan(forme.width, calques.fond.bounds.width, "la pastille s'étend")
        XCTAssertGreaterThanOrEqual(forme.minX - VerreVague.marge, -0.5, "entière dans la fenêtre, son verre compris")
    }

    // MARK: Verre des pastilles

    /// Aperçus ouverts : la pastille tenue a sa bosse de verre sous elle (le montage reste en vie avec la vue).
    private func monterTenue() throws -> (vue: BarreVue, bosse: FondFlou) {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        try mt.survolerLogo()
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        XCTAssertNotNil(vue.pastilleTenue)
        // La pastille descend avec le ressort : le verre la rejoint à l'image suivante.
        let maintenant = CACurrentMediaTime()
        vue.verre.suivreImage(maintenant: maintenant, vise: maintenant + 1.0 / 60)
        let bureau = try XCTUnwrap(vue.pastilleTenue.flatMap { vue.ordre[safe: $0] })
        let bosse = try XCTUnwrap(vue.verre.bosses[bureau])
        XCTAssertFalse(bosse.isHidden, "la pastille tenue a son verre")
        return (vue, bosse)
    }

    /// La fenêtre s'élargit autour de la rangée (`decaler`) : la bosse de verre la suit, sans attendre une image.
    func testDecalage_laBosseSuitLaRangee() throws {
        let (vue, bosse) = try monterTenue()
        let avant = bosse.frame
        vue.decaler(40)
        XCTAssertEqual(bosse.frame, avant.offsetBy(dx: 40, dy: 0))
    }

    /// La pastille relâchée remonte avec le ressort : sa bosse ne saute pas à l'arrivée (la présentation la
    /// donne déjà) ; l'horloge la suit, puis, la limite passée, la pose à l'arrivée et s'arrête.
    func testRetourAnime_laBosseSuitLaPastille_puisLHorlogeSArrete() throws {
        let (vue, bosse) = try monterTenue()
        let avant = bosse.frame
        vue.tenir(nil)
        XCTAssertEqual(bosse.frame, avant, "pas de saut vers l'arrivée avant que l'animation s'affiche")
        XCTAssertFalse(bosse.isHidden)
        XCTAssertTrue(vue.verre.suitLesFormes, "l'horloge suit le retour")
        let apres = CACurrentMediaTime() + VerreVague.dureeMaxHorloge + 1
        vue.verre.suivreImage(maintenant: apres, vise: apres + 1.0 / 60)
        XCTAssertFalse(vue.verre.suitLesFormes, "arrêtée à la limite")
        XCTAssertTrue(bosse.isHidden, "posée à l'arrivée : la pastille tient dans la barre")
    }

    /// Barre retirée ou masquée : l'horloge du verre s'arrête avec les autres.
    func testArreterHorloges_arreteAussiLeVerre() throws {
        let vue = try monterTenue().vue
        vue.tenir(nil)
        XCTAssertTrue(vue.verre.suitLesFormes)
        vue.arreterHorloges()
        XCTAssertFalse(vue.verre.suitLesFormes)
    }

    // MARK: Fenêtre recréée

    /// Fenêtre de barre recréée pendant que les aperçus sont ouverts sous elle : la nouvelle tient leur
    /// pastille, masque la bulle et garde la place sous la barre.
    func testBarreRecreee_apercusOuverts_pastilleTenue() throws {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        try mt.survolerLogo()
        let tenue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue.pastilleTenue)
        let hauteur = try XCTUnwrap(mt.barres.barres["A"]?.panel.frame.height)
        mt.barres.remplacerPanneau("A", espaces: mt.espaces.lire())
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(barre.panel.vue.pastilleTenue, tenue)
        XCTAssertTrue(barre.panel.bulleMasquee)
        XCTAssertTrue(barre.loupeOuverte)
        XCTAssertEqual(barre.panel.frame.height, hauteur, "la place sous la barre reste")
    }
}
