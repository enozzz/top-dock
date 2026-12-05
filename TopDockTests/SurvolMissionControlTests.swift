import XCTest
@testable import TopDock

/// Sous Mission Control, macOS anime chaque changement de cadre d'une fenêtre : la barre qui s'élargit au survol y
/// bondissait (rétrécie dans son ancien cadre, puis glissant vers le nouveau). Un survol commencé sous Mission Control
/// garde la fenêtre de la barre telle quelle et ne change pas de bureau ; le clic reste. Réglages : position manuelle,
/// places posées, mode fondu, « clic seulement », bureaux unifiés, autres écrans au survol, deux écrans. Gestes :
/// `SurvolMissionControlGesteTests`.
@MainActor
final class SurvolMissionControlTests: XCTestCase {
    private let source = AppsOuvertesFactices()
    private let donnees = DonneesApps()

    /// A (2560 pt) avec B (1920 pt) à sa gauche : quatre bureaux sur A, trois sur B, des logos et une étagère.
    private func monter(survol: Reglages.Survol = .clicSeulement) -> (Montage, AttenteFactice) {
        let attente = AttenteFactice()
        let mt = Montage(
            autresEcrans: [Fabrique.ecran("A", x: 0, largeur: 2560), Fabrique.ecran("B", x: -1920)],
            bureaux: [Fabrique.bureaux("A", [1, 6, 7, 8], actif: 1), Fabrique.bureaux("B", [205, 15, 16], actif: 16)],
            attente: attente,
            apps: donnees,
            appsOuvertes: source
        )
        mt.apparence.animationsReduites = true
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 2560, finMenus: 489, debutIcones: 833)
        mt.index.fenetresParBureau = [
            1: [Fenetre(id: 10, pid: 4, bundle: "app.a"), Fenetre(id: 11, pid: 5, bundle: "app.b")],
            7: [Fenetre(id: 13, pid: 4, bundle: "app.a")],
            205: [Fenetre(id: 20, pid: 4, bundle: "app.a")],
            16: [Fenetre(id: 30, pid: 30, bundle: "app.30")],
        ]
        source.apps = [AppOuverte(bundle: "app.a", pid: 4), AppOuverte(bundle: "app.b", pid: 5)]
            + (40 ..< 46).map { AppOuverte(bundle: "etagere.\($0)", pid: pid_t($0)) }
        var reglages = mt.barres.reglages
        reglages.appsSansFenetre = .ouvertes
        reglages.porteeBureaux = .unifie
        reglages.autresEcransAuSurvol = true
        reglages.survol = survol
        reglages.logosAutresBureauxActifs = true
        reglages.margeReduite = 20
        reglages.zones.chevauchement = .fondu
        var surcharges = SurchargesEcran()
        surcharges.parties = PlacesParties(bureaux: 724, etagere: 254)
        surcharges.position = PositionBarre(cible: .manuelle, reference: .tout, alignement: .gauche, valeur: 820)
        reglages.surchargesEcrans["A"] = surcharges
        mt.barres.reglages = reglages
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return (mt, attente)
    }

    private func barre(_ mt: Montage, _ ecran: String = "A") throws -> BarresController.Barre {
        try XCTUnwrap(mt.barres.barres[ecran])
    }

    /// Centre à l'écran de la pastille du bureau `bureau`, tel que la barre est disposée.
    private func centre(_ mt: Montage, bureau: UInt64, ecran: String = "A") throws -> CGFloat {
        let barre = try barre(mt, ecran)
        let rang = try XCTUnwrap(barre.contenus.firstIndex { $0.bureau == bureau })
        let pastille = try XCTUnwrap(barre.disposition?.pastilles[safe: rang])
        return barre.cadre.minX + pastille.x + pastille.largeur / 2
    }

    /// La souris arrive de l'extérieur à l'abscisse d'écran `x` (entrée de la vue, puis mouvement).
    private func arriver(_ mt: Montage, ecran x: CGFloat, sur ecran: String = "A") throws {
        let barre = try barre(mt, ecran)
        mt.ecrans.souris = CGPoint(x: x, y: barre.cadre.midY)
        barre.panel.vue.presence?()
        try souris(mt, ecran: x, sur: ecran)
    }

    /// La souris à l'abscisse d'écran `x`, montrée au contrôleur puis à la vue (dans son repère, qui suit la fenêtre).
    private func souris(_ mt: Montage, ecran x: CGFloat, sur ecran: String = "A") throws {
        let barre = try barre(mt, ecran)
        mt.ecrans.souris = CGPoint(x: x, y: barre.cadre.midY)
        barre.panel.vue.suivre(point: NSPoint(x: x - barre.panel.frame.minX, y: barre.panel.vue.hauteurBarre / 2))
    }

    /// La souris quitte la barre : la vue oublie sa pastille et sa loupe, puis le signale (comme `mouseExited`).
    private func partir(_ mt: Montage) throws {
        let vue = try barre(mt).panel.vue
        mt.sourisAilleurs()
        vue.oublierSurvol()
        vue.arreterLoupe()
        mt.barres.quitterPastille()
    }

    func testSousMissionControl_laFenetreDeLaBarreGardeSonCadre() async throws {
        let (mt, attente) = monter()
        mt.fenetres.missionControl = true
        let cadre = try barre(mt).panel.frame
        let vue = try barre(mt).panel.vue
        let centres = try [1, 6, 7, 8].map { try centre(mt, bureau: $0) }

        try arriver(mt, ecran: centres[0])
        XCTAssertTrue(mt.barres.survolSousMissionControl)
        for x in centres + [centres[1]] {
            try souris(mt, ecran: x)
            // Assez pour le « + » et une loupe qui monterait.
            await attente.avancer(.milliseconds(500))
            XCTAssertEqual(try barre(mt).panel.frame, cadre, "x \(x) : la fenêtre garde son cadre")
        }
        XCTAssertFalse(vue.loupeActive, "pas de loupe")
        XCTAssertNil(vue.pastilleLoupe)
        XCTAssertNil(try barre(mt).disposition?.boutonAjout, "pas de « + »")
        XCTAssertFalse(try barre(mt).contenus.contains { $0.ecranAutre != nil }, "pas de pastilles de l'autre écran")
        XCTAssertNil(mt.barres.etatZones.phasesFondu["A"], "le fondu reste")
        XCTAssertEqual(mt.barres.survol?.ecran, "A", "le survol a lieu")
        XCTAssertEqual(mt.barres.pastilleSurvolee?.bureau, 6, "la pastille sous la souris prend sa teinte")

        // Le clic reste.
        let rang = try XCTUnwrap(try barre(mt).contenus.firstIndex { $0.bureau == 7 })
        mt.barres.cliquer(identifiant: "A", index: rang)
        XCTAssertEqual(mt.demandes, [7])

        try partir(mt)
        XCTAssertFalse(mt.barres.survolSousMissionControl, "oublié une fois la souris partie")
    }

    /// Survol par défaut (le bureau montré au survol) : sous Mission Control, qui montre déjà tous les bureaux, le
    /// survol n'en change pas ; la pastille prend sa teinte et le clic emmène.
    func testSousMissionControl_leSurvolNeChangePasDeBureau() async throws {
        let (mt, attente) = monter(survol: .basculeInstantanee)
        mt.fenetres.missionControl = true
        let cadre = try barre(mt).panel.frame
        let centres = try [1, 6, 7, 8].map { try centre(mt, bureau: $0) }
        try arriver(mt, ecran: centres[0])
        for x in centres.dropFirst() {
            try souris(mt, ecran: x)
            await attente.avancer(.milliseconds(500))
        }
        XCTAssertTrue(mt.demandes.isEmpty, "aucun bureau montré au survol")
        XCTAssertEqual(mt.barres.pastilleSurvolee?.bureau, 8)
        XCTAssertEqual(try barre(mt).panel.frame, cadre)
        XCTAssertFalse(try barre(mt).panel.vue.loupeActive)

        let rang = try XCTUnwrap(try barre(mt).contenus.firstIndex { $0.bureau == 7 })
        mt.barres.cliquer(identifiant: "A", index: rang)
        XCTAssertEqual(mt.demandes, [7], "le clic emmène")
        try partir(mt)
        await attente.avancer(.milliseconds(300))
        XCTAssertEqual(mt.demandes, [7], "rien à défaire à la sortie")
    }

    /// La barre de l'autre écran aussi garde son cadre.
    func testSousMissionControl_laBarreDeLAutreEcranGardeSonCadre() async throws {
        let (mt, attente) = monter()
        mt.fenetres.missionControl = true
        let cadre = try barre(mt, "B").panel.frame
        let centres = try [205, 15, 16].map { try centre(mt, bureau: $0, ecran: "B") }
        try arriver(mt, ecran: centres[0], sur: "B")
        for x in centres + [centres[0]] {
            try souris(mt, ecran: x, sur: "B")
            await attente.avancer(.milliseconds(500))
            XCTAssertEqual(try barre(mt, "B").panel.frame, cadre, "x \(x)")
        }
        XCTAssertEqual(mt.barres.survol?.ecran, "B")
        XCTAssertFalse(try barre(mt, "B").panel.vue.loupeActive)
    }

    /// Souris partie sans que la sortie soit vue : le filet du survol oublie Mission Control avec le survol.
    func testSortieManquee_leFiletOublieMissionControl() async throws {
        let (mt, attente) = monter()
        mt.fenetres.missionControl = true
        try arriver(mt, ecran: centre(mt, bureau: 6))
        await attente.avancer(.milliseconds(300))
        XCTAssertNotNil(mt.barres.survol)
        mt.sourisAilleurs()
        await attente.avancer(.milliseconds(800))
        XCTAssertNil(mt.barres.survol)
        XCTAssertFalse(mt.barres.survolSousMissionControl)
    }

    /// Témoin : sans Mission Control, le même survol élargit la fenêtre (autres écrans, « + », loupe).
    func testSansMissionControl_leSurvolElargitLaFenetre() async throws {
        let (mt, attente) = monter()
        let cadre = try barre(mt).panel.frame
        try arriver(mt, ecran: centre(mt, bureau: 1))
        await attente.avancer(.milliseconds(500))
        XCTAssertFalse(mt.barres.survolSousMissionControl)
        XCTAssertTrue(try barre(mt).panel.vue.loupeActive)
        XCTAssertNotEqual(try barre(mt).panel.frame, cadre)
        XCTAssertTrue(try barre(mt).contenus.contains { $0.ecranAutre != nil })
    }

    func testMissionControlReferme_leSurvolSuivantRetrouveLaLoupe() async throws {
        let (mt, attente) = monter()
        mt.fenetres.missionControl = true
        try arriver(mt, ecran: centre(mt, bureau: 1))
        await attente.avancer(.milliseconds(300))
        try partir(mt)
        await attente.avancer(.milliseconds(300))

        mt.fenetres.missionControl = false
        try arriver(mt, ecran: centre(mt, bureau: 1))
        await attente.avancer(.milliseconds(300))
        XCTAssertFalse(mt.barres.survolSousMissionControl)
        XCTAssertTrue(try barre(mt).panel.vue.loupeActive, "la loupe revient")
        XCTAssertTrue(try barre(mt).contenus.contains { $0.ecranAutre != nil }, "l'extension aussi")
    }

    /// Un survol commencé hors de Mission Control n'est pas relu en chemin : rien ne change sous la souris.
    func testMissionControlOuvertPendantLeSurvol_leSurvolContinue() async throws {
        let (mt, attente) = monter()
        try arriver(mt, ecran: centre(mt, bureau: 1))
        await attente.avancer(.milliseconds(300))
        mt.fenetres.missionControl = true
        try barre(mt).panel.vue.presence?()
        XCTAssertFalse(mt.barres.survolSousMissionControl)
        XCTAssertTrue(try barre(mt).panel.vue.loupeActive)
    }

    func testSousMissionControl_pasDAperçus() throws {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.fenetres.missionControl = true
        try mt.sourisSurLaBarre()
        try XCTUnwrap(mt.barres.barres["A"]).panel.vue.presence?()
        try mt.survolerLogo(11)
        XCTAssertEqual(mt.apercus?.panel.isVisible, false, "Mission Control montre déjà les fenêtres")

        mt.sourisAilleurs()
        mt.barres.quitterPastille()
        mt.fenetres.missionControl = false
        try mt.sourisSurLaBarre()
        try XCTUnwrap(mt.barres.barres["A"]).panel.vue.presence?()
        try mt.survolerLogo(11)
        XCTAssertEqual(mt.apercus?.panel.isVisible, true, "hors de Mission Control, ils reviennent")
    }

    /// Mission Control cache la barre de menus : survoler les icônes que Top Dock recouvre n'y dégage rien, et la
    /// fenêtre de la barre, que macOS animerait, garde son cadre. Mission Control refermé, elles se dégagent.
    func testSousMissionControl_leSurvolDesIconesNeDegageRien() async throws {
        let attente = AttenteFactice()
        let souris = SourisMasquageFactice()
        let mt = Montage(attente: attente, sourisZones: souris)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        var maintenant = Date()
        mt.barres.horloge = { maintenant }
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 900, debutIcones: 500)
        mt.index.fenetresParBureau = [1: (0 ..< 40).map { Fenetre(id: CGWindowID(100 + $0), pid: 1, bundle: "a") }]
        mt.miseEnPage.parametres.largeurMaxPastille = 1000
        mt.barres.reglages.zones.chevauchement = .fondu
        mt.barres.reglages.zones.recouvrirIcones = true
        mt.barres.reglages.zones.limiteIcones = 100
        mt.barres.rafraichir()
        mt.barres.finirGlissement("A")
        await attente.avancer(.milliseconds(300))
        XCTAssertEqual(mt.barres.etatZones.zonesFondu["A"]?.fin, 1820)
        let cadre = try XCTUnwrap(mt.barres.barres["A"]?.panel.frame)

        mt.fenetres.missionControl = true
        souris.rappel?(CGPoint(x: 50000 + 1880, y: 10))
        await attente.avancer(.milliseconds(200))
        XCTAssertNil(mt.barres.etatZones.degagees["A"])
        XCTAssertEqual(mt.barres.etatZones.zonesFondu["A"]?.fin, 1820)
        XCTAssertEqual(mt.barres.barres["A"]?.panel.frame, cadre)

        mt.fenetres.missionControl = false
        souris.rappel?(CGPoint(x: 50000 + 1880, y: 400))
        maintenant.addTimeInterval(10)
        souris.rappel?(CGPoint(x: 50000 + 1880, y: 10))
        await attente.avancer(.milliseconds(200))
        XCTAssertEqual(mt.barres.etatZones.degagees["A"], .droite, "la souris revenue dans la zone la dégage")
    }
}
