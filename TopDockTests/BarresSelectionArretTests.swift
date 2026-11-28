import XCTest
@testable import TopDock

/// Sélection multiple, robustesse : arrêt d'une fermeture groupée (Échap, appui, barres masquées,
/// écran retiré), retour au bureau de départ, ⌘ + clic tremblé, Échap sur les barres seulement,
/// fermer N bureaux (arrêt, refus), menus habituels, nettoyage.
@MainActor
final class BarresSelectionArretTests: BancSelection {
    let f30 = Fenetre(id: 30, pid: 8, bundle: "app.f")

    /// Deux fenêtres sur les bureaux 2 et 3 (le 1 est affiché), sélectionnées puis jetées : la fermeture
    /// du bureau 2 attend (`rangement.immediat` faux) ; `pendant` agit pendant ce premier bureau.
    func jeterPendantLePremierBureau(_ pendant: (Montage) -> Void) async throws -> Montage {
        let mt = try monterSelection()
        mt.index.fenetresParBureau[3] = [f30]
        mt.barres.rafraichir(force: true)
        try cliquer(logo(mt, "A", f20, bureau: 2), .commande)
        try cliquer(logo(mt, "A", f30, bureau: 3), .commande)
        rangement.immediat = false
        let depart = try logo(mt, "A", f20, bureau: 2)
        glisser([depart, vers(depart, dy: 6)])
        // Sur la poubelle, le curseur arrêté dessus : elle s'arme (voie rapide).
        let dessous = try cible(mt, .poubelle)
        _ = interception.simuler(.glisse, en: dessous)
        tenirSurLaCible(dessous)
        await attente.avancer(.milliseconds(800))
        relacher(dessous)
        await attendreQue("premier bureau en cours") { rangement.enCours }
        XCTAssertEqual(rangement.demandes, [.fermer([f20], bureau: 2, ecran: "A", retour: nil)])
        // Le rangement est allé sur le bureau 2.
        mt.espaces.afficher(2, ecran: "A")
        pendant(mt)
        rangement.finir()
        await finRangement(mt)
        XCTAssertEqual(rangement.demandes.count, 1, "aucune fenêtre des bureaux suivants n'est fermée")
        return mt
    }

    // MARK: - Arrêt d'une fermeture groupée

    func testEchapPendantLePremierBureau_arretPuisRetourAuBureauDeDepart() async throws {
        let mt = try await jeterPendantLePremierBureau { _ in echap.appuyer() }
        XCTAssertEqual(mt.demandes, [1], "retour au bureau de départ")
        XCTAssertEqual(rangement.arretsApresEtape, 1)
    }

    func testAppuiReelPendantLePremierBureau_arretSansRetour() async throws {
        let mt = try await jeterPendantLePremierBureau { _ in echap.appuiReel() }
        XCTAssertTrue(mt.demandes.isEmpty, "souris reprise : on reste où l'on est")
    }

    func testMasquerPendantLePremierBureau_arretSansRetour() async throws {
        let mt = try await jeterPendantLePremierBureau { $0.barres.masquer() }
        XCTAssertTrue(mt.demandes.isEmpty)
    }

    func testEcranRetirePendantLePremierBureau_arret() async throws {
        let mt = try await jeterPendantLePremierBureau { mt in
            mt.ecrans.ecrans = [mt.ecranB]
            mt.barres.rafraichir(force: true)
        }
        XCTAssertNil(mt.barres.barres["A"])
        XCTAssertTrue(mt.demandes.isEmpty, "arrêt dur")
    }

    func testConfirmationDemandee_onResteSurLeBureauDeLApp() async throws {
        let mt = try monterSelection()
        mt.index.fenetresParBureau[3] = [f30]
        mt.barres.rafraichir(force: true)
        rangement.bilan = BilanRangement(reussis: 0, total: 1, enAttente: 1)
        try cliquer(logo(mt, "A", f20, bureau: 2), .commande)
        try cliquer(logo(mt, "A", f30, bureau: 3), .commande)
        mt.barres.fermerSelection(mt.barres.selection.contenu.fenetres, ecran: "A")
        await finRangement(mt)
        XCTAssertEqual(rangement.demandes.count, 1)
        XCTAssertTrue(mt.demandes.isEmpty, "pas de retour : sa demande est sur ce bureau")
    }

    // MARK: - ⌘ + clic tremblé

    func testCommandeClicTrembleSurUnLogo_garderLaSelection() throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        try cliquer(logo(mt, "A", f20, bureau: 2), .commande)
        let point = try logo(mt, "A", f12, bureau: 1)
        interception.modificateurs = .commande
        XCTAssertTrue(interception.simuler(.appui(.gauche), en: point))
        interception.modificateurs = []
        _ = interception.simuler(.glisse, en: vers(point, dx: 6))
        XCTAssertTrue(mt.barres.gesteEnCours, "seuil franchi")
        XCTAssertEqual(Set(choisies(mt)), [10, 20], "pas vidée au début du geste")
        relacher(vers(point, dx: 6))
        XCTAssertEqual(Set(choisies(mt)), [10, 20, 12], "un ⌘ + clic tremblé reste un ⌘ + clic")
    }

    func testCommandeClicTrembleSurUnePastille_garderLaSelection() throws {
        let mt = try monterSelection()
        try cliquer(pastille(mt, "A", 0), .commande)
        let point = try pastille(mt, "A", 2)
        interception.modificateurs = .commande
        XCTAssertTrue(interception.simuler(.appui(.gauche), en: point))
        interception.modificateurs = []
        _ = interception.simuler(.glisse, en: vers(point, dx: 6))
        relacher(vers(point, dx: 6))
        XCTAssertEqual(mt.barres.selection.contenu.bureaux.map(\.id), [1, 3])
        XCTAssertTrue(mt.demandes.isEmpty)
    }

    func testObjetRevenu_garderLaSelection() throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f20, bureau: 2), .commande)
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dx: 5), vers(depart, dy: 40)])
        relacher(vers(depart, dy: 40))
        XCTAssertEqual(choisies(mt), [20], "nulle part : rien n'est déposé")
    }

    // MARK: - Échap

    func testEchap_avaleSurLesBarresSeulementPendantLaSelection_partoutPendantUnGeste() throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        let zones = try XCTUnwrap(echap.zones, "sélection seule : des zones")
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertTrue(zones.contains(CGRect(origin: mt.barres.origineHaut(barre), size: barre.panel.frame.size)))
        let point = try logo(mt, "A", f20, bureau: 2)
        XCTAssertTrue(interception.simuler(.appui(.gauche), en: point))
        XCTAssertNil(echap.zones, "pendant un geste : partout")
        relacher(point)
        XCTAssertTrue(mt.barres.selection.contenu.estVide, "clic simple")
    }

    func testEchapHorsDesBarres_videSansEtreAvale() throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        // La surveillance signale Échap sans l'avaler hors des zones : la sélection se vide quand même.
        echap.appuyer()
        XCTAssertTrue(mt.barres.selection.contenu.estVide)
    }

    // MARK: - Fermer N bureaux

    func testFermerNBureaux_echapEntreDeuxBureaux() async throws {
        let gestion = GestionBureauxFactice()
        let mt = try monterSelection(gestion: gestion)
        mt.espaces.afficher(3, ecran: "A")
        mt.barres.rafraichir(force: true)
        try cliquer(pastille(mt, "A", 1), .commande)
        try cliquer(pastille(mt, "A", 2), .commande)
        mt.barres.fermerBureauxSelection(mt.barres.selection.contenu.bureaux)
        await attendreQue("bureaux à fermer quittés") { mt.demandes == [1] }
        XCTAssertTrue(echap.active, "Échap surveillé pendant la fermeture")
        echap.appuyer()
        XCTAssertEqual(bulles.last, EtatGeste.arretBureaux)
        mt.espaces.afficher(1, ecran: "A")
        await attente.avancer(.milliseconds(200))
        await finRangement(mt)
        XCTAssertEqual(gestion.fermetures, [.init(rang: 2, nombre: 3, ecran: "A")], "le bureau 3 seulement")
        XCTAssertEqual(annonces.last, "1 bureau fermé sur 2")
    }

    func testFermerNBureaux_refus() throws {
        let gestion = GestionBureauxFactice()
        let mt = try monterSelection(gestion: gestion)
        let choisis: [SelectionBarre.BureauChoisi] = [.init(id: 2, ecran: "A")]
        XCTAssertNil(mt.barres.refusFermetureBureaux(choisis))
        mt.barres.geste.operation = Task {}
        XCTAssertEqual(mt.barres.refusFermetureBureaux(choisis), "Une autre opération est en cours")
        mt.barres.geste.operation = nil
        XCTAssertEqual(
            mt.barres.refusFermetureBureaux([.init(id: 2, ecran: "Z")]),
            BarresController.ecranDebranche
        )
        gestion.voie = .indisponible
        XCTAssertEqual(mt.barres.refusFermetureBureaux(choisis), OffreBureaux.infobulleIndisponible)
        mt.barres.fermerBureauxSelection(choisis)
        XCTAssertTrue(gestion.fermetures.isEmpty)
        XCTAssertFalse(mt.barres.operationEnCours)
    }

    func testMessageBureauxFermes() {
        XCTAssertEqual(
            BarresController.messageBureauxFermes(2, sur: 2, destination: 1),
            "2 bureaux fermés, leurs fenêtres sont sur le bureau 1"
        )
        XCTAssertEqual(
            BarresController.messageBureauxFermes(1, sur: 1, destination: 2),
            "1 bureau fermé, ses fenêtres sont sur le bureau 2"
        )
        XCTAssertEqual(BarresController.messageBureauxFermes(1, sur: 3, destination: nil), "1 bureau fermé sur 3")
    }

    // MARK: - Menus et nettoyage

    func testMenuHabituel_proposeSelectionner() throws {
        let mt = try monterSelection()
        let menu = try menu(mt, en: logo(mt, "A", f20, bureau: 2))
        let choisir = try element(menu, BarresController.texteSelectionner)
        XCTAssertEqual(choisir.toolTip, BarresController.aideSelectionner)
        mt.barres.selection.menu.choisir(choisir)
        XCTAssertEqual(choisies(mt), [20])
    }

    func testEcranRetire_etenduesEtReperesOublies() throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "B", f70, bureau: 7), .commande)
        XCTAssertTrue(mt.barres.selection.marquees.contains("B"))
        mt.ecrans.ecrans = [mt.ecranA]
        mt.barres.rafraichir(force: true)
        XCTAssertFalse(mt.barres.selection.etendues.contains("B"))
        XCTAssertFalse(mt.barres.selection.marquees.contains("B"))
        XCTAssertTrue(mt.barres.selection.contenu.estVide, "barre retirée : ses éléments aussi")
    }
}
