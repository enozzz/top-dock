import XCTest
@testable import TopDock

/// Une seule exclusion des opérations (rangement, fermeture, duplication, bureau créé ou fermé) : elle
/// grise les menus et garde chaque départ ; les clics et le survol pendant une opération, un geste ou
/// un appui retenu ; Échap pendant un menu.
@MainActor
final class BarresExclusionTests: BancGeste {
    /// Lance une fermeture de fenêtres qui ne finit pas toute seule.
    private func rangementEnCours(_ mt: Montage) throws {
        rangement.immediat = false
        lancerFermeture(mt)
        XCTAssertTrue(mt.barres.operationEnCours)
    }

    func testReglageCoupePendantUnRangement_unAppuiLArreteQuandMeme() throws {
        let mt = monter()
        try rangementEnCours(mt)
        var reglages = mt.barres.reglages
        reglages.glisserDeposer = false
        mt.barres.reglages = reglages
        _ = try interception.simuler(.appui(.gauche), en: pastille(mt, "A", 2))
        XCTAssertEqual(rangement.arretsApresEtape, 1)
        XCTAssertTrue(mt.demandes.isEmpty, "le clic ne fait rien d'autre")
    }

    func testBureauEnCoursDeCreation_appuiAvaleSansClicNiGeste() throws {
        let mt = monter()
        mt.barres.operationsBureaux.reserver()
        XCTAssertTrue(mt.barres.operationExclusive)
        let depart = try pastille(mt, "A", 1)
        XCTAssertTrue(glisser([depart, vers(depart, dx: 30)]))
        relacher(vers(depart, dx: 30))
        XCTAssertFalse(mt.barres.gesteEnCours)
        XCTAssertTrue(mt.demandes.isEmpty, "ni clic ni bascule pendant que Mission Control est piloté")
        XCTAssertTrue(rangement.demandes.isEmpty)
        mt.barres.operationsBureaux.liberer()
    }

    func testPendantUnRangement_bureauxGrisesEtRefuses() throws {
        let gestion = GestionBureauxFactice()
        let mt = monter(gestion: gestion)
        gestion.espaces = mt.espaces
        try rangementEnCours(mt)
        let offre = mt.barres.offreBureaux(2, ecran: "A")
        XCTAssertFalse(offre.creationPossible)
        XCTAssertFalse(offre.fermeturePossible)
        XCTAssertEqual(offre.infobulleCreation, BarresController.autreOperation)
        mt.barres.creerBureau(identifiant: "A")
        XCTAssertNil(mt.barres.fermerBureau(identifiant: "A", bureau: 2))
        XCTAssertTrue(gestion.creations.isEmpty)
        XCTAssertTrue(gestion.fermetures.isEmpty)
        XCTAssertFalse(mt.barres.operationsBureaux.occupe, "rien n'est réservé")
    }

    func testBureauEnCoursDeCreation_groupesEtSelectionRefuses() {
        let gestion = GestionBureauxFactice()
        let mt = monter(gestion: gestion)
        gestion.espaces = mt.espaces
        mt.barres.operationsBureaux.reserver()
        XCTAssertNotNil(mt.barres.refusOperationGroupe)
        let choisie = SelectionBarre.FenetreChoisie(id: 10, bureau: 1, ecran: "A")
        mt.barres.fermerSelection([choisie], ecran: "A")
        XCTAssertTrue(rangement.demandes.isEmpty)
        XCTAssertEqual(
            mt.barres.refusFermetureBureaux([SelectionBarre.BureauChoisi(id: 2, ecran: "A")]),
            BarresController.autreOperation
        )
        mt.barres.operationsBureaux.liberer()
    }

    /// Clic droit sur la barre pendant un rangement : il l'arrête après l'étape, sans ouvrir de menu.
    func testClicDroitPendantUnRangement_lArreteSansMenu() throws {
        let mt = monter()
        try rangementEnCours(mt)
        var menus = 0
        mt.barres.ouvrirMenuContextuel = { _, _, _ in menus += 1 }
        XCTAssertTrue(try interception.simuler(.appui(.droit), en: pastille(mt, "A", 2)))
        XCTAssertEqual(rangement.arretsApresEtape, 1)
        XCTAssertEqual(menus, 0)
        // Par VoiceOver ou la fenêtre de la barre : pas de menu non plus.
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let evenement = try XCTUnwrap(BarresController.evenementClicDroit(NSPoint(x: 20, y: 10), panel: barre.panel))
        mt.barres.ouvrirMenu(identifiant: "A", index: 0, fenetre: nil, evenement: evenement)
        XCTAssertEqual(menus, 0)
    }

    /// Pendant que Mission Control est piloté : appui gauche et clic droit avalés, refusés par le son
    /// d'alerte ; aucun changement de bureau par aucun chemin.
    func testBureauEnCoursDeCreation_clicsRefusesAvecUnSon() throws {
        let mt = monter()
        var bips = 0
        mt.barres.geste.bip = { bips += 1 }
        var menus = 0
        mt.barres.ouvrirMenuContextuel = { _, _, _ in menus += 1 }
        mt.barres.operationsBureaux.reserver()
        XCTAssertTrue(try interception.simuler(.appui(.gauche), en: pastille(mt, "A", 1)))
        try relacher(pastille(mt, "A", 1))
        XCTAssertTrue(try interception.simuler(.appui(.droit), en: pastille(mt, "A", 1)))
        XCTAssertEqual(bips, 2)
        XCTAssertEqual(menus, 0)
        mt.barres.cliquer(identifiant: "A", index: 1)
        mt.barres.cliquerLogo(identifiant: "A", index: 0, fenetre: f10.id)
        mt.barres.afficher(f20, identifiant: "A", index: 1)
        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertTrue(mt.demandes.isEmpty, "ni clic, ni menu « Aller au bureau », ni VoiceOver, ni survol")
        XCTAssertNil(mt.barres.survol)
        XCTAssertEqual(bips, 5, "clic, logo, afficher (VoiceOver « appuyer ») refusés par le son")
        XCTAssertEqual(annonces.filter { $0 == BarresController.autreOperation }.count, 3, "et annoncés")
        mt.barres.cliquerAjout(identifiant: "A")
        XCTAssertEqual(bips, 6, "« + » refusé aussi")
        mt.barres.operationsBureaux.liberer()
    }

    /// Réglage du glisser-déposer coupé : l'appui pendant une opération sur les bureaux reste refusé.
    func testBureauEnCoursDeCreation_reglageCoupe_appuiQuandMemeRefuse() throws {
        let mt = monter()
        var reglages = mt.barres.reglages
        reglages.glisserDeposer = false
        mt.barres.reglages = reglages
        mt.barres.operationsBureaux.reserver()
        XCTAssertTrue(try interception.simuler(.appui(.gauche), en: pastille(mt, "A", 1)))
        XCTAssertTrue(mt.demandes.isEmpty)
        mt.barres.operationsBureaux.liberer()
    }

    /// Les infobulles n'ont pas de point final, même quand leur texte vient d'une bulle.
    func testInfobulles_sansPointFinal() {
        let offre = OffreBureaux(autorise: true, limiteAtteinte: true, peutFermer: true, occupe: false)
        XCTAssertEqual(offre.infobulleCreation, "macOS ne permet pas plus de 16 bureaux par écran")
        XCTAssertFalse(BarresController.autreOperation.hasSuffix("."))
    }

    /// Le « + » apparu pendant un survol est grisé si une opération est en cours.
    func testPlusGrisePendantUneOperation() throws {
        let gestion = GestionBureauxFactice()
        let mt = monter(gestion: gestion)
        gestion.espaces = mt.espaces
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        mt.barres.operationsBureaux.reserver()
        mt.barres.montrerBoutonAjout(identifiant: "A")
        XCTAssertEqual(mt.barres.barres["A"]?.panel.vue.boutonAjout.grise, true)
        mt.barres.operationsBureaux.liberer()
    }
}

/// Le survol d'un logo n'ouvre pas les miniatures pendant une opération ou un appui retenu, et les
/// clics des miniatures sont ignorés pendant une opération.
@MainActor
final class ApercusExclusionTests: XCTestCase {
    private func monter(_ attente: AttenteFactice) -> MontageApercus {
        let montage = MontageApercus(attente: attente)
        addTeardownBlock { @MainActor in montage.barres.masquer() }
        return montage
    }

    func testPendantUneOperation_aucuneMiniature() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente)
        mt.barres.operationsBureaux.reserver()
        try mt.survolerLogo()
        await attente.avancer(.milliseconds(500))
        XCTAssertNil(mt.apercus?.ouverts)
        mt.barres.operationsBureaux.liberer()
    }

    /// Un appui long et immobile sur un logo : pas de miniatures tant qu'il attend son relâchement.
    func testAppuiRetenuImmobile_aucuneMiniature() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let fenetre = try XCTUnwrap(barre.contenus[1].fenetres.first)
        mt.barres.geste.decideur.appuyer(
            .logo(ecran: "A", index: 1, bureau: barre.contenus[1].bureau, fenetre: fenetre),
            en: .zero
        )
        try mt.survolerLogo()
        await attente.avancer(.milliseconds(500))
        XCTAssertNil(mt.apercus?.ouverts)
        mt.barres.geste.decideur.oublier()
    }

    func testClicSurUneMiniaturePendantUneOperation_ignore() async throws {
        let attente = AttenteFactice()
        let mt = monter(attente)
        try mt.survolerLogo()
        await attente.avancer(.milliseconds(500))
        XCTAssertNotNil(mt.apercus?.ouverts)
        mt.barres.operationsBureaux.reserver()
        let zone = try XCTUnwrap(mt.apercus?.zoneClic)
        let clic = ClicIntercepte(bouton: .gauche, point: CGPoint(x: zone.cadre.midX, y: zone.cadre.midY))
        XCTAssertFalse(mt.barres.recevoirApercus(clic))
        mt.barres.operationsBureaux.liberer()
    }
}
