import XCTest
@testable import TopDock

/// Bureaux vides : leur aperçu (`ReglagesApercus.bureauxVides`) et leur pastille cachée
/// (`Reglages.cacherBureauxVides`). Écran A : bureau 1 vide et affiché, 2 et 3 occupés ; écran B : 7 vide et
/// affiché, 8 occupé.
@MainActor
class BureauxVidesCas: XCTestCase {
    func monter(_ reglage: (inout Reglages) -> Void = { _ in }) -> MontageApercus {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.regler {
            $0.survol = .clicSeulement
            reglage(&$0)
        }
        return mt
    }

    func enMiniature(_ reglages: inout Reglages, ou: Reglages.OuApercus = .bureau) {
        for chemin: WritableKeyPath<Reglages, ReglagesApercus> in [\.apercusCourant, \.apercusAutres] {
            reglages[keyPath: chemin].mode = .bureau
            reglages[keyPath: chemin].ou = ou
            reglages[keyPath: chemin].bureauxVides = true
            reglages[keyPath: chemin].tailleReelle = false
        }
    }

    func numeros(_ mt: MontageApercus, _ ecran: String = "A") -> [UInt64] {
        mt.barres.barres[ecran]?.contenus.filter { !$0.etagere }.map(\.bureau) ?? []
    }
}

@MainActor
final class BureauxVidesTests: BureauxVidesCas {
    // MARK: Par défaut

    func testParDefaut_rienNeChange() throws {
        let mt = monter { $0.apercusCourant.mode = .bureau }
        XCTAssertFalse(mt.barres.reglages.cacherBureauxVides)
        XCTAssertFalse(mt.barres.reglages.apercusCourant.bureauxVides)
        XCTAssertEqual(numeros(mt), [1, 2, 3], "toutes les pastilles")
        try mt.sourisSurLaBarre()
        mt.barres.survolerLogo(identifiant: "A", index: 0, fenetre: nil)
        XCTAssertEqual(mt.apercus?.ouvert, false, "pas d'aperçu pour un bureau vide")
    }

    func testReglages_seRelisent_etLesAnciensRestentCoupes() throws {
        var reglages = Reglages.standard
        reglages.cacherBureauxVides = true
        reglages.apercusDistincts = true
        reglages.apercusAutres.bureauxVides = true
        XCTAssertEqual(try JSONDecoder().decode(Reglages.self, from: JSONEncoder().encode(reglages)), reglages)
        let ancien = try JSONDecoder().decode(Reglages.self, from: Data("{}".utf8))
        XCTAssertFalse(ancien.cacherBureauxVides)
        XCTAssertFalse(ancien.apercusAutres.bureauxVides)
    }

    func testOption_seulementAvecDesBureauxEnMiniature() {
        var profil = ReglagesApercus()
        XCTAssertFalse(profil.bureauxEnMiniature, "les fenêtres d'une icône, sur son bureau")
        profil.ou = .bureauxDeLEcran
        XCTAssertFalse(profil.bureauxEnMiniature, "les mêmes fenêtres ailleurs")
        profil.ailleurs = .bureau
        XCTAssertTrue(profil.bureauxEnMiniature)
        profil = ReglagesApercus()
        profil.mode = .bureau
        XCTAssertTrue(profil.bureauxEnMiniature)
    }

    // MARK: Aperçu d'un bureau vide

    func testBureauVide_sonFondSeul() throws {
        let mt = monter { self.enMiniature(&$0) }
        try mt.sourisSurLaBarre()
        mt.barres.survolerLogo(identifiant: "A", index: 0, fenetre: nil)
        let apercus = try XCTUnwrap(mt.apercus)
        XCTAssertEqual(apercus.ouvert, true)
        XCTAssertEqual(apercus.ouverts?.groupe?.bureauEntier, true)
        let vue = apercus.panel.vue
        let commun = try XCTUnwrap(vue.disposition?.cadreCommun)
        let point = NSPoint(x: commun.midX, y: commun.midY)
        XCTAssertNil(vue.rang(a: point), "rien à viser")
        XCTAssertEqual(vue.bureau(a: point), 1, "son fond agit comme celui d'un bureau")
        XCTAssertTrue(vue.calquesMiniatures.allSatisfy(\.cadre.isHidden), "rien de dessiné")
        XCTAssertTrue(mt.captureur.appels.isEmpty, "rien à capturer")
    }

    func testBureauVide_laSourisDessus_lEcartNeCasseRien() throws {
        let mt = monter { self.enMiniature(&$0) }
        try mt.sourisSurLaBarre()
        mt.barres.survolerLogo(identifiant: "A", index: 0, fenetre: nil)
        let vue = try XCTUnwrap(mt.apercus?.panel.vue)
        let commun = try XCTUnwrap(vue.disposition?.cadreCommun)
        vue.entrer(point: NSPoint(x: commun.midX, y: commun.midY))
        XCTAssertTrue(try XCTUnwrap(vue.disposition).images.allSatisfy { $0.origin.x.isFinite && $0.width.isFinite })
        vue.sortir()
    }

    func testCoteACote_laSourisSurLaCaseVide_lEcartNeCasseRien() throws {
        let mt = monter { self.enMiniature(&$0, ou: .bureauxDeLEcran) }
        try mt.sourisSurLaBarre()
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: nil)
        let vue = try XCTUnwrap(mt.apercus?.panel.vue)
        let cadre = try XCTUnwrap(vue.disposition?.groupesInclus.first { $0.bureau == 1 }?.cadre)
        vue.ecarterCase(sous: NSPoint(x: cadre.midX, y: cadre.midY))
        XCTAssertTrue(try XCTUnwrap(vue.disposition).images.allSatisfy { $0.origin.x.isFinite && $0.width.isFinite })
        vue.ecarterCase(sous: nil)
    }

    func testBureauVide_uneFenetreArrivee_lAperçuLaMontre() throws {
        let mt = monter { self.enMiniature(&$0) }
        try mt.sourisSurLaBarre()
        mt.barres.survolerLogo(identifiant: "A", index: 0, fenetre: nil)
        let vue = try XCTUnwrap(mt.apercus?.panel.vue)
        mt.sourisAilleurs()
        mt.index.fenetresParBureau[1] = [Fenetre(id: 10, pid: 1, bundle: "app")]
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(mt.apercus?.ouverts?.groupe?.fenetres.map(\.fenetre.id), [10])
        XCTAssertFalse(vue.calquesMiniatures.contains(where: \.cadre.isHidden))
    }

    func testCoteACote_leBureauVideASaPlace() throws {
        let mt = monter { self.enMiniature(&$0, ou: .bureauxDeLEcran) }
        try mt.sourisSurLaBarre()
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: nil)
        let disposition = try XCTUnwrap(mt.apercus?.panel.vue.disposition)
        let cases = disposition.groupesInclus.sorted { $0.cadre.minX < $1.cadre.minX }.compactMap(\.bureau)
        XCTAssertEqual(cases, [1, 2, 3], "dans l'ordre réel des bureaux")
    }

    func testCoteACote_depuisLeBureauVide_etFenetresDeLIcone() throws {
        let mt = monter {
            $0.apercusOu = .bureauxDeLEcran
            $0.apercusCourant.ailleurs = .bureau
            $0.apercusCourant.bureauxVides = true
        }
        try mt.sourisSurLaBarre()
        mt.barres.survolerLogo(identifiant: "A", index: 0, fenetre: nil)
        let disposition = try XCTUnwrap(mt.apercus?.panel.vue.disposition)
        let cases = disposition.groupesInclus.sorted { $0.cadre.minX < $1.cadre.minX }.compactMap(\.bureau)
        XCTAssertEqual(cases, [1, 2, 3], "une pastille vide n'a pas de logo : son fond ouvre la rangée")
    }

    func testFondDUnBureauVide_lesIconesPoseesRepartent_etLaPastilleSuit() throws {
        let mt = monter { self.enMiniature(&$0, ou: .bureauxDeLEcran) }
        try mt.sourisSurLaBarre()
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: nil)
        mt.quitterLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        let cases = try XCTUnwrap(vue.disposition?.groupesInclus)
        let centre = { (bureau: UInt64) throws -> NSPoint in
            let cadre = try XCTUnwrap(cases.first { $0.bureau == bureau }?.cadre)
            return NSPoint(x: cadre.midX, y: cadre.midY)
        }
        try vue.entrer(point: centre(2))
        XCTAssertFalse(apercus.centresAlignes.isEmpty)

        try vue.suivre(point: centre(1))
        XCTAssertTrue(apercus.centresAlignes.isEmpty, "le bureau vide renvoie les icônes dans la barre")
        XCTAssertEqual(mt.barres.bureauApercus?.bureau, 1)

        vue.suivre(point: NSPoint(x: 0, y: -50))
        XCTAssertTrue(apercus.centresAlignes.isEmpty, "hors de tout bureau, le bureau vide reste désigné")

        try vue.suivre(point: centre(2))
        XCTAssertFalse(apercus.centresAlignes.isEmpty, "elles reviennent sur un bureau occupé")
    }

    func testCoteACote_sansLOption_pasDeCaseVide() throws {
        let mt = monter {
            self.enMiniature(&$0, ou: .bureauxDeLEcran)
            $0.apercusCourant.bureauxVides = false
            $0.apercusAutres.bureauxVides = false
        }
        try mt.sourisSurLaBarre()
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: nil)
        XCTAssertEqual(
            try Set(XCTUnwrap(mt.apercus?.panel.vue.disposition).groupesInclus.compactMap(\.bureau)),
            [2, 3]
        )
    }

    func testCoteACote_unBureauVideSansPastilleNaPasDAperçu() throws {
        let mt = monter {
            self.enMiniature(&$0, ou: .tousLesBureaux)
            $0.porteeBureaux = .parEcran
        }
        let contenu = try XCTUnwrap(mt.barres.barres["A"]?.contenus[safe: 1])
        let fenetre = try XCTUnwrap(contenu.fenetres.first)
        let ailleurs = mt.barres.fenetresAilleurs(
            fenetre,
            contenu: contenu,
            ecran: "A",
            profil: mt.barres.reglages.apercusAutres
        )
        XCTAssertFalse(ailleurs.contains { $0.bureau == 7 }, "le 7, vide, n'a pas de pastille ici")
    }

    func testBureauxPartages_chaqueBureauVideUneFois() throws {
        let mt = monter { self.enMiniature(&$0, ou: .tousLesBureaux) }
        mt.espaces.ecrans = [Fabrique.bureaux("Main", [1, 2, 3, 4], actif: 2)]
        mt.barres.rafraichir(force: true)
        let contenu = try XCTUnwrap(mt.barres.barres["A"]?.contenus.first { $0.bureau == 2 })
        let fenetre = try XCTUnwrap(contenu.fenetres.first)
        let ailleurs = mt.barres.fenetresAilleurs(
            fenetre,
            contenu: contenu,
            ecran: "A",
            profil: mt.barres.reglages.apercusAutres
        )
        XCTAssertEqual(ailleurs.filter(\.fenetre.estBureauVide).map(\.bureau), [1, 4])
    }

    func testRangee_unBureauAuxSeulesFenetresReduitesNEstPasVide() throws {
        let mt = monter {
            self.enMiniature(&$0, ou: .bureauxDeLEcran)
            $0.fenetresReduites = true
        }
        mt.index.fenetresReduites[1] = [Fenetre(id: 90, pid: 1, bundle: "app")]
        mt.barres.rafraichir(force: true)
        let contenu = try XCTUnwrap(mt.barres.barres["A"]?.contenus[safe: 1])
        let fenetre = try XCTUnwrap(contenu.fenetres.first)
        let ailleurs = mt.barres.fenetresAilleurs(
            fenetre,
            contenu: contenu,
            ecran: "A",
            profil: mt.barres.reglages.apercusAutres
        )
        XCTAssertFalse(ailleurs.contains { $0.fenetre.estBureauVide })
    }

    func testBureauxSeuls_pasDeRangeeDeVides() throws {
        let mt = monter {
            self.enMiniature(&$0, ou: .bureauxDeLEcran)
            $0.contenu = .bureauxSeuls
        }
        try mt.sourisSurLaBarre()
        mt.barres.survolerLogo(identifiant: "A", index: 0, fenetre: nil)
        XCTAssertEqual(mt.apercus?.ouverts?.groupe?.bureauEntier, true, "son bureau seul, comme les autres")
    }

    func testVoiceOver_leBureauVideLeDit() throws {
        let mt = monter { self.enMiniature(&$0, ou: .bureauxDeLEcran) }
        try mt.sourisSurLaBarre()
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: nil)
        let vue = try XCTUnwrap(mt.apercus?.panel.vue)
        let titres = vue.fonds.boutons.map { $0.accessibilityLabel() ?? "" }
        XCTAssertEqual(titres.filter { $0.hasSuffix("aucune fenêtre") }.count, 1, "\(titres)")
    }

    func testClicSurLeFondDUnBureauVide_yVa() {
        let mt = monter { self.enMiniature(&$0) }
        mt.espaces.ecrans[0] = Fabrique.bureaux("A", [1, 2, 3, 4], actif: 2)
        mt.barres.rafraichir(force: true)
        mt.barres.cliquerBureauApercu(CaseBureau(bureau: 9, ecran: "A"), identifiant: "A")
        XCTAssertEqual(mt.bascule.demandes.last?.0, 9, "sans pastille ni fenêtre : le bureau lui-même")
    }

    // MARK: Bureaux de l'app de l'icône

    private func casesAuSurvol(_ mt: MontageApercus, pastille: Int, logo: CGWindowID?) throws -> Set<UInt64> {
        try mt.sourisSurLaBarre()
        mt.barres.survolerLogo(identifiant: "A", index: pastille, fenetre: logo)
        return try Set(XCTUnwrap(mt.apercus?.panel.vue.disposition).groupesInclus.compactMap(\.bureau))
    }

    private func memeApp(_ reglages: inout Reglages) {
        enMiniature(&reglages, ou: .bureauxDeLEcran)
        reglages.apercusCourant.bureauxMemeApp = true
        reglages.apercusAutres.bureauxMemeApp = true
    }

    func testMemeApp_seulementSesBureaux() throws {
        // « autre » n'est que sur le 2 ; « app » est sur le 2 et le 3.
        let mt = monter { self.memeApp(&$0) }
        XCTAssertEqual(try casesAuSurvol(mt, pastille: 1, logo: 10), [2, 3], "les bureaux de « app »")
        mt.apercus?.fermer()
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: 12)
        XCTAssertEqual(mt.apercus?.ouvert, true)
        XCTAssertEqual(mt.apercus?.ouverts?.groupe?.bureauEntier, true, "« autre » n'a que son bureau : il reste seul")
    }

    func testMemeApp_leFondSeulMontreTout() throws {
        let mt = monter { self.memeApp(&$0) }
        XCTAssertEqual(try casesAuSurvol(mt, pastille: 1, logo: nil), [1, 2, 3], "bureau vide compris")
    }

    func testMemeApp_laSourisPasseDuLogoAuFond_rienNeChange() throws {
        let mt = monter { self.memeApp(&$0) }
        XCTAssertEqual(try casesAuSurvol(mt, pastille: 1, logo: 10), [2, 3])
        XCTAssertEqual(try casesAuSurvol(mt, pastille: 1, logo: nil), [2, 3])
    }

    func testMemeApp_sansLOption_tousLesBureaux() throws {
        let mt = monter { self.enMiniature(&$0, ou: .bureauxDeLEcran) }
        XCTAssertEqual(try casesAuSurvol(mt, pastille: 1, logo: 10), [1, 2, 3])
    }

    func testMemeApp_fenetresDeLIcone_bureauxDAilleursFiltres() throws {
        let mt = monter {
            $0.apercusOu = .bureauxDeLEcran
            $0.apercusDistincts = true
            $0.apercusAutres.ailleurs = .bureau
            $0.apercusAutres.bureauxMemeApp = true
            $0.apercusAutres.bureauxVides = true
        }
        XCTAssertEqual(try casesAuSurvol(mt, pastille: 1, logo: 10), [3], "pas le 1, vide")
    }
}
