import XCTest
@testable import TopDock

/// Quels bureaux en miniature écartent leurs fenêtres : la souris sur la barre (aucun, celui de la pastille,
/// qui la suit d'une pastille à l'autre, ou tous), puis sur les aperçus (celui sous la souris, le dernier
/// survolé le restant entre deux, ou tous) ; choix ramenés à ce que montrent les aperçus ; ancien
/// « Toujours » relu.
@MainActor
final class EcartPastillesTests: XCTestCase {
    /// Montage ouvert et ses deux bureaux côte à côte.
    private struct Ouverts {
        let mt: MontageApercus
        let vue: ApercusVue
        let case2: GroupeInclus
        let case3: GroupeInclus
    }

    /// Bureaux de A côte à côte (2 : 10, 11 et 12 qui se recouvrent ; 3 : 30), ouverts depuis le logo 10 de
    /// la pastille du bureau 2.
    private func coteACote(_ reglage: @escaping (inout ReglagesApercus) -> Void) throws -> Ouverts {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        let surA: [CGWindowID: DescriptionFenetre] = [
            12: Fabrique.description(12, pid: 2, cadre: CGRect(x: 50300, y: 250, width: 900, height: 600)),
            30: Fabrique.description(30, pid: 1, cadre: CGRect(x: 50500, y: 300, width: 800, height: 600)),
        ]
        mt.fenetres.descriptions = mt.fenetres.descriptions.map { surA[$0.id] ?? $0 }
        mt.regler {
            $0.apercusOu = .bureauxDeLEcran
            for chemin in [\Reglages.apercusCourant, \Reglages.apercusAutres] {
                $0[keyPath: chemin].mode = .bureau
                reglage(&$0[keyPath: chemin])
            }
        }
        try mt.survolerLogo(10)
        let vue = try XCTUnwrap(mt.apercus?.panel.vue)
        let cases = try XCTUnwrap(vue.disposition?.groupesInclus)
        return try Ouverts(
            mt: mt,
            vue: vue,
            case2: XCTUnwrap(cases.first { $0.bureau == 2 }),
            case3: XCTUnwrap(cases.first { $0.bureau == 3 })
        )
    }

    private func milieu(_ cadre: CGRect) -> NSPoint {
        NSPoint(x: cadre.midX, y: cadre.midY)
    }

    // MARK: Côte à côte

    /// Images des fenêtres d'une case.
    private func images(_ vue: ApercusVue, _ inclus: GroupeInclus) throws -> [CGRect] {
        let disposition = try XCTUnwrap(vue.disposition)
        return inclus.rangs.map { disposition.images[$0] }.filter { $0.width >= 1 }
    }

    func testSonBureauDesLaPastille_suitLaPastille_puisLaSourisSurLesApercus() throws {
        let ouverts = try coteACote { $0.ecartPastilles = .sonBureau }
        let (mt, vue, case2, case3) = (ouverts.mt, ouverts.vue, ouverts.case2, ouverts.case3)
        XCTAssertEqual(Set(vue.casesEcartees.keys), [2], "le bureau de la pastille, la souris sur la barre")
        XCTAssertFalse(try DeploiementApercus.seRecouvrent(images(vue, case2)))
        let ecarte2 = try images(vue, case2)
        let repos3 = try images(vue, case3)
        // Une autre pastille : la rangée glisse sans se rouvrir, son bureau s'écarte, l'autre se referme.
        mt.barres.survolerLogo(identifiant: "A", index: 2, fenetre: nil)
        XCTAssertTrue(vue === mt.apercus?.panel.vue)
        XCTAssertEqual(mt.apercus?.ouverts?.contenu.bureau, 3)
        XCTAssertEqual(Set(vue.casesEcartees.keys), [3])
        XCTAssertTrue(try DeploiementApercus.seRecouvrent(images(vue, case2)), "le bureau 2 tel quel")
        // Sur les aperçus : le bureau sous la souris ; entre deux, le dernier survolé le reste.
        try mt.sourisSurLePanneau()
        vue.entrer(point: milieu(case2.cadre))
        XCTAssertEqual(Set(vue.casesEcartees.keys), [2])
        XCTAssertEqual(try images(vue, case2), ecarte2, "le même écart, sans fenêtre gardée dès la pastille")
        XCTAssertEqual(try images(vue, case3), repos3)
        vue.suivre(point: NSPoint(x: (case2.cadre.maxX + case3.cadre.minX) / 2, y: case2.cadre.midY))
        XCTAssertEqual(Set(vue.casesEcartees.keys), [2], "entre deux bureaux")
        // La souris part : le dernier survolé le reste jusqu'à son retour sur la barre, puis le bureau de la
        // pastille.
        mt.sourisAilleurs()
        vue.sortir()
        XCTAssertEqual(Set(vue.casesEcartees.keys), [2], "rien ne bouge avant la barre")
        let apercus = try XCTUnwrap(mt.apercus)
        try apercus.suivreCurseur(XCTUnwrap(apercus.ouverts?.ancre))
        XCTAssertEqual(Set(vue.casesEcartees.keys), [3])
    }

    func testSonBureauDesLaPastille_remonteeVersUneAutrePastille_leBureauRegardeNeSeRefermePas() throws {
        let ouverts = try coteACote { $0.ecartPastilles = .sonBureau }
        let (mt, vue, case3) = (ouverts.mt, ouverts.vue, ouverts.case3)
        try mt.sourisSurLePanneau()
        vue.entrer(point: milieu(case3.cadre))
        XCTAssertEqual(Set(vue.casesEcartees.keys), [3])
        let ecarte3 = try images(vue, case3)
        var deplacements = 0
        let suite = vue.imagesDeplacees
        vue.imagesDeplacees = {
            deplacements += 1
            suite?()
        }
        // Remontée vers la pastille du bureau regardé : il ne se referme pas en route, ni ne se rouvre à
        // l'arrivée.
        mt.sourisAilleurs()
        vue.sortir()
        try mt.sourisSurLaBarre()
        mt.barres.survolerLogo(identifiant: "A", index: 2, fenetre: nil)
        XCTAssertEqual(mt.apercus?.ouverts?.contenu.bureau, 3)
        XCTAssertEqual(Set(vue.casesEcartees.keys), [3])
        XCTAssertEqual(try images(vue, case3), ecarte3)
        XCTAssertEqual(deplacements, 0, "ni refermé ni rouvert")
    }

    /// Une fenêtre fermée garde sa miniature estompée : passer à la pastille voisine, qui met son bureau parmi ceux
    /// d'ailleurs, ne la rend pas de nouveau active.
    func testFenetreFermee_uneAutrePastilleSurvolee_resteEstompeeEtInactive() throws {
        let ouverts = try coteACote { _ in }
        let (mt, vue) = (ouverts.mt, ouverts.vue)
        let apercus = try XCTUnwrap(mt.apercus)
        let rang = try XCTUnwrap(apercus.fenetres.firstIndex { $0.id == 12 })
        try mt.sourisSurLaBarre()
        mt.index.fenetresParBureau[2]?.removeAll { $0.id == 12 }
        mt.barres.rafraichir(deFond: true)
        XCTAssertEqual(vue.miniaturesEstompees, [rang])
        mt.barres.survolerLogo(identifiant: "A", index: 2, fenetre: nil)
        XCTAssertEqual(apercus.ouverts?.contenu.bureau, 3, "la rangée suit la souris")
        XCTAssertTrue(apercus.fenetres.contains { $0.id == 12 }, "sans se rouvrir")
        mt.barres.rafraichir(deFond: true)
        XCTAssertEqual(vue.miniaturesEstompees, [rang])
        XCTAssertTrue(apercus.disparue(rang), "un clic sur elle ne fait rien")
    }

    func testReglagesParDefaut_entreDeuxBureaux_leDernierSurvoleLeReste() throws {
        let ouverts = try coteACote { _ in }
        let (mt, vue, case2, case3) = (ouverts.mt, ouverts.vue, ouverts.case2, ouverts.case3)
        XCTAssertTrue(vue.casesEcartees.isEmpty)
        try mt.sourisSurLePanneau()
        vue.entrer(point: milieu(case3.cadre))
        XCTAssertEqual(Set(vue.casesEcartees.keys), [3])
        vue.suivre(point: NSPoint(x: (case2.cadre.maxX + case3.cadre.minX) / 2, y: case2.cadre.midY))
        XCTAssertEqual(Set(vue.casesEcartees.keys), [3], "entre deux bureaux")
        vue.ecarterCase(sous: nil)
        XCTAssertEqual(Set(vue.casesEcartees.keys), [3], "sur une languette, aucun bureau sous la souris")
        mt.sourisAilleurs()
        vue.sortir()
        let apercus = try XCTUnwrap(mt.apercus)
        try apercus.suivreCurseur(XCTUnwrap(apercus.ouverts?.ancre))
        XCTAssertTrue(vue.casesEcartees.isEmpty, "de retour sur la barre")
    }

    func testPanneauRefaitSousLaSouris_entreDeuxBureaux_leDernierSurvoleLeReste() throws {
        let ouverts = try coteACote { $0.ecartPastilles = .sonBureau }
        let (mt, vue, case2, case3) = (ouverts.mt, ouverts.vue, ouverts.case2, ouverts.case3)
        try mt.sourisSurLePanneau()
        vue.entrer(point: milieu(case3.cadre))
        let entreDeux = NSPoint(x: (case2.cadre.maxX + case3.cadre.minX) / 2, y: case2.cadre.midY)
        vue.suivre(point: entreDeux)
        let surEcran = vue.cadreEcran(CGRect(origin: entreDeux, size: .zero)).origin
        mt.ecrans.souris = surEcran
        let apercus = try XCTUnwrap(mt.apercus)
        try apercus.elargir(XCTUnwrap(apercus.ouverts))
        XCTAssertEqual(Set(vue.casesEcartees.keys), [3], "pas celui de la pastille à sa place")
    }

    func testSansEcart_rienNeSEcarteDesLaPastille() throws {
        let ouverts = try coteACote {
            $0.ecarter = false
            $0.ecartPastilles = .sonBureau
        }
        XCTAssertTrue(ouverts.vue.casesEcartees.isEmpty)
        try ouverts.mt.sourisSurLePanneau()
        ouverts.vue.entrer(point: milieu(ouverts.case2.cadre))
        XCTAssertTrue(ouverts.vue.casesEcartees.isEmpty)
    }

    func testTousSurLesApercus_laRangeeGlisse_chaqueBureauGardeSonEcart() throws {
        let ouverts = try coteACote { $0.ecartApercus = .tous }
        let (mt, vue) = (ouverts.mt, ouverts.vue)
        try mt.sourisSurLePanneau()
        vue.entrer(point: milieu(ouverts.case2.cadre))
        let inclus = try XCTUnwrap(vue.disposition?.groupesInclus.filter { $0.bureau != nil })
        XCTAssertEqual(vue.casesEcartees.count, inclus.count)
        let ecartes = try XCTUnwrap(vue.disposition).images
        // La rangée glisse de 30 pt (disposition sans écart, comme la pose de la bande) : chaque bureau garde
        // son écart.
        var glissee = try XCTUnwrap(vue.disposition)
        for origines in vue.casesEcartees.values {
            for (rang, image) in origines {
                glissee.images[rang] = image
            }
        }
        glissee.images = glissee.images.map { $0.offsetBy(dx: -30, dy: 0) }
        glissee.cellules = glissee.images
        vue.poserBande(glissee)
        let apres = try XCTUnwrap(vue.disposition).images
        for groupe in inclus {
            let cadre = groupe.cadre.offsetBy(dx: -30, dy: 0)
            for rang in groupe.rangs where ecartes[rang].width >= 1 {
                XCTAssertEqual(apres[rang], ecartes[rang].offsetBy(dx: -30, dy: 0), "bureau \(groupe.bureau ?? 0)")
                XCTAssertTrue(cadre.insetBy(dx: -1, dy: -1).contains(apres[rang]), "dans son cadre")
            }
            XCTAssertFalse(DeploiementApercus.seRecouvrent(groupe.rangs.map { apres[$0] }.filter { $0.width >= 1 }))
        }
    }

    // MARK: Préférences à part

    /// Bureau courant réglé sur `courant`, autres bureaux sur `autres` ; bureaux vides compris, pour que le
    /// bureau courant (1, vide) ait sa case ; aperçus ouverts sur la pastille du bureau courant.
    private func distincts(
        courant: ReglagesApercus.EcartPastilles,
        autres: ReglagesApercus.EcartPastilles
    ) throws -> (mt: MontageApercus, vue: ApercusVue) {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.regler {
            $0.apercusDistincts = true
            $0.apercusOu = .bureauxDeLEcran
            for chemin in [\Reglages.apercusCourant, \Reglages.apercusAutres] {
                $0[keyPath: chemin].mode = .bureau
                $0[keyPath: chemin].bureauxVides = true
            }
            $0.apercusCourant.ecartPastilles = courant
            $0.apercusAutres.ecartPastilles = autres
        }
        try mt.sourisSurLaBarre()
        mt.barres.entrer(identifiant: "A", index: 0)
        mt.barres.survolerLogo(identifiant: "A", index: 0, fenetre: nil)
        XCTAssertEqual(mt.apercus?.ouverts?.contenu.bureau, 1)
        return try (mt, XCTUnwrap(mt.apercus?.panel.vue))
    }

    func testPreferencesAPart_laRangeeGlisse_avecLesReglagesDeChaqueBureau() throws {
        let (mt, vue) = try distincts(courant: .aucun, autres: .sonBureau)
        XCTAssertTrue(vue.casesEcartees.isEmpty, "bureau courant : aucun dès la pastille")
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: nil)
        XCTAssertEqual(mt.apercus?.ouverts?.contenu.bureau, 2, "la rangée glisse")
        XCTAssertEqual(Set(vue.casesEcartees.keys), [2], "autres bureaux : le sien dès la pastille")
        mt.barres.survolerLogo(identifiant: "A", index: 0, fenetre: nil)
        XCTAssertEqual(mt.apercus?.ouverts?.contenu.bureau, 1)
        XCTAssertTrue(vue.casesEcartees.isEmpty)
    }

    func testPreferencesAPart_tousDesLaPastilleDUnCote_lesApercusSeRouvrent() throws {
        let (mt, vue) = try distincts(courant: .aucun, autres: .tous)
        XCTAssertFalse(vue.optionsEcart.toujours)
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: nil)
        XCTAssertEqual(mt.apercus?.ouverts?.contenu.bureau, 1, "pas de glissement : tous écartés dans la disposition")
        mt.attendre(self, "aperçus rouverts") { mt.apercus?.ouverts?.contenu.bureau == 2 }
        XCTAssertTrue(vue.optionsEcart.toujours)
    }

    func testTousSurLesApercus_aucunSurLaBarre() throws {
        let ouverts = try coteACote { $0.ecartApercus = .tous }
        let (mt, vue, case2) = (ouverts.mt, ouverts.vue, ouverts.case2)
        let ouverture = try XCTUnwrap(vue.disposition)
        XCTAssertTrue(vue.casesEcartees.isEmpty, "rien d'écarté sur la barre")
        let rang10 = try XCTUnwrap(mt.apercus?.fenetres.firstIndex { $0.id == 10 })
        try mt.sourisSurLePanneau()
        vue.entrer(point: milieu(case2.cadre))
        let cases = Set(ouverture.groupesInclus.compactMap(\.bureau))
        XCTAssertEqual(Set(vue.casesEcartees.keys), cases, "tous les bureaux")
        for inclus in ouverture.groupesInclus {
            XCTAssertFalse(try DeploiementApercus.seRecouvrent(images(vue, inclus)), "bureau \(inclus.bureau ?? 0)")
        }
        let apres = try XCTUnwrap(vue.disposition?.images[rang10])
        XCTAssertEqual(apres.midX, ouverture.images[rang10].midX, accuracy: 1, "10, visée, garde sa place")
        vue.suivre(point: NSPoint(x: 1, y: 1))
        XCTAssertEqual(Set(vue.casesEcartees.keys), cases, "partout sur les aperçus")
        mt.sourisAilleurs()
        vue.sortir()
        XCTAssertEqual(Set(vue.casesEcartees.keys), cases, "jusqu'au retour sur la barre")
        let apercus = try XCTUnwrap(mt.apercus)
        try apercus.suivreCurseur(XCTUnwrap(apercus.ouverts?.ancre))
        XCTAssertTrue(vue.casesEcartees.isEmpty)
        XCTAssertEqual(vue.disposition?.images, ouverture.images, "chacune à sa place")
    }

    func testSonBureauDesLaPastille_tousSurLesApercus_leSienNeBougePas() throws {
        let ouverts = try coteACote {
            $0.ecartPastilles = .sonBureau
            $0.ecartApercus = .tous
        }
        let (mt, vue, case2) = (ouverts.mt, ouverts.vue, ouverts.case2)
        let ecarte2 = try images(vue, case2)
        try mt.sourisSurLePanneau()
        vue.entrer(point: milieu(case2.cadre))
        XCTAssertEqual(vue.casesEcartees.count, vue.disposition?.groupesInclus.count(where: { $0.bureau != nil }))
        XCTAssertEqual(try images(vue, case2), ecarte2, "déjà écarté : rien ne bouge")
    }
}

/// Choix de l'écart ramenés à ce que montrent les aperçus, et ancien « Toujours » relu.
final class EcartPastillesReglagesTests: XCTestCase {
    func testEcartDesLaPastille_rameneACeQueMontrentLesApercus() {
        var profil = ReglagesApercus()
        profil.mode = .bureau
        profil.ecartPastilles = .tous
        XCTAssertEqual(profil.ecartPastillesEffectif, .sonBureau, "un bureau seul : le sien")
        profil.ou = .bureauxDeLEcran
        XCTAssertEqual(profil.ecartPastillesEffectif, .tous, "côte à côte")
        profil.ecartPastilles = .sonBureau
        XCTAssertEqual(profil.ecartPastillesEffectif, .sonBureau)
        profil.mode = .fenetres
        profil.ailleurs = .bureau
        XCTAssertEqual(profil.ecartPastillesEffectif, .aucun, "les fenêtres de l'icône : pas son bureau en miniature")
        XCTAssertTrue(profil.gardeLaVisee, "comme sans écart dès la pastille")
        profil.ecartPastilles = .tous
        XCTAssertEqual(profil.ecartPastillesEffectif, .tous, "les autres bureaux côte à côte")
        profil.ailleurs = .fenetres
        XCTAssertEqual(profil.ecartPastillesEffectif, .aucun, "aucun bureau en miniature")
        profil.ecartPastilles = .sonBureau
        XCTAssertEqual(profil.ecartPastillesEffectif, .aucun)
    }

    func testAncienMomentDeLEcart_toujours_devientTousDesLaPastille() throws {
        let lire = { (json: String) in try JSONDecoder().decode(ReglagesApercus.self, from: Data(json.utf8)) }
        let toujours = try lire(#"{"mode":"bureau","momentEcart":"toujours"}"#)
        XCTAssertEqual(toujours.ecartPastilles, .tous)
        XCTAssertEqual(toujours.ecartApercus, .sousLaSouris)
        XCTAssertEqual(try lire(#"{"momentEcart":"survol"}"#).ecartPastilles, .aucun)
        XCTAssertEqual(
            try lire(#"{"momentEcart":"toujours","ecartPastilles":"sonBureau"}"#).ecartPastilles,
            .sonBureau,
            "la nouvelle clé l'emporte"
        )
        XCTAssertEqual(try lire(#"{"momentEcart":"inconnu"}"#).ecartPastilles, .aucun)
        XCTAssertEqual(try lire(#"{"momentEcart":1}"#).ecartPastilles, .aucun)
        XCTAssertEqual(
            try lire(#"{"momentEcart":"toujours","ecartPastilles":"inconnu"}"#).ecartPastilles,
            .tous,
            "nouvelle clé illisible : l'ancienne"
        )
        XCTAssertEqual(try lire(#"{"ecartApercus":"x"}"#).ecartApercus, .sousLaSouris)
        let relu = try XCTUnwrap(String(data: JSONEncoder().encode(toujours), encoding: .utf8))
        XCTAssertFalse(relu.contains("\"momentEcart\""), "ancienne clé oubliée")
    }
}
