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

/// Verre des pastilles posé dans la même transaction qu'un changement sans animation.
extension LoupeSurLaBarreTests {
    /// Bosses visibles qui ne sont pas sous la forme de leur pastille.
    private func bossesDecalees(_ vue: BarreVue) -> [UInt64] {
        let formes = vue.formesAffichees()
        return vue.verre.bosses.filter { !$0.value.isHidden }.compactMap { bureau, bosse in
            let voulue = formes.affichees[bureau].flatMap { vue.verre.bosse(sous: $0) }
            // Bords alignés sur les pixels de l'écran : un demi-point au plus.
            guard let voulue, abs(voulue.minX - bosse.frame.minX) <= 0.5, abs(voulue.maxX - bosse.frame.maxX) <= 0.5,
                  abs(voulue.maxY - bosse.frame.maxY) <= 0.5
            else {
                return bureau
            }
            return nil
        }
    }

    /// Une pastille agrandie sous une fenêtre glissée, ou qui bat en attendant son bureau, ne change pas de place :
    /// le verre n'est pas recalculé à chaque image, la pulsation durant tant que le bureau n'est pas là.
    func testPastilleAgrandieOuEnRoute_neBougePasPourLeVerre() throws {
        let mt = monter(logos: [1: 2, 2: 2, 3: 2], etroite: false)
        let vue = try XCTUnwrap(mt.barres.barres["E0"]?.panel.vue)
        let bureau = try XCTUnwrap(mt.barres.barres["E0"]?.contenus.first?.bureau)
        // L'arrivée des pastilles, elle, bouge : on part d'une barre posée.
        vue.rangee.removeAllAnimations()
        for calques in vue.pastilles.values {
            calques.fond.removeAllAnimations()
            calques.forme.removeAllAnimations()
        }
        XCTAssertFalse(vue.formesAffichees().bougent)
        vue.agrandirPourGlissement(bureau: bureau, true, animationsReduites: false)
        vue.marquerEnRoute(bureau: bureau, true, animationsReduites: false)
        XCTAssertEqual(vue.calques(du: bureau)?.fond.animationKeys()?.count, 2)
        XCTAssertFalse(vue.formesAffichees().bougent)
    }

    /// Constaté : un bord de verre dépassait de la barre, sans pastille au-dessus, pendant un menu ouvert sur une
    /// icône. La loupe venait de sauter d'une pastille à l'autre sans animation, et le verre avait été posé sur les
    /// formes affichées, que le changement en cours n'avait pas encore atteintes : il gardait l'ancienne forme. Les
    /// bosses suivent la forme que les pastilles prennent.
    func testLoupeQuiSaute_leVerreSuitLesPastilles() async throws {
        let mt = monter(logos: [1: 2, 2: 2, 3: 2], etroite: false)
        let barre = try XCTUnwrap(mt.barres.barres["E0"])
        let vue = barre.panel.vue
        // Sans animation : rien ne glisse, le verre est posé d'un coup, dans la transaction du changement (réglage
        // de l'apparence : une redisposition ne le défait pas).
        mt.apparence.animationsReduites = true
        mt.barres.rafraichir(force: true)
        let couche = try XCTUnwrap(vue.contenu.layer)
        try mt.sourisSurLaBarre("E0")
        // Les glissements de l'arrivée sur la barre finis.
        mt.barres.finirGlissement("E0")
        try await Task.sleep(for: .milliseconds(450))
        let centre = { (bureau: UInt64) throws -> CGPoint in
            let calques = try XCTUnwrap(vue.calques(du: bureau))
            let logo = try XCTUnwrap(calques.montrees.first?.cadre)
            return couche.convert(CGPoint(x: logo.midX, y: 12), from: calques.fond)
        }
        try vue.suivre(point: centre(1))
        CATransaction.flush()
        XCTAssertTrue(vue.loupeActive)
        XCTAssertFalse(vue.verre.bosses.values.allSatisfy(\.isHidden), "la pastille survolée a son verre")
        XCTAssertEqual(bossesDecalees(vue), [])
        try vue.suivre(point: centre(2))
        CATransaction.flush()
        XCTAssertEqual(vue.survolee, vue.ordre.firstIndex(of: 2))
        XCTAssertEqual(bossesDecalees(vue), [], "chaque bosse sous sa pastille")
        XCTAssertEqual(vue.verre.bosses[2]?.isHidden, false, "la nouvelle pastille survolée a son verre")
    }

    /// Verre mesuré, la loupe sur une pastille : sa bosse, sa forme et le verre de la barre (repère de la vue).
    private struct VerreMesure {
        var bosse: CGRect?
        var forme: CGRect
        var barre: CGRect
        var basBarre: CGFloat
        /// De combien une bosse au bout commence sous le haut de la barre (repli : coins du haut droits).
        var retrait: CGFloat
    }

    /// La loupe entrée sur `bureau` (trois pastilles de deux logos, la première au bout gauche de la barre).
    private func mesurerVerre(sur bureau: UInt64) async throws -> VerreMesure {
        let mt = monter(logos: [1: 2, 2: 2, 3: 2], etroite: false)
        mt.apparence.animationsReduites = true
        mt.barres.rafraichir(force: true)
        try await entrerDansLaLoupe(mt, ecran: "E0", bureau: bureau)
        let vue = try XCTUnwrap(mt.barres.barres["E0"]?.panel.vue)
        let couche = try XCTUnwrap(vue.contenu.layer)
        let calques = try XCTUnwrap(vue.calques(du: bureau))
        // Les horloges d'images ne tournent pas sur les écrans factices : le verre de la barre et les bosses sont
        // posés comme à la fin de leurs glissements.
        vue.fond.arreterGlissement()
        vue.verre.actualiser()
        CATransaction.flush()
        let bosse = vue.verre.bosses[bureau].flatMap { $0.isHidden ? nil : $0.frame }
        return VerreMesure(
            bosse: bosse,
            forme: couche.convert(calques.cadreForme, from: calques.fond),
            barre: vue.fond.cadreAffiche.offsetBy(dx: vue.fond.frame.minX, dy: vue.fond.frame.minY),
            basBarre: vue.verre.basBarre,
            retrait: vue.fond.variante == .verreLiquide ? 0 : FondFlou.rayon
        )
    }

    /// Loupe sur la première pastille : elle descend avec son verre, au bout gauche de la barre.
    func testLoupeAuBout_premierePastilleAuBout() async throws {
        let mesure = try await mesurerVerre(sur: 1)
        XCTAssertNotNil(mesure.bosse, "la pastille descend avec son verre")
        XCTAssertEqual(mesure.forme.minX - VerreVague.marge, mesure.barre.minX, accuracy: 0.5, "au bout de la barre")
    }

    /// Au bout gauche, le verre de la pastille en prend le bord et monte jusqu'au haut de la barre : pas d'encoche
    /// entre les deux arrondis.
    func testLoupeAuBout_leVerreMonteDansLaBarre() async throws {
        let mesure = try await mesurerVerre(sur: 1)
        let bosse = try XCTUnwrap(mesure.bosse)
        XCTAssertEqual(bosse.minX, mesure.barre.minX, accuracy: 0.5, "le bord de la barre")
        XCTAssertLessThanOrEqual(bosse.minY, mesure.barre.minY + mesure.retrait + 0.5, "jusqu'au haut de la barre")
    }

    /// Sur la pastille du milieu, le verre n'entre que de `dansLaBarre` dans la barre, à son bord.
    func testLoupeAuMilieu_leVerreResteSousLaPastille() async throws {
        let mesure = try await mesurerVerre(sur: 2)
        let bosse = try XCTUnwrap(mesure.bosse, "la pastille descend avec son verre")
        XCTAssertEqual(bosse.minY, mesure.basBarre - VerreVague.dansLaBarre, accuracy: 0.5)
        XCTAssertEqual(bosse.minX, mesure.forme.minX - VerreVague.marge, accuracy: 0.5)
    }
}
