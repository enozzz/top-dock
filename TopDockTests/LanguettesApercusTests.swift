import XCTest
@testable import TopDock

/// Rangée coupée par le bord de l'écran : elle reste sous sa pastille, la souris fait entrer l'aperçu coupé
/// qu'elle survole, et les languettes amènent les autres. Logique pure.
final class ApercusCoupesTests: XCTestCase {
    private let bornes: ClosedRange<CGFloat> = 0 ... 1000
    private let marge: CGFloat = 10

    /// Six miniatures de 300 pt, écartées de 8 pt, depuis `marge`.
    private var rangee: DispositionApercus {
        let cellules = (0 ..< 6).map { CGRect(x: 10 + CGFloat($0) * 308, y: 10, width: 300, height: 200) }
        return DispositionApercus(
            panneau: CGRect(x: 0, y: 0, width: 1868, height: 220),
            cellules: cellules,
            images: cellules
        )
    }

    func testCurseurPresDuBord_laRangeeVaJusquAEntrerEntiere() {
        XCTAssertEqual(rangee.originesPermises(curseur: 998, bornes: bornes).lowerBound, 1000 - 1868)
        XCTAssertEqual(rangee.originesPermises(curseur: 2, bornes: bornes).upperBound, 0)
        XCTAssertEqual(rangee.originesPermises(curseur: 500, bornes: bornes), 500 - 1700 ... 340)
    }

    func testApercuEntier_rienNeBouge() {
        let cases = rangee.casesRangee
        XCTAssertNil(rangee.coteCoupe(cases[0], origine: 0, bornes: bornes, marge: marge))
        XCTAssertEqual(rangee.origineEntiere(cases[0], origine: 0, bornes: bornes, marge: marge), 0)
    }

    func testApercuCoupe_ilGlisseJusteAssez_horsDuFondu() {
        let cases = rangee.casesRangee
        XCTAssertEqual(rangee.coteCoupe(cases[1], origine: -400, bornes: bornes, marge: marge), .gauche)
        let cible = rangee.origineEntiere(cases[1], origine: -400, bornes: bornes, marge: marge)
        XCTAssertEqual(cible + cases[1].minX, BandeApercus.fondu)
        XCTAssertEqual(rangee.coteCoupe(cases[3], origine: 0, bornes: bornes, marge: marge), .droite)
        let aDroite = rangee.origineEntiere(cases[3], origine: 0, bornes: bornes, marge: marge)
        XCTAssertEqual(aDroite + cases[3].maxX, 1000 - BandeApercus.fondu)
    }

    func testPremierEtDernier_vontJusquAuBord() {
        let cases = rangee.casesRangee
        XCTAssertEqual(rangee.origineEntiere(cases[0], origine: -100, bornes: bornes, marge: marge), 0)
        XCTAssertEqual(rangee.origineEntiere(cases[5], origine: -500, bornes: bornes, marge: marge), 1000 - 1868)
    }

    func testApercuPlusLargeQueLEcran_centre_sansVaEtVient() {
        let large = CGRect(x: 10, y: 0, width: 1200, height: 200)
        let disposition = DispositionApercus(panneau: CGRect(x: 0, y: 0, width: 2800, height: 220), cellules: [
            CGRect(x: 10, y: 0, width: 80, height: 200), large.offsetBy(dx: 100, dy: 0),
            CGRect(x: 1400, y: 0, width: 80, height: 200),
        ], images: [])
        let visee = disposition.casesRangee[1]
        let cible = disposition.origineEntiere(visee, origine: 0, bornes: bornes, marge: marge)
        XCTAssertEqual(cible + visee.midX, 500, accuracy: 0.01)
        XCTAssertEqual(disposition.origineEntiere(visee, origine: cible, bornes: bornes, marge: marge), cible)
    }

    func testCaseSuivante_laPlusProcheDuCadre() {
        let cases = rangee.casesRangee
        XCTAssertEqual(rangee.casesCoupees(.gauche, origine: -700, bornes: bornes, marge: marge).first, cases[2])
        XCTAssertEqual(rangee.casesCoupees(.droite, origine: -700, bornes: bornes, marge: marge).first, cases[5])
        XCTAssertEqual(rangee.casesCoupees(.gauche, origine: 0, bornes: bornes, marge: marge), [])
        XCTAssertEqual(rangee.casesCoupees(.droite, origine: 1000 - 1868, bornes: bornes, marge: marge), [])
    }

    func testBureauEnCadre_compteUneSeuleCase() {
        var disposition = rangee
        let cadre = CGRect(x: 10, y: 10, width: 608, height: 200)
        disposition.groupesInclus = [GroupeInclus(
            nom: "Bureau 1",
            rangs: [0, 1],
            cadre: cadre,
            place: cadre,
            superpose: true,
            bureau: 1
        )]
        XCTAssertEqual(disposition.casesRangee.count, 5)
        XCTAssertEqual(disposition.casesRangee.first, cadre)
    }

    func testAncienReglage_languetteAuSurvol_quiRetientLaSouris() throws {
        let lu = try JSONDecoder().decode(ReglagesApercus.self, from: Data("{\"taille\":1.6}".utf8))
        XCTAssertEqual(lu.languette, .survol)
        XCTAssertEqual(lu.forceMur, ReglagesApercus.standard.forceMur)
    }

    /// La languette qui arrêtait la souris tout à fait, ou pas du tout : la force par défaut, ou aucun mur.
    func testAncienReglage_retenirSouris() throws {
        func lire(_ json: String) throws -> CGFloat {
            try JSONDecoder().decode(ReglagesApercus.self, from: Data(json.utf8)).forceMur
        }
        XCTAssertEqual(try lire("{\"retenirSouris\":false}"), 0)
        XCTAssertEqual(try lire("{\"retenirSouris\":true}"), ReglagesApercus.standard.forceMur)
        XCTAssertEqual(try lire("{\"retenirSouris\":false,\"forceMur\":0.8}"), 0.8)
        XCTAssertEqual(try lire("{\"forceMur\":7}"), 1, "borné")
    }
}

/// Dans le panneau : bureaux côte à côte, rangée plus large que l'écran.
@MainActor
final class LanguettesPanneauTests: XCTestCase {
    /// Où la souris a été remise (coordonnées du haut).
    var remises: [CGPoint] = []

    /// Pastille du bureau 2 au bord gauche du cadre visible, trois bureaux dans la rangée ; `mur` : le mur posé dans
    /// le flux des événements (sans lui, la souris est ramenée après coup).
    func monter(
        mur: DoublureMurSouris? = nil,
        _ reglage: (inout Reglages) -> Void = { _ in }
    ) throws -> (MontageApercus, Apercus) {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.index.fenetresParBureau = [
            1: [Fenetre(id: 10, pid: 4, bundle: "app.a")],
            2: [Fenetre(id: 20, pid: 4, bundle: "app.a")],
            3: [Fenetre(id: 30, pid: 4, bundle: "app.a")],
        ]
        mt.regler {
            $0.apercusCourant.mode = .bureau
            $0.apercusAutres.mode = .bureau
            $0.apercusOu = .bureauxDeLEcran
            reglage(&$0)
        }
        mt.barres.rafraichir(force: true)
        try mt.sourisSurLaBarre()
        mt.barres.entrer(identifiant: "A", index: 1)
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: nil)
        let ouverts = try XCTUnwrap(mt.apercus?.ouverts)
        let pastille = try XCTUnwrap(mt.apercus?.pastilleBarre?(ouverts))
        mt.apercus?.fermer()
        mt.barres.ressorts.animationsReduites = true
        var dependances = try XCTUnwrap(mt.barres.dependancesApercus())
        dependances.remettreSouris = { [weak self] in self?.remises.append($0) }
        dependances.murSouris = mur
        dependances.cadreVisible = { _ in CGRect(x: pastille.minX - 20, y: 0, width: 900, height: 1080) }
        mt.barres.brancherApercus(dependances)
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: nil)
        return try (mt, XCTUnwrap(mt.apercus))
    }

    private func cases(_ apercus: Apercus) throws -> [CGRect] {
        try XCTUnwrap(apercus.rangee).casesRangee
    }

    private func survolee(_ apercus: Apercus) throws -> CGRect {
        let bureau = try XCTUnwrap(apercus.ouverts?.contenu.bureau)
        return try XCTUnwrap(XCTUnwrap(apercus.rangee).groupesInclus.first { $0.bureau == bureau }?.cadre)
    }

    /// La souris à l'abscisse `x` de l'écran, sur le panneau.
    private func bouger(_ mt: MontageApercus, _ apercus: Apercus, _ x: CGFloat) {
        mt.ecrans.souris = CGPoint(x: x, y: apercus.panel.corps.midY)
        apercus.panel.vue.languettes.mouvement?()
    }

    func testALOuverture_lApercuResteSousSaPastille_memeCoupe() throws {
        let (_, apercus) = try monter()
        let ouverts = try XCTUnwrap(apercus.ouverts)
        let suivie = try XCTUnwrap(apercus.suiviRangee?.origine(curseur: ouverts.ancre))
        XCTAssertEqual(apercus.origineRangee, suivie, "aucun recalage automatique")
    }

    func testSourisSurLApercuCoupe_ilEntreEntier_unSeulALaFois() throws {
        let (mt, apercus) = try monter()
        let bornes = try XCTUnwrap(apercus.panel.etendue)
        let visee = try survolee(apercus)
        XCTAssertLessThan(apercus.origineRangee + visee.minX, bornes.lowerBound, "coupé à l'ouverture")

        let curseur = bornes.lowerBound + 40
        bouger(mt, apercus, curseur)
        XCTAssertEqual(apercus.origineRangee + visee.minX, bornes.lowerBound + BandeApercus.fondu, accuracy: 0.5)
        // La voisine, coupée à son tour sous une souris presque immobile, ne bouge pas.
        let posee = apercus.origineRangee
        bouger(mt, apercus, curseur + 2)
        XCTAssertEqual(apercus.origineRangee, posee)
    }

    func testDefilement_laSourisQuiBougeNeLeDefaitPas() throws {
        let (mt, apercus) = try monter()
        let bornes = try XCTUnwrap(apercus.panel.etendue)
        let visee = try survolee(apercus)
        // Souris déjà sur l'aperçu coupé, décalé une fois ; le défilement le recoupe sous elle.
        let curseur = bornes.lowerBound + 40
        bouger(mt, apercus, curseur)
        bouger(mt, apercus, curseur + 20)
        apercus.defiler(150)
        let defilee = apercus.origineRangee
        XCTAssertLessThan(defilee + visee.minX, bornes.lowerBound, "coupé par le défilement")
        bouger(mt, apercus, curseur + 21)
        bouger(mt, apercus, curseur + 40)
        XCTAssertEqual(apercus.origineRangee, defilee)
    }

    func testPastillesPlusEcarteesQueLeursCases_laBarreTientLaNouvellePastille() throws {
        let (mt, apercus) = try monter()
        // La même origine pour tous les curseurs : le suivi ne repose plus la rangée.
        let origine = apercus.origineRangee
        let suivi = SuiviRangee(logos: [(centre: origine, rangs: [0])], cellules: [.zero], blocs: [])
        apercus.suiviRangee = suivi
        apercus.origineVisee = try XCTUnwrap(suivi.origine(curseur: 0))
        mt.barres.survolerLogo(identifiant: "A", index: 0, fenetre: nil)
        let suivante = try XCTUnwrap(apercus.ouverts)
        XCTAssertEqual(suivante.contenu.bureau, 1)
        XCTAssertEqual(mt.barres.barres["A"]?.panel.vue.pastilleTenue, 0, "la pastille du bureau 1 descend")
        XCTAssertNotNil(mt.barres.barres["A"]?.panel.vue.calques(du: 1)?.etendue)
        XCTAssertNil(mt.barres.barres["A"]?.panel.vue.calques(du: 2)?.etendue, "celle du bureau 2 remonte")
    }

    func testSourisSurUnApercuEntier_rienNeBouge() throws {
        let (mt, apercus) = try monter()
        let bornes = try XCTUnwrap(apercus.panel.etendue)
        apercus.montrerSuivant(.gauche)
        let posee = apercus.origineRangee
        let entier = try XCTUnwrap(cases(apercus).first {
            posee + $0.minX >= bornes.lowerBound + 10 && posee + $0.maxX <= bornes.upperBound - 10
        })
        bouger(mt, apercus, posee + entier.midX)
        XCTAssertEqual(apercus.origineRangee, posee)
    }

    func testLanguette_unApercuParClic_puisElleDisparait() throws {
        let (_, apercus) = try monter()
        let languettes = apercus.panel.vue.languettes
        let total = try cases(apercus).count
        var clics = 0
        while languettes.gauche.montree, clics <= total {
            let languette = languettes.gauche
            XCTAssertTrue(languettes.cliquer(CGPoint(x: languette.frame.midX, y: languette.frame.midY)))
            clics += 1
        }
        XCTAssertLessThanOrEqual(clics, total, "elle finit par disparaître")
        XCTAssertGreaterThan(clics, 0)
        XCTAssertTrue(languettes.droite.montree, "celle d'en face prend le relais")
        let premier = try XCTUnwrap(cases(apercus).first)
        let bornes = try XCTUnwrap(apercus.panel.etendue)
        XCTAssertEqual(apercus.origineRangee, bornes.lowerBound, accuracy: 0.5, "sans interstice au bord")
        XCTAssertLessThanOrEqual(premier.minX, 20)
    }

    func testLanguette_laMiniatureDessousNestPasSurvolee() throws {
        let (_, apercus) = try monter()
        let languette = try XCTUnwrap(apercus.panel.vue.languettes.visibles.first)
        XCTAssertNil(apercus.panel.vue.rang(a: CGPoint(x: languette.frame.midX, y: languette.frame.midY)))
    }

    func testLanguetteAuSurvol_lesApercusEntrentUnAUn_tantQueLaSourisReste() async throws {
        let (_, apercus) = try monter()
        apercus.delais.languette = .milliseconds(1)
        apercus.delais.repetitionLanguette = .milliseconds(1)
        let languettes = apercus.panel.vue.languettes
        let depart = apercus.origineRangee
        let point = CGPoint(x: languettes.gauche.frame.midX, y: languettes.gauche.frame.midY)
        languettes.survoler(point)
        for _ in 0 ..< 200 where apercus.tacheLanguette != nil {
            try await Task.sleep(for: .milliseconds(5))
            apercus.panel.vue.suivre(point: point)
        }
        XCTAssertGreaterThan(apercus.origineRangee, depart)
        XCTAssertFalse(languettes.gauche.montree, "jusqu'au dernier")
    }

    func testLanguetteAuClic_leSurvolNeFaitRien() throws {
        let (_, apercus) = try monter { $0.apercusAutres.languette = .clic
            $0.apercusCourant.languette = .clic
        }
        let languettes = apercus.panel.vue.languettes
        let languette = try XCTUnwrap(languettes.visibles.first)
        languettes.survoler(CGPoint(x: languette.frame.midX, y: languette.frame.midY))
        XCTAssertNil(apercus.tacheLanguette)
    }

    func testLanguette_pleineHauteur() throws {
        let (_, apercus) = try monter()
        let vue = apercus.panel.vue
        let languette = vue.languettes.gauche
        XCTAssertEqual(languette.frame.height, vue.bounds.height)
        XCTAssertEqual(vue.languettes.cote(a: CGPoint(x: 1, y: 3)), .gauche, "tout en bas aussi")
    }

    func testSourisPousseeAuBord_retenueSurLaLanguette_panneauOuvert() throws {
        let (mt, apercus) = try monter()
        let vue = apercus.panel.vue
        let corps = apercus.panel.corps
        vue.entrer(point: CGPoint(x: 100, y: 40))
        mt.ecrans.souris = CGPoint(x: corps.minX - 30, y: corps.midY)
        vue.sortir()
        XCTAssertTrue(vue.sourisDedans, "pas de sortie : elle est retenue")
        apercus.buterSouris()
        XCTAssertEqual(remises.map(\.x), [corps.minX + 1])
        XCTAssertEqual(vue.languettes.survolee, .gauche, "elle agit comme sur la languette")
        // Au-dessus du panneau, elle passe.
        mt.ecrans.souris = CGPoint(x: corps.minX - 30, y: corps.maxY + 40)
        apercus.buterSouris()
        XCTAssertEqual(remises.count, 1)
    }

    func testDerniereLanguetteDisparue_laSourisResteRetenue_jusquACeQuElleRevienne() throws {
        let (mt, apercus) = try monter()
        let vue = apercus.panel.vue
        let languettes = vue.languettes
        let surLaLanguette = CGPoint(x: 5, y: 40)
        mt.ecrans.souris = CGPoint(x: apercus.panel.corps.minX + 5, y: apercus.panel.corps.midY)
        vue.entrer(point: surLaLanguette)
        XCTAssertEqual(languettes.survolee, .gauche)
        while apercus.montrerSuivant(.gauche) {}
        vue.suivre(point: surLaLanguette)
        XCTAssertFalse(languettes.gauche.montree)
        XCTAssertEqual(languettes.retenue, .gauche)

        let corps = apercus.panel.corps
        mt.ecrans.souris = CGPoint(x: corps.minX - 30, y: corps.midY)
        apercus.buterSouris()
        XCTAssertEqual(remises.map(\.x), [corps.minX + 1], "poussée au-delà, elle revient")

        mt.ecrans.souris = CGPoint(x: corps.minX + 200, y: corps.midY)
        vue.suivre(point: CGPoint(x: 200, y: 40))
        XCTAssertNil(languettes.retenue, "revenue sur les aperçus, elle est libre")
        mt.ecrans.souris = CGPoint(x: corps.minX - 30, y: corps.midY)
        apercus.buterSouris()
        XCTAssertEqual(remises.count, 1)
    }

    func testLaSourisArriveDAilleurs_elleNestPasAttiree() throws {
        let (mt, apercus) = try monter()
        let corps = apercus.panel.corps
        mt.ecrans.souris = CGPoint(x: corps.minX - 30, y: corps.midY)
        apercus.buterSouris()
        XCTAssertEqual(remises, [])
    }

    func testLaSourisPart_laLanguetteSArrete() throws {
        let (_, apercus) = try monter()
        let languettes = apercus.panel.vue.languettes
        let languette = try XCTUnwrap(languettes.visibles.first)
        languettes.survoler(CGPoint(x: languette.frame.midX, y: languette.frame.midY))
        XCTAssertNotNil(apercus.tacheLanguette)
        languettes.survoler(nil)
        XCTAssertNil(apercus.tacheLanguette)
    }
}
