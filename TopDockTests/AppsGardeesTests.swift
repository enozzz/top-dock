import XCTest
@testable import TopDock

/// Apps gardées : un seul sous-menu de lieux, visibilité au survol, sans doublon.
@MainActor
final class AppsGardeesTests: XCTestCase {
    private let source = AppsOuvertesFactices()
    private let donnees = DonneesApps()

    private func monter(_ changer: (inout Reglages) -> Void = { _ in }) -> Montage {
        let mt = Montage(apps: donnees, appsOuvertes: source)
        mt.index.fenetresParBureau[1] = [Fenetre(id: 10, pid: 4, bundle: "app.a")]
        source.apps = [AppOuverte(bundle: "app.a", pid: 4)]
        var reglages = mt.barres.reglages
        reglages.appsSansFenetre = .ouvertesEtGardees
        changer(&reglages)
        mt.barres.reglages = reglages
        mt.barres.rafraichir(force: true)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return mt
    }

    private func etagere(_ mt: Montage) -> [String] {
        mt.barres.barres["A"]?.contenus.first(where: \.etagere)?.fenetres.map(\.bundle) ?? []
    }

    func testSousMenu_lieuxCochesEtNePlusGarder() throws {
        let mt = monter()
        donnees.garder("com.garde")
        donnees.placer(IconePlacee(bundle: "com.garde", lieu: .bureau(ecran: "A", numero: 2)))
        let menu = NSMenu()
        mt.barres.ajouterAppGardee(menu, bundle: "com.garde", identifiant: "A", groupe: nil)
        let sous = try XCTUnwrap(menu.items.last?.submenu)
        XCTAssertEqual(menu.items.last?.title, "Garder l'app")
        let titres = sous.items.filter { !$0.isSeparatorItem }.map(\.title)
        XCTAssertEqual(
            titres,
            ["Sans bureau (étagère)", "Sur le bureau 1", "Sur le bureau 2", "Sur le bureau 3", "Ne plus garder"]
        )
        XCTAssertEqual(sous.items.first?.state, .on)
        XCTAssertEqual(sous.items.first { $0.title == "Sur le bureau 2" }?.state, .on)
        XCTAssertEqual(sous.items.first { $0.title == "Sur le bureau 1" }?.state, .off)
        try mt.barres.menus.choisir(XCTUnwrap(sous.items.first { $0.title == "Ne plus garder" }))
        XCTAssertTrue(donnees.gardees.isEmpty)
        XCTAssertTrue(donnees.placees.isEmpty)
    }

    func testSansBureauAuSurvol_etSansDoublon() {
        let mt = monter { $0.gardeesSansBureau = .auSurvol }
        donnees.garder("com.garde")
        mt.barres.rafraichir(force: true)
        XCTAssertFalse(etagere(mt).contains("com.garde"), "au repos : cachée")
        mt.barres.gardeesRevelees = RevelationGardees(ecran: "A", barre: true)
        XCTAssertEqual(mt.barres.gardeesSansBureauMontrees, ["com.garde"], "au survol : montrée")
        var reglages = mt.barres.reglages
        reglages.gardeesSansBureau = .toujours
        reglages.gardeesSansDoublon = true
        mt.barres.reglages = reglages
        donnees.placer(IconePlacee(bundle: "com.garde", lieu: .bureau(ecran: "A", numero: 1)))
        XCTAssertTrue(mt.barres.gardeesSansBureauMontrees.isEmpty, "gardée sur un bureau : pas dans l'étagère")
    }

    func testBureauCourantAuSurvol_revelesAuDebutDuSurvol() throws {
        let mt = monter { $0.gardeesCourant = .auSurvol }
        donnees.placer(IconePlacee(bundle: "com.garde", lieu: .bureau(ecran: "A", numero: 1)))
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.first?.fenetres.count, 1, "au repos : la fenêtre seule")
        XCTAssertTrue(mt.barres.revelerGardees(identifiant: "A"))
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(barre.contenus.first?.fenetres.count, 2, "au survol : l'icône gardée en plus")
        XCTAssertTrue(try XCTUnwrap(barre.disposition).valide(pour: barre.contenus.count))
    }

    /// Pastille d'un autre écran : ses icônes placées suivent le même réglage que sur son écran.
    func testAutreEcranAuSurvol_revelesAuDebutDuSurvol() throws {
        let mt = monter {
            $0.porteeBureaux = .unifie
            $0.gardeesCourant = .auSurvol
        }
        donnees.placer(IconePlacee(bundle: "com.garde", lieu: .bureau(ecran: "B", numero: 1)))
        mt.barres.rafraichir(force: true)
        func logos() -> [String]? {
            mt.barres.barres["A"]?.contenus.first { $0.bureau == 7 }?.fenetres.map(\.bundle)
        }
        XCTAssertFalse(try XCTUnwrap(logos()).contains("com.garde"), "au repos : cachée, comme sur son écran")
        XCTAssertTrue(mt.barres.revelerGardees(identifiant: "A"))
        XCTAssertTrue(try XCTUnwrap(logos()).contains("com.garde"), "au survol : révélée")
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertTrue(try XCTUnwrap(barre.disposition).valide(pour: barre.contenus.count))
    }

    /// « Au survol de leur pastille », sur la pastille d'un autre écran : révélées en y entrant, dans cette barre
    /// seule.
    func testAutreEcranAuSurvolDeLeurPastille() throws {
        let mt = monter {
            $0.porteeBureaux = .unifie
            $0.gardeesCourant = .auSurvolPastille
            $0.survol = .clicSeulement
        }
        donnees.placer(IconePlacee(bundle: "com.garde", lieu: .bureau(ecran: "B", numero: 1)))
        mt.barres.rafraichir(force: true)
        func logos(_ barre: String) -> [String] {
            mt.barres.barres[barre]?.contenus.first { $0.bureau == 7 }?.fenetres.map(\.bundle) ?? []
        }
        XCTAssertFalse(logos("A").contains("com.garde"), "au repos : cachée")
        let rang = try XCTUnwrap(mt.barres.barres["A"]?.contenus.firstIndex { $0.bureau == 7 })
        mt.barres.entrer(identifiant: "A", index: rang)
        XCTAssertTrue(logos("A").contains("com.garde"), "la souris sur sa pastille : révélée")
        XCTAssertFalse(logos("B").contains("com.garde"), "sur son écran, rien n'est survolé")
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertTrue(try XCTUnwrap(barre.disposition).valide(pour: barre.contenus.count))
    }

    /// Clic droit sur une icône placée que le survol vient de révéler : le menu de son écran, où elle est cachée.
    func testMenuDUneIconeRevelee_surSonEcran() throws {
        let mt = monter {
            $0.porteeBureaux = .unifie
            $0.gardeesCourant = .auSurvol
        }
        donnees.placer(IconePlacee(bundle: "com.garde", lieu: .bureau(ecran: "B", numero: 1)))
        mt.barres.rafraichir(force: true)
        XCTAssertTrue(mt.barres.revelerGardees(identifiant: "A"))
        let contenu = try XCTUnwrap(mt.barres.barres["A"]?.contenus.first { $0.bureau == 7 })
        let id = try XCTUnwrap(contenu.placees.keys.first)
        XCTAssertEqual(mt.barres.surSonEcran(contenu, fenetre: id)?.ecran, "B")
    }

    func testRevelationDeLEtagere_gardeLesBadges() throws {
        let mt = monter {
            $0.gardeesSansBureau = .auSurvol
            $0.badgesApps = .toutes
            $0.badgesSur = .toutes
        }
        donnees.garder("com.garde")
        source.apps = [AppOuverte(bundle: "app.a", pid: 4), AppOuverte(bundle: "com.mail", pid: 9)]
        donnees.garder("com.mail")
        mt.barres.badgesApps = ["com.mail": "3"]
        mt.barres.gardeesRevelees = nil
        mt.barres.rafraichir(force: true)
        XCTAssertTrue(mt.barres.revelerGardees(identifiant: "A"))
        let etagere = try XCTUnwrap(mt.barres.barres["A"]?.contenus.first(where: \.etagere))
        let mail = try XCTUnwrap(etagere.fenetres.first { $0.bundle == "com.mail" })
        XCTAssertEqual(etagere.badges, [mail.id: "3"])
    }

    func testRevelation_gardeLesBadges() {
        let mt = monter {
            $0.gardeesCourant = .auSurvol
            $0.badgesApps = .toutes
        }
        donnees.placer(IconePlacee(bundle: "com.garde", lieu: .bureau(ecran: "A", numero: 1)))
        mt.barres.badgesApps = ["app.a": "3"]
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.first?.badges, [10: "3"])
        XCTAssertTrue(mt.barres.revelerGardees(identifiant: "A"))
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.first?.badges, [10: "3"])
    }

    func testAuSurvolDeLeurPastille_lesLogosVisesNeBougentPas() throws {
        let mt = monter { $0.gardeesAutres = .auSurvolPastille }
        mt.index.fenetresParBureau[2] = [Fenetre(id: 20, pid: 6, bundle: "app.c")]
        donnees.placer(IconePlacee(bundle: "com.garde", lieu: .bureau(ecran: "A", numero: 2)))
        mt.barres.rafraichir(force: true)
        let avant = try XCTUnwrap(mt.barres.barres["A"]?.disposition)
        XCTAssertEqual(mt.barres.barres["A"]?.contenus[1].fenetres.count, 1, "au repos : cachée")
        mt.barres.revelerGardeesPastille(identifiant: "A", index: 1)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let apres = try XCTUnwrap(barre.disposition)
        XCTAssertEqual(barre.contenus[1].fenetres.count, 2, "entrée dans sa pastille")
        XCTAssertEqual(
            apres.x + apres.pastilles[1].x + apres.pastilles[1].logos.positions[0],
            avant.x + avant.pastilles[1].x + avant.pastilles[1].logos.positions[0],
            "le logo visé ne bouge pas"
        )
        XCTAssertEqual(apres.pastilles[0], avant.pastilles[0], "la pastille d'avant non plus")
        XCTAssertTrue(apres.valide(pour: barre.contenus.count))
        XCTAssertEqual(mt.barres.barres["A"]?.contenus[0].fenetres.count, 1, "les autres pastilles n'en reçoivent pas")
    }

    func testAjouterLogos_memePasEtPastillesSuivantesEcartees() throws {
        let parametres = ParametresMiseEnPage.standard
        let place = PlaceBarre(largeurEcran: 1920, finMenus: 400, debutIcones: 400)
        let base = try XCTUnwrap(parametres.disposer(logos: [3, 2], place: place))
        let elargie = try XCTUnwrap(parametres.ajouterLogos(2, a: 0, dans: base))
        XCTAssertEqual(Array(elargie.pastilles[0].logos.positions.prefix(3)), base.pastilles[0].logos.positions)
        XCTAssertEqual(elargie.pastilles[0].logos.positions.count, 5)
        let ecart = elargie.pastilles[0].largeur - base.pastilles[0].largeur
        XCTAssertEqual(elargie.pastilles[1].x, base.pastilles[1].x + ecart)
        XCTAssertEqual(elargie.largeur, base.largeur + ecart)
    }
}

/// Badges des apps : où ils se posent selon les deux choix.
final class BadgesAppsTests: XCTestCase {
    private let a1 = Fenetre(id: 1, pid: 4, bundle: "app.a")
    private let a2 = Fenetre(id: 2, pid: 4, bundle: "app.a")
    private let gardee = Fenetre(id: 0xE000_0001, pid: -1, bundle: "app.a")

    private func contenus() -> [ContenuPastille] {
        var premier = ContenuPastille(bureau: 1, numero: 1, fenetres: [a2])
        premier.placees[gardee.id] = IconePlacee(bundle: "app.a", lieu: .bureau(ecran: "A", numero: 1))
        premier.fenetres.append(gardee)
        return [ContenuPastille(bureau: 2, numero: 2, fenetres: [a1]), premier]
    }

    private func poses(_ place: Reglages.PlaceBadges, _ cible: Reglages.CibleBadges) -> [CGWindowID] {
        BarresController.marquerBadges(
            contenus(),
            badges: ["app.a": "3"],
            gardees: [],
            affiche: 1,
            choix: (place, cible)
        ).flatMap(\.badges.keys).sorted()
    }

    func testPlaces() {
        XCTAssertEqual(poses(.plusRecente, .toutes), [2], "la première du bureau affiché")
        XCTAssertEqual(poses(.toutes, .toutes), [1, 2])
        XCTAssertEqual(poses(.toutes, .gardeesSeules), [gardee.id])
        XCTAssertEqual(poses(.plusRecente, .gardeesEnPriorite), [gardee.id])
        XCTAssertTrue(poses(.non, .toutes).isEmpty)
    }

    func testRendu() {
        let icone = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { cadre in
            NSColor.blue.setFill()
            cadre.fill()
            return true
        }
        XCTAssertNotNil(BadgeApp.compose(icone, texte: "12", contraste: true))
        XCTAssertNotNil(MarquesLogos(badges: [5: "1"]).marque(5, contraste: false)?.badge)
    }
}

/// Apps gardées qui gardent leur place même ouvertes.
@MainActor
final class GardeesRestentTests: XCTestCase {
    func testFenetreALaPlaceDeLIconeGardee() {
        let fa = Fenetre(id: 1, pid: 1, bundle: "app.a")
        let fb = Fenetre(id: 2, pid: 2, bundle: "app.b")
        let fc = Fenetre(id: 3, pid: 3, bundle: "app.c")
        XCTAssertEqual(BarresController.aLaPlaceDesGardees([fa, fb, fc], gardees: ["app.a"]), [fb, fc, fa])
        XCTAssertEqual(BarresController.aLaPlaceDesGardees([fa, fb, fc], gardees: []), [fa, fb, fc])
    }

    func testEtagere_resteSiLesFenetresSontDansLaPortee() {
        let source = AppsOuvertesFactices()
        let donnees = DonneesApps()
        let mt = Montage(apps: donnees, appsOuvertes: source)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        source.apps = [AppOuverte(bundle: "app.a", pid: 4)]
        donnees.garder("app.a")
        mt.index.fenetresParBureau[1] = [Fenetre(id: 10, pid: 4, bundle: "app.a")]
        var reglages = mt.barres.reglages
        reglages.appsSansFenetre = .ouvertesEtGardees
        reglages.gardeesRestent = .jamais
        mt.barres.reglages = reglages
        XCTAssertNil(mt.barres.contenuEtagere(ecran: "A"), "jamais : la fenêtre la remplace")
        for (portee, reste) in [(Reglages.PorteeOuvertes.ceBureau, true), (.bureauxAffiches, true), (.partout, true)] {
            reglages.gardeesRestent = portee
            mt.barres.reglages = reglages
            XCTAssertEqual(
                mt.barres.contenuEtagere(ecran: "A")?.fenetres.map(\.bundle) == ["app.a"],
                reste,
                "\(portee)"
            )
        }
        // Fenêtre sur le bureau 2 (non affiché) : hors de « ce bureau ».
        mt.index.fenetresParBureau = [2: [Fenetre(id: 10, pid: 4, bundle: "app.a")]]
        reglages.gardeesRestent = .ceBureau
        mt.barres.reglages = reglages
        XCTAssertNil(mt.barres.contenuEtagere(ecran: "A"))
        reglages.gardeesRestent = .cetEcran
        mt.barres.reglages = reglages
        XCTAssertNotNil(mt.barres.contenuEtagere(ecran: "A"))
    }
}
