import XCTest
@testable import TopDock

/// « Cacher les bureaux vides » : pas de pastille pour eux, sauf celles qu'on regarde.
@MainActor
final class BureauxCachesTests: BureauxVidesCas {
    func testCacher_garderLeBureauAffiche_etLesNumeros() {
        let mt = monter {
            $0.cacherBureauxVides = true
        }
        XCTAssertEqual(numeros(mt), [1, 2, 3], "le 1 est affiché")
        mt.espaces.ecrans[0] = Fabrique.bureaux("A", [1, 2, 3], actif: 3)
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(numeros(mt), [2, 3], "le 1, vide, n'est plus montré")
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.map(\.numero), [2, 3], "chacun garde son numéro")
    }

    func testCacher_uneFenetreArrivee_laPastilleRevient() {
        let mt = monter { $0.cacherBureauxVides = true }
        mt.espaces.ecrans[0] = Fabrique.bureaux("A", [1, 2, 3], actif: 3)
        mt.barres.rafraichir(force: true)
        mt.index.fenetresParBureau[1] = [Fenetre(id: 90, pid: 1, bundle: "app")]
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(numeros(mt), [1, 2, 3])
    }

    func testCacher_fenetreReduiteMontree_gardeLaPastille() {
        let mt = monter {
            $0.cacherBureauxVides = true
            $0.fenetresReduites = true
        }
        mt.index.fenetresReduites[1] = [Fenetre(id: 90, pid: 1, bundle: "app")]
        mt.espaces.ecrans[0] = Fabrique.bureaux("A", [1, 2, 3], actif: 3)
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(numeros(mt), [1, 2, 3])
    }

    func testCacher_tousVides_surUnBureauPleinEcran_lesGarde() {
        let mt = monter { $0.cacherBureauxVides = true }
        let bureaux = BureauxEcran(
            identifiant: "A",
            tous: [
                Bureau(id: 1, genre: .utilisateur),
                Bureau(id: 2, genre: .utilisateur),
                Bureau(id: 5, genre: .pleinEcran),
            ],
            actif: 5
        )
        mt.index.fenetresParBureau = [:]
        XCTAssertEqual(mt.barres.bureauxCaches(bureaux, affiche: 5, propres: mt.barres.reglages), [])
    }

    func testCacher_pendantUnSurvol_leBureauDeDepartReste() throws {
        let mt = monter {
            $0.cacherBureauxVides = true
            $0.survol = .basculeInstantanee
        }
        try mt.sourisSurLaBarre()
        mt.barres.entrer(identifiant: "A", index: 2)
        let bureaux = try XCTUnwrap(mt.espaces.lire().pour("A"))
        XCTAssertFalse(
            mt.barres.bureauxCaches(bureaux, affiche: 3, propres: mt.barres.reglages).contains(1),
            "on y revient à la sortie"
        )
    }

    func testCacher_enIconesSeules_rienDeCache() {
        let mt = monter {
            $0.cacherBureauxVides = true
            $0.contenu = .iconesSeules
        }
        let bureaux = BureauxEcran(
            identifiant: "A",
            tous: [Bureau(id: 1, genre: .utilisateur), Bureau(id: 2, genre: .utilisateur)],
            actif: 2
        )
        XCTAssertEqual(mt.barres.bureauxCaches(bureaux, affiche: 2, propres: mt.barres.reglages), [])
    }

    func testCacher_uneFenetreGlisseeSurLaBarre_lesVidesReviennent() throws {
        let mt = monter { $0.cacherBureauxVides = true }
        mt.espaces.ecrans[0] = Fabrique.bureaux("A", [1, 2, 3], actif: 3)
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(numeros(mt), [2, 3])
        mt.barres.glissementFenetre.boutonEnfonce = { true }
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let origine = mt.barres.origineHaut(barre)
        mt.barres.recevoir(glissement: .dedans(CGPoint(x: origine.x + 1, y: origine.y + 1)))
        XCTAssertEqual(numeros(mt), [1, 2, 3], "une cible pour la fenêtre")
        mt.barres.recevoir(glissement: .dehors)
        XCTAssertEqual(numeros(mt), [1, 2, 3], "tant que la fenêtre est tenue")
        mt.barres.glissementFenetre.boutonEnfonce = { false }
        mt.barres.recevoir(glissement: .fin)
        XCTAssertEqual(numeros(mt), [2, 3], "relâchée, ils repartent")
    }

    func testCacher_autresEcrans_memeRegle() {
        let mt = monter {
            $0.cacherBureauxVides = true
            $0.porteeBureaux = .unifie
        }
        mt.espaces.ecrans[1] = Fabrique.bureaux("B", [7, 8], actif: 8)
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(mt.barres.contenusAutresEcrans(ecran: "A").map(\.bureau), [8], "le 7, vide, est caché")
    }

    func testLesDeuxOptions_seulLeBureauAfficheVideADeLAperçu() throws {
        let mt = monter {
            self.enMiniature(&$0, ou: .bureauxDeLEcran)
            $0.cacherBureauxVides = true
        }
        mt.espaces.ecrans[0] = Fabrique.bureaux("A", [1, 2, 3], actif: 3)
        mt.barres.rafraichir(force: true)
        try mt.sourisSurLaBarre()
        mt.barres.survolerLogo(identifiant: "A", index: 0, fenetre: nil)
        XCTAssertEqual(
            try Set(XCTUnwrap(mt.apercus?.panel.vue.disposition).groupesInclus.compactMap(\.bureau)),
            [2, 3],
            "pas de pastille, pas d'aperçu"
        )
    }
}
