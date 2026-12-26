import XCTest
@testable import TopDock

/// « À la fin du survol » : ce qui a été estompé se ferme bien, où qu'il soit et même si sa pastille a quitté la barre
/// ;
/// un geste, un appui ailleurs ou Échap l'arrêtent sans rien faire d'autre.
@MainActor
final class FermetureSuitesTests: BancGeste {
    private let gestion = GestionBureauxFactice()

    /// Souris sur la barre de A, survol du bureau affiché.
    private func survoler(_ reglage: (inout Reglages) -> Void = { _ in }) throws -> Montage {
        let mt = monter(gestion: gestion)
        var reglages = mt.barres.reglages
        reglage(&reglages)
        mt.barres.reglages = reglages
        mt.barres.rafraichir(force: true)
        gestion.espaces = mt.espaces
        mt.barres.operationsBureaux.signaler = { XCTFail("échec signalé : \($0.texte)") }
        mt.barres.operationsBureaux.annoncer = { _ in }
        mt.barres.geste.bip = {}
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 0)
        return mt
    }

    /// La souris quitte la barre ; le filet passe.
    private func sortir(_ mt: Montage) {
        mt.ecrans.souris = CGPoint(x: -10000, y: -10000)
        mt.barres.sortir()
        mt.barres.verifierSouris()
    }

    /// Une pastille que seul le survol montre a quitté la barre quand vient le tour de son bureau.
    func testPastilleReveleeAuSurvol_sonBureauSeFermeQuandMeme() async throws {
        let mt = try survoler { $0.bureauxMontres = .courantPuisTousAuSurvol }
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.count(where: { !$0.horsRangee }), 3)
        try mt.barres.cliquerMilieu(en: pastille(mt, "A", 2))
        XCTAssertEqual(mt.barres.fermetures.bureauxEstompes, [3])
        sortir(mt)
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.map(\.bureau), [1])
        await attendreQue("bureau fermé") { !self.gestion.fermetures.isEmpty }
        XCTAssertEqual(gestion.fermetures, [.init(rang: 2, nombre: 3, ecran: "A")])
    }

    /// « Cacher les bureaux vides » : sa dernière fenêtre partie, le bureau perd sa pastille avant de se fermer.
    func testBureauVideCache_seFermeQuandMeme() async throws {
        let mt = try survoler { $0.cacherBureauxVides = true }
        try mt.barres.cliquerMilieu(en: logo(mt, "A", f20, bureau: 2))
        try mt.barres.cliquerMilieu(en: pastille(mt, "A", 1))
        sortir(mt)
        await finRangement(mt)
        mt.index.fenetresParBureau[2] = []
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.map(\.bureau), [1])
        mt.barres.verifierSouris()
        await attendreQue("bureau fermé") { !self.gestion.fermetures.isEmpty }
        XCTAssertEqual(gestion.fermetures, [.init(rang: 1, nombre: 3, ecran: "A")])
    }

    /// Réduite sur le bureau d'un autre écran, cliquée dans la barre de A : fermée sur son écran.
    func testReduiteDUnAutreEcran_fermeeSurSonEcran() async throws {
        let mt = try survoler { $0.porteeBureaux = .unifie }
        let reduite = Fenetre(id: 80, pid: 8, bundle: "app.d")
        mt.index.fenetresReduites[8] = [reduite]
        mt.barres.fermerParClic(reduite, identifiant: "A", bureau: 8)
        sortir(mt)
        await finRangement(mt)
        XCTAssertEqual(rangement.demandes, [.fermer([reduite], bureau: 8, ecran: "B", retour: 7)])
    }

    /// Un clic qui annule, la main tremblant un peu : le geste commencé ne se rejoue pas en clic ordinaire.
    func testClicTrembleQuiAnnule_neFaitRienDAutre() throws {
        let mt = try survoler()
        let point = try logo(mt, "A", f12, bureau: 1)
        mt.barres.cliquerMilieu(en: point)
        _ = interception.simuler(.appui(.gauche), en: point)
        _ = interception.simuler(.glisse, en: vers(point, dy: 6))
        XCTAssertFalse(mt.barres.fermetures.aSuivre)
        _ = interception.simuler(.relache(.gauche), en: vers(point, dy: 6))
        XCTAssertNil(mt.barres.geste.prise)
        XCTAssertNotNil(mt.barres.survol, "le survol continue")
        XCTAssertTrue(mt.actions.premierPlan.isEmpty)
    }

    /// Échap pendant la fermeture d'une fenêtre : les bureaux qui attendaient leur tour restent.
    func testEchap_arreteLaSuite() async throws {
        let mt = try survoler()
        rangement.immediat = false
        try mt.barres.cliquerMilieu(en: logo(mt, "A", f20, bureau: 2))
        try mt.barres.cliquerMilieu(en: pastille(mt, "A", 2))
        sortir(mt)
        await attendreQue("fermeture en cours") { self.rangement.enCours }
        echap.appuyer()
        rangement.finir(BilanRangement(reussis: 0, total: 1, annule: true))
        await finRangement(mt)
        XCTAssertTrue(mt.barres.fermetures.bureaux.isEmpty)
        horloge.date += FermeturesEnAttente.delaiDepart
        mt.barres.verifierSouris()
        XCTAssertFalse(mt.barres.fermetures.aSuivre)
        XCTAssertTrue(gestion.fermetures.isEmpty)
    }
}

/// Appui dans le passage entre la barre et les aperçus : la fenêtre du dessous est peut-être saisie.
@MainActor
final class FermeturePassageTests: XCTestCase {
    func testAppuiDansLePassage_lesFermeturesAttendentLeRelachement() throws {
        let rangement = RangementFactice()
        let souris = SourisLoupeFactice()
        let mt = MontageApercus(
            depot: DependancesDepot(rangement: rangement, echap: EchapFactice()),
            sourisPassage: souris
        )
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        let horloge = mt.horloge
        mt.barres.horloge = { horloge.maintenant }
        try mt.survolerLogo()
        mt.espaces.afficher(2, ecran: "A")
        mt.barres.fermerParClic(Fenetre(id: 11, pid: 1, bundle: "app"), identifiant: "A", bureau: 2)
        let passage = try XCTUnwrap(mt.apercus?.passage).cadre
        souris.boutonsEnfonces = true
        mt.sourisAilleurs()
        mt.barres.traverser(CGPoint(x: passage.midX, y: passage.midY))
        XCTAssertNil(mt.barres.survol)
        mt.horloge.avancer(2)
        mt.barres.verifierSouris()
        XCTAssertTrue(mt.actions.fermees.isEmpty, "bouton enfoncé : rien ne bouge sous la main")
        souris.boutonsEnfonces = false
        mt.barres.verifierSouris()
        XCTAssertEqual(mt.actions.fermees.map(\.id), [11])
    }
}
