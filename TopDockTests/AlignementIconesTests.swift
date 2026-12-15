import XCTest
@testable import TopDock

/// Aperçus dans l'ordre des logos, et logos en face de leurs miniatures quand la souris est dessus.
@MainActor
final class AlignementIconesTests: XCTestCase {
    private func cellule(_ x: CGFloat, largeur: CGFloat = 160, y: CGFloat = 10) -> CGRect {
        CGRect(x: x, y: y, width: largeur, height: 140)
    }

    // MARK: - Ordre des miniatures

    func testToutesLesFenetres_dansLOrdreDesLogos_quelQueSoitLeLogoSurvole() {
        let fenetres = [
            Fenetre(id: 1, pid: 1, bundle: "a"), Fenetre(id: 2, pid: 2, bundle: "b"),
            Fenetre(id: 3, pid: 3, bundle: "c"),
        ]
        let contenu = ContenuPastille(bureau: 1, numero: 1, fenetres: fenetres)
        for survolee in fenetres {
            XCTAssertEqual(ChoixApercus.fenetres(de: survolee, dans: contenu, quoi: .toutes).map(\.id), [1, 2, 3])
        }
    }

    func testIconesReunies_leursFenetresALaPlaceDuLogo() {
        let a1 = Fenetre(id: 1, pid: 1, bundle: "a")
        let a2 = Fenetre(id: 2, pid: 1, bundle: "a")
        let autre = Fenetre(id: 3, pid: 2, bundle: "b")
        var contenu = ContenuPastille(bureau: 1, numero: 1, fenetres: [autre, a1])
        contenu.reunies = [1: [a1, a2]]
        XCTAssertEqual(ChoixApercus.fenetres(de: a1, dans: contenu, quoi: .toutes).map(\.id), [3, 1, 2])
    }

    func testPlafond_lOrdreEstGarde() {
        let fenetres = (1 ... 20).map { Fenetre(id: CGWindowID($0), pid: 1, bundle: "a") }
        let (montrees, _) = ChoixApercus.plafonner(fenetres, garder: fenetres[15])
        XCTAssertEqual(montrees.map(\.id), Array(1 ... 11) + [16])
    }

    func testAutresBureaux_dansLOrdreDeLeurPastille() throws {
        let mt = Montage()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.index.fenetresParBureau = [
            1: [Fenetre(id: 10, pid: 4, bundle: "app.a")],
            3: [Fenetre(id: 31, pid: 4, bundle: "app.a"), Fenetre(id: 30, pid: 4, bundle: "app.a")],
        ]
        var reglages = mt.barres.reglages
        reglages.apercusOu = .bureauxDeLEcran
        mt.barres.reglages = reglages
        // La pastille du bureau 3 montre 30 avant 31 (ordre de la barre, pas celui de l'index).
        var barre = try XCTUnwrap(mt.barres.barres["A"])
        let rang = try XCTUnwrap(barre.contenus.firstIndex { $0.bureau == 3 })
        barre.contenus[rang].fenetres = [
            Fenetre(id: 30, pid: 4, bundle: "app.a"), Fenetre(id: 31, pid: 4, bundle: "app.a"),
        ]
        mt.barres.barres["A"] = barre
        let contenu = try XCTUnwrap(barre.contenus.first { $0.bureau == 1 })
        let fenetre = try XCTUnwrap(contenu.fenetres.first)
        let profil = mt.barres.reglages.apercusAutres
        let ailleurs = mt.barres.fenetresAilleurs(fenetre, contenu: contenu, ecran: "A", profil: profil)
        XCTAssertEqual(ailleurs.map(\.fenetre.id), [30, 31])
    }

    // MARK: - Place des logos

    /// Image d'une miniature à l'écran (coordonnées d'AppKit), son haut à 900.
    private func image(_ x: CGFloat, largeur: CGFloat = 160, haut: CGFloat = 900) -> CGRect {
        CGRect(x: x, y: haut - 100, width: largeur, height: 100)
    }

    func testChaqueLogoPoseSurSaMiniature_aChevalSurSonBordHaut() throws {
        let alignement = try XCTUnwrap(AlignementIcones.calculer(
            images: [image(100), image(268), image(436)],
            fenetres: [1, 2, 3],
            logos: [7, 8, 9],
            tailleLogo: 20
        ))
        XCTAssertEqual(alignement.centres, [
            1: CGPoint(x: 180, y: 900), 2: CGPoint(x: 348, y: 900), 3: CGPoint(x: 516, y: 900),
        ])
        XCTAssertEqual(alignement.logos, [7, 8, 9])
        XCTAssertEqual(alignement.cote, 24, "un peu plus grands qu'au repos")
    }

    func testIconeReunie_seDepile_uneCopieParFenetre_etFenetreDAilleursSansLogo() throws {
        let alignement = try XCTUnwrap(AlignementIcones.calculer(
            images: [image(100), image(268), image(436)],
            fenetres: [1, 2, 3],
            logos: [7, 7, nil],
            tailleLogo: 20
        ))
        XCTAssertEqual(alignement.centres, [1: CGPoint(x: 180, y: 900), 2: CGPoint(x: 348, y: 900)])
        XCTAssertEqual(alignement.cibles.map(\.logo), [7, 7], "les deux copies sortent du logo réuni")
        XCTAssertEqual(alignement.logos, [7])
    }

    func testJamaisDeuxLogosLUnSurLAutre() throws {
        let alignement = try XCTUnwrap(AlignementIcones.calculer(
            images: [image(100, largeur: 10), image(105, largeur: 10)],
            fenetres: [1, 2],
            logos: [7, 8],
            tailleLogo: 20
        ))
        let centres = try [XCTUnwrap(alignement.centres[1]), XCTUnwrap(alignement.centres[2])]
        XCTAssertGreaterThanOrEqual(centres[1].x - centres[0].x, alignement.cote + AlignementIcones.ecartMin)
    }

    func testPlusieursRangeesOuSuperposees_chacuneSurLaSienne_sansLogoRien() throws {
        let alignement = try XCTUnwrap(AlignementIcones.calculer(
            images: [image(100), image(100, haut: 700)],
            fenetres: [1, 2],
            logos: [7, 8],
            tailleLogo: 20
        ))
        XCTAssertEqual(alignement.centres, [1: CGPoint(x: 180, y: 900), 2: CGPoint(x: 180, y: 700)])
        XCTAssertNil(AlignementIcones.calculer(images: [image(100)], fenetres: [1], logos: [nil], tailleLogo: 20))
    }

    // MARK: - Sous la pastille étendue

    /// Aperçus ouverts : leur pastille reste étendue vers le bas, et le panneau s'ouvre juste sous son verre.
    func testPanneauOuvert_sousLaPastilleTenue() throws {
        let mt = monter()
        try mt.survolerLogo(11)
        let apercus = try XCTUnwrap(mt.apercus)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let vue = barre.panel.vue
        XCTAssertEqual(vue.pastilleTenue, 1, "la pastille du bureau 2")
        let calques = try XCTUnwrap(vue.calques(du: 2))
        let etendue = try XCTUnwrap(calques.etendue, "étendue vers le bas")
        XCTAssertEqual(etendue.descente, try XCTUnwrap(vue.vagueLoupe).descenteMax, accuracy: 0.01)
        let forme = try XCTUnwrap(vue.contenu.layer).convert(calques.cadreForme, from: calques.fond)
        let aLEcran = barre.panel.convertToScreen(vue.convert(forme, to: nil))
        let ecart = aLEcran.minY - VerreVague.marge - apercus.panel.corps.maxY
        XCTAssertGreaterThanOrEqual(ecart, Apercus.ecartBarre, "le verre de la pastille finit au-dessus du panneau")
        XCTAssertLessThan(ecart, Apercus.ecartBarre + 1)
        XCTAssertTrue(barre.panel.frame.contains(aLEcran), "la fenêtre de la barre a grandi pour elle")
    }

    /// Pastille tenue sous les aperçus (fenêtre déjà agrandie vers le bas) : la loupe de la souris élargit
    /// aussi les côtés, et les rend quand la souris quitte la barre pour les aperçus, sans toucher au bas.
    func testPastilleTenue_puisLoupe_lesCotesSuiventLaSouris() throws {
        let mt = monter()
        try mt.survolerLogo(11)
        var barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertTrue(barre.loupeOuverte, "agrandie vers le bas pour la pastille tenue")
        XCTAssertFalse(mt.barres.fenetreElargie(barre), "pas sur les côtés sans la loupe")
        let hauteur = barre.panel.frame.height
        mt.barres.agrandir(identifiant: "A", true)
        barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertTrue(mt.barres.fenetreElargie(barre), "la loupe élargit les côtés")
        XCTAssertEqual(barre.panel.frame.height, hauteur)
        mt.barres.agrandir(identifiant: "A", false)
        barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertTrue(mt.barres.fenetreElargie(barre), "côtés gardés le temps du retour au repos")
        XCTAssertEqual(barre.panel.frame.height, hauteur)
        mt.barres.finirRetrait("A")
        barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertFalse(mt.barres.fenetreElargie(barre), "côtés rendus")
        XCTAssertTrue(barre.loupeOuverte, "toujours agrandie pour la pastille tenue")
        XCTAssertEqual(barre.panel.frame.height, hauteur)
    }

    /// Le panneau s'ouvre à la même hauteur sous toutes les pastilles, qu'elles aient un logo ou plusieurs.
    func testPanneau_memeHauteurSousToutesLesPastilles() throws {
        let plusieurs = monter()
        try plusieurs.survolerLogo(11)
        let haut = try XCTUnwrap(plusieurs.apercus?.panel.corps.maxY)
        let un = monter()
        try un.survolerLogo(30, pastille: 2)
        XCTAssertEqual(un.barres.barres["A"]?.panel.vue.pastilleTenue, 2)
        XCTAssertEqual(try XCTUnwrap(un.apercus?.panel.corps.maxY), haut)
    }

    // MARK: - Survol du panneau

    private func monter() -> MontageApercus {
        let montage = MontageApercus()
        addTeardownBlock { @MainActor in montage.barres.masquer() }
        return montage
    }

    func testSourisSurLePanneau_lesLogosSAlignentPuisReviennent() throws {
        let mt = monter()
        try mt.survolerLogo(11)
        let apercus = try XCTUnwrap(mt.apercus)
        XCTAssertEqual(apercus.fenetres.map(\.id).sorted(), [10, 11])
        try mt.sourisSurLePanneau()
        apercus.panel.vue.entree?()
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        XCTAssertEqual(Set(apercus.centresAlignes.keys), [10, 11])
        XCTAssertTrue(vue.logoCache(10, bureau: 2), "le logo de la barre laisse sa place à sa copie")
        XCTAssertTrue(apercus.iconesAlignees.isVisible)
        // Chaque copie posée sur sa miniature : centrée, sur son bord haut.
        let base = try XCTUnwrap(apercus.panneauDeBase)
        let images = try XCTUnwrap(apercus.panel.vue.disposition?.images)
        for (rang, fenetre) in apercus.fenetres.enumerated() {
            let centre = try XCTUnwrap(apercus.centresAlignes[fenetre.id])
            XCTAssertEqual(centre.x, (base.minX + images[rang].midX).rounded(), accuracy: 0.5)
            XCTAssertEqual(centre.y, (base.maxY - images[rang].minY).rounded(), accuracy: 0.5)
        }
        // Aucune autre app n'est alignée : « autre » (12) reste à sa place.
        XCTAssertFalse(vue.logoCache(12, bureau: 2))
        apercus.desaligner(anime: false)
        XCTAssertTrue(apercus.centresAlignes.isEmpty)
        XCTAssertFalse(vue.logoCache(10, bureau: 2))
        XCTAssertFalse(vue.logoCache(11, bureau: 2))
        XCTAssertFalse(apercus.iconesAlignees.isVisible)
    }

    func testReglageCoupe_rienNeBouge() throws {
        let mt = monter()
        mt.regler { $0.apercusIconesAlignees = false }
        try mt.survolerLogo(11)
        let apercus = try XCTUnwrap(mt.apercus)
        apercus.panel.vue.entree?()
        XCTAssertTrue(apercus.centresAlignes.isEmpty)
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        XCTAssertFalse(vue.logoCache(10, bureau: 2))
    }

    func testFermeture_lesLogosReparaissent() throws {
        let mt = monter()
        try mt.survolerLogo(11)
        let apercus = try XCTUnwrap(mt.apercus)
        apercus.panel.vue.entree?()
        XCTAssertFalse(apercus.centresAlignes.isEmpty)
        mt.barres.fermerApercus(sur: "A")
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        XCTAssertFalse(vue.logoCache(10, bureau: 2))
        XCTAssertFalse(vue.logoCache(11, bureau: 2))
        XCTAssertNil(apercus.logosAlignes)
    }

    func testBureauEnMiniature_pastilleCourante_lesLogosSePosentSurLesFenetresEcartees() throws {
        let mt = monter()
        // Réglages d'essai : « Bureau courant » et « Autres bureaux » montrés en bureau en miniature.
        mt.regler {
            $0.apercusCourant.mode = .bureau
            $0.apercusAutres.mode = .bureau
        }
        try mt.survolerLogo(10)
        let apercus = try XCTUnwrap(mt.apercus)
        XCTAssertEqual(apercus.ouverts?.groupe?.bureauEntier, true, "aperçu du bureau en miniature")
        let vue = apercus.panel.vue
        try mt.sourisSurLePanneau()
        vue.entrer(point: NSPoint(x: vue.bounds.midX, y: vue.bounds.midY))
        XCTAssertEqual(Set(apercus.centresAlignes.keys), Set(apercus.fenetres.map(\.id)))
        let images = try XCTUnwrap(vue.disposition?.images)
        for (rang, fenetre) in apercus.fenetres.enumerated() {
            let centre = try XCTUnwrap(apercus.centresAlignes[fenetre.id])
            XCTAssertEqual(centre.y, vue.cadreEcran(images[rang]).maxY.rounded(), accuracy: 0.5, "sur sa fenêtre")
        }
    }

    func testIconeReunie_seDepileSurChacuneDeSesMiniatures() throws {
        let mt = monter()
        mt.regler { $0.regrouperParApp = true }
        let contenu = try XCTUnwrap(mt.barres.barres["A"]?.contenus[1])
        let reunie = try XCTUnwrap(contenu.fenetres.first { $0.bundle == "app" })
        XCTAssertEqual(contenu.representees(par: reunie).count, 2, "10 et 11 sous un seul logo")
        try mt.survolerLogo(reunie.id)
        let apercus = try XCTUnwrap(mt.apercus)
        try mt.sourisSurLePanneau()
        apercus.panel.vue.entree?()
        let centres = apercus.centresAlignes
        XCTAssertEqual(Set(centres.keys), [10, 11], "une copie par fenêtre")
        XCTAssertNotEqual(centres[10]?.x, centres[11]?.x)
        XCTAssertTrue(try XCTUnwrap(mt.barres.barres["A"]?.panel.vue).logoCache(reunie.id, bureau: 2))
    }

    func testSurvolDUneIconePosee_saFenetrePasseDevant_etLeClicLaChoisit() throws {
        let mt = monter()
        mt.regler {
            $0.apercusCourant.mode = .bureau
            $0.apercusAutres.mode = .bureau
        }
        try mt.survolerLogo(10)
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        try mt.sourisSurLePanneau()
        vue.entrer(point: NSPoint(x: vue.bounds.midX, y: vue.bounds.midY))
        // Les copies arrivées sur leurs miniatures.
        mt.horloge.avancer(TrajetIcone.duree + 0.01)
        var clics: [CGWindowID] = []
        apercus.clic = { fenetre, _, _ in clics.append(fenetre.id) }
        let fenetre = try XCTUnwrap(vue.window)
        for (rang, element) in apercus.elements.enumerated() {
            let cadre = try XCTUnwrap(apercus.iconesAlignees.cadreIcone(element.fenetre.id))
            let point = vue.convert(fenetre.convertPoint(fromScreen: CGPoint(x: cadre.midX, y: cadre.midY)), from: nil)
            XCTAssertEqual(apercus.rangSousIcone(point), rang)
            vue.entrer(point: point)
            XCTAssertEqual(vue.miniatureDevant, rang, "la fenêtre de l'icône survolée passe devant")
            XCTAssertEqual(vue.rang(a: point), rang, "le clic sur l'icône vaut celui sur sa fenêtre")
        }
        let dernier = try XCTUnwrap(apercus.elements.last)
        let cadre = try XCTUnwrap(apercus.iconesAlignees.cadreIcone(dernier.fenetre.id))
        vue.cliquer(a: vue.convert(fenetre.convertPoint(fromScreen: CGPoint(x: cadre.midX, y: cadre.midY)), from: nil))
        XCTAssertEqual(clics, [dernier.fenetre.id])
    }
}

// MARK: - Copies en route

extension AlignementIconesTests {
    /// Point de la copie d'icône de chaque miniature, à sa place d'arrivée, en coordonnées de la vue du panneau :
    /// son centre, ou son haut (au-dessus de sa fenêtre).
    private func pointsIcones(_ apercus: Apercus, enHaut: Bool = false) throws -> [NSPoint] {
        let vue = apercus.panel.vue
        let fenetre = try XCTUnwrap(vue.window)
        return try apercus.elements.map { element in
            let cadre = try XCTUnwrap(apercus.iconesAlignees.cadreModele(element.fenetre.id))
            let point = CGPoint(x: cadre.midX, y: enHaut ? cadre.maxY - 1 : cadre.midY)
            return vue.convert(fenetre.convertPoint(fromScreen: point), from: nil)
        }
    }

    /// Aperçus du bureau en miniature ouverts depuis le logo de la fenêtre 10, la souris entrée au milieu : les copies
    /// partent vers leurs miniatures.
    private func entrerSurLesApercus(reduites: Bool = false) throws -> (MontageApercus, Apercus) {
        let mt = monter()
        if reduites {
            (mt.barres.dependances.apparence as? ApparenceFactice)?.animationsReduites = true
            mt.barres.ressorts.animationsReduites = true
        }
        mt.regler {
            $0.apercusCourant.mode = .bureau
            $0.apercusAutres.mode = .bureau
        }
        try mt.survolerLogo(10)
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        try mt.sourisSurLePanneau()
        vue.entrer(point: NSPoint(x: vue.bounds.midX, y: vue.bounds.midY))
        return (mt, apercus)
    }

    func testIconeEnRouteVersSaMiniature_sonSurvolNeCompteQuUneFoisPosee() throws {
        let (mt, apercus) = try entrerSurLesApercus()
        let centres = try pointsIcones(apercus)
        XCTAssertFalse(centres.isEmpty)
        // Les copies sortent de leurs logos : celle qui passe sous la souris ne vaut pas sa fenêtre.
        for point in centres {
            XCTAssertNil(apercus.rangSousIcone(point), "copie en route")
        }
        mt.horloge.avancer(TrajetIcone.duree - 0.01)
        XCTAssertNil(apercus.rangSousIcone(centres[0]), "pas encore posée")
        mt.horloge.avancer(0.02)
        for (rang, point) in centres.enumerated() {
            XCTAssertEqual(apercus.rangSousIcone(point), rang, "posée, elle vaut sa fenêtre")
        }
    }

    func testIconeSansTrajet_reduireLesAnimations_sonSurvolCompteAussitot() throws {
        let (_, apercus) = try entrerSurLesApercus(reduites: true)
        for (rang, point) in try pointsIcones(apercus).enumerated() {
            XCTAssertEqual(apercus.rangSousIcone(point), rang, "en fondu à sa place, sans trajet")
        }
    }

    func testIconeEnRoute_horlogeQuiRecule_elleNeResteEnRouteQuUnTrajet() throws {
        let (mt, apercus) = try entrerSurLesApercus()
        let centres = try pointsIcones(apercus)
        XCTAssertNil(apercus.rangSousIcone(centres[0]), "copie en route")
        // L'heure recalée en arrière d'une minute : la copie n'attend pas une minute de plus.
        mt.horloge.avancer(-60)
        for (rang, point) in centres.enumerated() {
            XCTAssertEqual(apercus.rangSousIcone(point), rang)
        }
    }

    func testIconeEnRoute_unClicLaChoisitQuandMeme() throws {
        let (_, apercus) = try entrerSurLesApercus()
        let vue = apercus.panel.vue
        // La dernière copie posée l'emporte sur les autres : son haut, au-dessus de sa fenêtre.
        let rang = try XCTUnwrap(apercus.elements.indices.last)
        let point = try XCTUnwrap(pointsIcones(apercus, enHaut: true).last)
        XCTAssertNil(apercus.rangSousIcone(point), "en route, son survol ne compte pas")
        XCTAssertNotEqual(vue.rang(a: point), rang, "hors de sa fenêtre")
        var milieux: [Int] = []
        vue.clicMilieu = { milieux.append($0) }
        vue.cliquerMilieu(a: point)
        XCTAssertEqual(milieux, [rang], "un clic, voulu, la compte")
        let attendue = apercus.elements[rang].fenetre.id
        var clics: [CGWindowID] = []
        apercus.clic = { fenetre, _, _ in clics.append(fenetre.id) }
        vue.cliquer(a: point)
        XCTAssertEqual(clics, [attendue])
    }

    /// Glissement additif long, vers la gauche, du calque `calque` (comme une redisposition animée de la barre).
    private func glisser(_ calque: CALayer, de decalage: CGFloat) {
        let glissement = CABasicAnimation(keyPath: "position.x")
        glissement.fromValue = decalage
        glissement.toValue = 0
        glissement.isAdditive = true
        glissement.duration = 1000
        calque.add(glissement, forKey: "essai")
        CATransaction.flush()
    }

    func testCadreAfficheDUnLogo_compteLesGlissementsDeSaPastilleEtDeLaRangee() throws {
        let mt = monter()
        try mt.survolerLogo(11)
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let modele = try XCTUnwrap(vue.cadreLogo(10, bureau: 2))
        let fond = try XCTUnwrap(vue.calques(du: 2)?.fond)
        glisser(fond, de: 60)
        try glisser(XCTUnwrap(fond.superlayer), de: 25)
        let affiche = try XCTUnwrap(vue.cadreAfficheLogo(10, bureau: 2))
        XCTAssertEqual(affiche.minX - modele.minX, 85, accuracy: 1, "pastille et rangée en route")
        XCTAssertEqual(affiche.midY, modele.midY, accuracy: 0.5)
        XCTAssertEqual(affiche.width, modele.width, accuracy: 0.5)
    }

    func testRetour_lesCopiesSuiventLesLogosTelsQueLaBarreLesAffiche() throws {
        let mt = monter()
        try mt.survolerLogo(11)
        let apercus = try XCTUnwrap(mt.apercus)
        try mt.sourisSurLePanneau()
        apercus.panel.vue.entree?()
        XCTAssertEqual(Set(apercus.centresAlignes.keys), [10, 11])
        apercus.desaligner()
        let icones = apercus.iconesAlignees
        addTeardownBlock { @MainActor in icones.arreterRetour() }
        XCTAssertTrue(icones.enRetour)
        XCTAssertNotNil(icones.horlogeRetour, "suivies à chaque image, jusqu'à la fin du fondu")
        let avant = icones.logosAffiches?() ?? [:]
        // La barre se redispose en glissant pendant le retour : les copies vont où ses logos sont affichés.
        let fond = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue.calques(du: 2)?.fond)
        glisser(fond, de: 60)
        let pendant = icones.logosAffiches?() ?? [:]
        for id: CGWindowID in [10, 11] {
            let depart = try XCTUnwrap(avant[id]?.cadre, "logo \(id)")
            let cadre = try XCTUnwrap(pendant[id]?.cadre, "logo \(id)")
            XCTAssertEqual(cadre.midX - depart.midX, 60, accuracy: 1, "logo \(id) tel qu'affiché")
            XCTAssertEqual(cadre.width, depart.width, accuracy: 0.5)
        }
    }
}
