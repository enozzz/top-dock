import XCTest
@testable import TopDock

/// Aperçus des éléments que la barre n'a pas la place de montrer : au bout de la rangée, le défilement ou la
/// languette les fait entrer, et la barre fait de la place à leurs pastilles.
@MainActor
final class ApercusEnAttenteTests: XCTestCase {
    private var remises: [CGPoint] = []
    private var mur: DoublureMurSouris?

    /// Quarante bureaux : la pastille du 20 est trop près du bord gauche de la barre pour révéler le bureau 1.
    private func monter(_ reglage: (inout Reglages) -> Void = { _ in }) throws -> (MontageApercus, Apercus) {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        let ids = (UInt64(1) ... 40).map(\.self)
        mt.espaces.ecrans = [Fabrique.bureaux("A", ids, actif: 20), Fabrique.bureaux("B", [7, 8], actif: 7)]
        let app = { (id: CGWindowID) in Fenetre(id: id, pid: 4, bundle: "app.a") }
        mt.index.fenetresParBureau = [1: [app(10)], 20: [app(200)], 21: [app(210)], 40: [app(400)]]
        let miseEnPage = try XCTUnwrap(mt.barres.dependances.miseEnPage as? MiseEnPageFactice)
        miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 0, debutIcones: 1800)
        mt.regler {
            $0.bureauxMontres = .courantPuisTousAuSurvol
            $0.apercusCourant.mode = .bureau
            $0.apercusAutres.mode = .bureau
            $0.apercusOu = .bureauxDeLEcran
            reglage(&$0)
        }
        mt.barres.rafraichir(force: true)
        try mt.sourisSurLaBarre()
        mt.barres.entrer(identifiant: "A", index: 0)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertFalse(barre.contenus.contains { $0.bureau == 1 }, "hors de la barre")
        let rang = try XCTUnwrap(barre.contenus.firstIndex { $0.bureau == 20 })
        mt.ecrans.souris = CGPoint(x: barre.panel.frame.midX, y: barre.panel.frame.midY)
        var dependances = try XCTUnwrap(mt.barres.dependancesApercus())
        dependances.remettreSouris = { [weak self] in self?.remises.append($0) }
        let mur = DoublureMurSouris(tient: true)
        self.mur = mur
        dependances.murSouris = mur
        mt.barres.brancherApercus(dependances)
        mt.barres.ressorts.animationsReduites = true
        mt.barres.survolerLogo(identifiant: "A", index: rang, fenetre: nil)
        let apercus = try XCTUnwrap(mt.apercus)
        try attendreOuverture(apercus)
        return (mt, apercus)
    }

    private func attendreOuverture(_ apercus: Apercus) throws {
        let attente = expectation(description: "ouverture")
        attendre(attente) { apercus.ouvert }
        wait(for: [attente], timeout: 5)
    }

    private func ids(_ apercus: Apercus) -> Set<CGWindowID> {
        Set(apercus.fenetres.map(\.id))
    }

    /// Bord gauche à l'écran de la miniature d'une fenêtre.
    private func abscisse(_ id: CGWindowID, _ apercus: Apercus) throws -> CGFloat {
        let rang = try XCTUnwrap(apercus.fenetres.firstIndex { $0.id == id })
        return try apercus.origineRangee + XCTUnwrap(apercus.rangee?.cellules[safe: rang]).minX
    }

    func testAttente_leCoteDesBureauxDehors_etSaLanguette() throws {
        let (_, apercus) = try monter()
        XCTAssertEqual(ids(apercus), [200, 210, 400], "seuls les bureaux dans la barre")
        let languettes = apercus.panel.vue.languettes
        XCTAssertEqual(languettes.attente, [.gauche])
        XCTAssertTrue(languettes.gauche.montree)
    }

    /// Relue à chaque logo traversé, la liste des bureaux attend le serveur de fenêtres : celle du survol sert à
    /// tout, pastilles à faire entrer comprises (celles des autres écrans aussi), même sans survol en cours.
    func testAttente_bureauxDejaLusPourLeSurvol() throws {
        for portee in [Reglages.PorteeEcrans.parEcran, .unifie] {
            let (mt, apercus) = try monter { $0.porteeBureaux = portee }
            let logo = try XCTUnwrap(apercus.ouverts)
            _ = mt.barres.espacesDuSurvol()
            mt.espaces.lectures = 0
            XCTAssertTrue(mt.barres.cotesEnAttente(logo).contains(.gauche))
            XCTAssertEqual(mt.espaces.lectures, 0, "\(portee)")
            mt.barres.survol = nil
            _ = mt.barres.cotesEnAttente(logo)
            XCTAssertEqual(mt.espaces.lectures, 0, "\(portee), sans survol")
            mt.barres.masquer()
        }
    }

    func testDefilementAuBout_faitEntrerLesPastillesEtLeursApercus() throws {
        let (mt, apercus) = try monter()
        try mt.sourisSurLePanneau()
        let avant = try abscisse(200, apercus)
        apercus.defiler(100_000)
        XCTAssertEqual(ids(apercus), [200, 210, 400], "rien n'attend de ce côté")
        // La rangée va jusqu'à son bout : le coup suivant fait entrer ce qui attend.
        for _ in 0 ..< 3 where !apercus.panel.vue.languettes.attente.isEmpty {
            apercus.defiler(-100_000)
        }
        XCTAssertEqual(ids(apercus), [10, 200, 210, 400])
        let contenus = try XCTUnwrap(mt.barres.barres["A"]?.contenus)
        XCTAssertTrue(contenus.contains { $0.bureau == 1 })
        XCTAssertEqual(mt.barres.barreDefilee, "A", "la sortie la ramènera au repos")
        XCTAssertTrue(apercus.panel.vue.languettes.attente.isEmpty, "plus rien n'attend")
        XCTAssertTrue(apercus.ouvert)
        XCTAssertGreaterThan(try abscisse(200, apercus), avant, "la rangée revient vers la droite")
    }

    func testPastilleVide_fenetresDeLIcone_laRangeeGardeSonBureauApresLEntree() throws {
        let (mt, apercus) = try monter()
        mt.regler {
            $0.apercusCourant.mode = .fenetres
            $0.apercusCourant.ailleurs = .bureau
            $0.apercusAutres.mode = .fenetres
            $0.apercusAutres.ailleurs = .bureau
            $0.apercusCourant.bureauxVides = true
            $0.apercusAutres.bureauxVides = true
        }
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let vide = try XCTUnwrap(barre.contenus.firstIndex { $0.fenetres.isEmpty && !$0.horsRangee })
        let bureau = barre.contenus[vide].bureau
        apercus.fermer()
        mt.barres.survolerLogo(identifiant: "A", index: vide, fenetre: nil)
        try attendreOuverture(apercus)
        XCTAssertEqual(apercus.ouverts?.contenu.bureau, bureau)
        XCTAssertTrue(mt.barres.faireEntrerApercus(), "les bureaux dehors entrent")
        XCTAssertTrue(
            apercus.ouverts?.groupesInclus.contains { $0.caseBureau?.bureau == bureau } == true,
            "sa case reste"
        )
    }

    func testEntree_lesApercusDejaLaNeBougentPas() throws {
        let (mt, apercus) = try monter()
        try mt.sourisSurLePanneau()
        let avant = try abscisse(210, apercus)
        XCTAssertTrue(mt.barres.faireEntrerApercus())
        XCTAssertEqual(try abscisse(210, apercus), avant, accuracy: 0.5)
    }

    func testLanguette_faitEntrerPuisAmeneLeSuivant() throws {
        let (mt, apercus) = try monter()
        try mt.sourisSurLePanneau()
        let cible = try XCTUnwrap(apercus.panel.etendue)
        for _ in 0 ..< 4 where !ids(apercus).contains(10) {
            XCTAssertTrue(apercus.montrerSuivant(.gauche))
        }
        XCTAssertTrue(ids(apercus).contains(10))
        XCTAssertEqual(apercus.panel.etendue, cible)
    }

    func testSortie_laBarreRevientAuRepos() throws {
        let (mt, apercus) = try monter()
        try mt.sourisSurLePanneau()
        XCTAssertTrue(mt.barres.faireEntrerApercus())
        mt.sourisAilleurs()
        apercus.fermer()
        mt.barres.sortir()
        XCTAssertNil(mt.barres.barreDefilee)
        XCTAssertNil(mt.barres.survol)
    }

    func testSansElargissementDeLaBarre_rienNAttend() throws {
        let (mt, apercus) = try monter { $0.extensionAuSurvol = false }
        XCTAssertTrue(apercus.panel.vue.languettes.attente.isEmpty)
        XCTAssertFalse(mt.barres.faireEntrerApercus())
        XCTAssertEqual(ids(apercus), [200, 210, 400])
    }

    func testPanneauLoinDuBord_laLanguetteNeRetientPasLaSouris() throws {
        let (mt, apercus) = try monter()
        let vue = apercus.panel.vue
        let corps = apercus.panel.corps
        let bornes = try XCTUnwrap(apercus.panel.etendue)
        try XCTSkipIf(corps.minX <= bornes.lowerBound + 0.5, "panneau collé au bord gauche")
        XCTAssertNil(mur?.poses.compactMap(\.self).first, "aucun mur au milieu de l'écran")
        vue.sourisDedans = true
        mt.ecrans.souris = CGPoint(x: corps.minX - 5, y: corps.midY)
        apercus.buterSouris()
        XCTAssertTrue(remises.isEmpty)
        XCTAssertNil(mur?.poses.compactMap(\.self).first)
        vue.sortir()
        XCTAssertFalse(vue.sourisDedans, "elle est vraiment sortie")
    }

    func testPastilleTropEtroite_seDeploieQuandLaSourisVaSurSonApercu() throws {
        let (mt, apercus) = try monter()
        let app = { (id: CGWindowID) in Fenetre(id: id, pid: 4, bundle: "app.a") }
        // Le bureau 1 prend toute la place vide en entrant : il ne reste rien au bureau 2.
        mt.index.fenetresParBureau[1] = (0 ..< 40).map { app(1000 + $0) }
        mt.index.fenetresParBureau[2] = (0 ..< 40).map { app(2000 + $0) }
        try mt.sourisSurLePanneau()
        XCTAssertTrue(mt.barres.faireEntrerApercus())
        var logo = try XCTUnwrap(apercus.ouverts)
        logo.contenu = try XCTUnwrap(mt.barres.barres["A"]?.contenus.first { $0.bureau == 2 })
        let rang = try XCTUnwrap(mt.barres.barres["A"]?.contenus.firstIndex { $0.bureau == 2 })
        let avant = try XCTUnwrap(mt.barres.barres["A"]?.disposition?.pastilles[rang].largeur)
        XCTAssertTrue(mt.barres.faireDeLaPlace(logo))
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let disposition = try XCTUnwrap(barre.disposition)
        XCTAssertGreaterThan(disposition.pastilles[rang].largeur, avant)
        XCTAssertGreaterThan(disposition.pastilles[rang].logos.positions.count, 0)
        XCTAssertGreaterThanOrEqual(barre.cadre.minX, mt.ecranA.cadre.minX)
        XCTAssertLessThanOrEqual(barre.cadre.maxX, mt.ecranA.cadre.maxX)
    }

    func testBarreAuRepos_laSourisSurUnApercuNeLaBougePas() throws {
        let (mt, apercus) = try monter()
        let logo = try XCTUnwrap(apercus.ouverts)
        XCTAssertFalse(mt.barres.faireDeLaPlace(logo))
    }

    func testDefilementSansDeplacement_rienNEntre() throws {
        let (mt, apercus) = try monter()
        try mt.sourisSurLePanneau()
        apercus.defiler(0)
        XCTAssertEqual(ids(apercus), [200, 210, 400])
        XCTAssertNil(mt.barres.barreDefilee)
    }

    func testDefilementInfime_ceNEstPasUnBlocage() throws {
        let (mt, apercus) = try monter()
        try mt.sourisSurLePanneau()
        let bornes = try XCTUnwrap(apercus.panel.etendue)
        apercus.origineRangee = bornes.lowerBound - 100
        apercus.origineVisee = apercus.origineRangee
        apercus.defiler(-0.3)
        XCTAssertEqual(ids(apercus), [200, 210, 400], "la rangée peut encore avancer")
    }

    func testRangeeBloqueeAvantSonBout_ceQuiAttendEntreQuandMeme() throws {
        let (mt, apercus) = try monter()
        let bornes = try XCTUnwrap(apercus.panel.etendue)
        // Souris tout près du bord droit : la rangée bute sur sa première miniature sous le curseur.
        mt.ecrans.souris = CGPoint(x: bornes.upperBound - 2, y: apercus.panel.corps.midY)
        for _ in 0 ..< 3 where !ids(apercus).contains(10) {
            apercus.defiler(-100_000)
        }
        XCTAssertTrue(ids(apercus).contains(10))
    }

    func testLogosPoses_restentAlignes() throws {
        let (mt, apercus) = try monter()
        let vue = apercus.panel.vue
        let cadre = try XCTUnwrap(vue.disposition?.groupesInclus.first?.cadre)
        let ecran = vue.cadreEcran(cadre)
        mt.ecrans.souris = CGPoint(x: ecran.midX, y: ecran.midY)
        vue.entrer(point: CGPoint(x: cadre.midX, y: cadre.midY))
        let avant = apercus.centresAlignes
        XCTAssertFalse(avant.isEmpty)
        XCTAssertTrue(mt.barres.faireEntrerApercus())
        let apres = apercus.centresAlignes
        XCTAssertEqual(Set(apres.keys), Set(avant.keys))
        for (id, centre) in avant {
            XCTAssertEqual(apres[id]?.x ?? 0, centre.x, accuracy: 0.5, "le logo reste sur sa miniature")
        }
    }
}
