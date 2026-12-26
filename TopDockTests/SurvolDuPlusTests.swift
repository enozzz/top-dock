import XCTest
@testable import TopDock

/// Sur le « + », la souris est toujours sur la barre : la pastille qu'elle vient de
/// quitter reste survolée jusqu'à la suivante. Avant, la rangée étirée par la loupe revenait d'un coup au repos,
/// la pastille remontait et perdait sa teinte, et la loupe se refermait un instant entre le « + » et sa voisine.
@MainActor
final class SurvolDuPlusTests: XCTestCase {
    private let source = AppsOuvertesFactices()
    private let donnees = DonneesApps()
    let gestion = GestionBureauxFactice()

    /// A (2560 pt) avec B à sa gauche, bureaux unifiés, et une étagère (Mail sans fenêtre) : au survol, les
    /// bureaux de B à gauche, puis ceux de A, le « + », l'étagère. « Clic seulement », loupe sur
    /// toutes les pastilles. Animations réduites : la loupe est entière dès le premier mouvement.
    func monter(
        etagere: Bool = true,
        autreEcran: Bool = true,
        interception: InterceptionFactice? = nil
    ) -> (Montage, AttenteFactice) {
        let attente = AttenteFactice()
        let mt = Montage(
            autresEcrans: autreEcran
                ? [Fabrique.ecran("A", x: 0, largeur: 2560), Fabrique.ecran("B", x: -1920)]
                : [Fabrique.ecran("A", x: 0, largeur: 2560)],
            bureaux: autreEcran ? nil : [Fabrique.bureaux("A", [1, 2, 3], actif: 1)],
            interception: interception,
            attente: attente,
            gestionBureaux: gestion,
            apps: donnees,
            appsOuvertes: source
        )
        gestion.espaces = mt.espaces
        mt.apparence.animationsReduites = true
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 2560, finMenus: 900, debutIcones: 900)
        mt.index.fenetresParBureau = [
            1: [Fenetre(id: 10, pid: 4, bundle: "app.a")],
            3: [
                Fenetre(id: 13, pid: 4, bundle: "app.a"), Fenetre(id: 14, pid: 5, bundle: "app.b"),
                Fenetre(id: 15, pid: 7, bundle: "app.c"),
            ],
        ]
        source.apps = [
            AppOuverte(bundle: "app.a", pid: 4), AppOuverte(bundle: "app.b", pid: 5),
            AppOuverte(bundle: "app.c", pid: 7),
        ] + (etagere ? [AppOuverte(bundle: "com.apple.mail", pid: 6)] : [])
        var reglages = mt.barres.reglages
        reglages.appsSansFenetre = .ouvertes
        reglages.porteeBureaux = .unifie
        reglages.autresEcransAuSurvol = autreEcran
        reglages.survol = .clicSeulement
        reglages.logosAutresBureauxActifs = true
        mt.barres.reglages = reglages
        mt.barres.operationsBureaux.signaler = { XCTFail("échec signalé : \($0.texte)") }
        mt.barres.operationsBureaux.annoncer = { _ in }
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return (mt, attente)
    }

    func vue(_ mt: Montage) throws -> BarreVue {
        try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
    }

    /// La souris à l'abscisse `x` de la vue de A, à mi-hauteur de la bande, montrée à la vue et au contrôleur.
    func souris(_ mt: Montage, a x: CGFloat) throws {
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        mt.ecrans.souris = CGPoint(x: barre.panel.frame.minX + x, y: barre.cadre.midY)
        barre.panel.vue.suivre(point: NSPoint(x: x, y: barre.panel.vue.hauteurBarre / 2))
    }

    /// Centre de la pastille du bureau `bureau` dans la vue de A.
    func centre(_ mt: Montage, bureau: UInt64) throws -> CGFloat {
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let rang = try XCTUnwrap(barre.contenus.firstIndex { $0.bureau == bureau })
        let pastille = try XCTUnwrap(barre.disposition?.pastilles[safe: rang])
        return barre.panel.vue.rangee.frame.minX + pastille.x + pastille.largeur / 2
    }

    /// Survol de la pastille du bureau 3 (la dernière de A), jusqu'à l'apparition du « + » juste après elle.
    func survolerJusquAuPlus(_ mt: Montage, _ attente: AttenteFactice) async throws {
        try souris(mt, a: centre(mt, bureau: 3))
        await attente.avancer(.milliseconds(300))
        mt.barres.finirGlissement("A")
        try souris(mt, a: centre(mt, bureau: 3))
        XCTAssertTrue(try vue(mt).boutonAjout.visible, "le « + » est apparu")
    }

    /// Rang dans la vue de la pastille du bureau `bureau`.
    func rang(_ mt: Montage, bureau: UInt64) throws -> Int {
        try XCTUnwrap(mt.barres.barres["A"]?.contenus.firstIndex { $0.bureau == bureau })
    }

    /// Étendues affichées par la loupe, dans l'ordre de la rangée.
    func etendues(_ vue: BarreVue) -> [PastilleEtendue?] {
        vue.ordre.map { vue.pastilles[$0]?.etendue }
    }

    /// La souris glisse de la pastille au « + » : la pastille reste survolée et descendue, mais sans sa teinte (seul le
    /// « + » s'éclaire), et la rangée reste étirée comme juste avant ; le survol
    /// continue.
    func testSurLePlus_laPastilleQuitteeResteSurvolee() async throws {
        let (mt, attente) = monter()
        try await survolerJusquAuPlus(mt, attente)
        let vue = try vue(mt)
        let troisieme = try rang(mt, bureau: 3)
        var x = try centre(mt, bureau: 3)
        var avant = etendues(vue)
        // Jusqu'au « + », puis quelques points dessus : à chaque point, la rangée ne bouge que de ce que la souris
        // a bougé (le saut était au passage de la pastille au « + »).
        var surLePlus = 0
        while surLePlus < 4, x < vue.bounds.width {
            x += 1
            try souris(mt, a: x)
            let apres = etendues(vue)
            for (rang, (pastille, precedente)) in zip(apres, avant).enumerated() {
                XCTAssertEqual(
                    pastille?.decalage ?? 0,
                    precedente?.decalage ?? 0,
                    accuracy: 2,
                    "pastille \(rang) : sans saut à \(x)"
                )
            }
            avant = apres
            surLePlus += vue.surLePlus(NSPoint(x: x, y: vue.hauteurBarre / 2)) ? 1 : 0
        }
        XCTAssertTrue(vue.surLePlus(NSPoint(x: x, y: vue.hauteurBarre / 2)), "la souris est sur le « + »")
        XCTAssertEqual(vue.survolee, troisieme, "la pastille quittée reste survolée")
        XCTAssertEqual(mt.barres.pastilleSurvolee?.bureau, 3, "le survol la garde")
        XCTAssertNotEqual(vue.dernierEtat?.vu, 3, "sans sa teinte : seul le « + » s'éclaire")
        XCTAssertTrue(vue.boutonAjout.survole)
        XCTAssertNotNil(mt.barres.survol)
        XCTAssertTrue(vue.loupeActive)
        let apres = etendues(vue)
        XCTAssertGreaterThan(apres[troisieme]?.descente ?? 0, 0, "toujours descendue")
        XCTAssertTrue(apres.contains { ($0?.decalage ?? 0) != 0 }, "la rangée reste étirée")
        XCTAssertNil(vue.pastilleBulle, "aucun titre de fenêtre sur le « + »")
        XCTAssertFalse(vue.boutonAjout.estompe)
        try souris(mt, a: centre(mt, bureau: 3))
        XCTAssertEqual(vue.dernierEtat?.vu, 3, "revenue sur la pastille, elle reprend sa teinte")
        XCTAssertFalse(vue.boutonAjout.survole)
    }

    /// De la pastille à l'étagère en passant par le « + », point par point : la loupe ne se referme jamais et une
    /// pastille est toujours survolée (avant, l'endroit de resize entre le « + » et l'étagère, sans pastille
    /// survolée, comptait comme une arrivée de l'extérieur).
    func testDuPlusALaVoisine_laLoupeNeSeRefermeJamais() async throws {
        let (mt, attente) = monter()
        try await survolerJusquAuPlus(mt, attente)
        let vue = try vue(mt)
        let etagere = try XCTUnwrap(mt.barres.barres["A"]?.contenus.lastIndex { $0.etagere })
        var x = try centre(mt, bureau: 3)
        var passeSurLePlus = false
        while vue.survolee != etagere, x < vue.bounds.width {
            x += 1
            try souris(mt, a: x)
            passeSurLePlus = passeSurLePlus || vue.surLePlus(NSPoint(x: x, y: vue.hauteurBarre / 2))
            XCTAssertTrue(vue.loupeActive, "loupe ouverte à \(x)")
            XCTAssertNotNil(vue.survolee, "une pastille survolée à \(x)")
        }
        XCTAssertTrue(passeSurLePlus)
        XCTAssertEqual(vue.survolee, etagere, "arrivée sur l'étagère")
        XCTAssertNotNil(mt.barres.survol)
    }

    /// Le « + » au bout de la rangée (ni étagère ni autre écran) : la souris y garde aussi la pastille et la loupe.
    func testPlusAuBout_laPastilleEtLaLoupeRestent() async throws {
        let (mt, attente) = monter(etagere: false, autreEcran: false)
        try await survolerJusquAuPlus(mt, attente)
        let vue = try vue(mt)
        XCTAssertTrue(vue.boutonAjout.dernier, "au bout de la rangée")
        let troisieme = try rang(mt, bureau: 3)
        var x = try centre(mt, bureau: 3)
        // Jusqu'au « + », puis dessus jusqu'au bout de la barre.
        var passe = false
        while x < vue.bounds.width {
            x += 1
            let point = NSPoint(x: x, y: vue.hauteurBarre / 2)
            let dessus = vue.surLePlus(point)
            if passe, !dessus {
                break
            }
            passe = passe || dessus
            try souris(mt, a: x)
            XCTAssertTrue(vue.loupeActive, "loupe ouverte à \(x)")
            if dessus {
                XCTAssertEqual(vue.survolee, troisieme, "pastille gardée à \(x)")
            }
        }
        XCTAssertTrue(passe, "passée sur le « + »")
        try souris(mt, a: x - 2)
        XCTAssertEqual(vue.survolee, troisieme)
        XCTAssertGreaterThan(etendues(vue)[troisieme]?.descente ?? 0, 0, "toujours descendue")
        let cadre = vue.boutonAjout.cadreDansRangee(affiche: false).offsetBy(dx: vue.rangee.frame.minX, dy: 0)
        XCTAssertTrue(vue.surLePlus(NSPoint(x: cadre.midX, y: 4)), "sa zone couvre le « + »")
    }

    /// Loupe adoucie (le chemin réel, coupé sous XCTest et avec « Réduire les animations ») : sur le « + », le
    /// lissage arrive en quelques images, avec la pastille gardée comme sans elle, et l'horloge peut s'arrêter.
    func testLoupeAdoucieSurLePlus_leLissageArrive() async throws {
        let (mt, attente) = monter()
        try await survolerJusquAuPlus(mt, attente)
        let vue = try vue(mt)
        let troisieme = try rang(mt, bureau: 3)
        var x = try centre(mt, bureau: 3)
        while !vue.surLePlus(NSPoint(x: x, y: vue.hauteurBarre / 2)), x < vue.bounds.width {
            x += 1
            try souris(mt, a: x)
        }
        x += 2
        try souris(mt, a: x)
        mt.apparence.animationsReduites = false
        vue.ressorts.animationsReduites = false
        vue.loupeLissee = true
        for gardee in [true, false] {
            if !gardee {
                // Survol oublié, la souris repart : le point suivi la rejoint, la rangée seule s'étire.
                vue.oublierSurvol()
                x += 2
            }
            try souris(mt, a: x)
            XCTAssertTrue(vue.surLePlus(NSPoint(x: x, y: vue.hauteurBarre / 2)), "sur le « + »")
            XCTAssertFalse(vue.lissageLoupe.arrive, "la loupe bouge encore (pastille gardée : \(gardee))")
            for _ in 0 ..< 20 where !vue.lissageLoupe.arrive {
                try await Task.sleep(for: .milliseconds(35))
                vue.continuerLoupe()
            }
            XCTAssertTrue(vue.lissageLoupe.arrive, "lissage arrivé (pastille gardée : \(gardee))")
            XCTAssertTrue(vue.surLePlus(NSPoint(x: x, y: vue.hauteurBarre / 2)), "toujours sur le « + »")
            XCTAssertEqual(vue.survolee, gardee ? troisieme : nil)
            XCTAssertTrue(vue.loupeActive)
            XCTAssertTrue(etendues(vue).contains { ($0?.decalage ?? 0) != 0 }, "la rangée reste étirée")
        }
        vue.arreterLoupe()
        XCTAssertNil(vue.horlogeMouvements)
    }

    /// L'infobulle « Nouveau bureau » n'est reposée que si sa zone change (la loupe émet un changement des zones à
    /// chaque image) : elle suit quand même la zone du « + » poussée par la loupe, et part avec lui.
    func testInfobulle_suitLaZoneDuPlus() async throws {
        let (mt, attente) = monter()
        try await survolerJusquAuPlus(mt, attente)
        let vue = try vue(mt)
        let bouton = vue.boutonAjout
        func zone() -> CGRect? {
            bouton.zone(hauteur: vue.hauteurBarre)
        }
        XCTAssertNotNil(zone())
        XCTAssertEqual(bouton.infobullePosee?.zone, zone(), "infobulle posée avec le « + »")
        let depart = try XCTUnwrap(zone())
        var x = try centre(mt, bureau: 3)
        var deplacee = false
        while !vue.surLePlus(NSPoint(x: x, y: vue.hauteurBarre / 2)), x < vue.bounds.width {
            x += 1
            try souris(mt, a: x)
            deplacee = deplacee || zone() != depart
            XCTAssertEqual(bouton.infobullePosee?.zone, zone(), "infobulle sur la zone à \(x)")
        }
        XCTAssertTrue(deplacee, "la loupe a poussé le « + »")
        XCTAssertEqual(bouton.infobullePosee?.texte as String?, bouton.texte)
        mt.sourisAilleurs()
        mt.barres.sortir()
        mt.barres.finirGlissement("A")
        XCTAssertFalse(bouton.visible)
        XCTAssertNil(bouton.infobullePosee, "plus de « + », plus d'infobulle")
    }

    /// Sur le « + » sans pastille gardée (survol oublié) : la rangée reste étirée autour de la souris, sans descente.
    func testSurLePlusSansPastilleGardee_laRangeeResteEtiree() async throws {
        let (mt, attente) = monter()
        try await survolerJusquAuPlus(mt, attente)
        let vue = try vue(mt)
        let zone = try XCTUnwrap(vue.boutonAjout.zone(hauteur: vue.hauteurBarre))
        vue.oublierSurvol()
        try souris(mt, a: zone.midX)
        XCTAssertNil(vue.survolee)
        XCTAssertTrue(vue.loupeActive)
        let affichees = etendues(vue)
        XCTAssertTrue(affichees.contains { ($0?.decalage ?? 0) != 0 }, "la rangée reste étirée")
        XCTAssertTrue(affichees.allSatisfy { ($0?.descente ?? 0) == 0 }, "rien ne descend")
    }
}
