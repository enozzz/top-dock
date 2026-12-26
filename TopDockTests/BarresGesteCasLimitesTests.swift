import XCTest
@testable import TopDock

/// Cas limites du geste confiné : « + » différé pendant un geste, survol après la fin du geste,
/// arrêt avant qu'un logo devienne cible, fenêtre fermée pendant le geste, contraste.
@MainActor
final class BarresGesteCasLimitesTests: BancGroupes {
    /// Le « + » attendu d'un survol n'apparaît pas pendant le geste : la disposition garde ses cibles, et
    /// la poubelle reste sous sa zone (sinon un logo redisposé y arrivait, et lâcher pour grouper fermait).
    func testPlusDiffere_pendantUnGeste_neRedisposePas() async throws {
        let gestion = GestionBureauxFactice()
        let mt = monter(gestion: gestion)
        gestion.espaces = mt.espaces
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 0)
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dy: 6)])
        let geometrie = mt.barres.geste.geometrie
        await attente.avancer(.seconds(1))
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertNil(barre.disposition?.boutonAjout, "pas de « + » pendant le geste")
        XCTAssertNotNil(barre.disposition?.pastilles[0].cibles, "les cibles restent")
        XCTAssertEqual(barre.panel.vue.ciblesMontrees(bureau: 1), [.poubelle])
        XCTAssertEqual(mt.barres.geste.geometrie, geometrie)
        XCTAssertNil(mt.barres.outilsBureaux.apparitionAjout, "le « + » attendu est annulé")
    }

    /// Le survol qui étend la barre garde les cibles ouvertes (et les logos entre elles).
    func testEtendre_gardeLesCibles() throws {
        let parametres = ParametresMiseEnPage.standard
        let disposition = try XCTUnwrap(parametres.disposer(
            logos: [3, 1],
            place: PlaceBarre(largeurEcran: 1920, finMenus: 300, debutIcones: 300)
        ))
        let ouverte = try XCTUnwrap(parametres.ouvrirCibles(
            disposition,
            pastille: 0,
            gauche: 1,
            droite: 1,
            largeurEcran: 1920
        ))
        let etendue = try XCTUnwrap(parametres.etendre(
            ouverte,
            logos: [3, 1],
            ancre: 0,
            largeurEcran: 1920,
            boutonAjout: 1,
            logosEntiers: false
        ))
        XCTAssertEqual(etendue.pastilles[0].cibles, ouverte.pastilles[0].cibles)
        XCTAssertEqual(etendue.pastilles[0].logos, ouverte.pastilles[0].logos)
    }

    /// Fin du geste, la souris sur la barre : la pastille rétrécit, celle qui arrive sous la souris n'est
    /// pas prévisualisée avant une sortie.
    func testFinDuGeste_sourisSurLaBarre_pasDePrevisualisation() throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dy: 6)])
        echap.appuyer()
        XCTAssertTrue(mt.barres.ignorerJusquaSortie)
        mt.barres.entrer(identifiant: "A", index: 1)
        XCTAssertTrue(mt.demandes.isEmpty, "pas de bascule vers le bureau 2")
    }

    /// Un logo ne devient cible qu'après un arrêt au-dessus de lui ; le quitter avant annule le délai.
    func testLogo_cibleApresUnArret_annuleSiLeCentreLeQuitte() async throws {
        let mt = try monterGroupes()
        let depart = try logo(mt, "A", f10, bureau: 1)
        let surF12 = try await glisserSur(mt, depart, logo: f12, bureau: 1, arreter: false)
        XCTAssertEqual(mt.barres.geste.cible, .aucune, "pas encore")
        let arret = try XCTUnwrap(mt.barres.lignesDiagnostic().first { $0.hasPrefix("Arrêt (geste) : ") })
        XCTAssertTrue(arret.hasPrefix("Arrêt (geste) : logo 12 survolé depuis "), arret)
        XCTAssertTrue(arret.hasSuffix(", receveurs 11, 12"), arret)
        XCTAssertNil(try vue(mt).logoEnEvidence(bureau: 1))
        await attente.avancer(.milliseconds(200))
        _ = interception.simuler(.glisse, en: vers(depart, dy: 80))
        await attente.avancer(EtatGeste.arretSurLogo)
        XCTAssertEqual(mt.barres.geste.cible, .aucune, "quitté avant la fin du délai")
        XCTAssertNil(mt.barres.geste.armementReceveur, "aucune tâche ne reste")
        _ = interception.simuler(.glisse, en: surF12)
        await attente.avancer(EtatGeste.arretSurLogo)
        XCTAssertEqual(mt.barres.geste.cible, .logo(12))
        XCTAssertEqual(try vue(mt).logoEnEvidence(bureau: 1), 12)
    }

    /// Lâché sur un logo sans s'y arrêter : rien n'est groupé.
    func testLacheSurUnLogoSansArret_rien() async throws {
        let mt = try monterGroupes()
        let depart = try logo(mt, "A", f10, bureau: 1)
        let surF12 = try await glisserSur(mt, depart, logo: f12, bureau: 1, arreter: false)
        relacher(surF12)
        XCTAssertTrue(groupes.etat.estVide)
    }

    /// Une fenêtre fermée pendant le geste : son logo n'est plus une cible, la géométrie est relue.
    func testFenetreFermeePendantLeGeste_plusUneCible() async throws {
        let mt = try monterGroupes()
        let depart = try logo(mt, "A", f10, bureau: 1)
        let surF12 = try await glisserSur(mt, depart, logo: f12, bureau: 1)
        XCTAssertEqual(mt.barres.geste.cible, .logo(12))
        mt.index.fenetresParBureau[1] = [f10, f11]
        mt.barres.rafraichir()
        XCTAssertFalse(mt.barres.geste.geometrie?.logos.contains { $0.id == 12 } ?? true)
        XCTAssertEqual(mt.barres.geste.cible, .aucune)
        relacher(surF12)
        XCTAssertTrue(groupes.etat.estVide)
    }

    /// « Augmenter le contraste » : bordure de 1 pt et opacité relevée des cibles.
    func testContraste_bordureEtOpacite() throws {
        let mt = monter()
        mt.apparence.couleurs.accessibilite.contrasteAugmente = true
        mt.barres.rafraichir(force: true)
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dy: 6)])
        let fond = try XCTUnwrap(vue(mt).calques(du: 1)?.cibles?.fond(.poubelle))
        XCTAssertEqual(fond.borderWidth, 1)
        XCTAssertEqual(fond.backgroundColor?.alpha ?? 0, CiblesPastille.opaciteFondContraste, accuracy: 0.01)
    }

    /// Une fois par lancement, à la saisie d'un groupe : comment sortir un logo seul.
    func testIndiceOption_uneFoisALaSaisieDUnGroupe() throws {
        let mt = try monterGroupes()
        try grouper([f10, f11])
        let depart = try logo(mt, "A", f10, bureau: 1)
        for _ in 0 ..< 2 {
            glisser([depart, vers(depart, dy: 6)])
            relacher(vers(depart, dy: 80))
        }
        XCTAssertEqual(bulles, [EtatGeste.indiceOption])
    }

    /// Pendant un glissement de la barre, un point est pris dans la pastille affichée.
    func testPointDansLaPastilleAffichee() {
        let point = BarreVue.pointDansPastille(
            CGPoint(x: 150, y: 12),
            rangee: CGRect(x: 40, y: 2, width: 300, height: 30),
            fond: CGRect(x: 60, y: 3, width: 80, height: 24)
        )
        XCTAssertEqual(point, CGPoint(x: 50, y: 7))
    }

    /// Hors glissement : un appui au milieu d'un logo listé par `Logo …` prend ce logo, juste après une
    /// redisposition (groupe dissous).
    func testAppuiAuMilieuDUnLogoListe_apresDissolution_prendLeLogo() throws {
        let mt = try monterGroupes()
        let groupe = try grouper([f10, f12])
        mt.barres.dissoudreGroupe(groupe.id)
        mt.barres.rafraichir(force: true)
        for fenetre in [f10, f11, f12] {
            let point = try logo(mt, "A", fenetre, bureau: 1)
            XCTAssertEqual(mt.barres.prise(en: point)?.fenetre?.id, fenetre.id)
        }
    }

    /// Les logos bougent dans leur pastille pendant un glissement : le point est comparé à leurs cadres
    /// affichés, pas à ceux du modèle (déjà à l'arrivée), sinon il visait le voisin.
    func testPrise_comparéeAuxCadresAffichesDesLogos() {
        let calques = CalquesPastille(echelle: 2, ressorts: Ressorts())
        let parametres = ParametresMiseEnPage.standard
        calques.placerLogos(
            [f10, f11, f12],
            disposition: parametres.disposerLogos(3, largeurPastille: 120),
            parametres: parametres,
            icone: { _ in nil },
            anime: false
        )
        // Affichés 12 pt plus à droite que leur place d'arrivée (cibles refermées en route).
        let affiche: (CALayer) -> CGRect = { calque in
            calques.logos.values.contains { $0 === calque } ? calque.frame.offsetBy(dx: 12, dy: 0) : calque.frame
        }
        guard let cadre = calques.logos[11]?.frame else { return XCTFail("logo 11") }
        let point = CGPoint(x: cadre.midX + 12, y: cadre.midY)
        XCTAssertEqual(calques.fenetre(a: point, hauteurEntiere: true, cadre: affiche), 11, "le logo vu sous la souris")
        XCTAssertEqual(calques.fenetre(a: point, hauteurEntiere: true), 12, "avec le modèle, le voisin")
    }

    /// Cibles refermées en glissant (Échap), puis appui sur un logo à son cadre affiché : ce logo est pris.
    func testFermerCiblesAnime_appuiSurUnLogoAffiche_prendCeLogo() throws {
        let menus = MenusAppsFactices()
        let mt = monter(menusApps: menus)
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dy: 6)])
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let vue = barre.panel.vue
        // Horloge des calques arrêtée : le glissement est lu 50 ms après son début, même sur un Mac chargé.
        let couche = try XCTUnwrap(vue.layer)
        let debut = couche.convertTime(CACurrentMediaTime(), from: nil)
        couche.speed = 0
        couche.timeOffset = debut
        CATransaction.flush()
        echap.appuyer()
        relacher(vers(depart, dy: 6))
        XCTAssertTrue(vue.enGlissement, "la pastille se referme en glissant")
        CATransaction.flush()
        couche.timeOffset = debut + 0.05
        CATransaction.flush()
        XCTAssertNotNil(vue.calques(du: 1)?.fond.presentation(), "les cadres affichés sont lus")
        let pastille = try XCTUnwrap(vue.calques(du: 1)?.fond)
        XCTAssertNotEqual(BarreVue.cadreAffiche(pastille).width, pastille.frame.width, "encore en train de glisser")
        let origine = mt.barres.origineHaut(barre)
        // Pas f12 : le dernier logo, encore décalé par la cible de gauche, dépasse sa pastille déjà resserrée.
        for fenetre in [f10, f11] {
            let calques = try XCTUnwrap(vue.calques(du: 1))
            let logo = try XCTUnwrap(calques.logos[fenetre.id])
            // Cadre affiché du logo dans la vue : rangée, pastille et logo affichés.
            let rangee = BarreVue.cadreAffiche(vue.rangee)
            let fond = BarreVue.cadreAffiche(calques.fond)
            let cadre = BarreVue.cadreAffiche(logo).offsetBy(dx: rangee.minX + fond.minX, dy: rangee.minY + fond.minY)
            let point = CGPoint(x: origine.x + cadre.midX, y: origine.y + cadre.midY)
            XCTAssertEqual(mt.barres.prise(en: point)?.fenetre?.id, fenetre.id)
        }
    }
}
