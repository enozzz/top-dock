import XCTest
@testable import TopDock

/// Barres reliées à des doublures. Les écrans factices sont placés loin de l'écran réel
/// pour que rien ne s'affiche.
@MainActor
final class Montage {
    let ecranA = Fabrique.ecran("A", x: 50000)
    let ecranB = Fabrique.ecran("B", x: 60000)
    let espaces = EspacesFactices(ecrans: [
        Fabrique.bureaux("A", [1, 2, 3], actif: 1),
        Fabrique.bureaux("B", [7, 8], actif: 7),
    ])
    let ecrans: EcransFactices
    let bascule = BasculeFactice()
    let index = IndexFactice()
    let miseEnPage = MiseEnPageFactice()
    let actions = ActionsFactices()
    let apparence = ApparenceFactice()
    let interception: InterceptionFactice?
    let rattachement = RattachementFactice()
    let glissements: GlissementsFactice?
    let emportee = BasculeEmporteeFactice()
    let fenetres = FenetresFactices()
    let barres: BarresController

    /// `attente` : filet de la souris piloté à la main ; sinon, en temps réel. `autresEcrans` et
    /// `bureaux` remplacent les deux écrans et leurs bureaux.
    init(
        autresEcrans: [Ecran]? = nil,
        bureaux: [BureauxEcran]? = nil,
        interception: InterceptionFactice? = nil,
        glissements: GlissementsFactice? = nil,
        attente: AttenteFactice? = nil,
        gestionBureaux: GestionBureauxFactice? = nil,
        menusApps: MenusAppsFactices? = nil,
        depot: DependancesDepot? = nil,
        groupes: ServiceGroupes? = nil,
        captures: CapturesFenetres? = nil,
        focus: SuiviFocus? = nil,
        apps: DonneesApps? = nil,
        appsOuvertes: AppsOuvertes? = nil,
        sourisZones: SourisMouvements? = nil,
        sourisLoupe: SourisMouvements? = nil,
        deplacement: DeplacementFenetres? = nil,
        activite: JournalActivite? = nil
    ) {
        self.interception = interception
        self.glissements = glissements
        ecrans = EcransFactices(ecrans: autresEcrans ?? [ecranA, ecranB])
        if let bureaux {
            espaces.ecrans = bureaux
        }
        var dependances = DependancesBarres(
            miseEnPage: miseEnPage,
            bascule: bascule,
            index: index,
            apparence: apparence,
            espaces: espaces,
            ecrans: ecrans,
            fenetres: fenetres,
            actions: actions,
            focaliseur: Focaliseur(
                espaces: espaces,
                fenetres: fenetres,
                actions: actions,
                accessibilite: AccessibiliteFactice(),
                monPid: 99
            ),
            interception: interception,
            rattachement: rattachement,
            glissements: glissements,
            basculeEmportee: emportee,
            gestionBureaux: gestionBureaux,
            menusApps: menusApps
        )
        if let attente {
            dependances.attendre = { try await attente.attendre($0) }
        }
        dependances.depot = depot
        dependances.groupes = groupes
        dependances.captures = captures
        dependances.focus = focus
        dependances.apps = apps
        dependances.appsOuvertes = appsOuvertes
        dependances.sourisZones = sourisZones
        dependances.sourisLoupe = sourisLoupe
        dependances.deplacement = deplacement
        dependances.activite = activite
        barres = BarresController(dependances: dependances)
        // Jamais la vraie souris : l'état HID dit le bouton relevé, comme pour des événements imités.
        barres.geste.boutonEnfonceHID = { false }
        barres.afficher()
    }

    func sourisSurLaBarre(_ identifiant: String) throws {
        let cadre = try XCTUnwrap(barres.barres[identifiant]?.panel.frame)
        ecrans.souris = CGPoint(x: cadre.midX, y: cadre.midY)
    }

    func sourisAilleurs() {
        ecrans.souris = CGPoint(x: -10000, y: -10000)
    }

    var demandes: [UInt64] {
        bascule.demandes.map(\.0)
    }
}

/// Survol, clic et retour : les cas limites.
@MainActor
final class BarresControllerTests: XCTestCase {
    private func monter(attente: AttenteFactice? = nil) -> Montage {
        let montage = Montage(attente: attente)
        addTeardownBlock { @MainActor in montage.barres.masquer() }
        return montage
    }

    func testUneBarreParEcranEtUnePastilleParBureau() {
        let mt = monter()
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.map(\.numero), [1, 2, 3])
        XCTAssertEqual(mt.barres.barres["B"]?.contenus.map(\.bureau), [7, 8])
        XCTAssertEqual(mt.barres.barres["A"]?.visible, true)
    }

    func testSurvol_previsualisePuisRetourALaSortie() throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertEqual(mt.demandes, [3])
        XCTAssertEqual(mt.barres.survol, BarresController.Survol(origine: 1, ecran: "A", vu: 3))

        mt.sourisAilleurs()
        mt.barres.quitterPastille()
        XCTAssertEqual(mt.demandes, [3, 1], "retour immédiat au bureau de départ")
        XCTAssertNil(mt.barres.survol)
    }

    func testPassageSurLaPastilleVoisine_pasDeRetour() throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        mt.barres.quitterPastille()
        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertEqual(mt.demandes, [2, 3])
        XCTAssertEqual(mt.barres.survol?.origine, 1)
    }

    func testSortiePuisEntreeImmediate_leBureauDeDepartResteCeluiDAvant() throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 2)
        mt.sourisAilleurs()
        mt.barres.quitterPastille()
        // macOS affiche encore le bureau prévisualisé : le retour n'est pas arrivé.
        mt.espaces.afficher(3, ecran: "A")
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        XCTAssertEqual(mt.barres.survol?.origine, 1)
    }

    func testSourisPartieVersLAutreEcran_retourDesQuElleQuitteLaBarre() throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        try mt.sourisSurLaBarre("B")
        mt.barres.quitterPastille()
        XCTAssertEqual(mt.demandes, [2, 1])
        mt.barres.entrer(identifiant: "B", index: 1)
        XCTAssertEqual(mt.barres.survol, BarresController.Survol(origine: 7, ecran: "B", vu: 8))
    }

    func testPrevisualisationOrpheline_retourEnMoinsDUneDemiSeconde() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente: attente)
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        mt.sourisAilleurs()
        await attente.avancer(.milliseconds(450))
        XCTAssertEqual(mt.demandes, [2, 1])
        XCTAssertNil(mt.barres.survol)
    }

    func testClic_onResteEtPlusDePrevisualisationAvantLaSortie() throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        mt.barres.cliquer(identifiant: "A", index: 1)
        XCTAssertNil(mt.barres.survol)
        XCTAssertEqual(mt.demandes, [2, 2])

        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertEqual(mt.demandes, [2, 2], "les pastilles qui glissent sous la souris ne déclenchent rien")
    }

    func testCouleurs_departFonceVisiteIntermediaireEcranSansFocusAttenue() throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        mt.miseEnPage.ecranActif = "A"
        mt.barres.entrer(identifiant: "A", index: 2)
        let etatA = mt.barres.etatCouleurs(identifiant: "A", actif: 3, ecranActif: "A", couleurs: .sombre)
        XCTAssertEqual(etatA.retenu, 1)
        XCTAssertEqual(etatA.vu, 3)
        XCTAssertEqual(etatA.attenuation, 1)
        let etatB = mt.barres.etatCouleurs(identifiant: "B", actif: 7, ecranActif: "A", couleurs: .sombre)
        XCTAssertEqual(etatB.attenuation, Couleurs.ecranInactif)
        XCTAssertNil(etatB.vu)
    }

    func testCouleurs_clavierSurUnAutreMac_aucunEcranEnValeur() {
        let mt = monter()
        mt.miseEnPage.ecranActif = "A"
        mt.miseEnPage.clavierAilleurs = true
        for ecran in ["A", "B"] {
            let etat = mt.barres.etatCouleurs(identifiant: ecran, actif: 1, ecranActif: "A", couleurs: .sombre)
            XCTAssertEqual(etat.attenuation, Couleurs.ecranInactif, "l'écran quitté n'est plus mis en valeur")
        }
        mt.miseEnPage.clavierAilleurs = false
        XCTAssertEqual(
            mt.barres.etatCouleurs(identifiant: "A", actif: 1, ecranActif: "A", couleurs: .sombre).attenuation,
            1
        )
    }

    func testBureauPleinEcran_barreMasquee() {
        let mt = monter()
        mt.espaces.ecrans = [
            BureauxEcran(
                identifiant: "A",
                tous: [Bureau(id: 1, genre: .utilisateur), Bureau(id: 9, genre: .pleinEcran)],
                actif: 9
            ),
            Fabrique.bureaux("B", [7, 8], actif: 7),
        ]
        mt.barres.rafraichir()
        XCTAssertEqual(mt.barres.barres["A"]?.visible, false)
        XCTAssertEqual(mt.barres.barres["B"]?.visible, true)
    }

    func testBureauxAjoutes_pastillesMisesAJour() {
        let mt = monter()
        mt.espaces.ecrans = [Fabrique.bureaux("A", [1, 2, 3, 4], actif: 1), Fabrique.bureaux("B", [7, 8], actif: 7)]
        mt.barres.rafraichir()
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.count, 4)
    }

    func testEcranDebranche_barreSupprimee() {
        let mt = monter()
        mt.ecrans.ecrans = [mt.ecranA]
        mt.barres.rafraichir()
        XCTAssertNil(mt.barres.barres["B"])
    }

    func testEcransInstables_aucuneBarreRetireeNiRecreee_puisRetireeUneFoisStables() throws {
        let mt = monter()
        let fenetre = try XCTUnwrap(mt.barres.barres["B"]?.panel.windowNumber)
        mt.barres.ecransInstables = true
        // Réveil ou écran reconfiguré : B manque un instant, puis revient.
        mt.ecrans.ecrans = [mt.ecranA]
        mt.barres.rafraichir()
        XCTAssertEqual(mt.barres.barres["B"]?.panel.windowNumber, fenetre, "barre gardée pendant le changement")
        mt.ecrans.ecrans = [mt.ecranA, mt.ecranB]
        mt.barres.rafraichir()
        XCTAssertEqual(mt.barres.barres["B"]?.panel.windowNumber, fenetre, "même fenêtre : pas de disparition")
        // Vraiment débranché : retiré une fois les écrans stables.
        mt.ecrans.ecrans = [mt.ecranA]
        mt.barres.ecransInstables = false
        mt.barres.rafraichir(force: true)
        XCTAssertNil(mt.barres.barres["B"])
    }

    func testFenetreDeplaceeParMacOS_remiseASaPlace() throws {
        let mt = monter()
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        mt.barres.finirGlissement("A")
        let voulu = barre.panel.frame
        barre.panel.setFrame(voulu.offsetBy(dx: 0, dy: -40), display: false)
        mt.barres.rafraichir()
        XCTAssertEqual(mt.barres.barres["A"]?.panel.frame, voulu)
    }

    func testPendantUnSurvol_pasDeChangementDeDisposition() throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        let avant = mt.barres.barres["A"]?.contenus.count
        mt.espaces.ecrans = [Fabrique.bureaux("A", [1, 2, 3, 4], actif: 2), Fabrique.bureaux("B", [7, 8], actif: 7)]
        mt.barres.rafraichir()
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.count, avant)
    }

    func testClicSurUnLogoDuBureauAffiche_metLaFenetreAuPremierPlan() async {
        let attente = AttenteFactice()
        let mt = monter(attente: attente)
        mt.index.fenetresParBureau[1] = [Fenetre(id: 10, pid: 1, bundle: "app")]
        mt.barres.rafraichir()
        mt.barres.cliquerLogo(identifiant: "A", index: 0, fenetre: 10)
        await attente.avancer(.milliseconds(140))
        XCTAssertTrue(mt.actions.premierPlan.isEmpty, "pas avant 150 ms")
        await attente.avancer(.milliseconds(20))
        XCTAssertEqual(mt.actions.premierPlan.map(\.id), [10])
    }

    func testClicSurLeLogoDesReglagesDeTopDock_sansAttendre() {
        let attente = AttenteFactice()
        let mt = monter(attente: attente)
        let moi = ProcessInfo.processInfo.processIdentifier
        mt.index.fenetresParBureau[1] = [Fenetre(id: 10, pid: moi, bundle: "io.github.enozzz.topdock")]
        mt.barres.rafraichir()
        mt.barres.cliquerLogo(identifiant: "A", index: 0, fenetre: 10)
        XCTAssertEqual(mt.actions.premierPlan.map(\.id), [10], "aucun délai pour une fenêtre de Top Dock")
    }

    func testClicSurUnLogoDUnAutreBureau_valeCommeClicSurLaPastille() async {
        let attente = AttenteFactice()
        let mt = monter(attente: attente)
        mt.index.fenetresParBureau[3] = [Fenetre(id: 30, pid: 3, bundle: "app")]
        mt.barres.rafraichir()
        mt.barres.cliquerLogo(identifiant: "A", index: 2, fenetre: 30)
        await attente.avancer(.milliseconds(500))
        XCTAssertTrue(mt.actions.premierPlan.isEmpty)
        XCTAssertEqual(mt.demandes, [3])
    }
}

@MainActor
final class MenusContextuelsTests: XCTestCase {
    private let fenetre = Fenetre(id: 10, pid: 42, bundle: "com.exemple.app")

    func testMenuDuLogo() throws {
        let actions = ActionsFactices()
        let menus = MenusContextuels(actions: actions, fenetres: FenetresFactices())
        var apres = 0
        menus.apresAction = { apres += 1 }
        let menu = menus.menuLogo(index: 0, fenetre: fenetre)
        // Le menu du Dock retourné : fermer en haut, près de l'icône, puis à part masquer et quitter l'app ; la
        // fenêtre en bas.
        XCTAssertEqual(
            menu.items.map(\.title),
            ["Fermer la fenêtre", "", "Masquer", "Quitter", "", "Afficher la fenêtre"]
        )
        let quitter = try XCTUnwrap(menu.items.first { $0.title == "Quitter" })
        XCTAssertFalse(quitter.isAlternate, "« Quitter » toujours visible, sans ⌥")
        XCTAssertTrue(menu.items.allSatisfy { !$0.isAlternate })
        XCTAssertNil(menu.items.first?.toolTip)
        XCTAssertEqual(menu.items.last?.state, .off, "sans titre lisible, rien à cocher")

        for element in menu.items where !element.isSeparatorItem && element.title != "Afficher la fenêtre" {
            menus.choisir(element)
        }
        XCTAssertEqual(actions.fermees, [fenetre])
        XCTAssertEqual(actions.masquees, [42])
        XCTAssertEqual(actions.quittees, [42])
        XCTAssertEqual(apres, 3)
    }

    /// Icône réunie : « Fermer « titre » » vise celle que l'icône montre (cochée), ou celle d'une miniature
    /// (`cible`) ; « Fermer les 3 fenêtres de l'icône » les ferme toutes ; chaque fenêtre est listée à son titre,
    /// en bas. Sans titre lisible, « Fermer la fenêtre ».
    func testMenuDUneIconeReunie() throws {
        let actions = ActionsFactices()
        let fenetres = FenetresFactices()
        fenetres.titresConnus = [10: "Accueil", 11: "Documentation", 12: "GitHub"]
        let menus = MenusContextuels(actions: actions, fenetres: fenetres)
        let autres = [
            Fenetre(id: 11, pid: 42, bundle: "com.exemple.app"),
            Fenetre(id: 12, pid: 42, bundle: "com.exemple.app"),
        ]
        let pile = [fenetre] + autres
        var fermees: [[Fenetre]] = []
        menus.fermerFenetres = { fermees.append($0) }
        let menu = menus.menuLogo(index: 0, fenetre: fenetre, representees: pile)
        XCTAssertEqual(
            menu.items.filter { !$0.isSeparatorItem }.map(\.title),
            [
                "Fermer « Accueil »", "Fermer les 3 fenêtres de l'icône", "Masquer", "Quitter",
                "Accueil", "Documentation", "GitHub",
            ]
        )
        XCTAssertEqual(menu.items.filter { $0.state == .on }.map(\.title), ["Accueil"])
        try menus.choisir(XCTUnwrap(menu.items.first { $0.title == "Fermer « Accueil »" }))
        try menus.choisir(XCTUnwrap(menu.items.first { $0.title == "Fermer les 3 fenêtres de l'icône" }))
        XCTAssertEqual(fermees, [[fenetre], pile])
        XCTAssertTrue(actions.fermees.isEmpty, "la barre ferme (`fermerFenetres`), pas le menu")

        let depuisMiniature = menus.menuLogo(index: 0, fenetre: fenetre, representees: pile, cible: autres[1])
        XCTAssertEqual(depuisMiniature.items.filter { $0.state == .on }.map(\.title), ["GitHub"])
        try menus.choisir(XCTUnwrap(depuisMiniature.items.first { $0.title == "Fermer « GitHub »" }))
        XCTAssertEqual(fermees.last, [autres[1]])

        fenetres.titresConnus = [:]
        let sansTitres = menus.menuLogo(index: 0, fenetre: fenetre, representees: pile)
        XCTAssertEqual(sansTitres.items.first?.title, "Fermer la fenêtre")
        XCTAssertEqual(sansTitres.items.filter { $0.state == .on }.map(\.title), ["Fenêtre sans titre"])
    }

    func testTitreAbrege() {
        XCTAssertEqual(MenusContextuels.abrege("Court"), "Court")
        let long = String(repeating: "a", count: 60)
        XCTAssertEqual(MenusContextuels.abrege(long).count, 40)
        XCTAssertTrue(MenusContextuels.abrege(long).hasSuffix("…"))
    }

    /// Un titre de page web très long n'élargit plus le menu sur tout l'écran : abrégé dans la liste, entier
    /// dans l'infobulle ; un titre court n'a pas d'infobulle.
    func testTitreTresLong_abregeDansLaListe() throws {
        let fenetres = FenetresFactices()
        let long = "enozzz/top-dock: " + String(repeating: "une page au titre interminable ", count: 6)
        fenetres.titresConnus = [10: long]
        let menus = MenusContextuels(actions: ActionsFactices(), fenetres: fenetres)
        let menu = menus.menuLogo(index: 0, fenetre: fenetre)
        let element = try XCTUnwrap(menu.items.last)
        XCTAssertEqual(element.title.count, MenusContextuels.limiteTitreListe)
        XCTAssertTrue(element.title.hasPrefix("enozzz/top-dock: une page"))
        XCTAssertTrue(element.title.hasSuffix("…"))
        XCTAssertEqual(element.toolTip, long)
        XCTAssertEqual(element.state, .on)
        XCTAssertTrue(menu.items.allSatisfy { $0.title.count <= MenusContextuels.limiteTitreListe })

        fenetres.titresConnus = [10: "Accueil"]
        XCTAssertNil(menus.menuLogo(index: 0, fenetre: fenetre).items.last?.toolTip)

        // Menu de la pastille : « App — titre », le titre abrégé de même.
        fenetres.titresConnus = [10: long]
        let pastille = menus.menuPastille(index: 0, contenu: ContenuPastille(bureau: 1, numero: 1, fenetres: [fenetre]))
        let ligne = try XCTUnwrap(pastille.items[safe: 1])
        XCTAssertEqual(
            ligne.title,
            "App 42 — " + MenusContextuels.abrege(long, limite: MenusContextuels.limiteTitreListe)
        )
        XCTAssertEqual(ligne.toolTip, long)
    }

    func testMenuDuFinderSansQuitter() {
        let menus = MenusContextuels(actions: ActionsFactices(), fenetres: FenetresFactices())
        let finder = Fenetre(id: 10, pid: 42, bundle: MenusContextuels.finder)
        let titres = menus.menuLogo(index: 0, fenetre: finder).items.map(\.title)
        XCTAssertFalse(titres.contains { $0.hasPrefix("Quitter") })
        XCTAssertEqual(titres.prefix(3), ["Fermer la fenêtre", "", "Masquer"])
    }

    /// Coup d'œil, avec son propre logo, est un service de macOS : rien à quitter.
    func testMenuDeCoupDOeilSansQuitter() {
        let menus = MenusContextuels(actions: ActionsFactices(), fenetres: FenetresFactices())
        let apercu = Fenetre(id: 10, pid: 42, bundle: ClasseurFenetres.prefixeCoupDOeil + "UIService")
        XCTAssertFalse(menus.menuLogo(index: 0, fenetre: apercu).items.contains { $0.title.hasPrefix("Quitter") })
    }

    /// Sans vrai processus (le `pid` fictif, négatif, d'une icône placée) : rien à quitter.
    func testQuitterSansVraiProcessus() {
        let menus = MenusContextuels(actions: ActionsFactices(), fenetres: FenetresFactices())
        for pid: pid_t in [0, -3] {
            let menu = NSMenu()
            menus.ajouterQuitter(menu, fenetre: Fenetre(id: 10, pid: pid, bundle: "app"))
            XCTAssertTrue(menu.items.isEmpty, "pid \(pid)")
        }
    }

    func testSeparateursNettoyes() {
        let menu = NSMenu()
        for titre in ["", "A", "", "", "B", ""] {
            menu.addItem(titre.isEmpty ? .separator() : NSMenuItem(title: titre, action: nil, keyEquivalent: ""))
        }
        MenusContextuels.nettoyerSeparateurs(menu)
        XCTAssertEqual(menu.items.map { $0.isSeparatorItem ? "-" : $0.title }, ["A", "-", "B"])
    }

    func testMenuDeLaPastilleListeSesFenetres() {
        let actions = ActionsFactices()
        let fenetres = FenetresFactices()
        fenetres.titresConnus = [10: "Rapport.pdf"]
        let menus = MenusContextuels(actions: actions, fenetres: fenetres)
        var choisie: Fenetre?
        menus.afficherFenetre = { _, fenetre in choisie = fenetre }
        let contenu = ContenuPastille(bureau: 1, numero: 2, fenetres: [fenetre])
        let menu = menus.menuPastille(index: 1, contenu: contenu)
        let titres = menu.items.filter { !$0.isSeparatorItem }.map(\.title)
        XCTAssertEqual(titres, ["Aller au bureau 2", "App 42 — Rapport.pdf", "Ouvrir Mission Control"])

        menu.items.filter { $0.title == "Ouvrir Mission Control" || $0.title.hasPrefix("App 42") }
            .forEach(menus.choisir)
        XCTAssertEqual(actions.missionControl, 1)
        XCTAssertEqual(choisie, fenetre)
    }
}

extension BarreVue {
    /// La souris à `x` depuis le bord gauche de la barre, comme macOS la donne à la vue : pendant la loupe,
    /// la fenêtre s'élargit sur les côtés et la rangée s'y décale (`margesLoupe`).
    func suivre(depuisLaBarre x: CGFloat, y: CGFloat) {
        suivre(point: pointDepuisLaBarre(x, y: y))
    }

    func pointDepuisLaBarre(_ x: CGFloat, y: CGFloat) -> NSPoint {
        NSPoint(x: x + cadreRangee.minX, y: y)
    }
}
