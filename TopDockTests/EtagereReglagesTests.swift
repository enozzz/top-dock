import XCTest
@testable import TopDock

/// Étagère : nom des apps sans processus (bulle de la loupe, menus), étagère cachée au repos et montrée au
/// survol, opacité de ses icônes.
@MainActor
final class EtagereReglagesTests: XCTestCase {
    private let source = AppsOuvertesFactices()
    private let donnees = DonneesApps()

    private func monter(_ changer: (inout Reglages) -> Void = { _ in }) -> Montage {
        let mt = Montage(apps: donnees, appsOuvertes: source)
        mt.index.fenetresParBureau[1] = [Fenetre(id: 10, pid: 4, bundle: "app.a")]
        source.apps = [AppOuverte(bundle: "app.a", pid: 4), AppOuverte(bundle: "com.apple.mail", pid: 6)]
        donnees.garder("com.apple.AppStore")
        var reglages = mt.barres.reglages
        reglages.appsSansFenetre = .ouvertesEtGardees
        changer(&reglages)
        mt.barres.reglages = reglages
        mt.barres.rafraichir(force: true)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return mt
    }

    private func etagere(_ mt: Montage, _ ecran: String = "A") -> ContenuPastille? {
        mt.barres.barres[ecran]?.contenus.first(where: \.etagere)
    }

    /// Opacités des icônes de l'étagère, arrondies au centième.
    private func opacites(_ mt: Montage, _ ecran: String = "A") throws -> [Float] {
        let contenu = try XCTUnwrap(etagere(mt, ecran))
        let calques = try XCTUnwrap(mt.barres.barres[ecran]?.panel.vue.calques(du: ContenuPastille.bureauEtagere))
        return try contenu.fenetres.map { try XCTUnwrap(calques.logos[$0.id]).opacity }
            .map { ($0 * 100).rounded() / 100 }
    }

    // MARK: Noms

    /// Bug : la bulle d'une app gardée éteinte disait « com.apple.AppStore » au lieu de « App Store ».
    func testBulle_appEteinte_leNomDeSonPaquet() throws {
        let mt = monter()
        mt.actions.nomsPaquets = ["com.apple.AppStore": "App Store"]
        let gardee = try XCTUnwrap(etagere(mt)?.fenetres.first { $0.bundle == "com.apple.AppStore" })
        XCTAssertEqual(gardee.pid, 0, "éteinte")
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        XCTAssertEqual(vue.titre?(gardee), "App Store", "pas l'identifiant du bundle")
        XCTAssertEqual(mt.barres.nomEtagere(gardee), "App Store", "le menu aussi")
        XCTAssertEqual(vue.titre?(gardee), "App Store")
        XCTAssertEqual(mt.actions.lecturesPaquet, 1, "lu une seule fois")
    }

    /// Une icône placée n'a qu'un numéro de processus fictif : son nom vient aussi de son paquet.
    func testIconePlacee_leNomDeSonPaquet() {
        let mt = monter()
        mt.actions.nomsPaquets = ["com.apple.Photos": "Photos"]
        let placee = Fenetre(id: 0xE000_0001, pid: -1, bundle: "com.apple.Photos")
        XCTAssertEqual(mt.barres.nomApp(placee), "Photos")
        XCTAssertEqual(mt.barres.nomApp(Fenetre(id: 2, pid: -2, bundle: "inconnue")), "inconnue", "app introuvable")
    }

    func testNomsApps_sansProcessusOuQuittee_nomDuPaquetGardeParBundle() {
        var noms = NomsApps()
        var lectures = 0
        let paquet: (String) -> String? = { bundle in
            lectures += 1
            return bundle == "com.apple.AppStore" ? "App Store" : nil
        }
        let eteinte = Fenetre(id: 1, pid: 0, bundle: "com.apple.AppStore")
        XCTAssertEqual(noms.nom(eteinte, lire: { _ in "Processus" }, paquet: paquet), "App Store", "pas de processus 0")
        XCTAssertEqual(noms.nom(eteinte, lire: { _ in nil }, paquet: paquet), "App Store")
        XCTAssertEqual(lectures, 1, "gardé par bundle")
        let quittee = Fenetre(id: 2, pid: 8, bundle: "com.apple.AppStore")
        XCTAssertEqual(noms.nom(quittee, lire: { _ in nil }, paquet: paquet), "App Store", "app quittée")
        XCTAssertEqual(noms.nom(Fenetre(id: 3, pid: 9, bundle: "app.b"), lire: { _ in "B" }, paquet: paquet), "B")
        noms.garder([])
        XCTAssertEqual(noms.nom(eteinte, lire: { _ in nil }, paquet: paquet), "App Store")
        XCTAssertEqual(lectures, 1, "les noms des paquets restent")
    }

    /// App désinstallée : son paquet n'est pas recherché à chaque disposition, mais de nouveau après un changement des
    /// fenêtres (elle a pu être réinstallée).
    func testNomsApps_paquetIntrouvable_retenuJusquAuChangementDesFenetres() {
        var noms = NomsApps()
        var lectures = 0
        let paquet: (String) -> String? = { _ in
            lectures += 1
            return nil
        }
        let disparue = Fenetre(id: 1, pid: 0, bundle: "app.partie")
        XCTAssertEqual(noms.nom(disparue, lire: { _ in nil }, paquet: paquet), "app.partie")
        XCTAssertEqual(noms.nom(disparue, lire: { _ in nil }, paquet: paquet), "app.partie")
        XCTAssertEqual(lectures, 1)
        noms.garder([])
        XCTAssertEqual(noms.nom(disparue, lire: { _ in nil }, paquet: { _ in "Revenue" }), "Revenue")
        XCTAssertEqual(noms.nombre, 1)
    }

    // MARK: Cachée au repos

    func testCacheeAuRepos_montreeAuSurvol_cacheeApresLaSortie() throws {
        let mt = monter { $0.etagereAuSurvol = true }
        XCTAssertNil(etagere(mt), "au repos : cachée")
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 0)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(barre.contenus.last?.etagere, true, "au survol : au bout de la barre")
        XCTAssertEqual(etagere(mt)?.fenetres.map(\.bundle), ["com.apple.AppStore", "com.apple.mail"])
        XCTAssertTrue(try XCTUnwrap(barre.disposition).valide(pour: barre.contenus.count))
        XCTAssertEqual(try opacites(mt), [0.55, 0.6], "ses couleurs, apps éteinte puis ouverte")
        mt.sourisAilleurs()
        mt.barres.quitterPastille()
        XCTAssertNil(mt.barres.survol)
        XCTAssertNil(etagere(mt), "la souris partie : cachée")
    }

    /// Les apps gardées de l'étagère viennent avec elle, quel que soit leur propre choix.
    func testCacheeAuRepos_avecSesAppsGardeesAuSurvol() throws {
        let mt = monter {
            $0.etagereAuSurvol = true
            $0.gardeesSansBureau = .auSurvol
        }
        XCTAssertNil(etagere(mt))
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 0)
        XCTAssertEqual(etagere(mt)?.fenetres.map(\.bundle), ["com.apple.AppStore", "com.apple.mail"])
    }

    /// VoiceOver n'a pas de survol : l'étagère reste montrée, ses apps gardées « au survol » comprises.
    func testCacheeAuRepos_avecVoiceOver_montree() {
        let mt = monter {
            $0.etagereAuSurvol = true
            $0.gardeesSansBureau = .auSurvol
        }
        mt.barres.voiceOverActif = { true }
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(etagere(mt)?.fenetres.map(\.bundle), ["com.apple.AppStore", "com.apple.mail"])
    }

    /// Revenue à chaque survol, l'étagère ne relit pas ses icônes : la vue les garde pendant qu'elle est cachée.
    func testCacheeAuRepos_iconesLuesUneSeuleFois() throws {
        let mt = monter { $0.etagereAuSurvol = true }
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        var lectures: [String] = []
        vue.icone = { bundle in
            lectures.append(bundle)
            return NSImage(size: NSSize(width: 8, height: 8))
        }
        for _ in 0 ..< 2 {
            try mt.sourisSurLaBarre("A")
            mt.barres.entrer(identifiant: "A", index: 0)
            XCTAssertNotNil(etagere(mt))
            mt.sourisAilleurs()
            mt.barres.quitterPastille()
            XCTAssertNil(etagere(mt))
        }
        XCTAssertEqual(lectures.filter { $0 != "app.a" }.sorted(), ["com.apple.AppStore", "com.apple.mail"])
    }

    /// VoiceOver allumé ou coupé en route : l'étagère apparaît ou repart aussitôt, masquage automatique coupé.
    func testCacheeAuRepos_voiceOverAllumeEnRoute() {
        let mt = monter { $0.etagereAuSurvol = true }
        XCTAssertNotNil(mt.barres.observationVoiceOver, "VoiceOver observé, sans masquage automatique")
        XCTAssertNil(etagere(mt))
        mt.barres.voiceOverActif = { true }
        mt.barres.voiceOverChange()
        XCTAssertNotNil(etagere(mt), "VoiceOver allumé : montrée")
        mt.barres.voiceOverActif = { false }
        mt.barres.voiceOverChange()
        XCTAssertNil(etagere(mt), "coupé : cachée")
        var reglages = mt.barres.reglages
        reglages.etagereAuSurvol = false
        mt.barres.reglages = reglages
        XCTAssertNil(mt.barres.observationVoiceOver, "plus utile : plus observé")
    }

    /// Place trop juste au repos : au survol, la barre s'élargit pour elle (« Élargir la barre pour tout montrer »),
    /// comme si elle n'avait pas été cachée.
    func testCacheeAuRepos_sansPlace_montreeAuSurvol() throws {
        let mt = monter { $0.etagereAuSurvol = true }
        let place = PlaceBarre(largeurEcran: 1920, finMenus: 880, debutIcones: 880)
        mt.miseEnPage.placeFixe = place
        mt.barres.rafraichir(force: true)
        let repos = try XCTUnwrap(mt.barres.barres["A"]?.disposition)
        let parametres = mt.barres.parametresMiseEnPage(de: "A")
        XCTAssertNil(parametres.ajouterEtagere(repos, logos: 2, place: place), "aucune place au repos")
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 0)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let disposition = try XCTUnwrap(barre.disposition)
        XCTAssertNotNil(etagere(mt), "montrée au survol")
        XCTAssertTrue(disposition.valide(pour: barre.contenus.count))
        XCTAssertGreaterThanOrEqual(disposition.x, 0)
        XCTAssertLessThanOrEqual(disposition.x + disposition.largeur, 1920, "dans l'écran")
    }

    /// Survol commencé sur la pastille d'un autre écran, en « clic seulement » : l'étagère révélée prend ses couleurs.
    func testCacheeAuRepos_survolDepuisUnAutreEcran_colore() throws {
        let mt = Montage(
            autresEcrans: [Fabrique.ecran("A", x: 0, largeur: 2560), Fabrique.ecran("B", x: -1920)],
            apps: donnees,
            appsOuvertes: source
        )
        mt.index.fenetresParBureau = [1: [Fenetre(id: 10, pid: 4, bundle: "app.a")]]
        source.apps = [AppOuverte(bundle: "app.a", pid: 4), AppOuverte(bundle: "com.apple.mail", pid: 6)]
        var reglages = mt.barres.reglages
        reglages.porteeBureaux = .unifie
        reglages.survol = .clicSeulement
        reglages.appsSansFenetre = .ouvertes
        reglages.etagereAuSurvol = true
        reglages.opaciteEtagere = 0.8
        mt.barres.reglages = reglages
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let rang = try XCTUnwrap(barre.contenus.firstIndex { $0.ecranAutre != nil }, "pastille de B dans la barre de A")
        let pastille = try XCTUnwrap(barre.disposition?.pastilles[rang])
        mt.ecrans.souris = CGPoint(x: barre.cadre.minX + pastille.x + pastille.largeur / 2, y: barre.panel.frame.midY)
        mt.barres.entrer(identifiant: "A", index: rang)
        XCTAssertEqual(try opacites(mt), [0.8])
    }

    /// Étagère unifiée : révélée sur l'écran principal seul, jamais sur la barre d'un autre écran survolée.
    func testCacheeAuRepos_unifiee_jamaisSurUnAutreEcran() throws {
        let mt = Montage(
            autresEcrans: [Fabrique.ecran("A", x: 0), Fabrique.ecran("B", x: 1920)],
            apps: donnees,
            appsOuvertes: source
        )
        source.apps = [AppOuverte(bundle: "com.apple.mail", pid: 9)]
        var reglages = mt.barres.reglages
        reglages.appsSansFenetre = .ouvertes
        reglages.porteeEtagere = .unifie
        reglages.etagereAuSurvol = true
        mt.barres.reglages = reglages
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        XCTAssertNil(etagere(mt, "A"))
        try mt.sourisSurLaBarre("B")
        mt.barres.entrer(identifiant: "B", index: 0)
        XCTAssertNil(etagere(mt, "B"), "pas sur l'autre écran")
        XCTAssertNil(etagere(mt, "A"), "ni sur l'écran principal, qui n'est pas survolé")
        mt.sourisAilleurs()
        mt.barres.quitterPastille()
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 0)
        XCTAssertNotNil(etagere(mt, "A"))
    }

    // MARK: Opacité

    func testOpacite_appOuverteEtAppEteinte() throws {
        donnees.placer(IconePlacee(bundle: "com.apple.Photos", lieu: .bureau(ecran: "A", numero: 1)))
        let mt = monter { $0.opaciteEtagere = 0.9 }
        let pastille = try XCTUnwrap(mt.barres.barres["A"]?.contenus.first)
        let placee = try XCTUnwrap(pastille.fenetres.first { $0.bundle == "com.apple.Photos" }, "icône placée")
        let logoPlace = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue.calques(du: pastille.bureau)?.logos[placee.id])
        XCTAssertEqual(logoPlace.opacity, 0.9 * 11 / 12, accuracy: 0.001, "icône placée d'une app éteinte")
        let contenu = try XCTUnwrap(etagere(mt))
        let calques = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue.calques(du: ContenuPastille.bureauEtagere))
        let eteinte = try XCTUnwrap(contenu.fenetres.first { $0.pid == 0 })
        let ouverte = try XCTUnwrap(contenu.fenetres.first { $0.pid != 0 })
        XCTAssertEqual(try XCTUnwrap(calques.logos[ouverte.id]).opacity, 0.9, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(calques.logos[eteinte.id]).opacity, 0.9 * 11 / 12, accuracy: 0.001)

        var reglages = mt.barres.reglages
        reglages.opaciteEtagere = Reglages.standard.opaciteEtagere
        mt.barres.reglages = reglages
        mt.barres.colorer()
        XCTAssertEqual(try XCTUnwrap(calques.logos[ouverte.id]).opacity, 0.6, accuracy: 0.001, "comme avant")
        XCTAssertEqual(try XCTUnwrap(calques.logos[eteinte.id]).opacity, 0.55, accuracy: 0.001)
    }

    /// « Apps éteintes en couleur » : l'icône de l'app reste en couleur, toujours un peu plus atténuée et sans point ;
    /// coupé, elle repasse en gris.
    func testEteintesEnCouleur_iconeDeLAppPuisGrise() throws {
        donnees.placer(IconePlacee(bundle: "com.apple.Photos", lieu: .bureau(ecran: "A", numero: 1)))
        let mt = monter()
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let couleurs = NSImage(size: NSSize(width: 8, height: 8))
        vue.icone = { _ in couleurs }
        let gardee = try XCTUnwrap(etagere(mt)?.fenetres.first { $0.bundle == "com.apple.AppStore" })
        let pastille = try XCTUnwrap(mt.barres.barres["A"]?.contenus.first)
        let placee = try XCTUnwrap(pastille.fenetres.first { $0.bundle == "com.apple.Photos" })
        let logos = try [
            XCTUnwrap(vue.calques(du: ContenuPastille.bureauEtagere)?.logos[gardee.id]),
            XCTUnwrap(vue.calques(du: pastille.bureau)?.logos[placee.id]),
        ]
        var reglages = mt.barres.reglages
        reglages.eteintesEnCouleur = true
        mt.barres.reglages = reglages
        for logo in logos {
            XCTAssertTrue(logo.contents as? NSImage === couleurs, "en couleur")
            XCTAssertEqual(logo.opacity, 0.55, accuracy: 0.001, "toujours un peu plus atténuée")
            XCTAssertNil(logo.sublayers?.first { $0.name == BarreVue.nomPointEtagere }, "sans point")
        }
        reglages.eteintesEnCouleur = false
        mt.barres.reglages = reglages
        for logo in logos {
            let image = try XCTUnwrap(logo.contents as? NSImage, "en gris")
            XCTAssertFalse(image === couleurs)
        }
    }

    func testReglages_enregistresEtBornes() throws {
        var reglages = Reglages.standard
        reglages.etagereAuSurvol = true
        reglages.opaciteEtagere = 0.35
        let relus = try JSONDecoder().decode(Reglages.self, from: JSONEncoder().encode(reglages))
        XCTAssertTrue(relus.etagereAuSurvol)
        XCTAssertFalse(relus.eteintesEnCouleur)
        XCTAssertEqual(relus.opaciteEtagere, 0.35, accuracy: 0.0001)
        let ancien = try JSONDecoder().decode(Reglages.self, from: Data("{}".utf8))
        XCTAssertFalse(ancien.etagereAuSurvol, "réglages d'avant : étagère toujours montrée")
        XCTAssertFalse(ancien.eteintesEnCouleur, "réglages d'avant : apps éteintes en gris")
        XCTAssertEqual(ancien.opaciteEtagere, 0.6)
        reglages.opaciteEtagere = 5
        XCTAssertEqual(reglages.bornes().opaciteEtagere, Reglages.bornesOpacite.upperBound)
        XCTAssertEqual(Module.etagere.reinitialiser(reglages).etagereAuSurvol, false)
        XCTAssertEqual(Module.apparence.reinitialiser(reglages).opaciteEtagere, 0.6)
    }
}
