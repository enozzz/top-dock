import XCTest
@testable import TopDock

/// Mouvements de la souris imités : le rappel du moniteur, tant qu'il écoute.
@MainActor
final class SourisLoupeFactice: SourisMouvements {
    var rappel: (@MainActor (CGPoint) -> Void)?
    var boutonsEnfonces = false
    func demarrer(_ deplacee: @escaping @MainActor (CGPoint) -> Void) {
        rappel = deplacee
    }

    func arreter() {
        rappel = nil
    }
}

/// En largeur, la loupe est continue sur toute la rangée, les pastilles se
/// poussent sans se recouvrir, et les bouts de la barre ne gigotent pas d'une pastille à l'autre ; en hauteur,
/// seule la pastille sous la souris descend, et la frontière franchie, la précédente remonte aussitôt.
extension LoupeSurLaBarreTests {
    /// Trois bureaux, la souris sur celle du milieu.
    private func monterMilieu() async throws -> (Montage, BarreVue) {
        let mt = monter(logos: [1: 3, 2: 4, 3: 3], etroite: false)
        try await entrerDansLaLoupe(mt, ecran: "E0", bureau: 2)
        return try (mt, XCTUnwrap(mt.barres.barres["E0"]?.panel.vue))
    }

    /// Bords affichés de la forme de chaque pastille, dans le repère de la vue.
    private func formes(_ vue: BarreVue) throws -> [CGRect] {
        let couche = try XCTUnwrap(vue.contenu.layer)
        return try [UInt64(1), 2, 3].map { bureau in
            let calques = try XCTUnwrap(vue.calques(du: bureau))
            return couche.convert(calques.cadreForme, from: calques.fond)
        }
    }

    /// Place au repos de chaque pastille, dans le repère de la vue.
    private func repos(_ vue: BarreVue) throws -> [CGRect] {
        let couche = try XCTUnwrap(vue.contenu.layer)
        return try [UInt64(1), 2, 3].map { bureau in
            let calques = try XCTUnwrap(vue.calques(du: bureau))
            return couche.convert(calques.fond.bounds, from: calques.fond)
        }
    }

    /// La souris parcourt la pastille du milieu : elle seule descend, ses voisines gardent leur hauteur et
    /// leurs logos leur taille, aucune ne recouvre l'autre ; la fenêtre ne bouge pas, et le verre de la barre
    /// non plus tant que la souris est à plus d'un rayon de la loupe des bouts de la rangée.
    func testSurLaPastilleDuMilieu_elleSeuleDescend_laBarreNeGigotePas() async throws {
        let (mt, vue) = try await monterMilieu()
        let fenetre = try XCTUnwrap(mt.barres.barres["E0"]?.panel.frame)
        let rayon = try XCTUnwrap(vue.vagueLoupe).rayon
        let places = try repos(vue)
        let debut = try XCTUnwrap(places.first).minX
        let fin = try XCTUnwrap(places.last).maxX
        let zone = try XCTUnwrap(vue.zones[safe: 1])
        var verre: CGRect?
        for x in stride(from: zone.lowerBound + 1, through: zone.upperBound - 1, by: 2) {
            vue.suivre(point: NSPoint(x: x, y: 12))
            let milieu = try XCTUnwrap(vue.calques(du: 2)?.etendue)
            XCTAssertEqual(milieu.proximite, 1, "à \(x)")
            XCTAssertGreaterThan(milieu.descente, 0, "à \(x)")
            for bureau: UInt64 in [1, 3] {
                let calques = try XCTUnwrap(vue.calques(du: bureau))
                XCTAssertEqual(calques.etendue?.descente ?? 0, 0, "bureau \(bureau) ne descend pas (\(x))")
                for (fenetre, _) in calques.montrees {
                    XCTAssertEqual(
                        vue.cadreLogo(fenetre.id, bureau: bureau)?.width ?? 0,
                        vue.cadreReposLogo(fenetre.id, bureau: bureau)?.width ?? 1,
                        accuracy: 0.001,
                        "bureau \(bureau), logo à sa taille (\(x))"
                    )
                }
            }
            let affichees = try formes(vue)
            for (gauche, droite) in zip(affichees, affichees.dropFirst()) {
                XCTAssertGreaterThanOrEqual(droite.minX, gauche.maxX + 3.5, "aucun recouvrement (\(x))")
            }
            XCTAssertEqual(mt.barres.barres["E0"]?.panel.frame, fenetre, "la fenêtre ne bouge pas (\(x))")
            guard x >= debut + rayon, x <= fin - rayon else { continue }
            if let verre {
                XCTAssertEqual(vue.etendueRangee.frame.minX, verre.minX, accuracy: 0.01, "verre immobile (\(x))")
                XCTAssertEqual(vue.etendueRangee.frame.maxX, verre.maxX, accuracy: 0.01, "verre immobile (\(x))")
            }
            verre = vue.etendueRangee.frame
        }
        XCTAssertNotNil(verre, "la pastille du milieu est à plus d'un rayon des bouts")
    }

    /// Frontière franchie : rien ne glisse, la précédente remonte aussitôt, la nouvelle descend directement.
    func testFrontiereFranchie_rienNeGlisse_laNouvelleDescend() async throws {
        let (_, vue) = try await monterMilieu()
        let frontiere = try XCTUnwrap(vue.zones[safe: 2]).lowerBound
        vue.suivre(point: NSPoint(x: frontiere - 0.5, y: 12))
        let avant = try formes(vue)
        XCTAssertGreaterThan(vue.calques(du: 2)?.etendue?.descente ?? 0, 0)
        XCTAssertEqual(vue.calques(du: 3)?.etendue?.descente ?? 0, 0)
        vue.suivre(point: NSPoint(x: frontiere + 0.5, y: 12))
        XCTAssertEqual(vue.calques(du: 2)?.etendue?.descente ?? 0, 0, "la précédente remonte dès la frontière")
        let nouvelle = try XCTUnwrap(vue.calques(du: 3)?.etendue)
        XCTAssertGreaterThan(nouvelle.descente, 0, "la nouvelle descend directement")
        XCTAssertEqual(nouvelle.proximite, 1)
        for (ancienne, apres) in try zip(avant, formes(vue)) {
            XCTAssertEqual(ancienne.minX, apres.minX, accuracy: 1, "rien ne glisse")
            XCTAssertEqual(ancienne.maxX, apres.maxX, accuracy: 1, "rien ne glisse")
        }
    }

    /// Souris sur le dernier logo du milieu : la voisine de droite est poussée, jamais recouverte ; la loupe
    /// fermée, tout revient au repos.
    func testVoisinePoussee_puisAuRepos() async throws {
        let (mt, vue) = try await monterMilieu()
        let places = try repos(vue)
        let dernier = try XCTUnwrap(vue.calques(du: 2)?.montrees.last?.fenetre.id)
        let logo = try XCTUnwrap(vue.cadreReposLogo(dernier, bureau: 2))
        vue.suivre(point: NSPoint(x: logo.midX, y: 12))
        let affichees = try formes(vue)
        XCTAssertGreaterThan(affichees[2].minX, places[2].minX + 1, "la voisine de droite est poussée")
        XCTAssertGreaterThanOrEqual(affichees[2].minX, affichees[1].maxX + 3.5, "sans être recouverte")
        XCTAssertEqual(vue.cadreLogo(dernier, bureau: 2)?.midX ?? 0, logo.midX, accuracy: 0.5, "le logo reste dessous")
        mt.sourisAilleurs()
        vue.arreterLoupe()
        for bureau: UInt64 in [1, 2, 3] {
            XCTAssertNil(vue.calques(du: bureau)?.etendue, "bureau \(bureau) au repos")
        }
    }

    /// Pendant un glissement de la rangée, la loupe qui change l'étirement des bouts ne pose pas le
    /// verre d'un coup (il arrêtait son horloge et prenait l'arrivée pendant que la rangée glissait encore).
    func testGlissementEnCours_leVerreContinueDeSuivreLaRangee() async throws {
        let (_, vue) = try await monterMilieu()
        guard vue.fond.variante == .verreLiquide else { throw XCTSkip("verre Liquid Glass seulement") }
        let arrivee = vue.etendueRangee.frame
        changerCalques(anime: true) { vue.etendueRangee.frame = arrivee.offsetBy(dx: -30, dy: 0) }
        vue.fond.placer(vue.etendueRangee.frame, anime: true)
        XCTAssertTrue(vue.fond.glissementEnCours)
        // La souris au bout droit : les bouts de la rangée étirée changent.
        let derniere = try XCTUnwrap(vue.zones.last)
        let avant = vue.elargissementVague
        vue.suivre(point: NSPoint(x: derniere.upperBound - 2, y: 12))
        XCTAssertNotEqual(avant.droite, vue.elargissementVague.droite, "l'étirement a changé")
        XCTAssertTrue(vue.fond.glissementEnCours, "le verre suit toujours la rangée qui glisse")
    }

    /// À la fermeture de la loupe, une pastille seulement poussée (pas descendue) ne lance pas de
    /// ressort de son rayon vers lui-même.
    func testFermeture_aucunRessortDuRayonSurUnePastillePoussee() async throws {
        let (_, vue) = try await monterMilieu()
        let voisine = try XCTUnwrap(vue.calques(du: 1))
        XCTAssertNotEqual(voisine.etendue?.decalage ?? 0, 0, "poussée par la loupe")
        XCTAssertEqual(voisine.etendue?.descente ?? 0, 0)
        voisine.forme.removeAllAnimations()
        vue.arreterLoupe()
        XCTAssertNil(voisine.etendue)
        XCTAssertFalse(
            voisine.forme.animationKeys()?.contains { $0.contains("cornerRadius") } == true,
            "aucun ressort du rayon"
        )
        XCTAssertEqual(voisine.forme.cornerRadius, CalquesPastille.rayon)
    }

    /// Sous la bande de la barre, dans la pastille descendue, la frontière se juge comme dans la
    /// bande. La souris qui passe à la même hauteur de la pastille du milieu à sa voisine (qui, elle, n'est pas
    /// encore descendue) la fait descendre, sans fermer la loupe.
    func testSousLaBande_frontiereFranchie_laVoisineDescend() async throws {
        let (_, vue) = try await monterMilieu()
        // Frontière du repos : la souris dessus, elle est aussi la frontière affichée (le point sous la souris
        // ne bouge pas).
        let frontiere = try XCTUnwrap(vue.zones[safe: 2]).lowerBound
        vue.suivre(point: NSPoint(x: frontiere - 1, y: 12))
        let y = vue.hauteurBarre + 3
        vue.suivre(point: NSPoint(x: frontiere - 1, y: y))
        XCTAssertGreaterThan(vue.calques(du: 2)?.etendue?.descente ?? 0, 0, "le milieu descendu")
        let bas = try XCTUnwrap(vue.calques(du: 2)).cadreForme.maxY
        XCTAssertGreaterThan(bas, y, "la souris dans la pastille descendue")
        vue.suivre(point: NSPoint(x: frontiere + 1, y: y))
        XCTAssertTrue(vue.loupeActive, "la loupe reste ouverte")
        XCTAssertEqual(vue.calques(du: 2)?.etendue?.descente ?? 0, 0, "le milieu remonte")
        XCTAssertGreaterThan(vue.calques(du: 3)?.etendue?.descente ?? 0, 0, "la voisine descend")
    }

    /// Sous la bande, hors des pastilles étendues, la fenêtre est transparente et la vue ne
    /// reçoit pas la souris qui passe sous la voisine. Le moniteur de la loupe la lui montre (la voisine
    /// descend), et ne tourne que loupe ouverte. Le filet fait de même s'il passe avant lui.
    func testSousLaBande_fenetreTransparente_leMoniteurMontreLaSouris() async throws {
        let souris = SourisLoupeFactice()
        let mt = monter(logos: [1: 3, 2: 4, 3: 3], etroite: false, sourisLoupe: souris)
        XCTAssertNil(souris.rappel, "aucune écoute sans loupe")
        try await entrerDansLaLoupe(mt, ecran: "E0", bureau: 2)
        let barre = try XCTUnwrap(mt.barres.barres["E0"])
        let vue = barre.panel.vue
        XCTAssertNotNil(souris.rappel, "écoute pendant la loupe")
        let frontiere = try XCTUnwrap(vue.zones[safe: 2]).lowerBound
        let y = vue.hauteurBarre + 3
        vue.suivre(point: NSPoint(x: frontiere - 1, y: 12))
        vue.suivre(point: NSPoint(x: frontiere - 1, y: y))
        // Sous la voisine : seul le moniteur voit la souris.
        let ecran = { (point: NSPoint) in barre.panel.convertPoint(toScreen: vue.convert(point, to: nil)) }
        mt.ecrans.souris = ecran(NSPoint(x: frontiere + 6, y: y))
        // L'horloge d'images arrêtée : le mouvement s'applique aussitôt, sans attendre l'image suivante.
        vue.arreterHorlogeMouvements()
        souris.rappel?(.zero)
        XCTAssertTrue(vue.loupeActive)
        XCTAssertEqual(vue.calques(du: 2)?.etendue?.descente ?? 0, 0, "le milieu remonte")
        XCTAssertGreaterThan(vue.calques(du: 3)?.etendue?.descente ?? 0, 0, "la voisine descend")
        // Le filet, de retour sous le milieu.
        mt.ecrans.souris = ecran(NSPoint(x: frontiere - 6, y: y))
        mt.barres.fermerLoupesOubliees()
        XCTAssertGreaterThan(vue.calques(du: 2)?.etendue?.descente ?? 0, 0, "le filet : le milieu redescend")
        mt.sourisAilleurs()
        vue.arreterLoupe()
        XCTAssertNil(souris.rappel, "plus d'écoute, la loupe fermée")
    }

    /// « Pastilles vides » coupé, une pastille vide n'a que son numéro ; la loupe ouverte, il garde
    /// sa place dans la pastille (il sautait de quelques points vers le milieu de sa place fictive).
    func testPastilleVideReduiteASonNumero_leNumeroNeSautePas() async throws {
        let mt = monter(logos: [1: 0, 2: 3, 3: 4], actif: 2, etroite: false)
        mt.barres.reglages.pastillesConfort = false
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("E0")
        let vue = try XCTUnwrap(mt.barres.barres["E0"]?.panel.vue)
        let vide = try XCTUnwrap(vue.calques(du: 1))
        XCTAssertLessThan(vide.fond.bounds.width, vide.debutLogos + vide.tailleLogo, "réduite à son numéro")
        let auRepos = vide.numero.frame.minX - vide.cadreForme.minX
        try await entrerDansLaLoupe(mt, ecran: "E0", bureau: 3)
        XCTAssertNotNil(vide.etendue, "la loupe s'étend sur toute la rangée")
        XCTAssertEqual(vide.numero.frame.minX - vide.cadreForme.minX, auRepos, accuracy: 0.01, "le numéro ne saute pas")
    }
}
