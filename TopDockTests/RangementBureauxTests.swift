import XCTest
@testable import TopDock

/// Ranger un bureau dans la barre : ⌘ + glisser sa pastille (les autres s'écartent, le bureau prend la place où
/// elle est lâchée), « Déplacer le bureau à gauche » et « … à droite » du menu et de VoiceOver ; ⌘ + clic reste la
/// sélection, glisser sans touche déplace la barre ; rien sans le pont. Cas limites : `RangementBureauxCasTests`.
@MainActor
class BancRangementBureaux: BancGeste {
    var gestion = GestionBureauxFactice()

    func monterRangement(possible: Bool = true) -> Montage {
        gestion = GestionBureauxFactice()
        gestion.rangementPossible = possible
        let mt = monter(gestion: gestion)
        gestion.espaces = mt.espaces
        mt.barres.operationsBureaux.annoncer = { [unowned self] in annonces.append($0) }
        return mt
    }

    func fond(_ mt: Montage, _ bureau: UInt64, ecran: String = "A") throws -> CGFloat {
        try XCTUnwrap(mt.barres.barres[ecran]?.panel.vue.calques(du: bureau)).fond.frame.minX
    }

    func fonds(_ mt: Montage, _ bureaux: [UInt64] = [1, 2, 3]) throws -> [CGFloat] {
        try bureaux.map { try fond(mt, $0) }
    }

    /// ⌘ tenu à l'appui, puis glissements jusqu'au dernier point (au-delà du seuil d'abord).
    func glisserAvecCommande(_ points: [CGPoint]) {
        interception.modificateurs = .commande
        defer { interception.modificateurs = [] }
        glisser(points)
    }

    /// Point de la pastille `index` emmené de `dx` (le seuil franchi d'abord).
    func emmener(_ mt: Montage, index: Int = 0, dx: CGFloat) throws -> CGPoint {
        let depart = try pastille(mt, "A", index)
        let arrivee = vers(depart, dx: dx)
        glisserAvecCommande([depart, vers(depart, dx: dx > 0 ? 12 : -12), arrivee])
        return arrivee
    }

    func numeros(_ mt: Montage) -> [UInt64] {
        mt.barres.barres["A"]?.contenus.map(\.bureau) ?? []
    }

    /// Point au-delà de la dernière pastille de l'écran A, depuis la pastille `index`.
    func auBout(_ mt: Montage, depuis index: Int = 0) throws -> CGFloat {
        try milieu(mt, "A", 2).x + 15 - pastille(mt, "A", index).x
    }
}

@MainActor
final class RangementBureauxTests: BancRangementBureaux {
    // MARK: - Geste

    func testCommandeGlisser_lesAutresSEcartent_puisLeBureauPrendSaPlace() async throws {
        let mt = monterRangement()
        let repos = try fonds(mt)
        // Sur la dernière pastille : la pastille prise s'arrête au bout de la rangée, le bureau ira au bout.
        let point = try emmener(mt, dx: milieu(mt, "A", 2).x + 15 - pastille(mt, "A", 0).x)
        XCTAssertTrue(mt.barres.gesteEnCours, "disposition figée")
        XCTAssertNil(mt.barres.geste.fantome, "pas de fantôme : la pastille elle-même suit")
        XCTAssertNil(mt.barres.geste.deplacement, "la barre ne bouge pas")
        XCTAssertEqual(try fond(mt, 2), repos[0], "2 prend la place de 1")
        XCTAssertLessThan(try fond(mt, 3), repos[2], "3 s'écarte aussi")
        XCTAssertGreaterThan(try fond(mt, 1), try fond(mt, 3), "1 au bout de la rangée")
        XCTAssertTrue(mt.barres.lignesDiagnostic().contains("Rangement (barre) A : bureau 1 du rang 0 vers le rang 2"))

        relacher(point)
        let posees = try fonds(mt, [2, 3, 1])
        await attendreQue("rangé") { numeros(mt) == [2, 3, 1] }
        XCTAssertEqual(gestion.rangements, [.init(bureau: 1, rang: 2, ecran: "A")])
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.map(\.numero), [1, 2, 3], "les numéros suivent l'ordre")
        XCTAssertEqual(try fonds(mt, [2, 3, 1]), posees, "redisposées là où elles étaient posées : rien ne saute")
        XCTAssertTrue(mt.demandes.isEmpty, "le bureau affiché reste affiché")
        XCTAssertNil(mt.barres.geste.rangement)
        XCTAssertFalse(mt.barres.gesteEnCours)
        XCTAssertFalse(mt.barres.operationExclusive)
        XCTAssertEqual(annonces.last, "Bureau déplacé, maintenant bureau 3")
    }

    func testVersLaGauche_unePlace() async throws {
        let mt = monterRangement()
        let ecart = try milieu(mt, "A", 2).x - milieu(mt, "A", 1).x
        let point = try emmener(mt, index: 2, dx: -(ecart + 6))
        relacher(point)
        await attendreQue("rangé") { numeros(mt) == [1, 3, 2] }
        XCTAssertEqual(gestion.rangements, [.init(bureau: 3, rang: 1, ecran: "A")])
    }

    /// Un bureau caché (« Cacher les bureaux vides ») compte dans l'ordre de l'écran, sans bouger.
    func testBureauCache_rangCompletCompte() async throws {
        let mt = monterRangement()
        mt.espaces.ecrans = [Fabrique.bureaux("A", [1, 3, 2], actif: 1), Fabrique.bureaux("B", [7, 8], actif: 7)]
        mt.barres.reglages.cacherBureauxVides = true
        mt.barres.rafraichir(force: true)
        mt.barres.publierZones()
        XCTAssertEqual(numeros(mt), [1, 2], "3 est vide : caché")
        try relacher(emmener(mt, dx: milieu(mt, "A", 1).x + 15 - pastille(mt, "A", 0).x))
        await attendreQue("rangé") { !gestion.rangements.isEmpty && !mt.barres.operationExclusive }
        XCTAssertEqual(gestion.rangements, [.init(bureau: 1, rang: 2, ecran: "A")], "juste après 2, après le caché")
        XCTAssertEqual(mt.espaces.lire().pour("A")?.tous.map(\.id), [3, 2, 1])
    }

    func testEchap_lesPastillesReviennent() throws {
        let mt = monterRangement()
        let repos = try fonds(mt)
        let point = try emmener(mt, dx: 80)
        XCTAssertNotEqual(try fonds(mt), repos)
        echap.appuyer()
        XCTAssertEqual(try fonds(mt), repos)
        XCTAssertNil(mt.barres.geste.rangement)
        relacher(point)
        XCTAssertTrue(gestion.rangements.isEmpty)
        XCTAssertTrue(mt.demandes.isEmpty, "ni clic ni rangement")
        XCTAssertEqual(annonces.last, "Glisser annulé")
    }

    /// Sous la barre, les autres reviennent déjà à leur place : lâchée là, rien n'est rangé.
    func testLacheeSousLaBarre_annule() throws {
        let mt = monterRangement()
        let repos = try fonds(mt)
        let point = try emmener(mt, dx: 80)
        XCTAssertNotEqual(try fond(mt, 2), repos[1], "2 s'écarte")
        _ = interception.simuler(.glisse, en: vers(point, dy: 200))
        XCTAssertEqual(try fond(mt, 2), repos[1], "sous la barre : 2 revient")
        XCTAssertEqual(try fond(mt, 3), repos[2])
        relacher(vers(point, dy: 200))
        XCTAssertEqual(try fonds(mt), repos)
        XCTAssertTrue(gestion.rangements.isEmpty)
        XCTAssertNil(mt.barres.geste.rangement)
        XCTAssertFalse(mt.barres.operationExclusive)
    }

    /// Lâchée sur la barre d'un autre écran : aucun rangement vers l'autre écran.
    func testLacheeSurUneAutreBarre_annule() throws {
        let mt = monterRangement()
        let repos = try fonds(mt)
        _ = try emmener(mt, dx: 80)
        try relacher(pastille(mt, "B", 1))
        XCTAssertEqual(try fonds(mt), repos)
        XCTAssertTrue(gestion.rangements.isEmpty)
    }

    func testLacheeASaPlace_rien() throws {
        let mt = monterRangement()
        let repos = try fonds(mt)
        let depart = try pastille(mt, "A", 1)
        glisserAvecCommande([depart, vers(depart, dx: 12), vers(depart, dx: 14)])
        XCTAssertTrue(mt.barres.geste.rangement != nil)
        relacher(vers(depart, dx: 14))
        XCTAssertEqual(try fonds(mt), repos)
        XCTAssertTrue(gestion.rangements.isEmpty)
        XCTAssertTrue(mt.barres.selection.contenu.bureaux.isEmpty, "pas une sélection non plus")
    }

    func testEchecDuPont_lesPastillesReviennentEtLaBulleLeDit() async throws {
        let mt = monterRangement()
        gestion.erreur = .pontSansEffet
        let repos = try fonds(mt)
        try relacher(emmener(mt, dx: 80))
        await attendreQue("rangement fini") { !mt.barres.operationExclusive && mt.barres.geste.rangement == nil }
        XCTAssertEqual(try fonds(mt), repos)
        XCTAssertEqual(numeros(mt), [1, 2, 3])
        XCTAssertEqual(mt.barres.outilsBureaux.bulle.texte, "macOS n'a pas répondu. Réessayez.")
    }

    // MARK: - Ce qui ne change pas

    func testCommandeClic_resteUneSelection() throws {
        let mt = monterRangement()
        interception.modificateurs = .commande
        let point = try pastille(mt, "A", 1)
        XCTAssertTrue(interception.simuler(.appui(.gauche), en: point))
        interception.modificateurs = []
        relacher(point)
        XCTAssertEqual(mt.barres.selection.contenu.bureaux.map(\.id), [2])
        XCTAssertTrue(gestion.rangements.isEmpty)
    }

    func testCommandeClicTremble_resteUneSelection() throws {
        let mt = monterRangement()
        let point = try pastille(mt, "A", 1)
        glisserAvecCommande([point, vers(point, dx: 6)])
        XCTAssertNil(mt.barres.geste.rangement)
        relacher(vers(point, dx: 6))
        XCTAssertEqual(mt.barres.selection.contenu.bureaux.map(\.id), [2])
    }

    func testGlisserSansTouche_deplaceToujoursLaBarre() throws {
        let mt = monterRangement()
        let depart = try pastille(mt, "A", 1)
        glisser([depart, vers(depart, dx: 12), vers(depart, dx: 40)])
        XCTAssertNotNil(mt.barres.geste.deplacement)
        XCTAssertNil(mt.barres.geste.rangement)
        relacher(vers(depart, dx: 40))
        XCTAssertTrue(gestion.rangements.isEmpty)
    }

    /// Sans le pont, ni geste ni menu ; ⌘ + glisser une pastille le dit (son d'alerte, bulle avec Mission Control :
    /// ce macOS ne le permet pas).
    func testSansLePont_niGesteNiMenu() throws {
        let mt = monterRangement(possible: false)
        var bips = 0
        mt.barres.geste.bip = { bips += 1 }
        let repos = try fonds(mt)
        let point = try emmener(mt, dx: 80)
        XCTAssertNil(mt.barres.geste.rangement)
        XCTAssertEqual(try fonds(mt), repos, "la pastille reste en place")
        XCTAssertEqual(bips, 1)
        XCTAssertEqual(mt.barres.outilsBureaux.bulle.texte, OperationsBureaux.texteRangementIndisponible)
        relacher(point)
        XCTAssertTrue(gestion.rangements.isEmpty)
        XCTAssertNil(mt.barres.offreBureaux(1, ecran: "A").rangement)
        XCTAssertTrue(try XCTUnwrap(mt.barres.barres["A"]).panel.vue.actionsRangement(bureau: 1).isEmpty)
    }

    // MARK: - Menu et VoiceOver

    func testMenu_griseAuxBouts_etRangeDUnePlace() async throws {
        let mt = monterRangement()
        XCTAssertEqual(mt.barres.offreBureaux(1, ecran: "A").rangement, CotesRangement(gauche: false, droite: true))
        XCTAssertEqual(mt.barres.offreBureaux(2, ecran: "A").rangement, CotesRangement(gauche: true, droite: true))
        XCTAssertEqual(mt.barres.offreBureaux(3, ecran: "A").rangement, CotesRangement(gauche: true, droite: false))
        var ouvert: NSMenu?
        mt.barres.ouvrirMenuContextuel = { menu, _, _ in ouvert = menu }
        XCTAssertTrue(try interception.simuler(.appui(.droit), en: pastille(mt, "A", 0)))
        let menu = try XCTUnwrap(ouvert)
        let gauche = try XCTUnwrap(menu.items.first { $0.title == "Déplacer le bureau à gauche" })
        let droite = try XCTUnwrap(menu.items.first { $0.title == "Déplacer le bureau à droite" })
        XCTAssertFalse(gauche.isEnabled, "premier : rien à gauche")
        XCTAssertTrue(droite.isEnabled)
        mt.barres.menus.choisir(droite)
        await attendreQue("rangé") { numeros(mt) == [2, 1, 3] }
        XCTAssertEqual(gestion.rangements, [.init(bureau: 1, rang: 1, ecran: "A")])
    }

    func testVoiceOver_actionsPossiblesSeulement() async throws {
        let mt = monterRangement()
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        XCTAssertEqual(vue.actionsRangement(bureau: 1).map(\.name), ["Déplacer le bureau à droite"])
        XCTAssertEqual(
            vue.actionsRangement(bureau: 2).map(\.name),
            ["Déplacer le bureau à gauche", "Déplacer le bureau à droite"]
        )
        let gauche = try XCTUnwrap(vue.actionsRangement(bureau: 3).first)
        XCTAssertEqual(gauche.name, "Déplacer le bureau à gauche")
        XCTAssertTrue(try XCTUnwrap(gauche.handler)())
        await attendreQue("rangé") { numeros(mt) == [1, 3, 2] }
    }

    /// Pendant une autre opération : menu grisé, VoiceOver refusé par le son d'alerte, et le geste ne part pas.
    func testPendantUneOperation_menuGriseEtGesteRefuse() throws {
        let mt = monterRangement()
        var bips = 0
        mt.barres.geste.bip = { bips += 1 }
        let repos = try fonds(mt)
        mt.barres.operationsBureaux.reserver()
        defer { mt.barres.operationsBureaux.liberer() }
        XCTAssertTrue(try XCTUnwrap(mt.barres.offreBureaux(2, ecran: "A")).occupe)
        XCTAssertFalse(mt.barres.rangerBureau(identifiant: "A", bureau: 2, vers: .gauche))
        XCTAssertEqual(bips, 1, "VoiceOver : refusé avec le son d'alerte")
        XCTAssertEqual(annonces.last, "Une autre opération est en cours")
        let point = try emmener(mt, dx: 80)
        XCTAssertNil(mt.barres.geste.rangement)
        XCTAssertEqual(try fonds(mt), repos, "rien ne bouge")
        XCTAssertEqual(bips, 2, "appui refusé")
        relacher(point)
        XCTAssertTrue(gestion.rangements.isEmpty)
    }

    // MARK: - Fermer le bureau

    /// Par le pont, les fenêtres d'un bureau fermé vont sur le bureau affiché ; par Mission Control, sur son
    /// voisin de gauche (numéros d'après la fermeture).
    func testInfobulleFermeture_bureauAfficheParLePont() {
        let mt = monterRangement()
        XCTAssertEqual(mt.barres.destinationFermeture(3, ecran: "A"), 2, "Mission Control : le voisin de gauche")
        gestion.fenetresVersBureauAffiche = true
        XCTAssertEqual(mt.barres.destinationFermeture(3, ecran: "A"), 1, "le pont : le bureau affiché")
        XCTAssertEqual(mt.barres.destinationFermeture(1, ecran: "A"), 1, "affiché fermé : son voisin, devenu le 1")
        mt.espaces.afficher(3, ecran: "A")
        XCTAssertEqual(mt.barres.destinationFermeture(1, ecran: "A"), 2, "le 3 affiché devient le 2")
        XCTAssertEqual(
            mt.barres.offreBureaux(2, ecran: "A").infobulleFermeture(fenetres: 1),
            "Sa fenêtre ira sur le bureau 2"
        )
    }
}
