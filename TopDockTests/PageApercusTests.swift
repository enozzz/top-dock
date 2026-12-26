import XCTest
@testable import TopDock

/// Page Aperçus hiérarchique : réglages par genre de bureau, reprise des anciens, et aucun aperçu sans icône.
@MainActor
final class ReglagesApercusHierarchieTests: XCTestCase {
    func testAnciensReglagesCommuns_reprisPourLesDeuxGenresDeBureaux() throws {
        let ancien = Data(#"""
        {"apercusQuoi":"toutes","apercusOu":"bureauxAffiches","apercusGroupes":"coteACote",
         "apercusIconesAlignees":false,"apercusAutres":{"taille":1.5}}
        """#.utf8)
        let lu = try JSONDecoder().decode(Reglages.self, from: ancien)
        for profil in [lu.apercusCourant, lu.apercusAutres] {
            XCTAssertEqual(profil.quoi, .toutes)
            XCTAssertEqual(profil.ou, .bureauxAffiches)
            XCTAssertEqual(profil.groupes, .coteACote)
            XCTAssertFalse(profil.iconesAlignees)
        }
        XCTAssertEqual(lu.apercusAutres.taille, 1.5, "le reste du profil est gardé")
        XCTAssertNil(lu.manque(pour: .bureauxAffiches), "ce qui marchait continue, au survol")
        XCTAssertTrue(lu.autresEcransAuSurvol)
    }

    func testChaqueGenreDeBureau_gardeSesChoix_aLAllerRetour() throws {
        var reglages = Reglages.standard
        reglages.apercusDistincts = true
        reglages.apercusCourant.quoi = .fenetre
        reglages.apercusAutres.quoi = .toutes
        reglages.apercusAutres.groupes = .coteACote
        let lu = try JSONDecoder().decode(Reglages.self, from: JSONEncoder().encode(reglages))
        XCTAssertEqual(lu, reglages)
    }

    func testSuperpositionPossible_seulementAvecUnCadreOuUnBureau() {
        var profil = ReglagesApercus()
        XCTAssertTrue(profil.superpositionPossible)
        profil.groupes = .coteACote
        XCTAssertFalse(profil.superpositionPossible)
        profil.mode = .bureau
        XCTAssertTrue(profil.superpositionPossible)
    }

    func testManque_ceQueLaBarreDoitMontrer() {
        var reglages = Reglages.standard
        XCTAssertNil(reglages.manque(pour: .bureau))
        XCTAssertNil(reglages.manque(pour: .bureauxDeLEcran))
        XCTAssertEqual(reglages.manque(pour: .tousLesBureaux), .autresEcrans)
        reglages.bureauxMontres = .courant
        XCTAssertEqual(reglages.manque(pour: .bureauxDeLEcran), .autresBureaux)
        reglages.bureauxMontres = .courantPuisTousAuSurvol
        XCTAssertNil(reglages.manque(pour: .bureauxDeLEcran), "au survol suffit")
        reglages.iconesDe = .bureauCourant
        XCTAssertEqual(reglages.manque(pour: .bureauxDeLEcran), .autresBureaux)
        XCTAssertEqual(reglages.manque(pour: .bureauxAffiches), .autresEcrans)
        reglages.porteeBureaux = .unifie
        XCTAssertNil(reglages.manque(pour: .bureauxAffiches), "chaque bureau affiché a ses icônes")
        XCTAssertEqual(reglages.manque(pour: .tousLesBureaux), .autresBureaux)
    }

    func testMontrerIcones_auSurvolSansToucherAuReste() {
        var reglages = Reglages.standard
        reglages.bureauxMontres = .courant
        reglages.montrerIcones(pour: .tousLesBureaux)
        XCTAssertEqual(reglages.bureauxMontres, .courantPuisTousAuSurvol)
        XCTAssertEqual(reglages.porteeBureaux, .unifie)
        XCTAssertNil(reglages.manque(pour: .tousLesBureaux))
        var tous = Reglages.standard
        tous.montrerIcones(pour: .bureauxAffiches)
        XCTAssertEqual(tous.bureauxMontres, .tous, "déjà montrées, elles ne bougent pas")
        XCTAssertTrue(tous.autresEcransAuSurvol)
    }

    func testInsererPastilles_rienNeBougeAvant_etLEtagereSeDecale() throws {
        let parametres = ParametresMiseEnPage.standard
        let place = PlaceBarre(largeurEcran: 2560, finMenus: 400, debutIcones: 600)
        let base = try XCTUnwrap(parametres.disposer(logos: [2, 1, 1], place: place))
        let (avec, ajoutees) = parametres.insererPastilles(base, logos: [1, 3], rang: 2, limite: 2560)
        XCTAssertEqual(ajoutees, 2)
        XCTAssertEqual(avec.x, base.x, "la barre grandit vers la droite")
        XCTAssertEqual(Array(avec.pastilles.prefix(2)), Array(base.pastilles.prefix(2)))
        XCTAssertEqual(avec.pastilles.count, 5)
        XCTAssertGreaterThan(avec.pastilles[4].x, avec.pastilles[3].x + avec.pastilles[3].largeur)
        let etroit = base.x + base.largeur + parametres.ecartPastilles + parametres.largeurMinPastille + 1
        XCTAssertEqual(parametres.insererPastilles(base, logos: [1, 3], rang: 3, limite: etroit).ajoutees, 1)
        XCTAssertEqual(parametres.insererPastilles(base, logos: [1], rang: 3, limite: base.x).ajoutees, 0)
    }
}

/// Fenêtres d'ailleurs : seules celles dont la barre montre l'icône, et leurs groupes suivent le réglage.
@MainActor
final class AilleursApercusTests: XCTestCase {
    private func monter(
        groupes: ServiceGroupes? = nil,
        _ reglage: (inout Reglages) -> Void
    ) -> MontageApercus {
        let mt = MontageApercus(groupes: groupes)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.index.fenetresParBureau = [
            1: [Fenetre(id: 10, pid: 4, bundle: "app.a")],
            2: [Fenetre(id: 20, pid: 4, bundle: "app.a"), Fenetre(id: 21, pid: 4, bundle: "app.a")],
            7: [Fenetre(id: 70, pid: 4, bundle: "app.a")],
        ]
        mt.regler(reglage)
        mt.barres.rafraichir(force: true)
        return mt
    }

    func testClicSurLaMiniatureDUnAutreEcran_vaSurSonBureau() throws {
        let mt = monter {
            $0.apercusOu = .tousLesBureaux
            $0.porteeBureaux = .unifie
        }
        try mt.survolerLogo(10, pastille: 0)
        let apercus = try XCTUnwrap(mt.apercus)
        let rang = try XCTUnwrap(apercus.fenetres.firstIndex { $0.id == 70 })
        apercus.panel.vue.clic?(rang)
        XCTAssertEqual(mt.bascule.demandes.last?.0, 7)
        XCTAssertEqual(mt.bascule.demandes.last?.1, "B")
    }

    func testAutreEcranSansIconesDansLaBarre_aucunAperçu() throws {
        let mt = monter {
            $0.apercusOu = .tousLesBureaux
            $0.apercusQuoi = .toutes
        }
        try mt.survolerLogo(10, pastille: 0)
        XCTAssertEqual(try XCTUnwrap(mt.apercus).fenetres.map(\.id).sorted(), [10, 20, 21], "ni la 70, sans icône ici")
    }

    func testBureauSansIcones_aucunAperçu() throws {
        let mt = monter {
            $0.apercusOu = .bureauxDeLEcran
            $0.iconesDe = .bureauCourant
        }
        try mt.survolerLogo(10, pastille: 0)
        XCTAssertEqual(try XCTUnwrap(mt.apercus).fenetres.map(\.id), [10])
    }

    func testAutreEcranMontreAuSurvol_sonAperçuVient_etDisparaitALaSortie() throws {
        let mt = monter {
            $0.apercusOu = .tousLesBureaux
            $0.porteeBureaux = .unifie
            $0.autresEcransAuSurvol = true
        }
        XCTAssertFalse(mt.barres.barres["A"]?.contenus.contains { $0.ecranAutre != nil } ?? true, "au repos : rien")
        XCTAssertEqual(mt.barres.revelerAutresEcrans(identifiant: "A"), 0, "écran B à droite : rien devant")
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(barre.contenus.filter { $0.ecranAutre != nil }.map(\.numeroEcran), [2, 2])
        XCTAssertEqual(barre.disposition?.pastilles.count, barre.contenus.count)
        XCTAssertNil(mt.barres.revelerAutresEcrans(identifiant: "A"), "une seule fois")
        try mt.survolerLogo(10, pastille: 0)
        XCTAssertTrue(try XCTUnwrap(mt.apercus).fenetres.map(\.id).contains(70))
        mt.sourisAilleurs()
        mt.barres.sortir()
        mt.barres.rafraichir(force: true)
        XCTAssertFalse(mt.barres.barres["A"]?.contenus.contains { $0.ecranAutre != nil } ?? true)
    }

    func testGroupeDUnAutreBureau_suitLeReglageDesGroupes() throws {
        for mode in Reglages.ApercuDesGroupes.allCases {
            let groupes = Groupes(memoire: nil)
            let mt = monter(groupes: groupes) {
                $0.apercusOu = .bureauxDeLEcran
                $0.apercusQuoi = .toutes
                $0.apercusGroupes = mode
            }
            let groupe = groupes.creer(
                [Fenetre(id: 20, pid: 4, bundle: "app.a"), Fenetre(id: 21, pid: 4, bundle: "app.a")],
                nom: "Loin"
            )
            try groupes.colorer(XCTUnwrap(groupe).id, en: .rouge)
            mt.barres.rafraichir(force: true)
            try mt.survolerLogo(10, pastille: 0)
            let apercus = try XCTUnwrap(mt.apercus)
            let inclus = try XCTUnwrap(apercus.panel.vue.disposition?.groupesInclus.first)
            XCTAssertEqual(inclus.superpose, mode == .cadre, "\(mode)")
            XCTAssertEqual(inclus.nom, "Loin")
            XCTAssertEqual(apercus.ouverts?.couleursInclus[0], .rouge)
        }
    }

    func testFondDuGroupe_suitLaRangeeQuiGlisse() throws {
        let groupes = Groupes(memoire: nil)
        let mt = monter(groupes: groupes) {
            $0.apercusOu = .bureauxDeLEcran
            $0.apercusQuoi = .toutes
            $0.apercusGroupes = .coteACote
        }
        groupes.creer([Fenetre(id: 20, pid: 4, bundle: "app.a"), Fenetre(id: 21, pid: 4, bundle: "app.a")], nom: "Loin")
        mt.barres.rafraichir(force: true)
        try mt.survolerLogo(10, pastille: 0)
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        let avant = try XCTUnwrap(vue.miseEnValeur.cadres[0])
        var disposition = try XCTUnwrap(vue.disposition)
        disposition.images = disposition.images.map { $0.offsetBy(dx: -30, dy: 0) }
        disposition.cellules = disposition.cellules.map { $0.offsetBy(dx: -30, dy: 0) }
        vue.poserBande(disposition)
        XCTAssertEqual(try XCTUnwrap(vue.miseEnValeur.cadres[0]).minX, avant.minX - 30, accuracy: 0.5)
    }

    func testDefilement_sansBande_borneAuPremierEtAuDernierAperçu() throws {
        let mt = monter { $0.apercusOu = .bureauxDeLEcran }
        try mt.survolerLogo(10, pastille: 0)
        let apercus = try XCTUnwrap(mt.apercus)
        XCTAssertNil(apercus.panel.vue.disposition?.bande, "tout tient à l'écran")
        let rangee = try XCTUnwrap(apercus.rangee)
        let curseur = mt.ecrans.souris.x
        let depart = apercus.origineRangee
        apercus.defiler(30)
        XCTAssertEqual(apercus.origineRangee, depart - 30, accuracy: 1)
        apercus.defiler(100_000)
        let derniere = try XCTUnwrap(rangee.cellules.last)
        XCTAssertEqual(apercus.origineRangee + derniere.midX, curseur, accuracy: 1, "la dernière sous le curseur")
        apercus.defiler(-100_000)
        let premiere = try XCTUnwrap(rangee.cellules.first)
        XCTAssertEqual(apercus.origineRangee + premiere.midX, curseur, accuracy: 1, "la première sous le curseur")
    }

    func testOriginesPermises_laMiniatureDuBoutResteSousLeCurseur() {
        let cellules = [CGRect(x: 10, y: 0, width: 100, height: 50), CGRect(x: 118, y: 0, width: 100, height: 50)]
        let disposition = DispositionApercus(panneau: .zero, cellules: cellules, images: cellules)
        XCTAssertEqual(disposition.originesPermises(curseur: 500), 332 ... 440)
    }
}

/// Bureaux côte à côte, mélange avec les fenêtres, et pastilles des écrans à gauche.
@MainActor
final class BureauxCoteACoteTests: XCTestCase {
    private func monter(_ reglage: (inout Reglages) -> Void) -> MontageApercus {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.index.fenetresParBureau = [
            1: [Fenetre(id: 10, pid: 4, bundle: "app.a"), Fenetre(id: 11, pid: 5, bundle: "app.b")],
            2: [Fenetre(id: 20, pid: 4, bundle: "app.a"), Fenetre(id: 21, pid: 5, bundle: "app.b")],
        ]
        mt.regler(reglage)
        mt.barres.rafraichir(force: true)
        return mt
    }

    func testBureauEnMiniature_lesAutresBureauxCoteACote() throws {
        let mt = monter {
            $0.apercusCourant.mode = .bureau
            $0.apercusAutres.mode = .bureau
            $0.apercusOu = .bureauxDeLEcran
        }
        try mt.sourisSurLaBarre()
        mt.barres.entrer(identifiant: "A", index: 0)
        mt.barres.survolerLogo(identifiant: "A", index: 0, fenetre: nil)
        let disposition = try XCTUnwrap(mt.apercus?.panel.vue.disposition)
        XCTAssertNil(disposition.cadreCommun)
        XCTAssertEqual(disposition.groupesInclus.count, 2, "une case par bureau")
        XCTAssertTrue(disposition.groupesInclus.allSatisfy(\.superpose))
        let seul = try DispositionApercus.tailleBureauSeul(
            XCTUnwrap(mt.apercus?.cadreEnMiniature(mt.ecranA)),
            haut: XCTUnwrap(mt.apercus?.ouverts?.haut),
            ecran: mt.ecranA.cadre
        )
        XCTAssertEqual(disposition.groupesInclus[0].cadre.size, seul, "le rendu d'un bureau seul")
        // Une autre pastille : la même rangée glisse, sans se rouvrir.
        let vue = try XCTUnwrap(mt.apercus?.panel.vue)
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: nil)
        XCTAssertTrue(vue === mt.apercus?.panel.vue)
        XCTAssertEqual(mt.apercus?.ouverts?.contenu.bureau, 2)
        // Souris sur un bureau : ses fenêtres s'écartent dans son cadre, puis reprennent leur place.
        let cadre = try XCTUnwrap(vue.disposition?.groupesInclus[0].cadre)
        vue.ecarterCase(sous: CGPoint(x: cadre.midX, y: cadre.midY))
        XCTAssertEqual(Set(vue.casesEcartees.keys), Set([vue.disposition?.groupesInclus[0].bureau].compactMap(\.self)))
        vue.ecarterCase(sous: nil)
        XCTAssertTrue(vue.casesEcartees.isEmpty)
    }

    func testRangeeQuiGlisse_leBureauEcarteGardeSonEcart() throws {
        let mt = monter {
            $0.apercusCourant.mode = .bureau
            $0.apercusAutres.mode = .bureau
            $0.apercusOu = .bureauxDeLEcran
        }
        try mt.sourisSurLaBarre()
        mt.barres.entrer(identifiant: "A", index: 0)
        mt.barres.survolerLogo(identifiant: "A", index: 0, fenetre: nil)
        let vue = try XCTUnwrap(mt.apercus?.panel.vue)
        let inclus = try XCTUnwrap(vue.disposition?.groupesInclus[0])
        vue.ecarterCase(sous: CGPoint(x: inclus.cadre.midX, y: inclus.cadre.midY))
        let ecartes = try XCTUnwrap(vue.disposition).images
        var glissee = try XCTUnwrap(vue.casesEcartees[XCTUnwrap(inclus.bureau)])
            .reduce(into: try XCTUnwrap(vue.disposition)) { $0.images[$1.key] = $1.value }
        glissee.images = glissee.images.map { $0.offsetBy(dx: -30, dy: 0) }
        glissee.cellules = glissee.images
        vue.poserBande(glissee)
        let apres = try XCTUnwrap(vue.disposition).images
        for rang in inclus.rangs {
            XCTAssertEqual(apres[rang], ecartes[rang].offsetBy(dx: -30, dy: 0), "l'écart suit, sans repartir de zéro")
        }
        XCTAssertFalse(vue.casesEcartees.isEmpty)
    }

    /// Réglages d'essai : bureaux côte à côte, en miniature, fenêtres écartées, deux logos survolables.
    private func bureauxEcartes() throws -> (mt: MontageApercus, apercus: Apercus) {
        let mt = monter {
            $0.apercusCourant.mode = .bureau
            $0.apercusAutres.mode = .bureau
            $0.apercusOu = .bureauxDeLEcran
        }
        try mt.sourisSurLaBarre()
        mt.barres.entrer(identifiant: "A", index: 0)
        mt.barres.survolerLogo(identifiant: "A", index: 0, fenetre: 10)
        return try (mt, XCTUnwrap(mt.apercus))
    }

    /// Chaque copie posée sur le haut de l'image actuelle de sa miniature.
    private func verifierIconesSurLeursImages(
        _ apercus: Apercus,
        line: UInt = #line
    ) throws {
        let images = try XCTUnwrap(apercus.panel.vue.disposition).images
        XCTAssertFalse(apercus.centresAlignes.isEmpty, line: line)
        for (fenetre, centre) in apercus.centresAlignes {
            let rang = try XCTUnwrap(apercus.fenetres.firstIndex { $0.id == fenetre })
            let image = apercus.panel.vue.cadreEcran(images[rang])
            XCTAssertEqual(centre.y, image.maxY.rounded(), accuracy: 0.5, "fenêtre \(fenetre)", line: line)
            XCTAssertEqual(centre.x, image.midX.rounded(), accuracy: 3, "fenêtre \(fenetre)", line: line)
        }
    }

    func testBureauQuiSEcarteApres_sesIconesPoseesLeSuivent() throws {
        let (mt, apercus) = try bureauxEcartes()
        let vue = apercus.panel.vue
        // Venue d'un logo du bureau 1, la souris entre sur l'autre bureau : sa fenêtre reste choisie.
        let cases = try XCTUnwrap(vue.disposition?.groupesInclus)
        XCTAssertEqual(cases.count, 2)
        let (autre, sien) = (cases[1], cases[0])
        try mt.sourisSurLePanneau()
        vue.entrer(point: CGPoint(x: autre.cadre.midX, y: autre.cadre.midY))
        XCTAssertEqual(Set(vue.casesEcartees.keys), Set([autre.bureau].compactMap(\.self)))
        XCTAssertEqual(apercus.logosAlignes?.logo.contenu.bureau, sien.bureau, "les logos du bureau visé")
        // Elle passe sur le bureau de ces logos pendant le maintien : il s'écarte sous eux.
        let avant = apercus.centresAlignes
        vue.suivre(point: CGPoint(x: sien.cadre.midX, y: sien.cadre.midY))
        XCTAssertEqual(Set(vue.casesEcartees.keys), Set([sien.bureau].compactMap(\.self)))
        XCTAssertNotEqual(apercus.centresAlignes, avant, "les fenêtres ont bougé, les logos aussi")
        try verifierIconesSurLeursImages(apercus)
        vue.relacher()
        try verifierIconesSurLeursImages(apercus)
    }

    func testRangeeQuiDefile_lesIconesPoseesPendantLeGlissementRestentSurLeursImages() throws {
        let (_, apercus) = try bureauxEcartes()
        let vue = apercus.panel.vue
        let cases = try XCTUnwrap(vue.disposition?.groupesInclus)
        vue.entrer(point: CGPoint(x: cases[0].cadre.midX, y: cases[0].cadre.midY))
        vue.relacher()
        // La rangée glisse sous la souris immobile, jusqu'à mettre l'autre bureau sous elle.
        apercus.defiler(cases[1].cadre.midX - cases[0].cadre.midX)
        try verifierIconesSurLeursImages(apercus)
    }

    func testTailleReelleSurSonBureau_lEcranYPasseEtRevient_unClicYReste() {
        let mt = monter { $0.apercusOu = .bureauxDeLEcran }
        mt.barres.visiteApercu = nil
        mt.apercus?.visiterBureau?(2, "A")
        XCTAssertEqual(mt.bascule.demandes.last?.0, 2)
        mt.apercus?.visiterBureau?(3, "A")
        XCTAssertEqual(mt.barres.visiteApercu?.origine, 1, "le départ reste le premier")
        mt.apercus?.finirVisite?(nil)
        XCTAssertEqual(mt.bascule.demandes.last?.0, 1)
        let demandes = mt.bascule.demandes.count
        mt.apercus?.visiterBureau?(1, "A")
        XCTAssertEqual(mt.bascule.demandes.count, demandes, "déjà sur son bureau : rien")
        mt.apercus?.visiterBureau?(2, "A")
        mt.apercus?.finirVisite?("A")
        XCTAssertEqual(mt.bascule.demandes.last?.0, 2, "un clic y reste")
        XCTAssertNil(mt.barres.visiteApercu)
        mt.apercus?.visiterBureau?(8, "B")
        mt.apercus?.finirVisite?("A")
        XCTAssertEqual(mt.bascule.demandes.last?.0, 7, "un clic sur un autre écran : celui-ci revient")
    }

    func testVisite_partDuBureauDemande_pasDeCeluiQueMacOSDitEncore() {
        let mt = monter { $0.apercusOu = .bureauxDeLEcran }
        mt.barres.retenir(3, ecran: "A")
        mt.apercus?.visiterBureau?(2, "A")
        XCTAssertEqual(mt.barres.visiteApercu?.origine, 3)
    }

    func testRangeeMixte_lAutrePastilleRouvreSesFenetres() throws {
        let mt = monter {
            $0.apercusOu = .bureauxAffiches
            $0.porteeBureaux = .unifie
            $0.apercusQuoi = .toutes
            $0.apercusCourant.ailleurs = .bureau
            $0.apercusAutres.ailleurs = .bureau
        }
        mt.index.fenetresParBureau[7] = [Fenetre(id: 70, pid: 4, bundle: "app.a")]
        mt.barres.rafraichir(force: true)
        try mt.survolerLogo(10, pastille: 0)
        let ouverts = try XCTUnwrap(mt.apercus?.ouverts)
        var autre = ouverts
        autre.contenu = try XCTUnwrap(mt.barres.barres["A"]?.contenus[1])
        XCTAssertFalse(ouverts.memesApercus(que: autre), "les miniatures de ce bureau changent")
    }

    func testAutreEcran_sonBureauAfficheEstLeCourant() throws {
        let mt = monter { $0.porteeBureaux = .unifie }
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let index = try XCTUnwrap(barre.contenus.firstIndex { $0.bureau == 7 })
        XCTAssertTrue(mt.barres.pastilleCourante("A", index), "le bureau affiché de l'écran B")
    }

    func testPastilleSuivante_leBureauQuitteGardeSesMiniatures() throws {
        let mt = monter {
            $0.apercusCourant.mode = .bureau
            $0.apercusAutres.mode = .bureau
            $0.apercusOu = .bureauxDeLEcran
        }
        try mt.sourisSurLaBarre()
        mt.barres.entrer(identifiant: "A", index: 0)
        mt.barres.survolerLogo(identifiant: "A", index: 0, fenetre: nil)
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: nil)
        let apercus = try XCTUnwrap(mt.apercus)
        XCTAssertEqual(apercus.ouverts?.contenu.bureau, 2)
        XCTAssertEqual(apercus.bureauDe[10], 1)
        XCTAssertNotNil(apercus.ailleurs[10], "le bureau quitté est ailleurs")
        XCTAssertEqual(apercus.bureauDe[20], 2)
        XCTAssertNil(apercus.ailleurs[20], "celui de la pastille ne l'est pas : ses fenêtres fermées s'estompent")
    }

    func testIconeDUnAutreEcran_ouvreSesAperçus() throws {
        let mt = monter {
            $0.porteeBureaux = .unifie
            $0.apercusCourant.mode = .fenetres
        }
        mt.index.fenetresParBureau[7] = [Fenetre(id: 70, pid: 4, bundle: "app.a")]
        mt.barres.rafraichir(force: true)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let index = try XCTUnwrap(barre.contenus.firstIndex { $0.bureau == 7 })
        XCTAssertNotNil(barre.contenus[index].ecranAutre)
        try mt.sourisSurLaBarre()
        mt.barres.survolerLogo(identifiant: "A", index: index, fenetre: 70)
        let apercus = try XCTUnwrap(mt.apercus)
        XCTAssertEqual(apercus.fenetres.map(\.id), [70])
        apercus.panel.vue.surligner(0)
        apercus.panel.vue.survol?(0)
        XCTAssertEqual(apercus.repere.fenetre, 70, "mis en valeur sur son écran")
        apercus.panel.vue.clic?(0)
        XCTAssertEqual(mt.bascule.demandes.last?.0, 7, "un clic va sur son bureau")
    }

    func testMelange_cesFenetresEtLesAutresBureauxEnMiniature() throws {
        let mt = monter {
            $0.apercusOu = .bureauxDeLEcran
            $0.apercusCourant.ailleurs = .bureau
            $0.apercusAutres.ailleurs = .bureau
        }
        try mt.survolerLogo(10, pastille: 0)
        let apercus = try XCTUnwrap(mt.apercus)
        XCTAssertEqual(apercus.fenetres.map(\.id).sorted(), [10, 20, 21], "l'app ici, tout le bureau 2 là-bas")
        XCTAssertEqual(apercus.panel.vue.disposition?.groupesInclus.map(\.superpose), [true])
    }

    func testFenetreSeule_lesAutresBureauxEnMiniature() throws {
        let mt = monter {
            $0.apercusOu = .bureauxDeLEcran
            $0.apercusQuoi = .fenetre
        }
        try mt.survolerLogo(10, pastille: 0)
        XCTAssertEqual(try XCTUnwrap(mt.apercus).fenetres.map(\.id).sorted(), [10, 20, 21])
    }

    func testEcartPossible_bureauxSeulsOuCoteACote() {
        var profil = ReglagesApercus()
        XCTAssertFalse(profil.ecartPossible, "un groupe garde ses fenêtres à leur place relative")
        profil.mode = .bureau
        XCTAssertTrue(profil.ecartPossible)
        profil.ou = .bureauxDeLEcran
        XCTAssertTrue(profil.ecartPossible, "chaque bureau écarte ses fenêtres")
        profil.mode = .fenetres
        profil.ailleurs = .bureau
        XCTAssertTrue(profil.ecartPossible, "les autres bureaux en miniature, côte à côte")
    }

    func testInsererAGauche_lesPastillesRestentALeurPlaceALEcran() throws {
        let parametres = ParametresMiseEnPage.standard
        let place = PlaceBarre(largeurEcran: 2560, finMenus: 400, debutIcones: 600)
        let base = try XCTUnwrap(parametres.disposer(logos: [2, 1], place: place))
        let (avec, ajoutees) = parametres.insererAGauche(base, logos: [1, 2], debut: 0)
        XCTAssertEqual(ajoutees, 2)
        XCTAssertEqual(avec.x + avec.pastilles[2].x, base.x + base.pastilles[0].x, accuracy: 0.5)
        XCTAssertEqual(avec.x + avec.largeur, base.x + base.largeur, accuracy: 0.5)
        let juste = base.x - parametres.ecartPastilles - parametres.largeurMinPastille - 1
        let (une, seule) = parametres.insererAGauche(base, logos: [1, 2], debut: juste)
        XCTAssertEqual(seule, 1, "la plus proche d'abord")
        XCTAssertEqual(une.pastilles.count, 3)
    }
}
