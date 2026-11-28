import XCTest
@testable import TopDock

/// La souris passe des bureaux d'un écran à ceux d'un autre, loupe ouverte : la
/// barre partait d'un coup tout à gauche de l'écran. Venue du « + » qui suit les bureaux de B, la souris survolait
/// déjà la première pastille de A alors qu'au repos elle était encore sur le « + » ; celui-ci partait au bout des
/// bureaux de A, et la barre se recalait sur lui (285 pt ici, jusqu'au bord de l'écran sur un vrai Mac).
@MainActor
final class PlusEntreEcransTests: XCTestCase {
    private let source = AppsOuvertesFactices()
    private let donnees = DonneesApps()
    private let gestion = GestionBureauxFactice()

    /// A (2560 pt) avec B à sa gauche, bureaux unifiés, des logos et une étagère : au survol de A,
    /// les bureaux de B arrivent à gauche. Animations réduites : la loupe est entière dès le premier mouvement.
    private func monter() -> (Montage, AttenteFactice) {
        let attente = AttenteFactice()
        let mt = Montage(
            autresEcrans: [Fabrique.ecran("A", x: 0, largeur: 2560), Fabrique.ecran("B", x: -1920)],
            bureaux: [Fabrique.bureaux("A", [1, 2, 3, 4], actif: 1), Fabrique.bureaux("B", [7, 8, 9], actif: 7)],
            attente: attente,
            gestionBureaux: gestion,
            apps: donnees,
            appsOuvertes: source
        )
        gestion.espaces = mt.espaces
        mt.apparence.animationsReduites = true
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 2560, finMenus: 490, debutIcones: 836)
        mt.index.fenetresParBureau = [
            1: [
                Fenetre(id: 10, pid: 4, bundle: "app.a"), Fenetre(id: 11, pid: 5, bundle: "app.b"),
                Fenetre(id: 12, pid: 7, bundle: "app.c"), Fenetre(id: 16, pid: 8, bundle: "app.d"),
            ],
            3: [Fenetre(id: 13, pid: 4, bundle: "app.a")],
            7: [Fenetre(id: 20, pid: 4, bundle: "app.a"), Fenetre(id: 21, pid: 5, bundle: "app.b")],
            9: [
                Fenetre(id: 22, pid: 4, bundle: "app.a"), Fenetre(id: 23, pid: 5, bundle: "app.b"),
                Fenetre(id: 24, pid: 7, bundle: "app.c"),
            ],
        ]
        source.apps = [
            AppOuverte(bundle: "app.a", pid: 4), AppOuverte(bundle: "app.b", pid: 5),
            AppOuverte(bundle: "app.c", pid: 7), AppOuverte(bundle: "app.d", pid: 8),
            AppOuverte(bundle: "com.apple.mail", pid: 6),
        ]
        var reglages = mt.barres.reglages
        reglages.appsSansFenetre = .ouvertes
        reglages.porteeBureaux = .unifie
        reglages.autresEcransAuSurvol = true
        reglages.survol = .clicSeulement
        reglages.logosAutresBureauxActifs = true
        mt.barres.reglages = reglages
        mt.barres.operationsBureaux.signaler = { XCTFail("échec signalé : \($0.texte)") }
        mt.barres.operationsBureaux.annoncer = { _ in }
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return (mt, attente)
    }

    /// La souris à l'abscisse d'écran `x`, montrée au contrôleur puis à la vue (dans son repère, qui suit la fenêtre).
    private func souris(_ mt: Montage, ecran x: CGFloat) throws {
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        mt.ecrans.souris = CGPoint(x: x, y: barre.cadre.midY)
        barre.panel.vue.suivre(point: NSPoint(x: x - barre.panel.frame.minX, y: barre.panel.vue.hauteurBarre / 2))
        mt.barres.finirGlissement("A")
    }

    /// Centre de la pastille du bureau `bureau` à l'écran.
    private func centre(_ mt: Montage, bureau: UInt64) throws -> CGFloat {
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let rang = try XCTUnwrap(barre.contenus.firstIndex { $0.bureau == bureau })
        let pastille = try XCTUnwrap(barre.disposition?.pastilles[safe: rang])
        return barre.cadre.minX + pastille.x + pastille.largeur / 2
    }

    /// Bureau de la pastille que suit le « + ».
    private func suivi(_ mt: Montage) throws -> UInt64 {
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let bouton = try XCTUnwrap(barre.disposition?.boutonAjout, "« + » affiché")
        return try XCTUnwrap(barre.contenus[safe: bouton.apres]?.bureau)
    }

    /// Survol de la première pastille de A jusqu'au « + », puis la souris glisse jusqu'à la dernière de B.
    private func survolerJusquABDeB(_ mt: Montage, _ attente: AttenteFactice) async throws -> CGFloat {
        var x = try centre(mt, bureau: 1)
        try souris(mt, ecran: x)
        await attente.avancer(.milliseconds(300))
        try souris(mt, ecran: x)
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.map(\.bureau).prefix(4), [7, 8, 9, 1], "B arrivé à gauche")
        XCTAssertEqual(try suivi(mt), 4, "le « + » après les bureaux de A")
        let neuf = try centre(mt, bureau: 9)
        while x > neuf {
            x -= 1
            try souris(mt, ecran: x)
        }
        XCTAssertEqual(try suivi(mt), 9, "passé après les bureaux de B")
        return x
    }

    func testDuPlusAuxBureauxDeLAutreEcran_laBarreNeSautePas() async throws {
        let (mt, attente) = monter()
        var x = try await survolerJusquABDeB(mt, attente)
        // Point par point, de la dernière pastille de B, sur le « + », jusqu'au milieu de la première de A.
        var bord = try XCTUnwrap(mt.barres.barres["A"]?.cadre.minX)
        var deplacements: [CGFloat] = []
        let fin = try centre(mt, bureau: 1)
        while x < fin {
            x += 1
            try souris(mt, ecran: x)
            let nouveau = try XCTUnwrap(mt.barres.barres["A"]?.cadre.minX)
            if nouveau != bord {
                deplacements.append(nouveau - bord)
                bord = nouveau
            }
        }
        XCTAssertEqual(try suivi(mt), 4, "le « + » est revenu après les bureaux de A")
        let rangUn = try XCTUnwrap(mt.barres.barres["A"]?.contenus.firstIndex { $0.bureau == 1 })
        XCTAssertEqual(mt.barres.barres["A"]?.panel.vue.survolee, rangUn, "la souris est sur la première pastille de A")
        // Les bureaux de B laissent vide la place du « + » parti (`placesAjoutGardees`) : la barre ne bouge pas. Avant,
        // ils la refermaient en glissant vers la souris, et la barre avançait de cette place à chaque aller-retour.
        XCTAssertEqual(deplacements, [], "aucun déplacement")
        let ligne = try XCTUnwrap(mt.barres.suiviVise.lignes().first)
        XCTAssertTrue(ligne.hasSuffix("déplacement max 0.0 pt") || ligne.hasSuffix("déplacement max 0.5 pt"), ligne)
    }

    /// Le « + » ne suit la première pastille de A qu'une fois la souris sur elle au repos : avant, il reste après les
    /// bureaux de B (la loupe qui la montrait déjà sous la souris le faisait partir trop tôt, et la barre se recalait
    /// sur lui).
    func testEntreeDepuisLePlus_lePlusNeSuitQueLaSourisAuRepos() async throws {
        let (mt, attente) = monter()
        var x = try await survolerJusquABDeB(mt, attente)
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let rangUn = try XCTUnwrap(mt.barres.barres["A"]?.contenus.firstIndex { $0.bureau == 1 })
        let fin = try centre(mt, bureau: 1)
        while try suivi(mt) != 4 {
            guard x < fin else {
                XCTFail("le « + » n'a jamais suivi les bureaux de A")
                return
            }
            let barre = try XCTUnwrap(mt.barres.barres["A"])
            let pastille = try XCTUnwrap(barre.disposition?.pastilles[safe: rangUn])
            let debutAuRepos = barre.cadre.minX + pastille.x
                - mt.barres.parametresMiseEnPage(de: "A").ecartPastilles / 2
            x += 1
            try souris(mt, ecran: x)
            if try suivi(mt) == 4 {
                XCTAssertGreaterThanOrEqual(x, debutAuRepos, "la souris est sur la pastille au repos")
                XCTAssertEqual(vue.survolee, rangUn, "et la survole")
            }
        }
    }
}
