import XCTest
@testable import TopDock

/// Place verticale de la barre dans la barre de menus : une rangée qui y tient, centrée ; sinon (grands logos, barre
/// de menus basse), un verre qui prend toute la hauteur de la barre de menus, les pastilles centrées dedans. Toujours
/// ses quatre coins arrondis sur l'écran : jamais un coin du haut à moitié sorti (barre comme rognée à ses deux
/// bouts), ni des côtés droits jusqu'en haut (deux traits nets).
final class VerticaleBarreTests: XCTestCase {
    /// Paramètres d'une barre aux logos de `logo` pt, comme les réglages les donnent.
    private func parametres(logo: CGFloat) -> ParametresMiseEnPage {
        var reglages = Reglages()
        reglages.tailleLogo = logo
        return reglages.parametres
    }

    // MARK: Cas vus

    /// Icônes de 26 pt (réglage par défaut) dans une barre de menus de 30 pt : la rangée de 34 pt n'y tient pas. Le
    /// verre va du haut de l'écran à un pixel au-dessus du bas de la barre de menus, ses coins entiers, et se voit sous
    /// les pastilles, un peu plus qu'au-dessus.
    func testIconesDe26_barreDe30_toutLeHautDeLaBarre() {
        let parametres = parametres(logo: 26)
        XCTAssertEqual(parametres.hauteurPastille, 28)
        let retina = parametres.verticale(hauteurBarre: 30, echelle: 2)
        XCTAssertEqual(retina.verre, 0 ... 29.5)
        XCTAssertEqual(retina.hautPastilles, 0.5)
        XCTAssertEqual(retina.verre.upperBound - (retina.hautPastilles + 28), 1, "le verre sous les pastilles")
        let standard = parametres.verticale(hauteurBarre: 30, echelle: 1)
        XCTAssertEqual(standard.verre, 0 ... 29)
        XCTAssertEqual(standard.hautPastilles, 0, "le pixel de reste sous les pastilles")
    }

    /// Petites icônes (24 pt de pastille) dans la même barre de menus : la rangée y tient, rien ne change.
    func testPetitesIcones_barreDe30_rangeeEntiere() {
        let verticale = parametres(logo: 20).verticale(hauteurBarre: 30, echelle: 2)
        XCTAssertEqual(verticale.verre, 0 ... 29.5)
        XCTAssertEqual(verticale.hautPastilles, ParametresMiseEnPage.bordInterieur)
    }

    /// Barre de menus d'un écran à encoche (37 pt) : la rangée des icônes de 26 pt y tient, centrée.
    func testEncoche_rangeeEntiereCentree() {
        let verticale = parametres(logo: 26).verticale(hauteurBarre: 37, echelle: 2)
        XCTAssertEqual(verticale.verre, 1 ... 35)
        XCTAssertEqual(verticale.hautPastilles, 4)
    }

    /// Pastilles plus hautes que la barre de menus : elles commencent en haut de l'écran, comme avant, et le verre
    /// passe sous elles (la fenêtre au repos le coupe).
    func testPastillesPlusHautesQueLaBarre_commencentEnHaut() {
        let verticale = parametres(logo: 26).verticale(hauteurBarre: 24, echelle: 2)
        XCTAssertEqual(verticale.verre.lowerBound, 0)
        XCTAssertEqual(verticale.hautPastilles, 0)
        XCTAssertEqual(verticale.verre.upperBound, 28 + ParametresMiseEnPage.bordInterieur - 0.5)
    }

    // MARK: Toutes les tailles

    /// Toutes les tailles d'icônes, barres de menus et densités : verre entier sur l'écran, jamais sous la barre de
    /// menus ; pastilles au pixel près, dans l'écran, dans leur verre.
    func testToutesLesTailles_aucunCoinRogne() {
        for hauteurBarre in [22, 24, 25, 28, 30, 31, 33, 37, 38] as [CGFloat] {
            for echelle in [1, 2] as [CGFloat] {
                for logo in stride(from: Reglages.bornesTailleLogo.lowerBound, through: 40, by: 1) {
                    let parametres = parametres(logo: logo)
                    let verticale = parametres.verticale(hauteurBarre: hauteurBarre, echelle: echelle)
                    let cas = "barre \(hauteurBarre), ×\(echelle), logos \(logo)"
                    let haut = verticale.hautPastilles
                    let bas = haut + parametres.hauteurPastille
                    XCTAssertGreaterThanOrEqual(haut, 0, cas)
                    XCTAssertEqual((haut * echelle).rounded(), haut * echelle, "au pixel près, \(cas)")
                    if bas >= hauteurBarre - 1 / echelle {
                        // Pastilles plus hautes que la barre de menus : le verre sous elles, comme une bosse.
                        XCTAssertEqual(
                            verticale.verre.upperBound,
                            bas + ParametresMiseEnPage.bordInterieur - 1 / echelle,
                            cas
                        )
                    } else {
                        XCTAssertLessThanOrEqual(verticale.verre.upperBound, hauteurBarre - 1 / echelle, cas)
                    }
                    // Comme avant quand la rangée tient (centrée) ; jamais plus bas sinon (avant : au plus le bord
                    // intérieur hors de l'écran).
                    let rangee = parametres.hauteurPastille + 2 * ParametresMiseEnPage.bordInterieur
                    let avant = max(-ParametresMiseEnPage.bordInterieur, ((hauteurBarre - rangee) / 2).rounded(.down))
                    if rangee <= hauteurBarre {
                        XCTAssertEqual(haut - ParametresMiseEnPage.bordInterieur, avant, cas)
                    } else {
                        XCTAssertLessThanOrEqual(haut, avant + ParametresMiseEnPage.bordInterieur, cas)
                    }
                    XCTAssertGreaterThanOrEqual(verticale.verre.lowerBound, 0, "coins sur l'écran, \(cas)")
                    XCTAssertLessThanOrEqual(verticale.verre.lowerBound, haut, "dans le verre, \(cas)")
                    XCTAssertLessThan(bas, verticale.verre.upperBound, "dans le verre, \(cas)")
                    if rangee <= hauteurBarre {
                        XCTAssertEqual(verticale.verre.lowerBound + ParametresMiseEnPage.bordInterieur, haut, cas)
                    } else {
                        XCTAssertEqual(verticale.verre.lowerBound, 0, "tout le haut de la barre, \(cas)")
                        XCTAssertGreaterThanOrEqual(verticale.verre.upperBound - bas, haut, "verre dessous, \(cas)")
                    }
                }
            }
        }
    }
}

/// Le verre d'une barre aux icônes de 26 pt (réglage par défaut), au repos et sous la loupe : barre de menus de 30 pt
/// (macOS 26 et plus), où la rangée n'a pas la place de son bord intérieur, et de 24 pt, où les pastilles en dépassent.
@MainActor
final class VerreGrandsLogosTests: XCTestCase {
    /// Trois bureaux de deux fenêtres, sans glissement (« Réduire les animations »).
    private func monter(barreDeMenus hauteur: CGFloat) -> Montage {
        let cadre = CGRect(x: 50000, y: 0, width: 2560, height: 1440)
        let mt = Montage(
            autresEcrans: [Ecran(identifiant: "E0", cadre: cadre, cadreHaut: cadre, hauteurBarreMenus: hauteur)],
            bureaux: [Fabrique.bureaux("E0", [1, 2, 3], actif: 1)]
        )
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        var reglages = Reglages()
        reglages.tailleLogo = 26
        mt.miseEnPage.parametres = reglages.parametres
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 2560, finMenus: 600, debutIcones: 600)
        mt.barres.reglages.extensionAuSurvol = false
        mt.apparence.animationsReduites = true
        for bureau in [1, 2, 3] as [UInt64] {
            mt.index.fenetresParBureau[bureau] = (0 ..< 2).map {
                Fenetre(id: CGWindowID(Int(bureau) * 100 + $0), pid: pid_t(40 + $0), bundle: "app\($0)")
            }
        }
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("E0")
        return mt
    }

    /// Verre de la barre posé comme à la fin de ses glissements, entier (sans la coupe de la vue), dans le repère
    /// de la vue : le verre lui-même, ou en repli le masque de l'effet (même repère que la rangée).
    private func verreDeLaBarre(_ vue: BarreVue) -> CGRect {
        vue.fond.arreterGlissement()
        vue.verre.actualiser()
        CATransaction.flush()
        let verre = vue.fond.variante == .verreLiquide ? vue.fond.effet.frame : vue.fond.masque.frame
        return verre.offsetBy(dx: vue.fond.frame.minX, dy: vue.fond.frame.minY)
    }

    /// La loupe ouverte sur la pastille du milieu, glissements finis.
    private func ouvrirLaLoupe(_ mt: Montage, _ vue: BarreVue) async throws {
        let calques = try XCTUnwrap(vue.calques(du: 2))
        let couche = try XCTUnwrap(vue.contenu.layer)
        try mt.sourisSurLaBarre("E0")
        let logo = try XCTUnwrap(calques.montrees.first?.cadre)
        vue.suivre(point: couche.convert(CGPoint(x: logo.midX, y: 12), from: calques.fond))
        XCTAssertTrue(vue.loupeActive)
        mt.barres.finirGlissement("E0")
        try await Task.sleep(for: .milliseconds(450))
    }

    /// Au repos, le verre va du haut de l'écran (ses coins du haut entiers) à un pixel du bas de la barre de menus, et
    /// se voit sous les pastilles. Ses bouts sont un pixel en dedans de la fenêtre, sur les pixels de l'écran : le
    /// liseré, dessiné un pixel dehors, n'est pas coupé (bouts comme rognés au repos, entiers sous la loupe).
    func testRepos_verreEntierDansLaFenetre() throws {
        let mt = monter(barreDeMenus: 30)
        let vue = try XCTUnwrap(mt.barres.barres["E0"]?.panel.vue)
        let echelle = vue.window?.backingScaleFactor ?? 2
        let verre = verreDeLaBarre(vue)
        XCTAssertEqual(verre.minY, 0)
        XCTAssertEqual(verre.maxY, 30 - 1 / echelle, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(verre.minX, vue.bounds.minX + 1 / echelle, "liseré du bout gauche dans la fenêtre")
        XCTAssertLessThanOrEqual(verre.maxX, vue.bounds.maxX - 1 / echelle, "liseré du bout droit dans la fenêtre")
        for bord in [verre.minX, verre.maxX] {
            let global = vue.convert(CGPoint(x: bord, y: 0), to: nil).x
            XCTAssertEqual((global * echelle).rounded(), global * echelle, accuracy: 0.001, "sur les pixels")
        }
        let couche = try XCTUnwrap(vue.contenu.layer)
        for bureau in [1, 2, 3] as [UInt64] {
            let calques = try XCTUnwrap(vue.calques(du: bureau))
            let pastille = couche.convert(calques.fond.bounds, from: calques.fond)
            XCTAssertGreaterThanOrEqual(pastille.minY, 0, "bureau \(bureau) : dans l'écran")
            XCTAssertLessThan(pastille.maxY, verre.maxY, "bureau \(bureau) : le verre sous la pastille")
        }
    }

    /// Loupe sur la pastille du milieu : elle seule descend avec son verre. Ses voisines, poussées sur les côtés sans
    /// descendre, n'ont pas de bosse : le bas de la barre reste droit, sans marche sous elles ni sous le « + ».
    func testLoupe_seuleLaPastilleQuiDescendASonVerre() async throws {
        let mt = monter(barreDeMenus: 30)
        let vue = try XCTUnwrap(mt.barres.barres["E0"]?.panel.vue)
        try await ouvrirLaLoupe(mt, vue)
        let verre = verreDeLaBarre(vue)
        let visibles = vue.verre.bosses.filter { !$0.value.isHidden }
        XCTAssertEqual(Set(visibles.keys), [2], "seule la pastille survolée")
        let bosse = try XCTUnwrap(visibles[2]?.frame)
        let calques = try XCTUnwrap(vue.calques(du: 2))
        let forme = try XCTUnwrap(vue.contenu.layer).convert(calques.cadreForme, from: calques.fond)
        XCTAssertGreaterThan(forme.maxY, verre.maxY, "la pastille descend")
        XCTAssertEqual(bosse.maxY, forme.maxY + VerreVague.marge, accuracy: 0.5, "toute la marge sous elle")
        XCTAssertLessThanOrEqual(bosse.maxY, vue.bounds.height, "la fenêtre agrandie la montre entière")
    }

    /// Barre de menus de 24 pt : les pastilles (28 pt) en dépassent. La loupe agrandit la fenêtre, et les pastilles
    /// poussées sur les côtés gardent du verre sous elles, celui de la barre, qui descend sous toute la rangée.
    func testPastillesPlusHautesQueLaBarre_loupe_toutesSurLeVerre() async throws {
        let mt = monter(barreDeMenus: 24)
        let vue = try XCTUnwrap(mt.barres.barres["E0"]?.panel.vue)
        try await ouvrirLaLoupe(mt, vue)
        let verre = verreDeLaBarre(vue)
        XCTAssertLessThanOrEqual(verre.maxY, vue.bounds.height, "la fenêtre agrandie montre tout le verre")
        let couche = try XCTUnwrap(vue.contenu.layer)
        for bureau in [1, 3] as [UInt64] {
            let calques = try XCTUnwrap(vue.calques(du: bureau))
            let pastille = couche.convert(calques.cadreForme, from: calques.fond)
            XCTAssertGreaterThan(pastille.maxY, 24, "bureau \(bureau) : la pastille dépasse de la barre de menus")
            XCTAssertLessThan(pastille.maxY, verre.maxY, "bureau \(bureau) : sur le verre de la barre")
            XCTAssertEqual(vue.verre.bosses[bureau]?.isHidden ?? true, true, "bureau \(bureau) : pas de bosse")
        }
        let bosse = try XCTUnwrap(vue.verre.bosses[2].flatMap { $0.isHidden ? nil : $0.frame })
        XCTAssertGreaterThan(bosse.maxY, verre.maxY, "la pastille survolée descend plus bas, avec son verre")
    }
}
