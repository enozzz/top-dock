import XCTest
@testable import TopDock

/// Pastilles de l'autre écran révélées à gauche au début d'un survol : celle sous la souris change de
/// rang sans bouger à l'écran. La loupe reste sur elle, sans revenir au repos pour se rouvrir au mouvement
/// suivant (rebond vu sur l'écran dont le voisin est à gauche).
@MainActor
final class LoupeAutresEcransTests: XCTestCase {
    private func monter() -> Montage {
        let mt = Montage(autresEcrans: [
            Fabrique.ecran("A", x: 0, largeur: 2560),
            Fabrique.ecran("B", x: -1920),
        ])
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        // De la place à gauche de la barre, pour les pastilles de B.
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 2560, finMenus: 900, debutIcones: 900)
        mt.index.fenetresParBureau = [
            1: (0 ..< 4).map { Fenetre(id: CGWindowID(100 + $0), pid: pid_t(40 + $0), bundle: "app\($0)") },
            7: [Fenetre(id: 70, pid: 7, bundle: "d")],
        ]
        var reglages = mt.barres.reglages
        reglages.porteeBureaux = .unifie
        reglages.autresEcransAuSurvol = true
        reglages.survol = .clicSeulement
        reglages.logosAutresBureauxActifs = true
        mt.barres.reglages = reglages
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        return mt
    }

    func testPastillesReveleesAGauche_laLoupeResteSurLaPastilleSousLaSouris() throws {
        let mt = monter()
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.map(\.bureau), [1, 2, 3], "repos : les bureaux de A")
        let calques = try XCTUnwrap(vue.calques(du: 1))
        let couche = try XCTUnwrap(vue.contenu.layer)
        let repos = try XCTUnwrap(calques.montrees.first?.cadre)
        try mt.sourisSurLaBarre("A")

        vue.suivre(point: couche.convert(CGPoint(x: repos.midX, y: 12), from: calques.fond))

        let contenus = try XCTUnwrap(mt.barres.barres["A"]?.contenus)
        let rang = try XCTUnwrap(contenus.firstIndex { $0.bureau == 1 })
        XCTAssertGreaterThan(rang, 0, "les pastilles de B sont arrivées à gauche")
        XCTAssertEqual(vue.pastilleLoupe, rang, "la loupe suit sa pastille")
        XCTAssertEqual(vue.survolee, rang, "le survol aussi : pas de seconde entrée")
        XCTAssertNotNil(calques.cadresLoupe, "aucun retour au repos")
        let logo = try XCTUnwrap(calques.logos[100]?.frame.width)
        XCTAssertGreaterThan(logo, repos.width, "le logo sous la souris reste agrandi")
    }

    /// Souris sur le bord haut, au-dessus des logos agrandis : seules les zones la situent, et pendant le
    /// glissement celles des pastilles qui entrent recouvrent celle survolée.
    func testZonesChevauchees_lesPastillesQuiEntrentNePrennentPasLeSurvol() {
        let zones: [ClosedRange<CGFloat>] = [0 ... 200, 200 ... 400, 0 ... 300, 300 ... 500]
        XCTAssertEqual(BarreVue.pastille(sous: 100, zones: zones, retenue: 2), 2, "la survolée reste")
        XCTAssertEqual(BarreVue.pastille(sous: 350, zones: zones, retenue: 2), 1, "sortie de sa zone : la suivante")
        XCTAssertEqual(BarreVue.pastille(sous: 100, zones: zones, retenue: nil), 0, "sans survol : la première")
        XCTAssertEqual(BarreVue.pastille(sous: 100, zones: zones, retenue: 9), 0, "rang périmé ignoré")
        XCTAssertNil(BarreVue.pastille(sous: 900, zones: zones, retenue: 2))
    }

    func testPastilleRetireeDeLaRangee_plusDeRang() throws {
        let vue = try XCTUnwrap(monter().barres.barres["A"]?.panel.vue)
        vue.pastilleLoupe = 0
        vue.survolee = 1
        vue.suivreRangs(depuis: [999, 3])
        XCTAssertNil(vue.pastilleLoupe, "bureau parti : plus de pastille pour la loupe")
        XCTAssertEqual(vue.survolee, 2, "le bureau 3 est retrouvé à son rang")
    }

    /// Autre cas d'extension vers la gauche : la pastille d'à côté s'élargit, sans changer le rang de celle
    /// sous la souris ; la barre glisse sous elle, et la loupe y reste.
    func testPastilleVoisineEtendueAGauche_laLoupeResteOuverte() throws {
        let mt = Montage(
            autresEcrans: [Fabrique.ecran("A", x: 0, largeur: 2560)],
            bureaux: [Fabrique.bureaux("A", [1, 2, 3], actif: 2)]
        )
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 2560, finMenus: 1050, debutIcones: 1050)
        mt.index.fenetresParBureau = [
            1: (0 ..< 12).map { Fenetre(id: CGWindowID(100 + $0), pid: pid_t(40 + $0), bundle: "app\($0)") },
            2: (0 ..< 3).map { Fenetre(id: CGWindowID(200 + $0), pid: pid_t(60 + $0), bundle: "bpp\($0)") },
        ]
        var reglages = mt.barres.reglages
        reglages.survol = .clicSeulement
        reglages.logosAutresBureauxActifs = true
        reglages.iconesDe = .tousLesBureaux
        mt.barres.reglages = reglages
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let vue = barre.panel.vue
        let calques = try XCTUnwrap(vue.calques(du: 2))
        let couche = try XCTUnwrap(vue.contenu.layer)
        let repos = try XCTUnwrap(calques.montrees.first?.cadre)
        let point = couche.convert(CGPoint(x: repos.midX, y: 12), from: calques.fond)
        let debut = barre.panel.frame.minX
        mt.ecrans.souris = CGPoint(x: debut + point.x, y: barre.panel.frame.midY)

        vue.suivre(point: point)

        let apres = try XCTUnwrap(mt.barres.barres["A"]?.disposition)
        XCTAssertLessThan(apres.x, debut, "la barre s'est étendue vers la gauche")
        XCTAssertEqual(vue.pastilleLoupe, 1)
        XCTAssertNotNil(calques.cadresLoupe, "aucun retour au repos")
    }
}
