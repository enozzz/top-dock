import XCTest
@testable import TopDock

/// Icônes posées sur les aperçus : celles du bureau sous la souris, une taille qui suit la loupe, et le
/// logo mis en valeur sur son écran pour un aperçu d'un autre écran ; aperçus placés selon les écrans.
@MainActor
final class BasculeIconesTests: XCTestCase {
    private func monter(_ reglage: (inout Reglages) -> Void) -> MontageApercus {
        let montage = MontageApercus()
        addTeardownBlock { @MainActor in montage.barres.masquer() }
        montage.regler(reglage)
        return montage
    }

    private func survoler(_ apercus: Apercus, fenetre: CGWindowID) throws {
        let rang = try XCTUnwrap(apercus.fenetres.firstIndex { $0.id == fenetre })
        apercus.panel.vue.surligner(rang)
        apercus.panel.vue.survol?(rang)
    }

    private func ecran(_ nom: String, _ cadre: CGRect) -> Ecran {
        Ecran(identifiant: nom, cadre: cadre, cadreHaut: cadre, hauteurBarreMenus: 24)
    }

    // MARK: - Bureaux du même écran

    func testAutreBureauSurvole_sesIconesSortentEtLesAutresReviennent() throws {
        let mt = monter { $0.apercusOu = .bureauxDeLEcran }
        try mt.survolerLogo(11)
        let apercus = try XCTUnwrap(mt.apercus)
        XCTAssertEqual(Set(apercus.fenetres.map(\.id)), [10, 11, 30])
        apercus.panel.vue.entree?()
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        XCTAssertEqual(Set(apercus.centresAlignes.keys), [10, 11])

        try survoler(apercus, fenetre: 30)
        XCTAssertEqual(Set(apercus.centresAlignes.keys), [30], "les logos du bureau survolé prennent la place")
        XCTAssertTrue(vue.logoCache(30, bureau: 3))

        try survoler(apercus, fenetre: 10)
        XCTAssertEqual(Set(apercus.centresAlignes.keys), [10, 11], "retour sur le bureau du logo")
        XCTAssertTrue(vue.logoCache(10, bureau: 2), "le retour d'avant ne fait pas reparaître ses logos reposés")

        apercus.desaligner(anime: false)
        for (id, bureau) in [(10, 2), (11, 2), (30, 3)] as [(CGWindowID, UInt64)] {
            XCTAssertFalse(vue.logoCache(id, bureau: bureau), "logo \(id) reparu")
        }
    }

    func testReduireLesAnimations_lesLogosQuittesReparaissentAussitot() throws {
        let mt = monter { $0.apercusOu = .bureauxDeLEcran }
        try mt.survolerLogo(11)
        mt.barres.ressorts.animationsReduites = true
        addTeardownBlock { @MainActor in mt.barres.ressorts.animationsReduites = false }
        let apercus = try XCTUnwrap(mt.apercus)
        apercus.panel.vue.entree?()
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        try survoler(apercus, fenetre: 30)
        XCTAssertFalse(vue.logoCache(10, bureau: 2), "les logos du bureau quitté reviennent")
        XCTAssertTrue(vue.logoCache(30, bureau: 3))
        try survoler(apercus, fenetre: 10)
        XCTAssertFalse(vue.logoCache(30, bureau: 3))
        XCTAssertTrue(vue.logoCache(10, bureau: 2))
    }

    func testEntreeSurUnAutreBureau_sesIconesSortentDAbord() throws {
        let mt = monter { $0.apercusOu = .bureauxDeLEcran }
        try mt.survolerLogo(11)
        let apercus = try XCTUnwrap(mt.apercus)
        let rang = try XCTUnwrap(apercus.fenetres.firstIndex { $0.id == 30 })
        apercus.panel.vue.surligner(rang)
        apercus.panel.vue.entree?()
        XCTAssertEqual(Set(apercus.centresAlignes.keys), [30])
    }

    func testFermetureApresUneBascule_toutReparait() throws {
        let mt = monter { $0.apercusOu = .bureauxDeLEcran }
        try mt.survolerLogo(11)
        let apercus = try XCTUnwrap(mt.apercus)
        apercus.panel.vue.entree?()
        try survoler(apercus, fenetre: 30)
        mt.barres.fermerApercus(sur: "A")
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        XCTAssertFalse(vue.logoCache(10, bureau: 2))
        XCTAssertFalse(vue.logoCache(30, bureau: 3))
        XCTAssertNil(apercus.logosAlignes)
    }

    // MARK: - Loupe des icônes posées

    func testLoupe_unSeulZoom_celuiDeLaFenetreSurvolee() {
        let loupe = LoupeIcones(agrandissement: 2)
        XCTAssertEqual(loupe.cote(pose: 30, repos: 25, survolee: true), 50)
        XCTAssertEqual(loupe.cote(pose: 30, repos: 25, survolee: false), 30)
    }

    func testLoupe_plusPetiteQueLeLogoPose_ilNeRapetissePas() {
        XCTAssertEqual(LoupeIcones(agrandissement: 1.2).cote(pose: 36, repos: 25, survolee: true), 36)
    }

    func testLoupe_leHautDuLogoResteEnPlace() {
        let cadre = LoupeIcones.cadre(centre: CGPoint(x: 100, y: 200), pose: 30, cote: 50)
        XCTAssertEqual(cadre.maxY, 215)
        XCTAssertEqual(cadre.midX, 100)
    }

    func testFenetreSurvolee_seulSonLogoGrossit() throws {
        let mt = monter {
            $0.apercusCourant.grossissementIcones = 3
            $0.apercusAutres.grossissementIcones = 3
        }
        try mt.survolerLogo(11)
        let apercus = try XCTUnwrap(mt.apercus)
        apercus.panel.vue.entree?()
        let icones = apercus.iconesAlignees
        let posee = try XCTUnwrap(icones.coteIcone(10))
        try survoler(apercus, fenetre: 11)
        XCTAssertGreaterThan(try XCTUnwrap(icones.coteIcone(11)), posee)
        XCTAssertEqual(icones.coteIcone(10), posee)
        try survoler(apercus, fenetre: 10)
        XCTAssertEqual(icones.coteIcone(11), posee, "un seul zoom à la fois")
        XCTAssertGreaterThan(try XCTUnwrap(icones.coteIcone(10)), posee)
        apercus.panel.vue.surligner(nil)
        apercus.panel.vue.survol?(nil)
        XCTAssertEqual(icones.coteIcone(10), posee, "hors de toute fenêtre, aucun zoom")
    }

    func testBascule_leLogoDeLaFenetreSurvoleeArriveAgrandi() throws {
        let mt = monter {
            $0.apercusOu = .bureauxDeLEcran
            $0.apercusCourant.grossissementIcones = 3
            $0.apercusAutres.grossissementIcones = 3
        }
        try mt.survolerLogo(11)
        let apercus = try XCTUnwrap(mt.apercus)
        apercus.panel.vue.entree?()
        let posee = try XCTUnwrap(apercus.iconesAlignees.coteIcone(10))
        try survoler(apercus, fenetre: 30)
        XCTAssertGreaterThan(try XCTUnwrap(apercus.iconesAlignees.coteIcone(30)), posee)
    }

    func testLoupeCoupee_lesLogosGardentLeurTaille() throws {
        let mt = monter {
            $0.apercusCourant.loupeIcones = false
            $0.apercusAutres.loupeIcones = false
        }
        try mt.survolerLogo(11)
        let apercus = try XCTUnwrap(mt.apercus)
        apercus.panel.vue.entree?()
        let posee = apercus.iconesAlignees.coteIcone(10)
        try survoler(apercus, fenetre: 10)
        XCTAssertEqual(apercus.iconesAlignees.coteIcone(10), posee)
    }

    func testSansLoupeDansLaBarre_lesLogosPosesGrossissentQuandMeme() throws {
        let mt = monter { $0.loupe = false }
        try mt.survolerLogo(11)
        let apercus = try XCTUnwrap(mt.apercus)
        apercus.panel.vue.entree?()
        let posee = try XCTUnwrap(apercus.iconesAlignees.coteIcone(10))
        try survoler(apercus, fenetre: 10)
        XCTAssertGreaterThan(try XCTUnwrap(apercus.iconesAlignees.coteIcone(10)), posee, "réglée à part")
    }

    // MARK: - Autre écran

    func testAutreEcran_sonIconeVientDeSaPastilleIci_etSonLogoResteMisEnValeur() throws {
        let mt = monter {
            $0.apercusOu = .tousLesBureaux
            $0.porteeBureaux = .unifie
        }
        try mt.survolerLogo(11)
        let apercus = try XCTUnwrap(mt.apercus)
        apercus.panel.vue.entree?()
        try survoler(apercus, fenetre: 80)
        XCTAssertEqual(Set(apercus.centresAlignes.keys), [80], "depuis la pastille de son bureau dans cette barre")
        XCTAssertEqual(apercus.repere.fenetre, 80)
        let vueB = try XCTUnwrap(mt.barres.barres["B"]?.panel.vue)
        XCTAssertFalse(vueB.logoCache(80, bureau: 8), "le logo reste dans sa barre")
        // Il grossit sur son écran.
        XCTAssertTrue(apercus.repere.isVisible)
        XCTAssertGreaterThanOrEqual(apercus.repere.frame.minX, mt.ecranB.cadre.minX - 16)

        try survoler(apercus, fenetre: 10)
        XCTAssertNil(apercus.repere.fenetre, "sur une miniature de cet écran, plus de repère")
    }

    func testRepere_tombeQuandLaSourisQuitteLesAperçus() throws {
        let mt = monter {
            $0.apercusOu = .tousLesBureaux
            $0.porteeBureaux = .unifie
        }
        try mt.survolerLogo(11)
        let apercus = try XCTUnwrap(mt.apercus)
        apercus.panel.vue.entree?()
        try survoler(apercus, fenetre: 80)
        apercus.quitterPanneau()
        XCTAssertNil(apercus.repere.fenetre)
    }

    func testBarreDeLAutreEcranPartie_leRepereTombe() throws {
        let mt = monter {
            $0.apercusOu = .tousLesBureaux
            $0.porteeBureaux = .unifie
        }
        try mt.survolerLogo(11)
        let apercus = try XCTUnwrap(mt.apercus)
        apercus.panel.vue.entree?()
        try survoler(apercus, fenetre: 80)
        mt.barres.fermerApercus(sur: "B")
        XCTAssertNil(apercus.repere.fenetre)
    }

    func testIconesCoupees_pasDeRepere() throws {
        let mt = monter {
            $0.apercusOu = .tousLesBureaux
            $0.porteeBureaux = .unifie
            $0.apercusIconesAlignees = false
        }
        try mt.survolerLogo(11)
        let apercus = try XCTUnwrap(mt.apercus)
        try survoler(apercus, fenetre: 80)
        XCTAssertNil(apercus.repere.fenetre)
    }

    // MARK: - Écrans dans l'espace

    func testCotes_selonLaPositionDesEcrans() {
        let ici = ecran("ici", CGRect(x: 0, y: 0, width: 2560, height: 1440))
        let gauche = ecran("gauche", CGRect(x: -1920, y: 0, width: 1920, height: 1080))
        let loin = ecran("loin", CGRect(x: -3840, y: 0, width: 1920, height: 1080))
        let droite = ecran("droite", CGRect(x: 2560, y: 0, width: 1920, height: 1080))
        let cotes = CotesEcrans(ici: ici, autres: [droite, gauche, loin])
        XCTAssertEqual(cotes.gauche, ["loin", "gauche"], "le plus loin au bout de la rangée")
        XCTAssertEqual(cotes.droite, ["droite"])
    }

    func testCotes_ecransEmpiles_dessusAGaucheDessousADroite() {
        let ici = ecran("ici", CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let dessus = ecran("dessus", CGRect(x: 100, y: 1080, width: 1920, height: 1080))
        let dessous = ecran("dessous", CGRect(x: -100, y: -1080, width: 1920, height: 1080))
        let cotes = CotesEcrans(ici: ici, autres: [dessous, dessus])
        XCTAssertEqual(cotes.gauche, ["dessus"])
        XCTAssertEqual(cotes.droite, ["dessous"])
    }

    func testRangee_lesApercusDeLEcranDeGauchePassentAvant() throws {
        let mt = monter {
            $0.apercusOu = .tousLesBureaux
            $0.porteeBureaux = .unifie
        }
        // L'écran B est à droite de A : vu de B, les fenêtres de A passent avant les siennes.
        try mt.survolerLogo(80, ecran: "B")
        let apercus = try XCTUnwrap(mt.apercus)
        let ids = apercus.fenetres.map(\.id)
        let rang80 = try XCTUnwrap(ids.firstIndex(of: 80))
        for id in [10, 11, 30] as [CGWindowID] {
            XCTAssertLessThan(try XCTUnwrap(ids.firstIndex(of: id)), rang80, "fenêtre \(id)")
        }
    }

    func testRangee_lesApercusDeLEcranDeDroitePassentApres() throws {
        let mt = monter {
            $0.apercusOu = .tousLesBureaux
            $0.porteeBureaux = .unifie
        }
        try mt.survolerLogo(11)
        let ids = try XCTUnwrap(mt.apercus).fenetres.map(\.id)
        XCTAssertEqual(ids.last, 80)
    }
}
