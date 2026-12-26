import XCTest
@testable import TopDock

/// Apps lancées, réglées à la main.
@MainActor
final class AppsOuvertesFactices: AppsOuvertes {
    var apps: [AppOuverte] = []
    var changement: (@MainActor () -> Void)?
    private(set) var demarre = false
    private(set) var ouvertes: [String] = []
    private(set) var rouvertes: [String] = []

    func demarrer() {
        demarre = true
    }

    func arreter() {
        demarre = false
    }

    func ouvrir(_ bundle: String) {
        ouvertes.append(bundle)
    }

    func rouvrir(_ bundle: String) {
        rouvertes.append(bundle)
    }

    func pid(de bundle: String) -> pid_t? {
        apps.first { $0.bundle == bundle }?.pid
    }

    func changer(_ apps: [AppOuverte]) {
        self.apps = apps
        changement?()
    }
}

/// Étagère des apps sans fenêtre : place (en dernier, elle cède d'abord), import du Dock, contenu,
/// clics et survol.
@MainActor
final class EtagereTests: XCTestCase {
    private let parametres = ParametresMiseEnPage.standard

    func testAjouterEtagere_entiereChevaucheePlusNPuisRien() throws {
        let large = PlaceBarre(largeurEcran: 2560, finMenus: 400, debutIcones: 600)
        let base = try XCTUnwrap(parametres.disposer(logos: [3, 1], place: large))
        let avec = try XCTUnwrap(parametres.ajouterEtagere(base, logos: 4, place: large))
        XCTAssertEqual(avec.pastilles.count, 3)
        XCTAssertEqual(Array(avec.pastilles.prefix(2)), base.pastilles, "les pastilles ne changent pas")
        XCTAssertEqual(avec.pastilles[2].largeur, parametres.largeurEtagere(4))
        XCTAssertEqual(avec.pastilles[2].logos.reste, 0)

        // Juste la place de la barre et d'une petite étagère : ses icônes cèdent (« +n »).
        let juste = base.largeur + parametres.ecartPastilles + 40 + 2 * base.marge
        let etroite = PlaceBarre(largeurEcran: juste, finMenus: 0, debutIcones: 0)
        let base2 = try XCTUnwrap(parametres.disposer(logos: [3, 1], place: etroite))
        let reduite = try XCTUnwrap(parametres.ajouterEtagere(base2, logos: 8, place: etroite))
        XCTAssertGreaterThan(reduite.pastilles[2].logos.reste, 0)
        XCTAssertLessThanOrEqual(reduite.x + reduite.largeur, juste - base2.marge)

        let pleine = PlaceBarre(largeurEcran: base2.largeur + 2 * base2.marge + 10, finMenus: 0, debutIcones: 0)
        let base3 = try XCTUnwrap(parametres.disposer(logos: [3, 1], place: pleine))
        XCTAssertNil(parametres.ajouterEtagere(base3, logos: 2, place: pleine), "pas même le « +n » : cachée")
    }

    func testDock_identifiantsDesTuiles() {
        let tuiles: [[String: Any]] = [
            ["tile-data": ["bundle-identifier": "com.apple.mail"]],
            ["tile-data": ["file-label": "sans identifiant"]],
            ["tile-data": ["bundle-identifier": "com.apple.Notes"]],
        ]
        XCTAssertEqual(AppsDuDock.extraire(tuiles), ["com.apple.mail", "com.apple.Notes"])
    }

    func testDonnees_garderImporter() {
        let apps = DonneesApps()
        apps.garder("a")
        apps.garder("a")
        XCTAssertEqual(apps.importer(["a", "b", "c"]), 2)
        XCTAssertEqual(apps.gardees, ["a", "b", "c"])
        apps.neplusGarder("b")
        XCTAssertEqual(apps.gardees, ["a", "c"])
        apps.oublierGardees()
        XCTAssertTrue(apps.gardees.isEmpty)
    }

    func testIdEtagere_stableEtHorsDesNumerosDeMacOS() {
        XCTAssertEqual(ContenuPastille.idEtagere("com.apple.mail"), ContenuPastille.idEtagere("com.apple.mail"))
        XCTAssertNotEqual(ContenuPastille.idEtagere("com.apple.mail"), ContenuPastille.idEtagere("com.apple.Notes"))
        XCTAssertGreaterThanOrEqual(ContenuPastille.idEtagere("x"), ContenuPastille.premierIdEtagere)
    }

    // MARK: Barre

    private let source = AppsOuvertesFactices()
    private let donnees = DonneesApps()

    private func monter(_ reglage: Reglages.AppsSansFenetre = .ouvertesEtGardees) -> Montage {
        let mt = Montage(apps: donnees, appsOuvertes: source)
        mt.index.fenetresParBureau[1] = [Fenetre(id: 10, pid: 4, bundle: "app.a")]
        source.apps = [
            AppOuverte(bundle: "app.a", pid: 4),
            AppOuverte(bundle: "com.apple.finder", pid: 5),
            AppOuverte(bundle: "com.apple.mail", pid: 6),
        ]
        donnees.garder("com.garde")
        var reglages = mt.barres.reglages
        reglages.appsSansFenetre = reglage
        mt.barres.reglages = reglages
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return mt
    }

    private func etagere(_ mt: Montage) -> ContenuPastille? {
        mt.barres.barres["A"]?.contenus.last.flatMap { $0.etagere ? $0 : nil }
    }

    /// Menu de l'icône : l'étagère n'est pas un bureau, elle n'y a pas de ligne « Bureau 0 ».
    func testMenuDeLIcone_etagereAbsente() {
        let mt = monter()
        mt.barres.rafraichir(force: true)
        XCTAssertNotNil(etagere(mt))
        let titres = mt.barres.elementsMenuBureaux(noms: [:]).map(\.title)
        XCTAssertTrue(titres.contains { $0.hasPrefix("Bureau 1 ") })
        XCTAssertFalse(titres.contains { $0.hasPrefix("Bureau 0 ") }, "\(titres)")
    }

    /// Le séparateur suit le bord gauche de l'étagère poussée par la loupe, même quand les couleurs sont
    /// reposées (la pastille survolée se teinte) : il revenait à sa place du repos, et sautait d'une pastille
    /// survolée à l'autre.
    func testSeparateur_suitLEtagerePousseeParLaLoupe() throws {
        let mt = monter()
        mt.barres.reglages.extensionAuSurvol = false
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        try mt.sourisSurLaBarre("A")
        let logo = try XCTUnwrap(vue.cadreReposLogo(10, bureau: 1))
        vue.suivre(point: CGPoint(x: logo.midX, y: 12))
        XCTAssertTrue(vue.loupeActive)
        let calques = try XCTUnwrap(vue.calques(du: ContenuPastille.bureauEtagere))
        let decalage = try XCTUnwrap(calques.etendue?.decalage)
        XCTAssertGreaterThan(decalage, 0, "poussée par la loupe")
        let trait = try XCTUnwrap(calques.fond.sublayers?.first { $0.name == BarreVue.nomSeparateurEtagere })
        XCTAssertEqual(trait.frame.minX, decalage, accuracy: 0.01)
        mt.barres.colorer()
        XCTAssertEqual(trait.frame.minX, decalage, accuracy: 0.01, "toujours au bord gauche affiché de l'étagère")
        vue.arreterLoupe()
        XCTAssertEqual(trait.frame.minX, 0, accuracy: 0.01, "au repos, à sa place")
    }

    func testEtagere_gardeesPuisOuvertesSansFenetre_sansFinder() throws {
        let mt = monter()
        XCTAssertTrue(source.demarre)
        let contenu = try XCTUnwrap(etagere(mt))
        XCTAssertEqual(contenu.fenetres.map(\.bundle), ["com.garde", "com.apple.mail"], "app.a a une fenêtre")
        XCTAssertEqual(contenu.fenetres.map(\.pid), [0, 6], "gardée éteinte, ouverte")
        XCTAssertTrue(mt.barres.lignesEtagere().first?.hasPrefix("Étagère A : x ") == true)
        XCTAssertFalse(mt.barres.descriptionPastilles().contains { $0.contains("\(ContenuPastille.bureauEtagere)") })

        // Mail ouvre une fenêtre : elle quitte l'étagère.
        mt.index.fenetresParBureau[1]?.append(Fenetre(id: 11, pid: 6, bundle: "com.apple.mail"))
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(etagere(mt)?.fenetres.map(\.bundle), ["com.garde"])
    }

    func testOuvertesSeules_sansLesGardees_etCoupe() {
        let mt = monter(.ouvertes)
        XCTAssertEqual(etagere(mt)?.fenetres.map(\.bundle), ["com.apple.mail"])
        var reglages = mt.barres.reglages
        reglages.appsSansFenetre = .non
        mt.barres.reglages = reglages
        XCTAssertNil(etagere(mt))
        XCTAssertFalse(source.demarre, "coupé : rien ne suit les apps")
    }

    func testClicEtSurvol_ouvreLApp_sansChangerDeBureau() throws {
        let mt = monter()
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let rang = barre.contenus.count - 1
        let mail = try XCTUnwrap(etagere(mt)?.fenetres.last)
        let demandes = mt.demandes
        mt.barres.entrer(identifiant: "A", index: rang)
        mt.barres.cliquer(identifiant: "A", index: rang)
        XCTAssertEqual(mt.demandes, demandes, "l'étagère n'est pas un bureau")
        mt.barres.cliquerLogo(identifiant: "A", index: rang, fenetre: mail.id)
        XCTAssertEqual(source.rouvertes, ["com.apple.mail"], "comme dans le Dock : une app sans fenêtre en montre une")
        XCTAssertEqual(source.ouvertes, [], "pas seulement mise au premier plan")
    }

    /// Comme dans le Dock, une app ouverte de l'étagère se quitte depuis son menu ; une app gardée éteinte n'a
    /// rien à quitter.
    func testMenu_quitterUneAppOuverte_pasUneEteinte() throws {
        let mt = monter()
        let contenu = try XCTUnwrap(etagere(mt))
        let mail = try XCTUnwrap(contenu.fenetres.last)
        let menu = mt.barres.menuEtagere(contenu, fenetre: mail.id, identifiant: "A")
        XCTAssertEqual(menu.items.map(\.title).prefix(4), ["App 6", "Ouvrir App 6", "", "Quitter"])
        try mt.barres.menus.choisir(XCTUnwrap(menu.items.first { $0.title == "Quitter" }))
        XCTAssertEqual(mt.actions.quittees, [6])

        let garde = try XCTUnwrap(contenu.fenetres.first)
        XCTAssertEqual(garde.pid, 0, "gardée éteinte")
        let eteinte = mt.barres.menuEtagere(contenu, fenetre: garde.id, identifiant: "A")
        XCTAssertFalse(eteinte.items.contains { $0.title.hasPrefix("Quitter") })
        XCTAssertEqual(eteinte.items.map(\.title).prefix(4), ["com.garde", "Ouvrir com.garde", "", "Garder l'app"])
    }

    /// La barre n'est pas redisposée tant que la souris y est : « Quitter » suit le processus de l'app à
    /// l'ouverture du menu, pas celui de la dernière disposition.
    func testMenu_quitterRelitLeProcessus() throws {
        let mt = monter()
        let contenu = try XCTUnwrap(etagere(mt))
        let mail = try XCTUnwrap(contenu.fenetres.last)
        let garde = try XCTUnwrap(contenu.fenetres.first)
        // Mail relancé et l'app gardée lancée, sans nouvelle disposition.
        source.apps = source.apps.filter { $0.bundle != "com.apple.mail" }
            + [AppOuverte(bundle: "com.apple.mail", pid: 66), AppOuverte(bundle: "com.garde", pid: 9)]
        let relance = mt.barres.menuEtagere(contenu, fenetre: mail.id, identifiant: "A")
        try mt.barres.menus.choisir(XCTUnwrap(relance.items.first { $0.title == "Quitter" }))
        let lancee = mt.barres.menuEtagere(contenu, fenetre: garde.id, identifiant: "A")
        try mt.barres.menus.choisir(XCTUnwrap(lancee.items.first { $0.title == "Quitter" }))
        XCTAssertEqual(mt.actions.quittees, [66, 9])

        // Mail quitté entre-temps : rien à quitter.
        source.apps = source.apps.filter { $0.bundle != "com.apple.mail" }
        let quittee = mt.barres.menuEtagere(contenu, fenetre: mail.id, identifiant: "A")
        XCTAssertFalse(quittee.items.contains { $0.title.hasPrefix("Quitter") })
    }

    /// La fenêtre rouverte naît sur le bureau montré par le survol : la sortie ne repart pas au bureau de départ.
    func testClicPendantUnSurvol_onResteSurLeBureauMontre() throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertEqual(mt.barres.survol?.vu, 3)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let mail = try XCTUnwrap(etagere(mt)?.fenetres.last)
        mt.barres.cliquerLogo(identifiant: "A", index: barre.contenus.count - 1, fenetre: mail.id)
        mt.sourisAilleurs()
        mt.barres.quitterPastille()
        XCTAssertEqual(source.rouvertes, ["com.apple.mail"])
        XCTAssertFalse(mt.demandes.contains(1), "aucun retour au bureau de départ")
    }

    /// Bug : pendant un survol, une fenêtre fermée reconstruisait les pastilles sans leur étagère ; l'étagère
    /// devenait une pastille numérotée, ses icônes disparaissaient et la barre se resserrait à gauche.
    func testFenetreFermeePendantUnSurvol_lEtagereReste() throws {
        let mt = monter()
        mt.index.fenetresParBureau[1]?.append(Fenetre(id: 12, pid: 4, bundle: "app.a"))
        mt.barres.rafraichir(force: true)
        let avant = try XCTUnwrap(etagere(mt))
        mt.barres.entrer(identifiant: "A", index: 0)
        mt.index.fenetresParBureau[1]?.removeLast()
        mt.barres.rafraichir()
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(etagere(mt), avant, "l'étagère garde ses icônes pendant le survol")
        XCTAssertEqual(barre.contenus.first?.fenetres.map(\.id), [10], "la fenêtre fermée est retirée")
        let disposition = try XCTUnwrap(barre.disposition)
        XCTAssertTrue(disposition.valide(pour: barre.contenus.count))
        XCTAssertEqual(disposition.pastilles.last?.sansNumero, true)
    }

    /// Bug : « le courant, les autres au survol » ne révélait rien dès que l'étagère était là.
    func testCourantPuisTousAuSurvol_avecLEtagere_lesAutresApparaissent() throws {
        let mt = monter()
        var reglages = mt.barres.reglages
        reglages.bureauxMontres = .courantPuisTousAuSurvol
        mt.barres.reglages = reglages
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.count, 2, "le bureau courant et l'étagère")
        mt.barres.entrer(identifiant: "A", index: 0)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(barre.contenus.map(\.bureau).prefix(3), [1, 2, 3], "les autres bureaux révélés")
        XCTAssertEqual(barre.contenus.last?.etagere, true, "l'étagère au bout")
        XCTAssertTrue(try XCTUnwrap(barre.disposition).valide(pour: barre.contenus.count))
    }

    func testEtendre_etagereSansNumero() {
        let parametres = ParametresMiseEnPage.standard
        let place = PlaceBarre(largeurEcran: 1920, finMenus: 400, debutIcones: 400)
        guard let base = parametres.disposer(logos: [1], place: place),
              let avec = parametres.ajouterEtagere(base, logos: 3, place: place)
        else {
            return XCTFail("disposition")
        }
        let etendue = parametres.etendre(avec, logos: [5, 3], ancre: 0, largeurEcran: 1920, boutonAjout: 1)
        XCTAssertEqual(etendue?.pastilles.last?.sansNumero, true)
        XCTAssertEqual(etendue?.pastilles.last?.logos.positions.first, ParametresMiseEnPage.finPastille)
        XCTAssertFalse(DispositionBarre(x: .nan, largeur: 10, pastilles: [], marge: 0).valide(pour: 0))
    }

    /// Ce qui peut céder : sans « +n », l'étagère est entière ou cachée ; sans pouvoir se cacher, les
    /// pastilles lui font place.
    func testCessions_plusNEtSeCacher() throws {
        let mt = monter()
        source.apps += (1 ... 12).map { AppOuverte(bundle: "app.\($0)", pid: pid_t(100 + $0)) }
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 800, debutIcones: 800)
        mt.barres.rafraichir(force: true)
        let reste = etagere(mt).flatMap { _ in mt.barres.barres["A"]?.disposition?.pastilles.last?.logos.reste }
        XCTAssertEqual(reste.map { $0 > 0 }, true, "à l'étroit : l'étagère en « +n »")
        var reglages = mt.barres.reglages
        reglages.etagerePlusN = false
        mt.barres.reglages = reglages
        XCTAssertNil(etagere(mt), "sans « +n » : cachée")
        reglages.etagereSeCache = false
        mt.barres.reglages = reglages
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertNotNil(etagere(mt), "ne peut pas se cacher : les pastilles lui font place")
        XCTAssertTrue(try XCTUnwrap(barre.disposition).valide(pour: barre.contenus.count))
    }

    func testVoiceOver_ouvreUneAppDeLEtagere() throws {
        let mt = monter()
        let mail = try XCTUnwrap(etagere(mt)?.fenetres.last)
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        XCTAssertTrue(try vue.logoAccessible(mail.id).accessibilityPerformPress())
        XCTAssertEqual(source.rouvertes, ["com.apple.mail"])
    }
}
