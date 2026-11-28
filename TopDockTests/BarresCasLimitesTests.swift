import XCTest
@testable import TopDock

/// Cas limites de la barre de pastilles.
@MainActor
final class BarresCasLimitesTests: XCTestCase {
    private func monter() -> Montage {
        let montage = Montage()
        addTeardownBlock { @MainActor in montage.barres.masquer() }
        return montage
    }

    /// Place étroite : la pastille du bureau actif (8 logos) est coupée, l'extension l'élargit.
    private func monterEtroit(logos bureau: UInt64 = 1, nombre: Int = 8) -> Montage {
        let mt = monter()
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 800, debutIcones: 800)
        mt.index.fenetresParBureau[bureau] = (0 ..< nombre).map {
            Fenetre(id: CGWindowID(100 + $0), pid: 1, bundle: "app\($0)")
        }
        mt.barres.rafraichir(force: true)
        // Fin du glissement vers la place étroite, sans attendre.
        mt.barres.finirGlissement("A")
        return mt
    }

    private func evenement(_ type: NSEvent.EventType, a point: NSPoint, dans panel: NSPanel) throws -> NSEvent {
        // Point de la vue (retournée) vers la fenêtre (origine en bas).
        try XCTUnwrap(NSEvent.mouseEvent(
            with: type,
            location: NSPoint(x: point.x, y: panel.frame.height - point.y),
            modifierFlags: [],
            timestamp: 0,
            windowNumber: panel.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        ))
    }

    // MARK: Souris collée en haut de l'écran

    func testSourisColleeEnHautDeLEcran_resteSurLaBarre() throws {
        let mt = monter()
        let cadre = try XCTUnwrap(mt.barres.barres["A"]?.panel.frame)
        mt.ecrans.souris = CGPoint(x: cadre.midX, y: cadre.maxY)
        XCTAssertTrue(mt.barres.sourisSurUneBarre())
        mt.barres.entrer(identifiant: "A", index: 2)
        mt.barres.quitterPastille()
        mt.barres.verifierSouris()
        XCTAssertEqual(mt.demandes, [3], "pas de retour : la souris est encore sur la barre")
        XCTAssertNotNil(mt.barres.survol)
    }

    // MARK: Menu ouvert pendant une prévisualisation

    func testMenuOuvertPendantUnePrevisualisation_retourALaFermetureSiLaSourisEstPartie() throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 2)
        let panel = try XCTUnwrap(mt.barres.barres["A"]?.panel)
        var pendant: [UInt64] = []
        mt.barres.ouvrirMenuContextuel = { _, _, _ in
            // La souris part vers le menu ; filet, rafraîchissements et sortie de la vue arrivent.
            mt.sourisAilleurs()
            mt.barres.quitterPastille()
            mt.barres.verifierSouris()
            mt.barres.rafraichir()
            pendant = mt.demandes
        }
        try mt.barres.ouvrirMenu(
            identifiant: "A",
            index: 2,
            fenetre: nil,
            evenement: evenement(.rightMouseDown, a: NSPoint(x: 10, y: 10), dans: panel)
        )
        XCTAssertEqual(pendant, [3], "menu ouvert : on reste sur le bureau prévisualisé")
        XCTAssertEqual(mt.demandes, [3, 1], "fermé sans choix, souris hors de la barre : retour")
        XCTAssertFalse(mt.barres.menuOuvert)
    }

    func testMenuFermeSourisSurLaBarre_pasDeRetour() throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 2)
        let panel = try XCTUnwrap(mt.barres.barres["A"]?.panel)
        mt.barres.ouvrirMenuContextuel = { _, _, _ in mt.barres.rafraichir() }
        try mt.barres.ouvrirMenu(
            identifiant: "A",
            index: 2,
            fenetre: nil,
            evenement: evenement(.rightMouseDown, a: NSPoint(x: 10, y: 10), dans: panel)
        )
        XCTAssertEqual(mt.demandes, [3])
        XCTAssertNotNil(mt.barres.survol)
    }

    // MARK: Loupe et extension

    func testLoupeEtExtension_hauteurEtRangeeCorrectesApresLaFinDuGlissement() async throws {
        let mt = monterEtroit()
        try mt.sourisSurLaBarre("A")
        let avant = try XCTUnwrap(mt.barres.barres["A"]?.disposition)
        // Ordre de la vue : la loupe s'ouvre, puis l'entrée étend la barre.
        mt.barres.agrandir(identifiant: "A", true)
        mt.barres.entrer(identifiant: "A", index: 0)
        let etendue = try XCTUnwrap(mt.barres.barres["A"]?.disposition)
        XCTAssertNotEqual(avant, etendue, "la barre s'étend")
        await attendreQue("fin du glissement") { mt.barres.barres["A"]?.glissement == nil }

        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let hauteurLoupe = mt.barres.hauteurLoupe(barre)
        XCTAssertGreaterThan(hauteurLoupe, 0)
        // Sur les côtés, la place d'une pastille étendue, dans l'écran : la rangée garde sa place à l'écran.
        let gauche = barre.cadre.minX - barre.panel.frame.minX
        let droite = barre.panel.frame.maxX - barre.cadre.maxX
        XCTAssertGreaterThan(gauche, 0, "élargie à gauche")
        XCTAssertGreaterThan(droite, 0, "élargie à droite")
        let voulues = barre.panel.vue.debordementsLoupe
        XCTAssertLessThanOrEqual(gauche, voulues.gauche.rounded(.up))
        XCTAssertLessThanOrEqual(droite, voulues.droite.rounded(.up))
        XCTAssertGreaterThanOrEqual(barre.panel.frame.minX, barre.ecran.cadre.minX)
        XCTAssertLessThanOrEqual(barre.panel.frame.maxX, barre.ecran.cadre.maxX)
        XCTAssertEqual(barre.panel.frame.maxY, barre.cadre.maxY, "le haut reste au bord de l'écran")
        XCTAssertEqual(barre.panel.frame.height, barre.cadre.height + hauteurLoupe)
        // Rangée de 30 pt centrée dans la barre de menus de 24 pt, pas dans la fenêtre agrandie.
        XCTAssertEqual(barre.panel.vue.cadreRangee.minY, -3)
        XCTAssertEqual(barre.panel.vue.cadreRangee.minX, gauche)

        let ouverte = barre.panel.frame
        mt.barres.agrandir(identifiant: "A", false)
        XCTAssertEqual(mt.barres.barres["A"]?.panel.frame, ouverte, "gardée le temps du retour au repos")
        mt.barres.finirRetrait("A")
        XCTAssertEqual(mt.barres.barres["A"]?.panel.frame, barre.cadre)
    }

    // MARK: Sortie puis entrée immédiate

    func testSortiePuisEntreeImmediateAvecExtension_laReentreeEstPrise() throws {
        let mt = monterEtroit()
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 0)
        mt.sourisAilleurs()
        mt.barres.quitterPastille()
        XCTAssertEqual(mt.demandes, [1, 1])
        // Le retour d'extension glisse, mais la souris n'était pas sur la barre.
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        XCTAssertEqual(mt.demandes, [1, 1, 2])
        XCTAssertNotNil(mt.barres.survol)
    }

    // MARK: Couleurs inchangées

    func testDeuxColorerIdentiques_aucuneAnimationRelancee() throws {
        let mt = monter()
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let forme = try XCTUnwrap(vue.calques(du: 1)?.forme)
        mt.barres.colorer()
        forme.removeAllAnimations()
        mt.barres.colorer()
        XCTAssertTrue(forme.animationKeys()?.isEmpty ?? true)

        // Un vrai changement est animé.
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 2)
        let formeVue = try XCTUnwrap(vue.calques(du: 3)?.forme)
        XCTAssertNotNil(formeVue.animation(forKey: "backgroundColor"))
    }

    // MARK: Barre cachée puis remontrée pendant le fondu

    func testCacherPuisRemontrerAvantLaFinDuFondu_laBarreResteAffichee() async throws {
        let mt = monter()
        let bureaux = mt.espaces.ecrans
        mt.espaces.ecrans = [
            BureauxEcran(
                identifiant: "A",
                tous: [Bureau(id: 1, genre: .utilisateur), Bureau(id: 9, genre: .pleinEcran)],
                actif: 9
            ),
            Fabrique.bureaux("B", [7, 8], actif: 7),
        ]
        mt.barres.rafraichir()
        XCTAssertEqual(mt.barres.barres["A"]?.visible, false)
        mt.espaces.ecrans = bureaux
        mt.barres.rafraichir()
        try await Task.sleep(for: .milliseconds(500))
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertTrue(barre.visible)
        XCTAssertTrue(barre.panel.isVisible, "le fondu de disparition ne masque pas la barre remontrée")
    }

    // MARK: Disposition après la sortie

    func testApresLaSortie_dispositionDuBureauDeDepart() throws {
        let mt = monterEtroit(logos: 3)
        let depart = try XCTUnwrap(mt.barres.barres["A"]?.disposition)
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 2)
        // macOS affiche le bureau prévisualisé : le retour n'est pas encore arrivé.
        mt.espaces.afficher(3, ecran: "A")
        mt.sourisAilleurs()
        mt.barres.quitterPastille()
        XCTAssertEqual(mt.barres.barres["A"]?.disposition, depart, "un seul glissement, vers la place de départ")
    }

    // MARK: Loupe sur une pastille pleine (le dernier logo débordait sur la voisine)

    func testLoupeSurUnePastillePleine_unAppuiSurChaqueLogoLePrend() throws {
        let mt = monterEtroit(nombre: 9)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let vue = barre.panel.vue
        let calques = try XCTUnwrap(vue.calques(du: 1))
        let couche = try XCTUnwrap(vue.contenu.layer)
        try mt.sourisSurLaBarre("A")
        let zones = vue.zonesPastilles
        for (gauche, droite) in zip(zones, zones.dropFirst()) {
            XCTAssertLessThanOrEqual(gauche.maxX, droite.minX + 0.001, "les pastilles ne se chevauchent pas")
        }
        let ids = calques.montrees.map(\.fenetre.id)
        XCTAssertEqual(ids.count, 9)
        for id in ids {
            // Souris au milieu du logo (au repos, puis tel que la loupe l'a placé) : l'appui le prend.
            let repos = try XCTUnwrap(calques.montrees.first { $0.fenetre.id == id }?.cadre)
            vue.suivre(point: couche.convert(CGPoint(x: repos.midX, y: 12), from: calques.fond))
            XCTAssertTrue(vue.loupeActive)
            let agrandi = try XCTUnwrap(calques.logos[id]?.frame)
            let milieu = couche.convert(CGPoint(x: agrandi.midX, y: min(agrandi.midY, 14)), from: calques.fond)
            vue.suivre(point: milieu)
            let place = try XCTUnwrap(calques.logos[id]?.frame)
            let point = couche.convert(CGPoint(x: place.midX, y: min(place.midY, 14)), from: calques.fond)
            XCTAssertEqual(vue.pastille(a: point), 0, "logo \(id) : sa pastille, pas la voisine")
            XCTAssertEqual(vue.fenetre(a: point, pastille: 0), id, "logo \(id)")
            // La pastille s'étend pour lui : il ne déborde jamais sur la voisine.
            let forme = calques.cadreForme.insetBy(dx: -0.5, dy: -0.5)
            XCTAssertTrue(forme.contains(place), "logo \(id) : dans sa pastille étendue")
        }
        // Ce qui est pris est ce qui est dessiné : la pastille de la loupe passe devant ses voisines.
        let voisine = try XCTUnwrap(vue.calques(du: 2))
        XCTAssertGreaterThan(calques.fond.zPosition, voisine.fond.zPosition, "loupe ouverte : devant la voisine")
        mt.sourisAilleurs()
        vue.suivre(point: NSPoint(x: -500, y: 200))
        XCTAssertFalse(vue.loupeActive)
        XCTAssertEqual(calques.fond.zPosition, 0, "loupe fermée : à plat")
    }

    // MARK: Clic sous la bande pendant la loupe

    func testClicSousLaBandePendantLaLoupe_niClicNiLogo() throws {
        let mt = monterEtroit()
        mt.reglages(extension: false)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let vue = barre.panel.vue
        let disposition = try XCTUnwrap(barre.disposition)
        try mt.sourisSurLaBarre("A")
        // Souris sur les logos de la pastille du bureau affiché : la loupe s'ouvre.
        vue.suivre(point: NSPoint(x: disposition.pastilles[0].x + 60, y: 12))
        XCTAssertTrue(vue.loupeActive)
        XCTAssertEqual(mt.demandes, [1])
        let agrandie = try XCTUnwrap(mt.barres.barres["A"]?.panel.frame)
        XCTAssertGreaterThan(agrandie.height, barre.cadre.height)

        // Sous la bande, au-dessous d'une autre pastille : rien n'est cliqué.
        let dessous = vue.pointDepuisLaBarre(disposition.pastilles[2].x + 10, y: barre.cadre.height + 30)
        XCTAssertNil(vue.pastille(a: dessous))
        try vue.mouseDown(with: evenement(.leftMouseDown, a: dessous, dans: barre.panel))
        try vue.rightMouseDown(with: evenement(.rightMouseDown, a: dessous, dans: barre.panel))
        XCTAssertEqual(mt.demandes, [1])

        // La souris y passe : la loupe se referme et c'est une sortie de la barre.
        mt.sourisAilleurs()
        vue.suivre(point: dessous)
        XCTAssertFalse(vue.loupeActive)
        XCTAssertNil(mt.barres.survol)
        mt.barres.finirRetrait("A")
        XCTAssertEqual(mt.barres.barres["A"]?.panel.frame, barre.cadre)
    }

    // MARK: Extension ancrée sur la dernière pastille

    func testExtensionAncreeSurLaDernierePastille_resteDansLEcran() throws {
        let mt = monter()
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 1500, debutIcones: 60)
        mt.index.fenetresParBureau[3] = (0 ..< 20).map { Fenetre(id: CGWindowID(300 + $0), pid: 3, bundle: "app") }
        mt.barres.rafraichir(force: true)
        let avant = try XCTUnwrap(mt.barres.barres["A"])
        let disposition = try XCTUnwrap(avant.disposition)
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 2)
        let apres = try XCTUnwrap(mt.barres.barres["A"])
        let etendue = try XCTUnwrap(apres.disposition)
        XCTAssertNotEqual(etendue, disposition, "la barre s'étend")
        XCTAssertLessThanOrEqual(apres.cadre.maxX, mt.ecranA.cadre.maxX)
        XCTAssertEqual(
            etendue.x + etendue.pastilles[2].x,
            disposition.x + disposition.pastilles[2].x,
            "la pastille sous la souris ne bouge pas"
        )
    }

    // MARK: Glissement de fenêtre interrompu

    func testGlissementInterrompu_laFenetreFinitSurLaPlaceDeLaBarre() async throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        mt.espaces.ecrans = [Fabrique.bureaux("A", [1, 2, 3, 4], actif: 1), Fabrique.bureaux("B", [7, 8], actif: 7)]
        mt.barres.rafraichir()
        try await Task.sleep(for: .milliseconds(100))
        mt.espaces.ecrans = [
            Fabrique.bureaux("A", [1, 2, 3, 4, 5, 6], actif: 1),
            Fabrique.bureaux("B", [7, 8], actif: 7),
        ]
        mt.barres.rafraichir()
        let pendant = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertNotNil(pendant.glissement)
        await attendreQue("fin du glissement") { mt.barres.barres["A"]?.glissement == nil }
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertNil(barre.glissement)
        XCTAssertEqual(barre.panel.frame, barre.cadre)
        XCTAssertEqual(barre.panel.vue.cadreRangee.minX, 0)
    }
}

/// Filet, clics et écrans pendant un survol.
@MainActor
final class BarresFiletCasLimitesTests: XCTestCase {
    private func monter(attente: AttenteFactice? = nil) -> Montage {
        let montage = Montage(attente: attente)
        addTeardownBlock { @MainActor in montage.barres.masquer() }
        return montage
    }

    // MARK: Filet pendant un survol

    func testFiletSeulementPendantUnSurvol() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente: attente)
        XCTAssertNil(mt.barres.filetSurvol, "aucun filet au repos")
        mt.barres.afficher()
        XCTAssertNil(mt.barres.filetSurvol)
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        XCTAssertNotNil(mt.barres.filetSurvol)
        mt.sourisAilleurs()
        await attente.avancer(.milliseconds(450))
        XCTAssertEqual(mt.demandes, [2, 1], "prévisualisation orpheline : retour en moins de 0,5 s")
        XCTAssertNil(mt.barres.filetSurvol)
    }

    // MARK: Pastilles qui glissent sous une souris immobile

    func testPastillesQuiGlissentSousUneSourisImmobile_aucunePrevisualisation() throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        mt.espaces.ecrans = [Fabrique.bureaux("A", [1, 2, 3, 4], actif: 1), Fabrique.bureaux("B", [7, 8], actif: 7)]
        mt.barres.rafraichir()
        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertTrue(mt.demandes.isEmpty)
    }

    func testPastillesQuiGlissentLoinDeLaSouris_lEntreeSuivanteEstPrise() throws {
        let mt = monter()
        mt.sourisAilleurs()
        mt.espaces.ecrans = [Fabrique.bureaux("A", [1, 2], actif: 1), Fabrique.bureaux("B", [7, 8], actif: 7)]
        mt.barres.rafraichir()
        XCTAssertNotNil(mt.barres.barres["A"]?.glissement)
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        XCTAssertEqual(mt.demandes, [2])
    }

    // MARK: Entrées après un clic

    func testApresUnClic_lesEntreesRevienentSansMouseExited() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente: attente)
        try mt.sourisSurLaBarre("A")
        mt.barres.cliquer(identifiant: "A", index: 1, focus: false)
        XCTAssertTrue(mt.barres.ignorerJusquaSortie)
        XCTAssertNotNil(mt.barres.filetSurvol)
        // La barre a glissé sous une souris immobile, puis la souris est partie sans mouseExited.
        mt.sourisAilleurs()
        await attente.avancer(.milliseconds(350))
        XCTAssertFalse(mt.barres.ignorerJusquaSortie)
        XCTAssertNil(mt.barres.filetSurvol)
    }

    /// Souris restée sur la barre après un clic : le filet s'arrête environ 2 s après le dernier
    /// changement des zones, et repart quand la barre bouge.
    func testApresUnClic_sourisRestee_filetBorneA2s() async throws {
        let attente = AttenteFactice()
        let mt = Montage(interception: InterceptionFactice(), attente: attente)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        try mt.sourisSurLaBarre("A")
        mt.barres.cliquer(identifiant: "A", index: 1, focus: false)
        XCTAssertNotNil(mt.barres.filetSurvol)
        await attente.avancer(.milliseconds(2100))
        XCTAssertNil(mt.barres.filetSurvol, "plus de filet au bout de 2 s sans changement")
        XCTAssertTrue(mt.barres.ignorerJusquaSortie, "le clic attend toujours la sortie")
        mt.espaces.ecrans = [Fabrique.bureaux("A", [1, 2, 3, 4], actif: 2), Fabrique.bureaux("B", [7, 8], actif: 7)]
        mt.barres.rafraichir(force: true)
        mt.barres.publierZones()
        XCTAssertNotNil(mt.barres.filetSurvol, "la barre a bougé : le filet repart")
    }

    func testMasquer_oublieLeClic() throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        mt.barres.cliquer(identifiant: "A", index: 1, focus: false)
        mt.barres.masquer()
        XCTAssertFalse(mt.barres.ignorerJusquaSortie)
        XCTAssertNil(mt.barres.filetSurvol)
    }

    // MARK: Survol abandonné sur l'autre écran

    func testSurvolAbandonneSurLAutreEcran_retourAuBureauDeDepart() throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        // La souris arrive sur la barre de l'autre écran sans que la sortie ait été vue.
        try mt.sourisSurLaBarre("B")
        mt.barres.entrer(identifiant: "B", index: 1)
        XCTAssertEqual(mt.bascule.demandes.map(\.0), [2, 1, 8])
        XCTAssertEqual(mt.bascule.demandes.map(\.1), ["A", "A", "B"])
        XCTAssertEqual(mt.barres.survol, BarresController.Survol(origine: 7, ecran: "B", vu: 8))
    }

    // MARK: Écran débranché pendant un survol

    func testEcranDebranchePendantUnSurvol_barreSupprimee() throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        mt.ecrans.ecrans = [mt.ecranB]
        mt.barres.rafraichir()
        XCTAssertNil(mt.barres.barres["A"])
        XCTAssertNil(mt.barres.survol)
    }

    func testLogoFermeDepuisLeMenuPendantUnSurvol_disparaitAussitot() throws {
        let mt = monter()
        mt.index.fenetresParBureau[2] = [Fenetre(id: 20, pid: 2, bundle: "a"), Fenetre(id: 21, pid: 2, bundle: "b")]
        mt.barres.rafraichir()
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        let largeur = mt.barres.barres["A"]?.disposition?.pastilles[1].largeur
        mt.index.fenetresParBureau[2] = [Fenetre(id: 20, pid: 2, bundle: "a")]
        mt.barres.rafraichir()
        XCTAssertEqual(mt.barres.barres["A"]?.contenus[1].fenetres.map(\.id), [20])
        XCTAssertEqual(mt.barres.barres["A"]?.disposition?.pastilles[1].logos.positions.count, 1)
        XCTAssertEqual(mt.barres.barres["A"]?.disposition?.pastilles[1].largeur, largeur, "la pastille ne bouge pas")
        XCTAssertNotNil(mt.barres.survol)
    }

    // MARK: Demande échue

    func testDemandeEchue_recolorationSansAutreEvenement() async throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        mt.barres.cliquer(identifiant: "A", index: 2, focus: false)
        XCTAssertNotNil(mt.barres.echeanceRetenu)
        await attendreQue("échéance") { mt.barres.echeanceRetenu == nil }
        XCTAssertNil(mt.barres.echeanceRetenu)
        let etat = mt.barres.etatCouleurs(identifiant: "A", actif: 1, ecranActif: nil, couleurs: .sombre)
        XCTAssertEqual(etat.retenu, 1, "passé l'échéance, macOS l'emporte")
    }
}

extension Montage {
    /// Change les réglages des barres.
    func reglages(extension etendre: Bool) {
        var reglages = barres.reglages
        reglages.extensionAuSurvol = etendre
        barres.reglages = reglages
    }
}
