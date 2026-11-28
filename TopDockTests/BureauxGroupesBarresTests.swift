import XCTest
@testable import TopDock

/// Un groupe vit sur un seul bureau, dans la barre : menus grisés pour des fenêtres de plusieurs
/// bureaux, annonce discrète et diagnostic quand une fenêtre part ailleurs.
@MainActor
final class BureauxGroupesBarresTests: BancGroupes {
    /// Un groupe vit sur un seul bureau : des fenêtres de deux pastilles ne se groupent pas.
    func testSelectionSurDeuxBureaux_grouperGrise() throws {
        let mt = try monterGroupes()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        try cliquer(logo(mt, "A", f20, bureau: 2), .commande)
        let grouper = try element(menu(mt, en: logo(mt, "A", f20, bureau: 2)), "Grouper 2 fenêtres")
        XCTAssertFalse(grouper.isEnabled)
        XCTAssertEqual(
            grouper.toolTip,
            "Un groupe vit sur un seul bureau : choisissez des fenêtres d'une même pastille"
        )
    }

    /// Fenêtre partie sur un autre bureau (Mission Control, raccourci…) : elle sort, annonce discrète
    /// sans bulle, et la ligne du diagnostic suit.
    func testFenetrePartieAilleurs_annonceDiscreteEtDiagnostic() throws {
        let mt = try monterGroupes()
        var discretes: [String] = []
        mt.barres.groupesBarres.annoncerDiscret = { discretes.append($0) }
        var bulles = 0
        mt.barres.geste.signaler = { _ in bulles += 1 }
        try grouper([f10, f11, f12], nom: "Travail")
        let annoncesAvant = annonces.count
        let partie = [UInt64(1): [CGWindowID(10), 11], 2: [12, 20]]
        groupes.suivreBureaux(LectureBureauxGroupes(parBureau: [1: [10, 11, 12], 2: [20]], instant: 0))
        groupes.suivreBureaux(LectureBureauxGroupes(parBureau: partie, instant: 3))
        groupes.suivreBureaux(LectureBureauxGroupes(parBureau: partie, instant: 6))
        XCTAssertEqual(discretes, ["Une fenêtre de App 5 a quitté Travail : elle est sur le bureau 2"])
        XCTAssertEqual(annonces.count, annoncesAvant, "pas d'annonce forte")
        XCTAssertEqual(bulles, 0, "pas de bulle")
        XCTAssertTrue(mt.barres.lignesDiagnostic()
            .contains("Groupe « Travail » : fenêtres 10, 11 ; couleur automatique"))
        let encore = [UInt64(1): [CGWindowID(10)], 2: [11, 12, 20]]
        groupes.suivreBureaux(LectureBureauxGroupes(parBureau: encore, instant: 9))
        groupes.suivreBureaux(LectureBureauxGroupes(parBureau: encore, instant: 12))
        XCTAssertEqual(
            discretes.last,
            "Une fenêtre de App 4 a quitté Travail : elle est sur le bureau 2, Travail dissous"
        )
        XCTAssertTrue(mt.barres.lignesDiagnostic().contains("Groupes : aucun"))
    }

    /// Fenêtre groupée glissée sur une pastille et déposée là (glisser natif vu par la barre) : elle sort
    /// à la lecture suivante, avec une bulle brève et sans annonce discrète en double.
    func testDepotSurUnePastille_sortieImmediateEtBulleBreve() throws {
        let glissements = GlissementsFactice()
        let mt = Montage(interception: InterceptionFactice(), glissements: glissements, groupes: groupes)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        var discretes: [String] = []
        mt.barres.groupesBarres.annoncerDiscret = { discretes.append($0) }
        var bulles: [Signalement] = []
        mt.barres.geste.signaler = { bulles.append($0) }
        mt.barres.glissementFenetre.boutonEnfonce = { true }
        try grouper([f10, f11], nom: "Travail")
        let maintenant = ProcessInfo.processInfo.systemUptime
        groupes.suivreBureaux(LectureBureauxGroupes(parBureau: [1: [10, 11]], instant: maintenant))
        mt.barres.publierZones()
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let zones = barre.panel.vue.zonesPastilles
        let origine = mt.barres.origineHaut(barre)
        var date = Date(timeIntervalSinceReferenceDate: 1000)
        mt.barres.horloge = { date }
        glissements.simuler(.dedans(CGPoint(x: origine.x + zones[1].midX, y: origine.y + zones[1].midY)))
        date = date.addingTimeInterval(0.3)
        mt.barres.echeanceGlissement()
        XCTAssertEqual(mt.emportee.demandes.map(\.0), [2], "bascule vers le bureau 2")
        mt.espaces.afficher(2, ecran: "A")
        mt.emportee.fin?(.arrivee(bureau: 2, ecran: "A"))
        glissements.fenetreTenue = 11
        let lectures = mt.index.lectures
        mt.barres.glissementFenetre.boutonEnfonce = { false }
        glissements.simuler(.fin)
        XCTAssertGreaterThan(mt.index.lectures, lectures, "l'index est relu aussitôt")
        groupes.suivreBureaux(LectureBureauxGroupes(parBureau: [1: [10], 2: [11]], instant: maintenant + 0.2))
        XCTAssertTrue(groupes.etat.estVide, "sortie dès la première lecture")
        XCTAssertEqual(bulles.map(\.texte), ["Travail dissous"])
        XCTAssertEqual(bulles.first?.breve, true)
        XCTAssertTrue(discretes.isEmpty, "la bulle l'annonce déjà")
    }

    func testAjouterAuGroupe_fenetrePleinEcran_pasGriseeAutreBureau() throws {
        let mt = try monterGroupes()
        try grouper([f10, f11], nom: "Travail")
        // 11 en plein écran : son bureau ne compte pas pour dire où vit le groupe.
        mt.espaces.ecrans = mt.espaces.ecrans.map { ecran in
            guard ecran.identifiant == "A" else { return ecran }
            return BureauxEcran(
                identifiant: "A",
                tous: ecran.tous + [Bureau(id: 9, genre: .pleinEcran)],
                actif: ecran.actif
            )
        }
        mt.index.fenetresParBureau = [1: [f10, f12], 2: [f20], 9: [f11]]
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(mt.barres.bureauxLus([10, 11]), [1])
    }

    /// Groupe créé ou agrandi : l'index est relu aussitôt (l'ancre est posée avant tout déplacement) ;
    /// renommé : rien n'est relu.
    func testGroupeCreeOuAgrandi_lIndexEstReluAussitot() throws {
        let mt = try monterGroupes()
        let avant = mt.index.lectures
        let groupe = try grouper([f10, f11], nom: "Travail")
        XCTAssertEqual(mt.index.lectures, avant + 1, "création")
        groupes.ajouter([f12], a: groupe.id)
        XCTAssertEqual(mt.index.lectures, avant + 2, "ajout")
        groupes.renommer(groupe.id, en: "Autre")
        XCTAssertEqual(mt.index.lectures, avant + 2, "renommage : rien")
    }

    func testAjouterAuGroupe_unGroupeDUnAutreBureauGrise() throws {
        let mt = try monterGroupes()
        try grouper([f10, f11], nom: "Travail")
        let menu = try menu(mt, en: logo(mt, "A", f20, bureau: 2))
        let ajouter = try XCTUnwrap(element(menu, BarresController.texteAjouterAuGroupe).submenu)
        let travail = try element(ajouter, "Travail")
        XCTAssertFalse(travail.isEnabled)
        XCTAssertEqual(travail.toolTip, "Un groupe vit sur un seul bureau : ce groupe est sur un autre bureau")
        let menuIci = try self.menu(mt, en: logo(mt, "A", f12, bureau: 1))
        let ici = try XCTUnwrap(element(menuIci, BarresController.texteAjouterAuGroupe).submenu)
        XCTAssertTrue(try element(ici, "Travail").isEnabled)
    }
}
