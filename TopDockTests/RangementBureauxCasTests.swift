import XCTest
@testable import TopDock

/// Ranger un bureau, cas limites : zone de pose, ⌘ + clic tremblé, prise par un logo, opération en cours, barres
/// masquées, relâchement pas vu, survol, pont coupé, une seule pastille, glisser-déposer coupé.
@MainActor
final class RangementBureauxCasTests: BancRangementBureaux {
    // MARK: - Zone de pose

    /// À droite de la barre, sur son écran : posée au bout, comme on la voit.
    func testLacheeADroiteDeLaBarre_poseeAuBout() async throws {
        let mt = monterRangement()
        try relacher(emmener(mt, dx: auBout(mt) + 200))
        await attendreQue("rangé") { numeros(mt) == [2, 3, 1] }
        XCTAssertEqual(gestion.rangements, [.init(bureau: 1, rang: 2, ecran: "A")])
    }

    /// Un ⌘ + clic tremblé au-delà du seuil puis revenu près de l'appui reste une sélection.
    func testRelacheePresDeLAppui_resteUnCommandeClic() throws {
        let mt = monterRangement()
        let depart = try pastille(mt, "A", 1)
        glisserAvecCommande([depart, vers(depart, dx: 12), vers(depart, dx: 3)])
        XCTAssertNotNil(mt.barres.geste.rangement)
        relacher(vers(depart, dx: 3))
        XCTAssertNil(mt.barres.geste.rangement)
        XCTAssertEqual(mt.barres.selection.contenu.bureaux.map(\.id), [2])
        XCTAssertTrue(gestion.rangements.isEmpty)
    }

    /// La pastille emmenée passe au-dessus des autres, et y reste pendant son retour.
    func testPlan_auDessusJusquALaFinDeSonRetour() async throws {
        let mt = monterRangement()
        let point = try emmener(mt, dx: 80)
        let fond = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue.calques(du: 1)).fond
        XCTAssertEqual(fond.zPosition, BarresController.planRangement)
        echap.appuyer()
        XCTAssertEqual(fond.zPosition, BarresController.planRangement, "au-dessus pendant son retour")
        await attendreQue("plan rendu") { fond.zPosition == 0 }
        relacher(point)
    }

    // MARK: - Prise par un logo

    /// ⌘ + glisser une icône de la pastille range la pastille, comme dans la barre des menus : le logo ne glisse
    /// pas.
    func testCommandeGlisserUnLogo_rangeSaPastille() async throws {
        let mt = monterRangement()
        let depart = try logo(mt, "A", f10, bureau: 1)
        let arrivee = try vers(depart, dx: milieu(mt, "A", 2).x + 15 - depart.x)
        glisserAvecCommande([depart, vers(depart, dx: 6), vers(depart, dx: 12), arrivee])
        XCTAssertNotNil(mt.barres.geste.rangement)
        XCTAssertNil(mt.barres.geste.prise, "pas de glisser du logo")
        XCTAssertNil(mt.barres.geste.fantome)
        relacher(arrivee)
        await attendreQue("rangé") { numeros(mt) == [2, 3, 1] }
    }

    /// Un logo de la sélection emporte toujours la sélection.
    func testCommandeGlisserUnLogoChoisi_glisseLaSelection() throws {
        let mt = monterRangement()
        let point = try logo(mt, "A", f10, bureau: 1)
        interception.modificateurs = .commande
        XCTAssertTrue(interception.simuler(.appui(.gauche), en: point))
        interception.modificateurs = []
        relacher(point)
        XCTAssertTrue(mt.barres.selection.contenu.contient(fenetre: f10.id))
        glisserAvecCommande([point, vers(point, dx: 6), vers(point, dx: 40)])
        XCTAssertNil(mt.barres.geste.rangement)
        XCTAssertNotNil(mt.barres.geste.prise, "le logo glisse")
        echap.appuyer()
        relacher(vers(point, dx: 40))
        XCTAssertTrue(gestion.rangements.isEmpty)
    }

    // MARK: - Pendant le rangement

    /// Posées, les pastilles restent là jusqu'à la fin, même au rafraîchissement ; un autre geste et le menu sont
    /// refusés.
    func testPendantLeRangement_poseesEtLeResteAttend() async throws {
        let mt = monterRangement()
        var bips = 0
        mt.barres.geste.bip = { bips += 1 }
        gestion.pendantRangement = { [attente] in try? await attente.attendre(.seconds(1)) }
        try relacher(emmener(mt, dx: auBout(mt)))
        let posees = try fonds(mt, [2, 3, 1])
        await attendreQue("demandé") { !gestion.rangements.isEmpty }
        XCTAssertEqual(mt.barres.geste.rangement?.pose, true)
        XCTAssertTrue(mt.barres.gesteEnCours, "disposition figée")
        XCTAssertTrue(
            mt.barres.lignesDiagnostic().contains("Rangement (barre) A : bureau 1 du rang 0 vers le rang 2, posé")
        )
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(try fonds(mt, [2, 3, 1]), posees, "un rafraîchissement ne les remet pas en place")
        XCTAssertFalse(mt.barres.rangerBureau(identifiant: "A", bureau: 2, vers: .gauche))
        _ = try emmener(mt, index: 1, dx: -40)
        XCTAssertEqual(bips, 2, "menu et appui refusés")
        XCTAssertEqual(gestion.rangements.count, 1)
        await attente.avancer(.seconds(1))
        await attendreQue("rangé") { numeros(mt) == [2, 3, 1] }
        XCTAssertEqual(try fonds(mt, [2, 3, 1]), posees, "rien ne saute")
        XCTAssertNil(mt.barres.geste.rangement)
    }

    /// Barres masquées pendant l'opération : rien n'est signalé, rien ne reste figé, et les barres reviennent.
    func testMasquerPendantLeRangement_rienNeResteFige() async throws {
        let mt = monterRangement()
        gestion.pendantRangement = { [attente] in try? await attente.attendre(.seconds(1)) }
        try relacher(emmener(mt, dx: auBout(mt)))
        await attendreQue("demandé") { !gestion.rangements.isEmpty }
        mt.barres.masquer()
        gestion.erreur = .annulee
        await attente.avancer(.seconds(1))
        await attendreQue("fini") { !mt.barres.operationExclusive }
        XCTAssertNil(mt.barres.geste.rangement)
        XCTAssertFalse(mt.barres.gesteEnCours)
        XCTAssertFalse(annonces.contains("macOS n'a pas répondu. Réessayez."))
        mt.barres.afficher()
        XCTAssertEqual(numeros(mt), [1, 2, 3])
    }

    /// Relâchement pas vu (bouton relevé selon macOS sur deux tours du filet) : les pastilles reviennent.
    func testRelachementPasVu_lesPastillesReviennent() async throws {
        let mt = monterRangement()
        let repos = try fonds(mt)
        _ = try emmener(mt, dx: 80)
        XCTAssertNotNil(mt.barres.geste.rangement)
        bouton = false
        boutonHID = false
        await attente.avancer(.milliseconds(600))
        await attente.avancer(EtatGeste.periodeFilet)
        await attente.avancer(EtatGeste.periodeFilet)
        XCTAssertNil(mt.barres.geste.rangement)
        XCTAssertFalse(mt.barres.gesteEnCours)
        XCTAssertEqual(try fonds(mt), repos)
        XCTAssertTrue(gestion.rangements.isEmpty)
    }

    // MARK: - Survol

    /// Pendant un survol : rien n'est montré pendant le geste ; relâchée, l'écran revient au bureau de départ, et
    /// le rangement n'est demandé qu'une fois arrivé.
    func testSurvol_rangeApresLeRetourAuBureauDeDepart() async throws {
        let mt = monterRangement()
        mt.barres.entrer(identifiant: "A", index: 1)
        mt.espaces.afficher(2, ecran: "A")
        let avant = mt.demandes.count
        let point = try emmener(mt, index: 1, dx: auBout(mt, depuis: 1))
        XCTAssertEqual(mt.demandes.count, avant, "rien n'est montré pendant le geste")
        relacher(point)
        XCTAssertEqual(mt.demandes.last, 1, "retour au bureau de départ")
        XCTAssertNil(mt.barres.survol)
        await attente.avancer(.milliseconds(100))
        XCTAssertTrue(gestion.rangements.isEmpty, "pas avant l'arrivée")
        mt.espaces.afficher(1, ecran: "A")
        await attente.avancer(.milliseconds(100))
        await attendreQue("rangé") { numeros(mt) == [1, 3, 2] }
        XCTAssertEqual(gestion.rangements, [.init(bureau: 2, rang: 2, ecran: "A")])
    }

    // MARK: - Pont coupé, une seule pastille, glisser-déposer coupé

    /// Le pont coupé par cet échec : la bulle ne dit pas de réessayer, et le rangement disparaît.
    func testPontCoupe_bulleSansReessayer() async throws {
        let mt = monterRangement()
        gestion.erreur = .pontSansEffet
        gestion.pendantRangement = { [gestion] in gestion.rangementPossible = false }
        try relacher(emmener(mt, dx: 80))
        await attendreQue("fini") { !mt.barres.operationExclusive && mt.barres.geste.rangement == nil }
        XCTAssertEqual(mt.barres.outilsBureaux.bulle.texte, OperationsBureaux.texteRangementRefuse)
        XCTAssertNil(mt.barres.offreBureaux(1, ecran: "A").rangement)
    }

    func testUneSeulePastille_niMenuNiGeste() throws {
        let mt = monterRangement()
        mt.espaces.ecrans = [Fabrique.bureaux("A", [1, 3], actif: 1), Fabrique.bureaux("B", [7, 8], actif: 7)]
        mt.barres.reglages.cacherBureauxVides = true
        mt.barres.rafraichir(force: true)
        mt.barres.publierZones()
        XCTAssertEqual(numeros(mt), [1], "3 est vide : caché")
        XCTAssertNil(mt.barres.offreBureaux(1, ecran: "A").rangement, "ni « à gauche » ni « à droite » grisés")
        var bips = 0
        mt.barres.geste.bip = { bips += 1 }
        let point = try emmener(mt, dx: 40)
        XCTAssertNil(mt.barres.geste.rangement)
        XCTAssertEqual(bips, 1, "le geste est refusé par le son d'alerte")
        XCTAssertNotEqual(mt.barres.outilsBureaux.bulle.texte, OperationsBureaux.texteRangementRefuse, "pas de bulle")
        relacher(point)
        XCTAssertTrue(gestion.rangements.isEmpty)
    }

    /// Le geste passe par le glisser-déposer : coupé, plus de geste, mais le menu reste.
    func testGlisserDeposerCoupe_pasDeGesteMaisLeMenu() throws {
        let mt = monterRangement()
        mt.barres.reglages.glisserDeposer = false
        let point = try emmener(mt, dx: 80)
        XCTAssertNil(mt.barres.geste.rangement)
        relacher(point)
        XCTAssertTrue(gestion.rangements.isEmpty)
        XCTAssertEqual(mt.barres.offreBureaux(1, ecran: "A").rangement, CotesRangement(gauche: false, droite: true))
    }

    // MARK: - Fermer le bureau

    /// App en plein écran affichée : la fermeture passe par Mission Control, les fenêtres vont sur le voisin de
    /// gauche.
    func testInfobulleFermeture_pleinEcranAffiche_voisinDeGauche() {
        let mt = monterRangement()
        gestion.fenetresVersBureauAffiche = true
        mt.espaces.ecrans = [
            BureauxEcran(identifiant: "A", tous: [
                Bureau(id: 1, genre: .utilisateur),
                Bureau(id: 2, genre: .utilisateur),
                Bureau(id: 9, genre: .pleinEcran),
                Bureau(id: 3, genre: .utilisateur),
            ], actif: 9),
            Fabrique.bureaux("B", [7, 8], actif: 7),
        ]
        XCTAssertEqual(mt.barres.destinationFermeture(3, ecran: "A"), 2)
    }
}
