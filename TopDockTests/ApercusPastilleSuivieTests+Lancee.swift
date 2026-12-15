import XCTest
@testable import TopDock

/// Bureaux côte à côte : la souris lancée vite, presque à plat, le long de la bande de la barre ne se distingue pas,
/// en route, de celle qui va vers la case de son bureau en traversant la voisine. Tout la suit en route ; arrivée
/// vite sur les aperçus au-dessus de la case visée au départ, ils y reviennent.
extension ApercusPastilleSuivieTests {
    /// Bureaux côte à côte : la souris parcourt vite les pastilles, presque à plat : chaque pastille emmène les
    /// aperçus dès que la souris y arrive, et la rangée la suit, sans attente.
    func testCoteACote_balayageVif_lesApercusSuiventChaquePastille() async throws {
        let attente = AttenteFactice()
        let mt = monterCoteACote(attente)
        let depart = try await ouvrirSurLaPastille1(mt, attente)
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let lance = try lancerAPlatSurLaPastille2(mt, depart: depart)
        XCTAssertEqual(apercus.ouverts?.contenu.bureau, 3, "aussitôt")
        XCTAssertFalse(apercus.changementEnAttente)
        XCTAssertEqual(vue.pastilleTenue, 2)
        let rangee = try XCTUnwrap(apercus.suiviRangee)
        let attendue = try XCTUnwrap(rangee.origine(curseur: ecranX(mt, lance.point)))
        XCTAssertEqual(apercus.origineVisee, attendue, accuracy: 0.5, "la rangée suit la souris")
    }

    /// Bureaux côte à côte : d'un geste vif et presque à plat vers la moitié droite de la case de son bureau, bien
    /// plus large que sa pastille, la souris traverse la pastille voisine dans la bande de la barre, et la rangée la
    /// suit en route ; arrivée sur le panneau au-dessus de la case visée au départ, les aperçus de son bureau et la
    /// rangée y reviennent (l'aperçu voisin venait sous elle).
    func testCoteACote_gesteVifVersSaCase_sonApercuRevientALArrivee() async throws {
        let attente = AttenteFactice()
        let mt = monterCoteACote(attente)
        let depart = try await ouvrirSurLaPastille1(mt, attente)
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let lance = try lancerAPlatSurLaPastille2(mt, depart: depart)
        XCTAssertEqual(apercus.ouverts?.contenu.bureau, 3)
        XCTAssertNotEqual(apercus.origineVisee, lance.avant, "en route, la rangée suit")
        try arriverSurLePanneau(mt, x: ecranX(mt, lance.point))
        XCTAssertEqual(apercus.ouverts?.contenu.bureau, 2, "les aperçus de son bureau reviennent")
        XCTAssertEqual(vue.pastilleTenue, 1)
        XCTAssertEqual(apercus.origineRangee, lance.avant, accuracy: 0.5, "la rangée revient où elle était, d'un coup")
        XCTAssertEqual(apercus.origineVisee, lance.avant, accuracy: 0.5)
        XCTAssertEqual(apercus.bureauDesigne, 2, "son bureau désigné dès l'arrivée, pas le voisin")
    }

    /// Bureaux côte à côte : la rangée revenue à l'arrivée d'un geste vif fait glisser la vue sous la souris, immobile
    /// à l'écran : c'est son bureau, désormais sous elle, qui est visé et écarté, pas le voisin qui y était.
    func testCoteACote_gesteVif_laSourisArreteeVoitSonBureau() async throws {
        let attente = AttenteFactice()
        let mt = monterCoteACote(attente)
        let depart = try await ouvrirSurLaPastille1(mt, attente)
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        let lance = try lancerAPlatSurLaPastille2(mt, depart: depart)
        // La rangée a rejoint la souris en route : la case voisine est dessous.
        apercus.avancerSuivi(10)
        let gauche = apercus.panel.corps.minX
        try arriverSurLePanneau(mt, x: ecranX(mt, lance.point), y: lance.cadre.midY)
        XCTAssertGreaterThan(abs(apercus.panel.corps.minX - gauche), 5, "la vue a glissé sous la souris")
        XCTAssertEqual(vue.bureauVise, 2)
        XCTAssertEqual(Set(vue.casesEcartees.keys), [2])
        XCTAssertEqual(apercus.bureauDesigne, 2)
    }

    /// Bureaux côte à côte : partie de la moitié droite de sa pastille, la souris accélère et ne devient lancée que
    /// sur la voisine, la rangée ayant commencé à la suivre : le départ du geste est ce qu'elle voyait, lente, sur sa
    /// pastille, et c'est là que tout revient à l'arrivée.
    func testCoteACote_gesteVifQuiAccelere_partDeSaPastille() async throws {
        let attente = AttenteFactice()
        let mt = monterCoteACote(attente)
        _ = try await ouvrirSurLaPastille1(mt, attente)
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let suivi = try XCTUnwrap(mt.barres.barres["A"]?.panel.suiviLogos)
        let xs = abscisses(vue, pastille: 1, y: 2)
        var point = try NSPoint(x: XCTUnwrap(xs.last) - 10, y: 2)
        try glisser(mt, point, pas: 0.2)
        apercus.avancerSuivi(10)
        let avant = apercus.origineRangee
        var pas: CGFloat = 0
        var lanceeSur: Int?
        while suivi.pastille != 2 || lanceeSur == nil, point.x < vue.bounds.width {
            pas = min(pas + 1, 12)
            point.x += pas
            try glisser(mt, point, pas: 0.004)
            apercus.avancerSuivi(0.004)
            if lanceeSur == nil, suivi.trajet.lancee {
                lanceeSur = suivi.pastille
            }
        }
        XCTAssertEqual(lanceeSur, 2, "lancée seulement sur la voisine")
        XCTAssertEqual(apercus.ouverts?.contenu.bureau, 3)
        XCTAssertGreaterThan(abs(apercus.origineRangee - avant), 5, "la rangée a suivi la souris")
        try arriverSurLePanneau(mt, x: ecranX(mt, point))
        XCTAssertEqual(apercus.ouverts?.contenu.bureau, 2)
        XCTAssertEqual(vue.pastilleTenue, 1)
        XCTAssertEqual(apercus.origineRangee, avant, accuracy: 1, "là où elle était avant le geste")
    }

    /// Bureaux côte à côte, Préférences à part pour le bureau courant : revenus à l'arrivée d'un geste vif vers la
    /// case de son bureau, les aperçus reprennent ses Préférences, pas celles du bureau courant, voisin traversé.
    func testCoteACote_gesteVif_reprendLesPreferencesDeSaPastille() async throws {
        let attente = AttenteFactice()
        let mt = monterCoteACote(attente)
        mt.regler {
            $0.apercusDistincts = true
            $0.apercusAutres.tailleReelle = true
        }
        mt.espaces.afficher(3, ecran: "A")
        XCTAssertFalse(mt.barres.pastilleCourante("A", 1))
        XCTAssertTrue(mt.barres.pastilleCourante("A", 2))
        let depart = try await ouvrirSurLaPastille1(mt, attente)
        let apercus = try XCTUnwrap(mt.apercus)
        XCTAssertTrue(apercus.tailleReelle)
        let lance = try lancerAPlatSurLaPastille2(mt, depart: depart)
        XCTAssertEqual(apercus.ouverts?.contenu.bureau, 3)
        XCTAssertFalse(apercus.tailleReelle, "celles de la voisine, en route")
        try arriverSurLePanneau(mt, x: ecranX(mt, lance.point))
        XCTAssertEqual(apercus.ouverts?.contenu.bureau, 2)
        XCTAssertTrue(apercus.tailleReelle, "celles de sa pastille")
    }

    /// Bureaux côte à côte : aperçus refermés puis rouverts sur la même pastille, le geste vif d'avant est oublié.
    func testCoteACote_gesteVifPuisFermeture_oublie() async throws {
        let attente = AttenteFactice()
        let mt = monterCoteACote(attente)
        let depart = try await ouvrirSurLaPastille1(mt, attente)
        let apercus = try XCTUnwrap(mt.apercus)
        _ = try lancerAPlat(mt, depart: depart, vers: 2)
        XCTAssertNotNil(apercus.gesteVif.depart)
        apercus.fermer()
        XCTAssertNil(apercus.gesteVif.depart)
        XCTAssertNil(apercus.gesteVif.posee)
    }

    /// Bureaux côte à côte : lancée sur la pastille voisine, la souris y ralentit, toujours dans la bande : elle
    /// parcourt les pastilles, et ce qu'elle trouve en arrivant sur les aperçus reste.
    func testCoteACote_gesteVifPuisRalentiSurLaBarre_rienNeRevient() async throws {
        let attente = AttenteFactice()
        let mt = monterCoteACote(attente)
        let depart = try await ouvrirSurLaPastille1(mt, attente)
        let apercus = try XCTUnwrap(mt.apercus)
        let suivi = try XCTUnwrap(mt.barres.barres["A"]?.panel.suiviLogos)
        var point = try lancerAPlatSurLaPastille2(mt, depart: depart).point
        var pas = 0
        while suivi.trajet.lancee, pas < 10 {
            point.x += 1
            try glisser(mt, point)
            pas += 1
        }
        XCTAssertFalse(suivi.trajet.lancee)
        // Arrivée sur le panneau : la rangée en route s'arrête où elle est montrée, et y reste.
        let affichee = apercus.origineRangee
        try arriverSurLePanneau(mt, x: ecranX(mt, point))
        XCTAssertEqual(apercus.ouverts?.contenu.bureau, 3)
        XCTAssertEqual(apercus.origineVisee, affichee, accuracy: 0.5)
    }

    /// Bureaux côte à côte : arrivée sur les aperçus longtemps après le départ du geste vif, ou au-delà de la case
    /// visée au départ : la souris a regardé ce qui défilait, rien ne revient.
    func testCoteACote_gesteVifArriveTardOuAilleurs_rienNeRevient() async throws {
        for tard in [true, false] {
            let attente = AttenteFactice()
            let mt = monterCoteACote(attente)
            let depart = try await ouvrirSurLaPastille1(mt, attente)
            let apercus = try XCTUnwrap(mt.apercus)
            let lance = try lancerAPlatSurLaPastille2(mt, depart: depart)
            if tard {
                mt.horloge.avancer(ApercusPastilleSuivieTests.apresLeGeste)
            }
            let x = try tard ? ecranX(mt, lance.point) : lance.cadre.maxX + 30
            XCTAssertLessThan(x, apercus.panel.corps.maxX)
            try arriverSurLePanneau(mt, x: x)
            XCTAssertEqual(apercus.ouverts?.contenu.bureau, 3, tard ? "tard" : "ailleurs")
        }
    }

    /// Loupe des bureaux allumée : la case retenue au départ d'un geste vif est celle qui est montrée, grossie, là
    /// où la rangée est affichée.
    func testCoteACote_loupeDesBureaux_caseOuverteCommeMontree() async throws {
        let attente = AttenteFactice()
        let mt = monterCoteACote(attente)
        mt.regler {
            for chemin in [\Reglages.apercusCourant, \Reglages.apercusAutres] {
                $0[keyPath: chemin].loupeBureaux = true
                $0[keyPath: chemin].grossissementBureaux = 1.5
            }
        }
        _ = try await ouvrirSurLaPastille1(mt, attente)
        let apercus = try XCTUnwrap(mt.apercus)
        apercus.avancerSuivi(10)
        let vue = apercus.panel.vue
        let fenetre = try XCTUnwrap(vue.window)
        let inclus = vue.disposition?.groupesInclus ?? []
        let montree = try XCTUnwrap(inclus.first { $0.superpose && $0.bureau == 2 }?.cadre)
        let autre = try XCTUnwrap(inclus.first { $0.superpose && $0.bureau == 3 }?.cadre)
        XCTAssertGreaterThan(montree.width, autre.width * 1.4, "grossie par la loupe")
        let ecran = fenetre.convertToScreen(vue.convert(montree, to: nil))
        let calculee = try XCTUnwrap(apercus.cadreCaseOuverte)
        XCTAssertEqual(calculee.minX, ecran.minX, accuracy: 0.5)
        XCTAssertEqual(calculee.maxX, ecran.maxX, accuracy: 0.5)
        XCTAssertEqual(calculee.maxY, ecran.maxY, accuracy: 0.5)
    }

    /// Un peu plus que la durée d'un geste vif.
    static let apresLeGeste: TimeInterval = Apercus.dureeGesteVif + 0.1

    /// La souris arrive sur le panneau, en `x` (écran), à la hauteur `y` ou 20 pt sous son haut.
    private func arriverSurLePanneau(_ mt: MontageApercus, x: CGFloat, y: CGFloat? = nil) throws {
        let apercus = try XCTUnwrap(mt.apercus)
        let ecran = CGPoint(x: x, y: y ?? apercus.panel.corps.maxY - 20)
        mt.ecrans.souris = ecran
        let vue = apercus.panel.vue
        let fenetre = try XCTUnwrap(vue.window)
        vue.entrer(point: vue.convert(fenetre.convertPoint(fromScreen: ecran), from: nil))
    }

    private func lancerAPlatSurLaPastille2(_ mt: MontageApercus, depart: NSPoint) throws -> GesteLance {
        try lancerAPlat(mt, depart: depart, vers: 2)
    }

    /// Depuis `depart`, en haut de la bande, la souris part à 3000 pt/s vers la droite en descendant de 1 pt tous les
    /// 24 (un peu plus de 2°), jusqu'à la pastille `index`, sans quitter la bande ni la case du bureau des aperçus
    /// telle qu'elle était au départ. Rend la rangée et cette case au départ, et le dernier point.
    private func lancerAPlat(_ mt: MontageApercus, depart: NSPoint, vers index: Int) throws -> GesteLance {
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let suivi = try XCTUnwrap(mt.barres.barres["A"]?.panel.suiviLogos)
        var point = NSPoint(x: depart.x, y: 2)
        try glisser(mt, point, pas: 0.2)
        let avant = apercus.origineRangee
        let cadre = try XCTUnwrap(apercus.cadreCaseOuverte)
        var dansLaPastille2 = 0
        while dansLaPastille2 < 3, point.y < vue.hauteurBarre {
            point.x += 12
            point.y += 0.5
            try glisser(mt, point, pas: 0.004)
            dansLaPastille2 += suivi.pastille == index ? 1 : 0
        }
        XCTAssertEqual(suivi.pastille, index, "la pastille atteinte dans la bande de la barre")
        XCTAssertTrue(suivi.trajet.lancee)
        XCTAssertLessThan(try ecranX(mt, point), cadre.maxX, "au-dessus de la case de son bureau au départ")
        return GesteLance(avant: avant, cadre: cadre, point: point)
    }
}

/// Geste vif d'une pastille à la voisine : la rangée et la case du bureau des aperçus au départ, et le dernier point.
private struct GesteLance {
    let avant: CGFloat
    let cadre: CGRect
    let point: NSPoint
}
