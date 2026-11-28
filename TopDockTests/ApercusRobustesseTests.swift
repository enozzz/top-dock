import XCTest
@testable import TopDock

/// Aperçus des fenêtres : barre cachée ou retirée, réglages, fenêtres fermées, loupe, VoiceOver,
/// événements réels et barre recréée.
/// Une ouverture d'aperçus qui attend son délai est annulée quand la barre de son écran s'en va.
@MainActor
final class ApercusOuvertureAnnuleeTests: XCTestCase {
    func testEcranRetirePendantLeDelai_aucuneOuverture() async throws {
        let attente = AttenteFactice()
        let mt = MontageApercus(attente: attente)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.regler { $0.delaiApercus = 0.3 }
        try mt.survolerLogo()
        XCTAssertEqual(mt.apercus?.ouvertureEnAttente, true)
        mt.ecrans.ecrans = [mt.ecranB]
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(mt.apercus?.ouvertureEnAttente, false)
        await attente.avancer(.seconds(1))
        XCTAssertNil(mt.apercus?.ouverts)
    }
}

@MainActor
final class ApercusRobustesseTests: XCTestCase {
    private func monter(interception: InterceptionFactice? = nil) -> MontageApercus {
        let montage = MontageApercus(interception: interception)
        addTeardownBlock { @MainActor in montage.barres.masquer() }
        return montage
    }

    // MARK: - Barre cachée ou retirée

    func testPleinEcran_laBarreSeCache_lesAperçusAussi() async throws {
        let interception = InterceptionFactice()
        let mt = monter(interception: interception)
        try mt.survolerLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        let numero = apercus.panel.windowNumber
        mt.espaces.ecrans = [
            BureauxEcran(
                identifiant: "A",
                tous: [
                    Bureau(id: 1, genre: .utilisateur),
                    Bureau(id: 2, genre: .utilisateur),
                    Bureau(id: 3, genre: .utilisateur),
                    Bureau(id: 50, genre: .pleinEcran),
                ],
                actif: 50
            ),
            Fabrique.bureaux("B", [7, 8], actif: 7),
        ]
        mt.sourisAilleurs()
        mt.barres.rafraichir(force: true)
        XCTAssertFalse(apercus.ouvert)
        XCTAssertFalse(apercus.panel.isVisible)
        await attendreQue("zones retirées") { !interception.zones.fenetres.contains(numero) }
        XCTAssertFalse(interception.zones.fenetres.contains(numero), "plus aucun clic avalé")
    }

    func testEcranDebranche_sesAperçusSeFerment_pasCeuxDeLAutre() throws {
        let mt = monter()
        try mt.survolerLogo(80, pastille: 1, ecran: "B")
        let apercus = try XCTUnwrap(mt.apercus)
        XCTAssertEqual(apercus.ouverts?.ecran.identifiant, "B")
        // L'écran A est débranché : les aperçus de B restent.
        mt.ecrans.ecrans = [mt.ecranB]
        mt.espaces.ecrans = [Fabrique.bureaux("B", [7, 8], actif: 8)]
        try mt.sourisSurLaBarre("B")
        mt.barres.rafraichir(force: true)
        XCTAssertTrue(apercus.ouvert)
        // Puis B aussi.
        mt.ecrans.ecrans = []
        mt.barres.rafraichir(force: true)
        XCTAssertFalse(apercus.ouvert)
    }

    func testReglageDecoche_pendantLOuverture_ferme() throws {
        let mt = monter()
        try mt.survolerLogo()
        mt.regler { $0.apercus = false }
        XCTAssertEqual(mt.apercus?.ouvert, false)
        try mt.survolerLogo()
        XCTAssertEqual(mt.apercus?.ouvert, false)
    }

    func testLogosMasques_ferme() throws {
        let mt = monter()
        try mt.survolerLogo()
        mt.regler { $0.logosAffiches = false }
        XCTAssertEqual(mt.apercus?.ouvert, false)
    }

    func testZonesDeLInterception_seulementSiLaBarreEstVisible() throws {
        let mt = monter()
        try mt.survolerLogo()
        var zones = ZonesClic.aucune
        mt.barres.ajouterZonesApercus(&zones)
        XCTAssertEqual(zones.cadres.count, 1)
        mt.barres.barres["A"]?.visible = false
        zones = .aucune
        mt.barres.ajouterZonesApercus(&zones)
        XCTAssertTrue(zones.cadres.isEmpty)
    }

    // MARK: - Fenêtres fermées

    func testFenetreFermee_lesMiniaturesSuivent() throws {
        let mt = monter()
        try mt.survolerLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        mt.index.fenetresParBureau[2] = [
            Fenetre(id: 10, pid: 1, bundle: "app"),
            Fenetre(id: 12, pid: 2, bundle: "autre"),
        ]
        // Souris sur la barre : la miniature de la fenêtre fermée reste à sa place, estompée et inactive.
        mt.barres.rafraichir()
        XCTAssertEqual(apercus.fenetres.map(\.id), [10, 11])
        XCTAssertEqual(apercus.panel.vue.miniaturesEstompees, [1])
        apercus.cliquer(1)
        XCTAssertTrue(apercus.ouvert, "clic sur une miniature estompée : rien")
        XCTAssertTrue(mt.actions.premierPlan.isEmpty)
        // Souris partie : les miniatures suivent.
        mt.sourisAilleurs()
        mt.barres.rafraichir()
        XCTAssertNotEqual(apercus.fenetres.map(\.id), [10, 11])
    }

    func testOrdreDeRecenceChange_rienNEstReconstruit() throws {
        let mt = monter()
        try mt.survolerLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        let disposition = apercus.panel.vue.disposition
        mt.index.fenetresParBureau[2] = [
            Fenetre(id: 11, pid: 1, bundle: "app"), Fenetre(id: 10, pid: 1, bundle: "app"),
            Fenetre(id: 12, pid: 2, bundle: "autre"),
        ]
        mt.barres.rafraichir()
        XCTAssertEqual(apercus.fenetres.map(\.id), [10, 11], "même ensemble : miniatures gardées")
        XCTAssertEqual(apercus.panel.vue.disposition, disposition)
    }

    func testAppQuittee_toutSeFerme_etLesCapturesSontOubliees() throws {
        let mt = monter()
        try mt.survolerLogo()
        mt.attendreCaptures(self)
        let apercus = try XCTUnwrap(mt.apercus)
        mt.index.fenetresParBureau[2] = [Fenetre(id: 12, pid: 2, bundle: "autre")]
        mt.barres.rafraichir()
        XCTAssertFalse(apercus.ouvert)
        XCTAssertNil(mt.captures.connue(10, qualite: .miniature), "captures des fenêtres disparues oubliées")
    }

    func testFenetreDeLAperçuReelFermee_aperçuCache() async throws {
        let mt = monter()
        try mt.survolerLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        apercus.panel.vue.surligner(1)
        apercus.survolerMiniature(1)
        await attendreQue("aperçu réel") { apercus.reel.fenetre != nil }
        XCTAssertEqual(apercus.reel.fenetre, 11)
        mt.index.fenetresParBureau[2] = [Fenetre(id: 10, pid: 1, bundle: "app")]
        mt.barres.rafraichir()
        XCTAssertFalse(apercus.reel.isVisible)
        XCTAssertTrue(apercus.ouvert)
    }

    // MARK: - Loupe

    /// Le panneau s'ouvre à sa hauteur fixe, sous la pastille tenue ; la loupe qui s'ouvre ou se ferme ne
    /// le déplace pas.
    func testLoupe_lePanneauResteAHauteurFixe_etLaBulleEstMasquee() throws {
        let mt = monter()
        try mt.survolerLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertTrue(barre.panel.bulleMasquee)
        let haut = try XCTUnwrap(apercus.ouverts?.haut)
        XCTAssertEqual(haut, barre.cadre.minY - mt.barres.hauteurExtension(barre) - Apercus.ecartBarre)
        XCTAssertEqual(barre.panel.frame.minY, haut + Apercus.ecartBarre, "la fenêtre grandie pour la pastille tenue")
        let avant = apercus.panel.corps
        for loupe in [true, false] {
            mt.barres.agrandir(identifiant: "A", loupe)
            XCTAssertEqual(apercus.ouverts?.haut, haut, "loupe \(loupe)")
            XCTAssertEqual(apercus.panel.corps, avant, "loupe \(loupe)")
            XCTAssertEqual(mt.barres.barres["A"]?.panel.frame.minY, haut + Apercus.ecartBarre, "loupe \(loupe)")
        }
        XCTAssertTrue(apercus.contient(CGPoint(x: apercus.panel.corps.midX, y: barre.cadre.minY - 1)), "le pont")
        apercus.fermer()
        XCTAssertFalse(barre.panel.bulleMasquee)
        // La pastille remonte avec le ressort : la fenêtre garde sa place jusqu'à la fin du retour.
        XCTAssertNil(barre.panel.vue.pastilleTenue)
        XCTAssertEqual(mt.barres.barres["A"]?.panel.frame.minY, haut + Apercus.ecartBarre, "pastille qui remonte")
        mt.barres.finirRetrait("A")
        XCTAssertEqual(mt.barres.barres["A"]?.panel.frame.minY, barre.cadre.minY, "plus de place sous la barre")
    }

    // MARK: - VoiceOver

    func testVoiceOver_boutonsQuiAgissent_libelleDeLApp() async throws {
        let mt = monter()
        try mt.survolerLogo()
        let vue = try XCTUnwrap(mt.apercus?.panel.vue)
        XCTAssertEqual(vue.accessibilityLabel(), "Fenêtres de App 1")
        XCTAssertEqual(vue.boutons.map { $0.accessibilityLabel() }, ["Document 1", "App 1"])
        XCTAssertEqual(vue.boutons.first?.accessibilityRole(), .button)
        XCTAssertEqual(vue.boutons[1].accessibilityPerformPress(), true)
        await attendreQue("premier plan") { !mt.actions.premierPlan.isEmpty }
        XCTAssertEqual(mt.actions.premierPlan.map(\.id), [11])
    }

    func testVoiceOver_cadresSurDeuxRangees() throws {
        let mt = monter()
        let ids = (100 ..< 112).map { CGWindowID($0) }
        mt.index.fenetresParBureau[2] = ids.map { Fenetre(id: $0, pid: 1, bundle: "app") }
        mt.fenetres.descriptions = ids.map { Fabrique.description($0, pid: 1) }
        mt.barres.rafraichir(force: true)
        // Cadre visible étroit : plusieurs rangées.
        var dependances = try XCTUnwrap(mt.barres.dependancesApercus())
        dependances.cadreVisible = { _ in CGRect(x: 50000, y: 0, width: 700, height: 1080) }
        mt.barres.brancherApercus(dependances)
        try mt.survolerLogo(100)
        let vue = try XCTUnwrap(mt.apercus?.panel.vue)
        let disposition = try XCTUnwrap(vue.disposition)
        let rangees = Set(disposition.cellules.map(\.minY)).sorted()
        XCTAssertGreaterThan(rangees.count, 1)
        let premier = try XCTUnwrap(vue.boutons.first?.accessibilityFrame())
        let dernier = try XCTUnwrap(vue.boutons.last?.accessibilityFrame())
        XCTAssertGreaterThan(premier.minY, dernier.minY, "la première rangée est au-dessus (y vers le haut)")
        let panneau = try XCTUnwrap(mt.apercus?.panel.corps)
        for bouton in vue.boutons {
            XCTAssertTrue(panneau.contains(bouton.accessibilityFrame()), "dans le panneau, à l'écran")
        }
    }

    /// Cadres lus à chaque demande (le panneau a bougé) ; `layoutChanged` à chaque ouverture, panneau
    /// remplacé compris ; `uiElementDestroyed` à la fermeture.
    func testVoiceOver_cadresRelusEtNotificationsDOuvertureEtDeFermeture() throws {
        let mt = monter()
        try mt.survolerLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        var recues: [NSAccessibility.Notification] = []
        vue.poster = { _, notification in recues.append(notification) }
        let avant = try XCTUnwrap(vue.boutons.first?.accessibilityFrame())
        apercus.panel.setFrameOrigin(NSPoint(x: apercus.panel.frame.minX + 40, y: apercus.panel.frame.minY))
        let apres = try XCTUnwrap(vue.boutons.first?.accessibilityFrame())
        XCTAssertEqual(apres.minX - avant.minX, 40, accuracy: 0.5, "cadre relu, pas celui de l'ouverture")
        try mt.survolerLogo(12)
        mt.attendre(self, "autre app") { mt.apercus?.fenetres.map(\.id) == [12] }
        XCTAssertEqual(recues, [.layoutChanged], "panneau remplacé : annoncé")
        apercus.fermer()
        XCTAssertEqual(recues.last, .uiElementDestroyed)
    }

    // MARK: - Événements réels et barre recréée

    func testSendEvent_avecDeVraisEvenements() throws {
        let mt = monter()
        let panel = try XCTUnwrap(mt.barres.barres["A"]?.panel)
        let point = try XCTUnwrap(pointSurLeLogo(10, vue: panel.vue))
        var signaux: [String] = []
        panel.suiviLogos.rappel = { index, fenetre in signaux.append("\(index ?? -1):\(fenetre ?? 0)") }
        let dansLaFenetre = NSPoint(x: point.x, y: panel.frame.height - point.y)
        let mouvement = try XCTUnwrap(NSEvent.mouseEvent(
            with: .mouseMoved, location: dansLaFenetre, modifierFlags: [], timestamp: 0,
            windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0
        ))
        panel.sendEvent(mouvement)
        panel.sendEvent(mouvement)
        let sortie = try XCTUnwrap(NSEvent.enterExitEvent(
            with: .mouseExited, location: dansLaFenetre, modifierFlags: [], timestamp: 0,
            windowNumber: panel.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil
        ))
        panel.sendEvent(sortie)
        XCTAssertEqual(signaux, ["1:10", "-1:0"], "une fois par logo, puis la sortie")
    }

    func testBarreRecreee_lesAperçusSOuvrentEncore() throws {
        let mt = monter()
        let ancien = try XCTUnwrap(mt.barres.barres["A"]?.panel)
        mt.barres.remplacerPanneau("A", espaces: mt.espaces.lire())
        let panel = try XCTUnwrap(mt.barres.barres["A"]?.panel)
        XCTAssertFalse(panel === ancien)
        let point = try XCTUnwrap(pointSurLeLogo(10, vue: panel.vue))
        try mt.sourisSurLaBarre()
        mt.barres.entrer(identifiant: "A", index: 1)
        panel.suiviLogos.suivre(point: point, vue: panel.vue)
        XCTAssertEqual(mt.apercus?.ouvert, true)
        XCTAssertEqual(mt.apercus?.fenetres.map(\.id), [10, 11])
    }

    /// Point de la vue sur le logo d'une fenêtre (balayage de la bande des pastilles).
    private func pointSurLeLogo(_ fenetre: CGWindowID, vue: BarreVue) -> NSPoint? {
        let y = vue.hauteurBarre / 2
        for x in stride(from: CGFloat(0), to: vue.bounds.width, by: 1) {
            let candidat = NSPoint(x: x, y: y)
            if let index = vue.pastille(a: candidat), vue.fenetre(a: candidat, pastille: index) == fenetre {
                return candidat
            }
        }
        return nil
    }
}
