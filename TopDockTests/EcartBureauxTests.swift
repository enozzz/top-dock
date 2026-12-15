import XCTest
@testable import TopDock

/// Écartement des bureaux en miniature, avec leurs barres : écart coupé (les icônes restent dans la barre),
/// bureaux toujours écartés côte à côte, groupe d'un bloc dans sa case, fenêtre visée gardée, écarts gardés
/// d'une ouverture à l'autre, réglages d'un ancien format relus.
@MainActor
final class EcartBureauxTests: XCTestCase {
    /// Bureau 2 de A en miniature, 12 posée sur l'écran, par-dessus 10 et 11 : trois fenêtres qui se
    /// recouvrent (10 et 11 de « app », 12 d'« autre ») ; 30, seule sur le bureau 3, posée sur l'écran.
    private func monter(
        groupes: Groupes = Groupes(memoire: nil),
        _ reglage: (inout Reglages) -> Void = { _ in }
    ) -> MontageApercus {
        let mt = MontageApercus(groupes: groupes)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        let surA: [CGWindowID: DescriptionFenetre] = [
            12: Fabrique.description(12, pid: 2, cadre: CGRect(x: 50300, y: 250, width: 900, height: 600)),
            30: Fabrique.description(30, pid: 1, cadre: CGRect(x: 50500, y: 300, width: 800, height: 600)),
        ]
        mt.fenetres.descriptions = mt.fenetres.descriptions.map { surA[$0.id] ?? $0 }
        mt.regler {
            $0.apercusCourant.mode = .bureau
            $0.apercusAutres.mode = .bureau
            reglage(&$0)
        }
        return mt
    }

    /// Bureaux de A côte à côte, ouverts depuis le logo `fenetre` de la pastille du bureau 2.
    private func coteACote(
        _ mt: MontageApercus,
        fenetre: CGWindowID = 10
    ) throws -> (vue: ApercusVue, case2: GroupeInclus) {
        try mt.sourisSurLaBarre()
        mt.barres.entrer(identifiant: "A", index: 1)
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: fenetre)
        let vue = try XCTUnwrap(mt.apercus?.panel.vue)
        let case2 = try XCTUnwrap(vue.disposition?.groupesInclus.first { $0.bureau == 2 })
        return (vue, case2)
    }

    private func rang(_ mt: MontageApercus, _ id: CGWindowID) throws -> Int {
        try XCTUnwrap(mt.apercus?.fenetres.firstIndex { $0.id == id })
    }

    private func milieu(_ cadre: CGRect) -> NSPoint {
        NSPoint(x: cadre.midX, y: cadre.midY)
    }

    // MARK: Écart coupé

    func testEcartCoupe_bureauTelQuel_lesIconesRestentDansLaBarre() throws {
        let mt = monter {
            $0.apercusAutres.ecarter = false
            $0.apercusCourant.ecarter = false
        }
        try mt.survolerLogo(10)
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        let avant = vue.disposition?.images
        try mt.sourisSurLePanneau()
        vue.entrer(point: NSPoint(x: vue.bounds.midX, y: vue.bounds.midY))
        XCTAssertEqual(vue.disposition?.images, avant, "le bureau tel quel")
        XCTAssertTrue(apercus.centresAlignes.isEmpty, "aucune icône sur les fenêtres")
        XCTAssertFalse(try XCTUnwrap(mt.barres.barres["A"]?.panel.vue).logoCache(10, bureau: 2), "dans la barre")
    }

    func testEcartCoupe_coteACote_aucuneCaseEcartee_aucuneIcone() throws {
        let mt = monter {
            $0.apercusAutres.ecarter = false
            $0.apercusCourant.ecarter = false
            $0.apercusOu = .bureauxDeLEcran
        }
        let (vue, case2) = try coteACote(mt)
        let apercus = try XCTUnwrap(mt.apercus)
        let avant = vue.disposition?.images
        try mt.sourisSurLePanneau()
        vue.entrer(point: milieu(case2.cadre))
        XCTAssertTrue(vue.casesEcartees.isEmpty)
        XCTAssertEqual(vue.disposition?.images, avant)
        XCTAssertTrue(apercus.centresAlignes.isEmpty)
    }

    // MARK: Côte à côte

    func testTousDesLaPastille_coteACote_chaqueCaseEcarteeDesLOuverture() throws {
        let mt = monter {
            $0.apercusOu = .bureauxDeLEcran
            $0.apercusAutres.ecartPastilles = .tous
            $0.apercusCourant.ecartPastilles = .tous
        }
        let (vue, case2) = try coteACote(mt)
        let apercus = try XCTUnwrap(mt.apercus)
        let ouverture = try XCTUnwrap(vue.disposition)
        for inclus in ouverture.groupesInclus {
            let images = inclus.rangs.map { ouverture.images[$0] }.filter { $0.width >= 1 }
            XCTAssertFalse(DeploiementApercus.seRecouvrent(images), "bureau \(inclus.bureau ?? 0)")
            for image in images {
                XCTAssertTrue(inclus.cadre.insetBy(dx: -0.5, dy: -0.5).contains(image), "dans sa case")
            }
        }
        XCTAssertEqual(vue.ecarts.nombre, ouverture.groupesInclus.count, "un écart par bureau, gardé")
        try mt.sourisSurLePanneau()
        vue.entrer(point: milieu(case2.cadre))
        XCTAssertTrue(vue.casesEcartees.isEmpty, "déjà écartées dès la disposition : rien de plus")
        XCTAssertEqual(vue.disposition?.images, ouverture.images, "la souris arrive : rien ne bouge")
        apercus.defiler(30)
        let glissee = try XCTUnwrap(vue.disposition)
        for inclus in glissee.groupesInclus {
            let dx = glissee.images[inclus.rangs[0]].minX - ouverture.images[inclus.rangs[0]].minX
            for rang in inclus.rangs {
                XCTAssertEqual(glissee.images[rang].size, ouverture.images[rang].size, "pas recalculées")
                XCTAssertEqual(glissee.images[rang].minX - ouverture.images[rang].minX, dx, accuracy: 0.5)
            }
        }
    }

    func testCoteACote_fenetreViseeGardeSonCentre() throws {
        let mt = monter { $0.apercusOu = .bureauxDeLEcran }
        let (vue, case2) = try coteACote(mt, fenetre: 10)
        let rang10 = try rang(mt, 10)
        let avant = try XCTUnwrap(vue.disposition?.images[rang10])
        try mt.sourisSurLePanneau()
        vue.entrer(point: milieu(case2.cadre))
        XCTAssertEqual(Set(vue.casesEcartees.keys), [2])
        let apres = try XCTUnwrap(vue.disposition?.images[rang10])
        XCTAssertEqual(apres.midX, avant.midX, accuracy: 1, "10, visée depuis son icône, garde sa place")
        XCTAssertEqual(apres.midY, avant.midY, accuracy: 1)
    }

    func testCoteACote_groupeDUnBloc_cadreExact_devantAuSurvolDeSonIcone() throws {
        let groupes = Groupes(memoire: nil)
        groupes.creer([Fenetre(id: 10, pid: 1, bundle: "app"), Fenetre(id: 11, pid: 1, bundle: "app")], nom: "Travail")
        let mt = monter(groupes: groupes) { $0.apercusOu = .bureauxDeLEcran }
        let (vue, case2) = try coteACote(mt, fenetre: 11)
        let (rang10, rang11, rang12) = try (rang(mt, 10), rang(mt, 11), rang(mt, 12))
        XCTAssertEqual(vue.miniatureDevant, rang11, "la fenêtre de l'icône devant")
        let avant = try XCTUnwrap(vue.disposition?.images)
        vue.ecarterCase(sous: milieu(case2.cadre))
        let images = try XCTUnwrap(vue.disposition?.images)
        let union = images[rang10].union(images[rang11])
        XCTAssertFalse(DeploiementApercus.recouvre(union, images[rang12]), "le groupe s'écarte d'un bloc")
        let echelle = images[rang10].width / avant[rang10].width
        XCTAssertEqual(
            images[rang11].minY - images[rang10].minY,
            (avant[rang11].minY - avant[rang10].minY) * echelle,
            accuracy: 1.5,
            "place relative gardée"
        )
        XCTAssertTrue(vue.miseEnValeur.cadres.values.contains(union), "contour exact du groupe")
        XCTAssertEqual(vue.miniatureDevant, rang11)
    }

    // MARK: Écarts gardés

    func testDesLaPastille_dUneIconeALAutre_lApercuNeBougePas() throws {
        let mt = monter {
            $0.apercusAutres.ecartPastilles = .sonBureau
            $0.apercusCourant.ecartPastilles = .sonBureau
        }
        try mt.survolerLogo(10)
        let depuis10 = try XCTUnwrap(mt.apercus?.panel.vue.disposition?.images)
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: 11)
        XCTAssertEqual(mt.apercus?.panel.vue.disposition?.images, depuis10, "aucune fenêtre gardée dès la pastille")
    }

    func testEcartsGardes_parBureau_recalculesSiCeQuiCompteChange() {
        let ecarts = EcartsBureaux()
        let zone = CGRect(x: 10, y: 40, width: 480, height: 270)
        let cadres = [
            CGRect(x: 60, y: 70, width: 300, height: 200),
            CGRect(x: 40, y: 100, width: 160, height: 120),
            CGRect(x: 280, y: 90, width: 180, height: 140),
        ]
        let contexte = ContexteDeploiement(apps: ["a", "b", "c"], groupes: [5, 5, nil])
        let premier = ecarts.ecarter(cadres, dans: zone, contexte: contexte, regles: ReglesEcart(), bureau: 2)
        XCTAssertEqual(premier, DeploiementApercus.ecarter(cadres, dans: zone, contexte: contexte))
        // Le bureau a glissé d'un peu moins d'un demi-point, ses groupes renumérotés : l'écart gardé, décalé
        // (recalculé, il serait arrondi au point).
        let glisse = { (cadre: CGRect) in cadre.offsetBy(dx: 30.4, dy: 0) }
        var renumerote = contexte
        renumerote.groupes = [9, 9, nil]
        let garde = ecarts.ecarter(
            cadres.map(glisse),
            dans: glisse(zone),
            contexte: renumerote,
            regles: ReglesEcart(),
            bureau: 2
        )
        XCTAssertEqual(garde, premier.map(glisse), "gardé")
        var vise = contexte
        vise.ancre = 1
        let autre = ecarts.ecarter(cadres, dans: zone, contexte: vise, regles: ReglesEcart(), bureau: 2)
        XCTAssertEqual(autre, DeploiementApercus.ecarter(cadres, dans: zone, contexte: vise), "recalculé")
        XCTAssertNotEqual(autre, premier, "la visée change l'écart")
        _ = ecarts.ecarter(cadres, dans: zone, contexte: contexte, regles: ReglesEcart(), bureau: 3)
        XCTAssertEqual(ecarts.nombre, 2, "un par bureau")
        ecarts.vider()
        XCTAssertEqual(ecarts.nombre, 0)
    }

    func testEcartsVidesALaFermeture() throws {
        let mt = monter {
            $0.apercusOu = .bureauxDeLEcran
            $0.apercusDistincts = true
            $0.apercusAutres.ecartPastilles = .tous
        }
        let (vue, _) = try coteACote(mt)
        XCTAssertGreaterThan(vue.ecarts.nombre, 0)
        mt.barres.fermerApercus(sur: "A")
        XCTAssertEqual(vue.ecarts.nombre, 0)
    }

    func testFenetreGardee_retrouveeParSonNumero_dansUnPanneauRefait() {
        var etat = EtatEcartVue()
        etat.ancre = 0
        etat.maintenue = 2
        let gardees = etat.fenetres(parmi: [10, 12, 11])
        XCTAssertEqual(gardees.ancre, 10)
        XCTAssertEqual(gardees.maintenue, 11)
        etat.reprendre(gardees, parmi: [11, 10, 30])
        XCTAssertEqual(etat.ancre, 1)
        XCTAssertEqual(etat.maintenue, 0)
        etat.reprendre(gardees, parmi: [30])
        XCTAssertNil(etat.ancre, "fenêtre disparue")
        XCTAssertNil(etat.maintenue)
    }

    func testVoiceOver_lesFenetresEcarteesLuesCommeOnLit() {
        let cellules = [
            CGRect(x: 200, y: 0, width: 100, height: 50),
            CGRect(x: 0, y: 10, width: 100, height: 50),
            CGRect(x: 0, y: 100, width: 100, height: 50),
        ]
        XCTAssertEqual(
            ApercusVue.ordreDeLecture([0, 1, 2], cellules: cellules),
            [1, 0, 2],
            "par lignes, de gauche à droite"
        )
    }

    // MARK: Réglages

    func testFenetreGardee_seulementQuandLesFenetresSEcartentALArrivee() {
        var profil = ReglagesApercus()
        profil.mode = .bureau
        profil.ou = .bureauxDeLEcran
        XCTAssertTrue(profil.reglesEcart.garderLaVisee)
        XCTAssertNotNil(profil.superposition.maintien)
        profil.ecartApercus = .tous
        XCTAssertTrue(profil.reglesEcart.garderLaVisee, "tous sur les aperçus : la visée s'écarte à l'arrivée")
        for choix in [ReglagesApercus.EcartPastilles.sonBureau, .tous] {
            profil.ecartPastilles = choix
            XCTAssertFalse(profil.reglesEcart.garderLaVisee, "écartée dès la pastille : rien ne bouge à l'arrivée")
            XCTAssertNil(profil.superposition.maintien)
        }
        profil.ecartPastilles = .aucun
        profil.ecarter = false
        XCTAssertFalse(profil.reglesEcart.garderLaVisee)
        XCTAssertNil(profil.superposition.maintien)
    }

    // MARK: Réglages d'un ancien format

    func testReglagesDeLaVersionPrecedente_relus_puisOublies() throws {
        let json = #"{"apercusAutres":{"mode":"bureau","ecarter":false,"ecartHorizontal":40,"ecartVertical":20,"#
            + #""zoneLargeur":900,"zoneHauteur":420,"critere":"fenetres","garderPlace":false,"maintien":0.4},"#
            + #""ecartFenetres":30}"#
        let reglages = try JSONDecoder().decode(Reglages.self, from: Data(json.utf8))
        let profil = reglages.apercusAutres
        XCTAssertEqual(profil.mode, .bureau)
        XCTAssertFalse(profil.ecarter)
        XCTAssertFalse(profil.garderPlace)
        XCTAssertEqual(profil.maintien, 0.4, accuracy: 0.001)
        XCTAssertEqual(profil.ecartPastilles, .aucun)
        XCTAssertEqual(profil.ecartApercus, .sousLaSouris)
        XCTAssertTrue(profil.grouperParApp && profil.resterPres && profil.occuperLaPlace, "règles par défaut")
        let relu = try XCTUnwrap(String(data: JSONEncoder().encode(reglages), encoding: .utf8))
        for cle in ["ecartHorizontal", "ecartVertical", "zoneLargeur", "zoneHauteur", "critere", "ecartFenetres"] {
            XCTAssertFalse(relu.contains("\"\(cle)\""), "\(cle) oubliée")
        }
    }
}
