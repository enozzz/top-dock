import XCTest
@testable import TopDock

/// Clic du milieu sur une icône de l'étagère : son app est quittée, au même moment qu'une fenêtre serait fermée (à la
/// fin du survol, ou tout de suite).
@MainActor
final class QuitterDepuisEtagereTests: BancGeste {
    private let source = AppsOuvertesFactices()
    private let donnees = DonneesApps()
    private let mail = "com.apple.mail"
    private var bips = 0

    /// Souris sur la barre de A ; étagère : l'app gardée éteinte, puis Mail ouvert sans fenêtre.
    private func monterEtagere(
        gardees: [String] = ["com.garde"],
        _ reglage: (inout Reglages) -> Void = { _ in }
    ) throws -> Montage {
        source.apps = [
            AppOuverte(bundle: "app.a", pid: 4),
            AppOuverte(bundle: "com.apple.finder", pid: 5),
            AppOuverte(bundle: mail, pid: 6),
        ]
        gardees.forEach(donnees.garder)
        let mt = Montage(interception: interception, attente: attente, apps: donnees, appsOuvertes: source)
        mt.index.fenetresParBureau = [1: [f10], 2: [], 3: []]
        var reglages = mt.barres.reglages
        reglages.appsSansFenetre = .ouvertesEtGardees
        reglage(&reglages)
        mt.barres.reglages = reglages
        mt.barres.geste.bip = { [unowned self] in bips += 1 }
        let horloge = horloge
        mt.barres.horloge = { horloge.date }
        mt.barres.publierZones()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        try mt.sourisSurLaBarre("A")
        return mt
    }

    private func icone(_ mt: Montage, _ bundle: String) throws -> CGPoint {
        let app = Fenetre(id: ContenuPastille.idEtagere(bundle), pid: 0, bundle: bundle)
        return try logo(mt, "A", app, bureau: ContenuPastille.bureauEtagere)
    }

    private func opacite(_ mt: Montage, _ bundle: String) throws -> Float? {
        let calques = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue.calques(du: ContenuPastille.bureauEtagere))
        return calques.fermetures[ContenuPastille.idEtagere(bundle)]
    }

    private func sortir(_ mt: Montage) {
        mt.sourisAilleurs()
        mt.barres.sortir()
        mt.barres.verifierSouris()
    }

    func testClicDuMilieu_estompe_puisQuitteALaSortie() throws {
        let mt = try monterEtagere()
        try mt.barres.cliquerMilieu(en: icone(mt, mail))
        XCTAssertTrue(mt.actions.quittees.isEmpty, "rien sous la souris")
        XCTAssertEqual(try opacite(mt, mail), FermeturesEnAttente.opacite)
        XCTAssertNil(try opacite(mt, "com.garde"))
        XCTAssertEqual(mt.barres.ligneFermetures, "Fermetures en attente : apps com.apple.mail")
        mt.barres.verifierSouris()
        XCTAssertTrue(mt.actions.quittees.isEmpty, "la souris est toujours sur la barre")
        sortir(mt)
        XCTAssertEqual(mt.actions.quittees, [6])
        mt.barres.verifierSouris()
        XCTAssertEqual(mt.actions.quittees, [6], "une seule fois")
        XCTAssertTrue(mt.barres.fermetures.aSuivre, "estompée jusqu'à son départ")
        source.changer(source.apps.filter { $0.bundle != mail })
        XCTAssertFalse(mt.barres.fermetures.aSuivre)
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.last?.fenetres.map(\.bundle), ["com.garde"])
        XCTAssertTrue(mt.actions.fermees.isEmpty)
        XCTAssertTrue(source.rouvertes.isEmpty)
    }

    func testSecondClic_gaucheOuDuMilieu_annule_sansOuvrirLApp() throws {
        let mt = try monterEtagere()
        let point = try icone(mt, mail)
        mt.barres.cliquerMilieu(en: point)
        mt.barres.cliquerMilieu(en: point)
        XCTAssertFalse(mt.barres.fermetures.aSuivre)
        mt.barres.cliquerMilieu(en: point)
        _ = interception.simuler(.appui(.gauche), en: point)
        _ = interception.simuler(.relache(.gauche), en: point)
        XCTAssertFalse(mt.barres.fermetures.aSuivre)
        XCTAssertTrue(source.rouvertes.isEmpty, "ce clic ne fait qu'annuler")
        sortir(mt)
        XCTAssertTrue(mt.actions.quittees.isEmpty)
    }

    /// Ouverte depuis son menu alors qu'elle allait être quittée : elle sert encore.
    func testOuvrir_annule() throws {
        let mt = try monterEtagere()
        try mt.barres.cliquerMilieu(en: icone(mt, mail))
        mt.barres.ouvrirDepuisEtagere(Fenetre(id: ContenuPastille.idEtagere(mail), pid: 6, bundle: mail))
        sortir(mt)
        XCTAssertEqual(source.rouvertes, [mail])
        XCTAssertTrue(mt.actions.quittees.isEmpty)
    }

    /// Rouverte autrement que par la barre pendant l'attente (au clavier, ou d'elle-même) : elle sert encore.
    func testFenetreArriveePendantLAttente_annule() throws {
        let mt = try monterEtagere()
        try mt.barres.cliquerMilieu(en: icone(mt, mail))
        mt.index.fenetresParBureau[1]?.append(Fenetre(id: 60, pid: 6, bundle: mail))
        sortir(mt)
        XCTAssertFalse(mt.barres.fermetures.aSuivre)
        XCTAssertTrue(mt.actions.quittees.isEmpty)
    }

    /// Ses fenêtres réduites au moment du clic ne la retiennent pas : elle est quittée avec elles, comme par son menu.
    func testFenetresReduites_quittee() throws {
        let mt = try monterEtagere()
        mt.index.fenetresReduites[1] = [Fenetre(id: 60, pid: 6, bundle: mail)]
        try mt.barres.cliquerMilieu(en: icone(mt, mail))
        sortir(mt)
        XCTAssertEqual(mt.actions.quittees, [6])
    }

    /// Une réduite rouverte pendant l'attente (clic sur son logo, ou au clavier) : l'app sert de nouveau.
    func testReduiteRouvertePendantLAttente_annule() throws {
        let mt = try monterEtagere()
        let reduite = Fenetre(id: 60, pid: 6, bundle: mail)
        mt.index.fenetresReduites[1] = [reduite]
        try mt.barres.cliquerMilieu(en: icone(mt, mail))
        mt.index.fenetresReduites = [:]
        mt.index.fenetresParBureau[1]?.append(reduite)
        sortir(mt)
        XCTAssertTrue(mt.actions.quittees.isEmpty)
        XCTAssertFalse(mt.barres.fermetures.aSuivre)
    }

    /// Réduite depuis longtemps, mais lue seulement après le clic : ce n'est pas une fenêtre qui s'ouvre.
    func testReduiteLueEnRetard_quittee() throws {
        let mt = try monterEtagere()
        try mt.barres.cliquerMilieu(en: icone(mt, mail))
        mt.index.fenetresReduites[1] = [Fenetre(id: 60, pid: 6, bundle: mail)]
        sortir(mt)
        XCTAssertEqual(mt.actions.quittees, [6])
    }

    /// Clic sur le logo d'une fenêtre de l'app, qui garde sa place dans l'étagère : elle n'est plus à quitter.
    func testClicSurUneDeSesFenetres_annule() throws {
        let mt = try monterEtagere()
        mt.barres.fermetures.demander(app: f10.bundle, fenetres: [f10.id])
        try mt.barres.cliquerLogo(identifiant: "A", index: 0, fenetre: XCTUnwrap(
            mt.barres.barres["A"]?.contenus.first?.fenetres.first?.id
        ))
        XCTAssertTrue(mt.barres.fermetures.apps.isEmpty)
    }

    /// Choisie dans un menu ou par VoiceOver, sur ce bureau ou sur un autre : elle sert encore aussi.
    func testFenetreDemandeeParUnMenu_annule() throws {
        let mt = try monterEtagere()
        mt.barres.fermetures.demander(app: f10.bundle, fenetres: [f10.id])
        mt.barres.afficher(f10, identifiant: "A", index: 0)
        XCTAssertTrue(mt.barres.fermetures.apps.isEmpty, "sur la barre")
        mt.barres.fermetures.demander(app: f10.bundle, fenetres: [f10.id])
        mt.barres.rejoindreEtAfficher(f10, bureau: 1)
        XCTAssertTrue(mt.barres.fermetures.apps.isEmpty, "sur son bureau")
    }

    /// « Tout de suite » : quittée sans attendre la sortie ; son icône reste à sa place, éteinte, tant que la souris y
    /// est, pour qu'un second clic n'atteigne pas l'app voisine.
    func testToutDeSuite_quitteAussitot_lIconeSEteintSurPlace() throws {
        let mt = try monterEtagere { $0.momentFermeture = .aussitot }
        mt.barres.entrer(identifiant: "A", index: 0)
        try mt.barres.cliquerMilieu(en: icone(mt, mail))
        XCTAssertEqual(mt.actions.quittees, [6])
        source.changer(source.apps.filter { $0.bundle != mail })
        let etagere = try XCTUnwrap(mt.barres.barres["A"]?.contenus.last)
        XCTAssertEqual(etagere.fenetres.map(\.bundle), ["com.garde", mail])
        XCTAssertEqual(etagere.fenetres.map(\.pid), [0, 0])
        XCTAssertNil(try opacite(mt, mail), "plus rien à voir partir")
        sortir(mt)
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.last?.fenetres.map(\.bundle), ["com.garde"])
    }

    /// Le processus du moment, pas celui de la dernière disposition : relancée depuis, l'app a changé de numéro.
    func testProcessusReluALaSortie() throws {
        let mt = try monterEtagere()
        try mt.barres.cliquerMilieu(en: icone(mt, mail))
        source.apps = source.apps.filter { $0.bundle != mail } + [AppOuverte(bundle: mail, pid: 66)]
        sortir(mt)
        XCTAssertEqual(mt.actions.quittees, [66])
    }

    /// Une app qui demande d'enregistrer reste ouverte : son icône redevient pleine.
    func testAppQuiRefuse_redevientPleine() throws {
        let mt = try monterEtagere()
        try mt.barres.cliquerMilieu(en: icone(mt, mail))
        sortir(mt)
        XCTAssertEqual(try opacite(mt, mail), FermeturesEnAttente.opacite)
        horloge.date += FermeturesEnAttente.delaiDepart + 0.1
        mt.barres.verifierSouris()
        XCTAssertNil(try opacite(mt, mail))
        XCTAssertFalse(mt.barres.fermetures.aSuivre)
        XCTAssertEqual(mt.actions.quittees, [6], "rien n'est redemandé")
    }

    func testAppEteinte_rien_Finder_sonDAlerte() throws {
        let mt = try monterEtagere(gardees: ["com.garde", "com.apple.finder"])
        try mt.barres.cliquerMilieu(en: icone(mt, "com.garde"))
        XCTAssertEqual(bips, 0)
        try mt.barres.cliquerMilieu(en: icone(mt, "com.apple.finder"))
        XCTAssertEqual(bips, 1, "le Finder ne se quitte pas : le clic ne passe pas pour perdu")
        XCTAssertFalse(mt.barres.fermetures.aSuivre)
        sortir(mt)
        XCTAssertTrue(mt.actions.quittees.isEmpty)
    }

    func testClicDuMilieuCoupe_rien() throws {
        let mt = try monterEtagere { $0.actionClicMilieuLogo = .rien }
        try mt.barres.cliquerMilieu(en: icone(mt, mail))
        sortir(mt)
        XCTAssertTrue(mt.actions.quittees.isEmpty)
    }
}
