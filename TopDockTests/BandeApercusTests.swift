import XCTest
@testable import TopDock

/// Rangée posée à l'écran et découpée par ses bords, suivi du curseur, amorti. Logique pure.
final class BandeApercusTests: XCTestCase {
    private let bornes: ClosedRange<CGFloat> = 8 ... 1192

    private func rangee(_ nombre: Int) -> DispositionApercus {
        DispositionApercus.disposerBande(proportions: Array(repeating: 1.6, count: nombre), haut: 870)
    }

    func testRangeeEntiere_uneSeuleLigne_plusLargeQueLEcran() {
        let entiere = rangee(20)
        XCTAssertGreaterThan(entiere.panneau.width, bornes.upperBound - bornes.lowerBound)
        XCTAssertEqual(Set(entiere.cellules.map(\.minY)).count, 1)
        XCTAssertNil(entiere.bande, "découpée seulement une fois posée")
    }

    func testDecoupee_lePanneauEstCeQuiResteALEcran() throws {
        let entiere = rangee(20)
        let posee = entiere.decoupee(origine: 500, bornes: bornes, marge: 10)
        XCTAssertEqual(posee.panneau.minX, 500, "le bord gauche de la rangée")
        XCTAssertEqual(posee.panneau.maxX, 1192, "le bord de l'écran coupe la droite")
        let bande = try XCTUnwrap(posee.bande)
        XCTAssertFalse(bande.resteAGauche)
        XCTAssertTrue(bande.resteADroite)
        XCTAssertEqual(posee.cellules[0], entiere.cellules[0], "repère du panneau")

        let aGauche = entiere.decoupee(origine: -600, bornes: bornes, marge: 10)
        XCTAssertEqual(aGauche.panneau.minX, 8)
        XCTAssertEqual(aGauche.panneau.maxX, 1192)
        XCTAssertTrue(try XCTUnwrap(aGauche.bande).resteAGauche)
        XCTAssertTrue(try XCTUnwrap(aGauche.bande).resteADroite)
        XCTAssertFalse(aGauche.visibles.contains(0), "les premières sortent du cadre")
    }

    func testDecoupee_chaqueMiniatureGardeSaPlaceALEcran() {
        let entiere = rangee(20)
        for origine: CGFloat in [-900, -600, 8, 500] {
            let posee = entiere.decoupee(origine: origine, bornes: bornes, marge: 10)
            for rang in [0, 7, 19] {
                XCTAssertEqual(
                    posee.panneau.minX + posee.cellules[rang].midX,
                    origine + entiere.cellules[rang].midX,
                    accuracy: 0.01
                )
            }
        }
    }

    func testRangeeQuiTient_pasDeBande() {
        let entiere = rangee(3)
        let posee = entiere.decoupee(origine: 300, bornes: bornes, marge: 10)
        XCTAssertNil(posee.bande)
        XCTAssertEqual(posee.panneau.width, entiere.panneau.width)
        XCTAssertEqual(posee.visibles, [0, 1, 2])
    }

    // MARK: - Suivi du curseur

    /// Quatre miniatures de 200 pt ; quatre logos espacés de 30 pt.
    private let cellules = (0 ..< 4).map { CGRect(x: 10 + CGFloat($0) * 208, y: 10, width: 200, height: 140) }

    private func suivi(blocs: [(rangs: Set<Int>, centre: CGFloat)] = []) -> SuiviRangee {
        let logos = (0 ..< 4).map { (centre: 600 + CGFloat($0) * 30, rangs: [$0]) }
        return SuiviRangee(logos: logos, cellules: cellules, blocs: blocs)
    }

    func testLaMiniatureSousSonLogo_quelQueSoitLeBordDeLEcran() throws {
        let suivi = suivi()
        for rang in 0 ..< 4 {
            let logo = 600 + CGFloat(rang) * 30
            let origine = try XCTUnwrap(suivi.origine(curseur: logo))
            XCTAssertEqual(origine + cellules[rang].midX, logo, accuracy: 0.01)
        }
    }

    func testEntreDeuxLogos_laRangeeInterpole_sansReculer() throws {
        let suivi = suivi()
        var precedente = CGFloat.infinity
        for curseur in stride(from: CGFloat(590), through: 700, by: 2) {
            let origine = try XCTUnwrap(suivi.origine(curseur: curseur))
            XCTAssertLessThanOrEqual(origine, precedente + 0.001, "pas de pas en arrière en glissant à droite")
            precedente = origine
        }
        let debut = try XCTUnwrap(suivi.origine(curseur: 600))
        let fin = try XCTUnwrap(suivi.origine(curseur: 630))
        let milieu = try XCTUnwrap(suivi.origine(curseur: 615))
        XCTAssertEqual(milieu, (debut + fin) / 2, accuracy: 0.01, "progressive, pas par à-coups")
    }

    func testAvantLePremierLogoEtApresLeDernier_laRangeeNeBougePlus() {
        let suivi = suivi()
        XCTAssertEqual(suivi.origine(curseur: 300), suivi.origine(curseur: 600))
        XCTAssertEqual(suivi.origine(curseur: 2000), suivi.origine(curseur: 690))
    }

    func testGroupeEnUnCadre_unSeulBloc_rienNeBougeSurSesLogos() throws {
        // Les logos 1 et 2 forment un groupe superposé, sa case centrée à 400 dans la rangée.
        let suivi = suivi(blocs: [(rangs: [1, 2], centre: 400)])
        let surLUn = try XCTUnwrap(suivi.origine(curseur: 630))
        let surLAutre = try XCTUnwrap(suivi.origine(curseur: 660))
        XCTAssertEqual(surLUn, surLAutre, accuracy: 0.01, "d'un logo du groupe à l'autre : rien")
        XCTAssertEqual(surLUn + 400, 645, accuracy: 0.01, "le centre de la case sous le centre de ses logos")
    }

    func testLogosInverses_laRangeeNeReculeToujoursPas() throws {
        // Miniatures plus serrées que les logos : l'écart des logos l'emporte.
        let serrees = (0 ..< 3).map { CGRect(x: CGFloat($0) * 10, y: 0, width: 10, height: 10) }
        let suivi = SuiviRangee(
            logos: (0 ..< 3).map { (centre: 600 + CGFloat($0) * 30, rangs: [$0]) },
            cellules: serrees,
            blocs: []
        )
        XCTAssertGreaterThanOrEqual(
            try XCTUnwrap(suivi.origine(curseur: 600)),
            try XCTUnwrap(suivi.origine(curseur: 660)) - 0.001
        )
    }

    // MARK: - Bureaux côte à côte

    /// Cases de 540 pt, 8 pt entre elles, sous des pastilles de `largeurs` séparées de `ecart`.
    private func cases(largeurs: [CGFloat], ecart: CGFloat = 6) -> [SuiviRangee.CaseBureau] {
        var gauche: CGFloat = 500
        return largeurs.enumerated().map { rang, largeur in
            defer { gauche += largeur + ecart }
            let debut = 10 + CGFloat(rang) * 548
            return .init(pastille: gauche ... gauche + largeur, cadre: debut ... debut + 540)
        }
    }

    private func suivi(_ cases: [SuiviRangee.CaseBureau]) -> SuiviRangee {
        SuiviRangee(logos: [], cellules: [], blocs: [], cases: cases)
    }

    func testBureauxCoteACote_auBordDUneGrandePastille_saCaseResteSousLeCurseur() throws {
        // Grande pastille entre deux petites : ses icônes du bord ne montrent pas le bureau voisin.
        let bureaux = cases(largeurs: [40, 170, 40])
        let suivi = suivi(bureaux)
        for bureau in bureaux {
            let debut = bureau.pastille.lowerBound
            for curseur in stride(from: debut + 1, to: bureau.pastille.upperBound, by: 2) {
                let dansLaRangee = try curseur - XCTUnwrap(suivi.origine(curseur: curseur))
                XCTAssertTrue(bureau.cadre.contains(dansLaRangee), "curseur \(curseur) : \(dansLaRangee)")
            }
        }
    }

    func testBureauxCoteACote_auCentreDeLaPastille_leCentreDeLaCase() throws {
        let bureaux = cases(largeurs: [40, 170, 90])
        let suivi = suivi(bureaux)
        for bureau in bureaux {
            let centre = (bureau.pastille.lowerBound + bureau.pastille.upperBound) / 2
            let origine = try XCTUnwrap(suivi.origine(curseur: centre))
            XCTAssertEqual(origine + (bureau.cadre.lowerBound + bureau.cadre.upperBound) / 2, centre, accuracy: 0.01)
        }
    }

    func testBureauxCoteACote_pastillesTresEcartees_rienNeSeReporteSurLesSuivantes() throws {
        // 60 pt entre les pastilles (autre écran), 8 pt entre les cases.
        let bureaux = cases(largeurs: [100, 100, 100], ecart: 60)
        let suivi = suivi(bureaux)
        let derniere = bureaux[2]
        let centre = (derniere.pastille.lowerBound + derniere.pastille.upperBound) / 2
        let origine = try XCTUnwrap(suivi.origine(curseur: centre))
        XCTAssertEqual(origine + (derniere.cadre.lowerBound + derniere.cadre.upperBound) / 2, centre, accuracy: 0.01)
        var precedente = CGFloat.infinity
        for curseur in stride(from: CGFloat(490), through: 900, by: 2) {
            let position = try XCTUnwrap(suivi.origine(curseur: curseur))
            XCTAssertLessThanOrEqual(position, precedente + 0.001, "la rangée ne recule pas")
            precedente = position
        }
    }

    func testBureauxCoteACote_casesDansUnAutreOrdre_laPastilleGardeTouteSaCase() throws {
        // Autre écran à gauche dans la rangée, à droite dans la barre.
        let ici = SuiviRangee.CaseBureau(pastille: 500 ... 540, cadre: 548 ... 1088)
        let ailleurs = SuiviRangee.CaseBureau(pastille: 546 ... 586, cadre: 0 ... 540)
        let origine = try XCTUnwrap(suivi([ici, ailleurs]).origine(curseur: 500))
        XCTAssertEqual(origine + 548, 500, accuracy: 0.01, "bord gauche de la pastille sur celui de sa case")
    }

    func testAmorti_serapproche_sansDepasser_etArrive() {
        let etape = SuiviRangee.amorti(de: 0, vers: 100, duree: 1.0 / 60)
        XCTAssertGreaterThan(etape, 0)
        XCTAssertLessThan(etape, 100)
        XCTAssertEqual(
            SuiviRangee.amorti(de: 99.8, vers: 100, duree: 1.0 / 60),
            100,
            "arrivée : l'horloge peut s'arrêter"
        )
        var position: CGFloat = 0
        for _ in 0 ..< 120 {
            position = SuiviRangee.amorti(de: position, vers: 100, duree: 1.0 / 60)
        }
        XCTAssertEqual(position, 100)
    }
}

/// Bande des miniatures dans le panneau : seulement les captures dans le cadre, défilement à la molette,
/// icônes posées qui suivent.
@MainActor
final class BandeApercusPanneauTests: XCTestCase {
    private func monter() throws -> MontageApercus {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        let ids = (100 ..< 120).map { CGWindowID($0) }
        mt.index.fenetresParBureau[2] = ids.map { Fenetre(id: $0, pid: 1, bundle: "app") }
        mt.fenetres.descriptions = ids.map { Fabrique.description($0, pid: 1) }
        if let image = CaptureurFactice.image() {
            mt.captureur.images = Dictionary(uniqueKeysWithValues: ids.map { ($0, image) })
        }
        mt.barres.rafraichir(force: true)
        try mt.survolerLogo(100)
        return mt
    }

    func testTropDeFenetres_toutesSurLaBande_capturesDuCadreSeulement() throws {
        let mt = try monter()
        let apercus = try XCTUnwrap(mt.apercus)
        XCTAssertEqual(apercus.fenetres.count, 20, "toutes, sans « +N »")
        let disposition = try XCTUnwrap(apercus.panel.vue.disposition)
        XCTAssertNotNil(disposition.bande)
        XCTAssertTrue(apercus.panel.vue.textePlus.isEmpty)
        mt.attendreCaptures(self)
        let visibles = Set(disposition.visibles.map { apercus.fenetres[$0].id })
        XCTAssertEqual(Set(mt.captureur.appels.map(\.fenetre)), visibles, "aucune capture hors du cadre")
        // Défilement jusqu'au bout : les miniatures qui entrent sont capturées à leur arrivée.
        apercus.defiler(100_000)
        mt.attendreCaptures(self)
        let fin = try XCTUnwrap(apercus.panel.vue.disposition)
        XCTAssertTrue(fin.visibles.contains(19))
        XCTAssertTrue(mt.captureur.appels.map(\.fenetre).contains(119))
    }

    func testLesIconesPoseesSuiventLaBande_etSEffacentHorsDuCadre() throws {
        let mt = try monter()
        let apercus = try XCTUnwrap(mt.apercus)
        try mt.sourisSurLePanneau()
        apercus.panel.vue.entree?()
        let disposition = try XCTUnwrap(apercus.panel.vue.disposition)
        let vus = disposition.visibles
        let vue = apercus.fenetres[vus[vus.count / 2]].id
        let cachee = try XCTUnwrap(apercus.fenetres.indices.first { !vus.contains($0) })
        let avant = try XCTUnwrap(apercus.iconesAlignees.cadreIcone(vue))
        XCTAssertTrue(apercus.iconesAlignees.iconeVisible(vue))
        XCTAssertFalse(apercus.iconesAlignees.iconeVisible(apercus.fenetres[cachee].id), "hors du cadre : effacée")
        apercus.defiler(40)
        let apres = try XCTUnwrap(apercus.iconesAlignees.cadreIcone(vue))
        XCTAssertEqual(apres.minX, avant.minX - 40, accuracy: 0.5, "chacune reste sur la sienne")
        apercus.defiler(100_000)
        XCTAssertTrue(apercus.iconesAlignees.iconeVisible(119))
        XCTAssertFalse(apercus.iconesAlignees.iconeVisible(100))
        apercus.defiler(-100_000)
        XCTAssertTrue(apercus.iconesAlignees.iconeVisible(100))
        XCTAssertFalse(apercus.iconesAlignees.iconeVisible(119))
    }
}

/// La souris glisse sur la barre : la rangée suit, sans rien faire tourner une fois arrivée.
@MainActor
final class SuiviLogoApercusTests: XCTestCase {
    private func centreLogo(_ mt: MontageApercus, _ id: CGWindowID) throws -> CGFloat {
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let cadre = try XCTUnwrap(barre.panel.vue.cadreReposLogo(id, bureau: 2))
        return barre.panel.convertToScreen(barre.panel.vue.convert(cadre, to: nil)).midX
    }

    func testGlisseDUnLogoALAutre_laMiniatureVientSousLeLogo() throws {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.regler { $0.apercusQuoi = .toutes }
        try mt.survolerLogo(10)
        let apercus = try XCTUnwrap(mt.apercus)
        let rangee = try XCTUnwrap(apercus.rangee)
        for id: CGWindowID in [10, 12, 11] {
            let rang = try XCTUnwrap(apercus.fenetres.firstIndex { $0.id == id })
            let logo = try centreLogo(mt, id)
            apercus.suivreCurseur(logo)
            XCTAssertEqual(apercus.origineVisee + rangee.cellules[rang].midX, logo, accuracy: 0.5, "fenêtre \(id)")
        }
    }

    func testRangeeQuiGlisse_laPastilleTenueResteEnPlace() throws {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.regler { $0.apercusQuoi = .toutes }
        try mt.survolerLogo(10)
        let apercus = try XCTUnwrap(mt.apercus)
        let panel = apercus.panel
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let calques = try XCTUnwrap(vue.calques(du: 2))
        let couche = try XCTUnwrap(vue.contenu.layer)
        // À l'écran : une rangée qui bougerait sous la pastille se verrait aussi.
        let formeALEcran = { [weak vue] in
            vue?.window?.convertToScreen(vue?.convert(couche.convert(calques.cadreForme, from: calques.fond), to: nil)
                ?? .zero)
        }
        let forme = try XCTUnwrap(formeALEcran())
        let corpsAvant = panel.corps
        for id: CGWindowID in [12, 11, 10, 12] {
            try apercus.suivreCurseur(centreLogo(mt, id))
            apercus.avancerSuivi(10)
            XCTAssertEqual(vue.pastilleTenue, 1, "fenêtre \(id)")
            XCTAssertEqual(formeALEcran(), forme, "la pastille ne suit pas le panneau (fenêtre \(id))")
            XCTAssertEqual(panel.corps.maxY, corpsAvant.maxY, "le panneau glisse à la même hauteur (\(id))")
        }
        XCTAssertNotEqual(panel.corps.minX, corpsAvant.minX, "le panneau a bien glissé")
    }

    func testSourisSurLesApercus_laRangeeNeSuitPlus() throws {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.regler { $0.apercusQuoi = .toutes }
        try mt.survolerLogo(10)
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        try mt.sourisSurLePanneau()
        vue.entrer(point: NSPoint(x: vue.bounds.midX, y: vue.bounds.midY))
        let visee = apercus.origineVisee
        try apercus.suivreCurseur(centreLogo(mt, 11))
        XCTAssertEqual(apercus.origineVisee, visee, "rien ne bouge sous la souris")
    }

    func testArrivee_lHorlogeSArrete() throws {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.regler { $0.apercusQuoi = .toutes }
        try mt.survolerLogo(10)
        let apercus = try XCTUnwrap(mt.apercus)
        apercus.arreterSuivi()
        XCTAssertNil(apercus.horlogeSuivi, "rien ne tourne au repos")
        XCTAssertEqual(apercus.origineVisee, apercus.origineRangee)
    }
}
