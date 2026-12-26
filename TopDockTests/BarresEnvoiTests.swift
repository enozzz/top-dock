import XCTest
@testable import TopDock

/// Envoi de fenêtres sur un autre bureau : logo, groupe ou sélection lâchés sur la pastille d'un autre
/// bureau (de cet écran ou d'un autre), et « Déplacer vers » du clic droit. L'écran reste sur son bureau.
@MainActor
final class BarresEnvoiTests: BancGroupes {
    private var envoi: DeplacementFactice {
        get throws {
            try XCTUnwrap(deplacement)
        }
    }

    override func setUp() async throws {
        try await super.setUp()
        deplacement = DeplacementFactice()
    }

    /// Centre de la pastille d'un bureau dans la barre d'un écran (coordonnées du haut).
    private func centre(_ mt: Montage, _ ecran: String, bureau: UInt64) throws -> CGPoint {
        let barre = try XCTUnwrap(mt.barres.barres[ecran])
        let cadre = try XCTUnwrap(barre.panel.vue.cadrePastille(bureau: bureau), "pastille du bureau \(bureau)")
        let origine = mt.barres.origineHaut(barre)
        return CGPoint(x: origine.x + cadre.midX, y: origine.y + cadre.midY)
    }

    /// Prend le logo de `prise` (bureau 1 de l'écran A), puis va sur la pastille du bureau visé.
    @discardableResult
    private func emmener(_ mt: Montage, _ prise: Fenetre, vers: UInt64, sur ecran: String = "A") throws -> CGPoint {
        let depart = try logo(mt, "A", prise, bureau: 1)
        glisser([depart, self.vers(depart, dy: 6)])
        let point = try centre(mt, ecran, bureau: vers)
        _ = interception.simuler(.glisse, en: point)
        return point
    }

    private func sousMenu(_ menu: NSMenu, _ titre: String) throws -> [NSMenuItem] {
        try XCTUnwrap(element(menu, titre).submenu).items
    }

    // MARK: - Glisser

    func testLogoSurUneAutrePastille_envoieSaFenetreSansChangerDeBureau() async throws {
        let mt = try monterGroupes()
        let point = try emmener(mt, f10, vers: 2)
        XCTAssertEqual(mt.barres.geste.cible, .bureau(barre: "A", bureau: 2))
        XCTAssertEqual(mt.barres.geste.fantome?.texteEtiquette, "Déplacer vers Bureau 2")
        XCTAssertEqual(annonces.last, "Déplacer vers Bureau 2", "VoiceOver dit la pastille visée")
        XCTAssertEqual(mt.barres.geste.pastilleVisee?.bureau, 2)
        relacher(point)
        await finRangement(mt)
        XCTAssertEqual(try envoi.demandes, [.init(fenetres: [10], bureau: 2)])
        XCTAssertEqual(annonces.last, "1 fenêtre déplacée vers Bureau 2")
        XCTAssertTrue(mt.demandes.isEmpty, "l'écran reste sur son bureau")
        XCTAssertNil(mt.barres.geste.pastilleVisee, "la pastille visée revient")
        XCTAssertTrue(bulles.isEmpty)
    }

    /// La fenêtre arrivée quitte sa pastille aussitôt, souris sur la barre et index en retard compris, et
    /// paraît sur son bureau d'arrivée ; l'envoi est oublié quand l'index la voit arrivée.
    func testEnvoiReussi_leLogoQuitteSaPastilleAvantQueLIndexLeVoie() async throws {
        let mt = try monterGroupes()
        let vue = try vue(mt)
        try relacher(emmener(mt, f10, vers: 2))
        await finRangement(mt)
        XCTAssertEqual(mt.index.fenetresParBureau[1]?.contains { $0.id == 10 }, true, "l'index la croit encore là")
        await attendreQue("logo parti du bureau 1") { vue.cadreLogo(10, bureau: 1) == nil }
        mt.barres.rafraichir(force: true)
        XCTAssertNil(vue.cadreLogo(10, bureau: 1), "une redisposition ne le ramène pas")
        XCTAssertNotNil(vue.cadreLogo(10, bureau: 2), "montré sur son bureau d'arrivée")
        mt.index.fenetresParBureau[1]?.removeAll { $0.id == 10 }
        mt.index.fenetresParBureau[2, default: []].insert(f10, at: 0)
        mt.barres.rafraichir(force: true)
        XCTAssertTrue(mt.barres.geste.envoyees.isEmpty, "oublié une fois vu par l'index")
        XCTAssertNotNil(vue.cadreLogo(10, bureau: 2))
    }

    /// Du côté de la poubelle, la pastille voisine ne commence qu'au-delà de la tolérance de la poubelle :
    /// juste après le bord, la poubelle charge et s'arme ; plus loin, la voisine est visée.
    func testPoubelleAuBord_gardeSaToleranceAvantLaPastilleVoisine() throws {
        let mt = try monterGroupes()
        let depart = try logo(mt, "A", f20, bureau: 2)
        glisser([depart, vers(depart, dy: 6)])
        let geometrie = try XCTUnwrap(mt.barres.geste.geometrie)
        let poubelle = try cible(mt, .poubelle)
        let voisine = try XCTUnwrap(geometrie.bureaux.first { $0.barre == "A" && $0.bureau == 3 })
        XCTAssertGreaterThan(voisine.zone.minX, geometrie.pastille.maxX + BarresController.toleranceCote)
        XCTAssertGreaterThan(voisine.zone.width, 0)
        let juste = CGPoint(x: geometrie.pastille.maxX + 12, y: poubelle.y)
        _ = interception.simuler(.glisse, en: juste)
        XCTAssertEqual(mt.barres.barres["A"]?.panel.vue.cibleChargee(bureau: 2), .poubelle, "la poubelle charge")
        horloge.date = horloge.date.addingTimeInterval(0.85)
        _ = interception.simuler(.glisse, en: juste)
        XCTAssertEqual(mt.barres.geste.cible, .cible(.poubelle), "armée")
        let loin = CGPoint(x: voisine.zone.minX + 1, y: poubelle.y)
        _ = interception.simuler(.glisse, en: loin)
        XCTAssertEqual(mt.barres.geste.cible, .bureau(barre: "A", bureau: 3))
        // Du côté sans cible à maintien, la voisine commence à 8 pt du bord.
        let gauche = try XCTUnwrap(geometrie.bureaux.first { $0.barre == "A" && $0.bureau == 1 })
        XCTAssertGreaterThan(geometrie.pastille.minX - gauche.zone.maxX, 0)
    }

    func testFantome_quitteSaPastillePourLaPastilleVisee() throws {
        let mt = try monterGroupes()
        let point = try emmener(mt, f10, vers: 3)
        let pastille = try XCTUnwrap(mt.barres.geste.geometrie?.pastille)
        XCTAssertFalse(pastille.contains(point), "la pastille visée est hors de celle d'origine")
        XCTAssertEqual(mt.barres.pointFantome(point), point, "le fantôme suit la souris jusqu'à elle")
    }

    func testPastilleDUnAutreEcran_nommeLEcran() async throws {
        let mt = try monterGroupes()
        let point = try emmener(mt, f10, vers: 8, sur: "B")
        XCTAssertEqual(mt.barres.geste.cible, .bureau(barre: "B", bureau: 8))
        XCTAssertEqual(mt.barres.geste.fantome?.texteEtiquette, "Déplacer vers Écran 2 · Bureau 2")
        relacher(point)
        await finRangement(mt)
        XCTAssertEqual(try envoi.demandes, [.init(fenetres: [10], bureau: 8)])
        XCTAssertEqual(annonces.last, "1 fenêtre déplacée vers Écran 2 · Bureau 2")
        XCTAssertTrue(mt.demandes.isEmpty)
    }

    func testSansEnvoiPossible_lAutrePastilleNEstPasUneCible() throws {
        deplacement = nil
        let mt = try monterGroupes()
        let point = try emmener(mt, f10, vers: 2)
        XCTAssertEqual(mt.barres.geste.cible, .aucune)
        XCTAssertNotEqual(mt.barres.pointFantome(point), point, "le fantôme reste dans sa pastille")
        relacher(point)
        XCTAssertNil(mt.barres.geste.fantome)
    }

    func testEnvoiIndisponibleSurCeMacOS_commeSansEnvoi() throws {
        deplacement?.disponible = false
        let mt = try monterGroupes()
        let point = try emmener(mt, f10, vers: 2)
        XCTAssertEqual(mt.barres.geste.cible, .aucune)
        relacher(point)
        XCTAssertTrue(try envoi.demandes.isEmpty)
    }

    func testEchec_laBulleLeDitEtLeLogoRevient() async throws {
        deplacement?.refusees = [10]
        let mt = try monterGroupes()
        let vue = try vue(mt)
        try relacher(emmener(mt, f10, vers: 2))
        XCTAssertTrue(vue.logoCache(10, bureau: 1), "caché pendant l'envoi")
        await finRangement(mt)
        XCTAssertEqual(bulles.last, "1 fenêtre n'a pas pu changer de bureau")
        await attendreQue("logo revenu") { !vue.logoCache(10, bureau: 1) }
    }

    func testGroupeEmporte_toutLeGroupePartEtResteGroupe() async throws {
        let mt = try monterGroupes()
        try grouper([f10, f11], nom: "Travail")
        let point = try emmener(mt, f10, vers: 3)
        XCTAssertEqual(mt.barres.geste.fantome?.texteEtiquette, "Déplacer Travail vers Bureau 3")
        relacher(point)
        await finRangement(mt)
        XCTAssertEqual(try envoi.demandes.first?.fenetres.sorted(), [10, 11])
        XCTAssertEqual(annonces.last, "2 fenêtres déplacées vers Bureau 3")
        XCTAssertEqual(groupes.etat.groupe(de: 10)?.nom, "Travail", "le groupe suit ses fenêtres")
    }

    /// Une fenêtre réduite du groupe ne peut pas partir : le groupe part sans elle, et personne n'en sort.
    func testGroupeAvecUneFenetreReduite_partSansElleEtResteGroupe() async throws {
        let mt = try monterGroupes()
        try grouper([f10, f11, f12], nom: "Travail")
        mt.index.fenetresParBureau[1] = [f10, f12]
        mt.index.fenetresReduites[1] = [f11]
        // Réduite, elle reste décrite par macOS : elle n'est pas fermée.
        mt.fenetres.descriptions = [Fabrique.description(11, pid: 4)]
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(mt.barres.sortantesDeLeurGroupe([10, 12]), [], "la réduite ne retient pas le groupe")
        try relacher(emmener(mt, f10, vers: 3))
        await finRangement(mt)
        XCTAssertEqual(try envoi.demandes.first?.fenetres.sorted(), [10, 12])
        XCTAssertEqual(groupes.etat.groupe(de: 10)?.nom, "Travail")
        XCTAssertEqual(groupes.etat.groupe(de: 11)?.nom, "Travail", "la réduite reste dans son groupe")
    }

    /// Échap n'arrête pas un envoi (une demi-seconde au plus) et ne dit rien.
    func testEchapPendantLEnvoi_neLArretePas() async throws {
        let mt = try monterGroupes()
        try relacher(emmener(mt, f10, vers: 2))
        XCTAssertTrue(mt.barres.operationEnCours, "envoi en cours")
        echap.appuyer()
        XCTAssertFalse(mt.barres.geste.arretDemande)
        XCTAssertTrue(bulles.isEmpty)
        await finRangement(mt)
        XCTAssertEqual(annonces.last, "1 fenêtre déplacée vers Bureau 2")
        XCTAssertEqual(try envoi.demandes.count, 1)
    }

    func testSortantes_seulesCellesDontLeGroupeNePartPasEnEntier() throws {
        let mt = try monterGroupes()
        try grouper([f10, f11, f20])
        XCTAssertEqual(mt.barres.sortantesDeLeurGroupe([10]), [10])
        XCTAssertEqual(mt.barres.sortantesDeLeurGroupe([10, 11, 20, 12]), [])
        XCTAssertEqual(mt.barres.sortantesDeLeurGroupe([12]), [], "une fenêtre sans groupe")
    }

    func testSelection_touteLaSelectionPartEtSeVide() async throws {
        let mt = try monterGroupes()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        try cliquer(logo(mt, "A", f12, bureau: 1), .commande)
        try relacher(emmener(mt, f10, vers: 2))
        await finRangement(mt)
        XCTAssertEqual(try envoi.demandes.first?.fenetres.sorted(), [10, 12])
        XCTAssertEqual(annonces.last, "2 fenêtres déplacées vers Bureau 2")
        XCTAssertTrue(choisies(mt).isEmpty, "la sélection est vidée")
    }

    func testLacherRapide_resteUnClic() async throws {
        let mt = try monterGroupes()
        let depart = try logo(mt, "A", f10, bureau: 1)
        _ = interception.simuler(.appui(.gauche), en: depart)
        let point = try centre(mt, "A", bureau: 2)
        _ = interception.simuler(.glisse, en: point)
        relacher(point)
        await attente.avancer(.milliseconds(200))
        XCTAssertTrue(try envoi.demandes.isEmpty, "lâché en moins de 0,3 s : un clic tremblé")
        XCTAssertEqual(mt.actions.premierPlan.map(\.id), [10], "un clic sur le logo")
    }

    // MARK: - Menus

    func testMenuDuLogo_deplacerVersChaqueBureau() async throws {
        let mt = try monterGroupes()
        let menu = try menu(mt, en: logo(mt, "A", f10, bureau: 1))
        let titres = menu.items.map(\.title)
        XCTAssertEqual(
            titres.prefix(6),
            ["Fermer la fenêtre", "", "Masquer", "Quitter", "", "Déplacer vers"],
            "« Déplacer vers ▸ » ouvre les options, sous fermer, masquer et quitter"
        )
        let bureaux = try sousMenu(menu, "Déplacer vers")
        XCTAssertEqual(
            bureaux.map(\.title),
            ["Écran 1", "Bureau 1", "Bureau 2", "Bureau 3", "Écran 2", "Bureau 1", "Bureau 2"]
        )
        XCTAssertEqual(bureaux[1].state, .on, "le bureau de la fenêtre est coché")
        XCTAssertFalse(bureaux[1].isEnabled)
        XCTAssertTrue(bureaux[3].isEnabled)
        try XCTUnwrap(bureaux[3] as? ElementMenuBureaux).choisir()
        await finRangement(mt)
        XCTAssertEqual(try envoi.demandes, [.init(fenetres: [10], bureau: 3)])
        XCTAssertEqual(annonces.last, "1 fenêtre déplacée vers Bureau 3")
        try XCTUnwrap(bureaux[6] as? ElementMenuBureaux).choisir()
        await finRangement(mt)
        XCTAssertEqual(try envoi.demandes.last, .init(fenetres: [10], bureau: 8))
    }

    func testMenuDuLogo_unSeulEcran_sansEnTete() throws {
        let mt = Montage(
            autresEcrans: [Fabrique.ecran("A", x: 50000)],
            bureaux: [Fabrique.bureaux("A", [1, 2], actif: 1)],
            deplacement: deplacement
        )
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.index.fenetresParBureau = [1: [f10], 2: []]
        mt.barres.rafraichir(force: true)
        let element = try XCTUnwrap(mt.barres.elementDeplacerVers([10], titre: "Déplacer vers", ecran: "A"))
        XCTAssertEqual(element.submenu?.items.map(\.title), ["Bureau 1", "Bureau 2"])
    }

    func testMenuDuLogo_sansEnvoiPossible_pasDElement() throws {
        deplacement = nil
        let mt = try monterGroupes()
        let menu = try menu(mt, en: logo(mt, "A", f10, bureau: 1))
        XCTAssertFalse(menu.items.contains { $0.title == "Déplacer vers" })
    }

    func testMenuDuLogoGroupe_laFenetreSeuleOuToutLeGroupe() throws {
        let mt = try monterGroupes()
        try grouper([f10, f11], nom: "Travail")
        let menu = try menu(mt, en: logo(mt, "A", f10, bureau: 1))
        let titres = menu.items.map(\.title)
        XCTAssertTrue(titres.contains("Déplacer la fenêtre vers"), "la fenêtre seule, qui quitte son groupe")
        XCTAssertTrue(titres.contains("Déplacer le groupe vers"))
        XCTAssertFalse(titres.contains("Déplacer vers"))
    }

    func testMenuDUneFenetreReduite_griseAvecLaRaison() throws {
        let mt = try monterGroupes()
        mt.index.fenetresParBureau[1] = [f10, f12]
        mt.index.fenetresReduites[1] = [f11]
        mt.barres.rafraichir(force: true)
        let element = try XCTUnwrap(mt.barres.elementDeplacerVers([11], titre: "Déplacer vers", ecran: "A"))
        XCTAssertFalse(element.isEnabled)
        XCTAssertNil(element.submenu)
        XCTAssertEqual(element.toolTip, "Fenêtre réduite, en plein écran ou sur tous les bureaux")
    }

    func testMenuDuGroupe_deplacerLeGroupe() async throws {
        let mt = try monterGroupes()
        try grouper([f10, f11], nom: "Travail")
        let menu = try menu(mt, en: logo(mt, "A", f10, bureau: 1))
        let bureaux = try sousMenu(menu, "Déplacer le groupe vers")
        try XCTUnwrap(bureaux.first { $0.title == "Bureau 2" } as? ElementMenuBureaux).choisir()
        await finRangement(mt)
        XCTAssertEqual(try envoi.demandes.first?.fenetres.sorted(), [10, 11])
    }

    func testMenuDeLaSelection_deplacerLesFenetresEtVider() async throws {
        let mt = try monterGroupes()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        try cliquer(logo(mt, "A", f20, bureau: 2), .commande)
        let menu = try menu(mt, en: logo(mt, "A", f10, bureau: 1))
        let bureaux = try sousMenu(menu, "Déplacer 2 fenêtres vers")
        XCTAssertFalse(bureaux.contains { $0.state == .on }, "fenêtres de deux bureaux : aucun coché")
        try XCTUnwrap(bureaux.first { $0.title == "Bureau 3" } as? ElementMenuBureaux).choisir()
        await finRangement(mt)
        XCTAssertEqual(try envoi.demandes.first?.fenetres.sorted(), [10, 20])
        XCTAssertTrue(choisies(mt).isEmpty)
    }

    // MARK: - Textes

    func testMessages() {
        XCTAssertNil(BarresController.messageEnvoi(BilanDeplacement(dejaLa: [1]), lieu: "Bureau 2"))
        XCTAssertEqual(
            BarresController.messageEnvoi(BilanDeplacement(deplacees: [1, 2]), lieu: "Bureau 2"),
            Message(texte: "2 fenêtres déplacées vers Bureau 2")
        )
        XCTAssertEqual(
            BarresController.messageEnvoi(BilanDeplacement(deplacees: [1], echouees: [2, 3]), lieu: "Bureau 2"),
            Message(texte: "2 fenêtres n'ont pas pu changer de bureau", bulle: true)
        )
        XCTAssertNil(
            BarresController.messageEnvoi(BilanDeplacement(enRoute: [1]), lieu: "Bureau 2"),
            "attente interrompue : rien à dire"
        )
        XCTAssertEqual(
            BarresController.messageEnvoi(BilanDeplacement(echouees: [1], coupe: true), lieu: "Bureau 2"),
            Message(texte: "macOS refuse cet envoi. Glissez la fenêtre elle-même sur une pastille.", bulle: true)
        )
        XCTAssertEqual(BarresController.texte(CibleDepot.bureau(barre: "A", bureau: 42)), "sur le bureau 42")
    }
}

// MARK: - Envois que l'index n'a pas encore vus

extension BarresEnvoiTests {
    /// Renvoyée sur son bureau avant que l'index ait vu le premier envoi : rien à corriger, le logo est
    /// de nouveau là où l'index la montre, et le menu montre le bureau où la barre la montrait.
    func testRenvoiAvantQueLIndexLeVoie_revientSansCorrection() async throws {
        let mt = try monterGroupes()
        // Sans glissement : l'appui prend ce qui est affiché, pas un logo encore en route vers sa nouvelle pastille.
        mt.apparence.animationsReduites = true
        mt.barres.ressorts.animationsReduites = true
        let vue = try vue(mt)
        try relacher(emmener(mt, f10, vers: 2))
        await finRangement(mt)
        let element = try XCTUnwrap(mt.barres.elementDeplacerVers([10], titre: "Déplacer vers", ecran: "A"))
        let bureaux = try XCTUnwrap(element.submenu?.items)
        XCTAssertEqual(bureaux[2].state, .on, "montrée sur le bureau 2 de l'écran 1")
        XCTAssertTrue(bureaux[1].isEnabled, "elle peut revenir sur le bureau 1")
        let depart = try logo(mt, "A", f10, bureau: 2)
        glisser([depart, vers(depart, dy: 6)])
        let retour = try centre(mt, "A", bureau: 1)
        _ = interception.simuler(.glisse, en: retour)
        XCTAssertEqual(mt.barres.geste.cible, .bureau(barre: "A", bureau: 1))
        relacher(retour)
        await finRangement(mt)
        XCTAssertEqual(try envoi.demandes.last, .init(fenetres: [10], bureau: 1))
        XCTAssertNil(mt.barres.geste.envoyees[10], "l'index la montre déjà sur le bureau 1")
        await attendreQue("logo revenu sur le bureau 1") { vue.cadreLogo(10, bureau: 1) != nil }
        XCTAssertNil(vue.cadreLogo(10, bureau: 2))
    }

    /// Un envoi que l'index ne voit jamais arriver n'est pas corrigé indéfiniment : passé quelques
    /// secondes, la barre suit de nouveau l'index.
    func testEnvoiJamaisVuParLIndex_oublieApresQuelquesSecondes() async throws {
        let mt = try monterGroupes()
        let vue = try vue(mt)
        try relacher(emmener(mt, f10, vers: 2))
        await finRangement(mt)
        horloge.date = horloge.date.addingTimeInterval(BarresController.dureeEnvoiCorrige - 0.1)
        mt.barres.rafraichir(force: true)
        XCTAssertNotNil(mt.barres.geste.envoyees[10], "encore corrigé")
        horloge.date = horloge.date.addingTimeInterval(0.2)
        mt.barres.rafraichir(force: true)
        XCTAssertNil(mt.barres.geste.envoyees[10], "oublié")
        await attendreQue("logo revenu là où l'index le montre") { vue.cadreLogo(10, bureau: 1) != nil }
        XCTAssertNil(vue.cadreLogo(10, bureau: 2))
    }
}

// MARK: - D'une pastille à l'autre

extension BarresEnvoiTests {
    /// D'une pastille à la suivante, point par point : une fois hors de sa pastille, l'objet suit la souris sans
    /// jamais revenir à elle, et une pastille est toujours visée.
    func testDUnePastilleALaSuivante_leFantomeNeRevientPasASaPastille() throws {
        let mt = try monterGroupes()
        let depart = try emmener(mt, f10, vers: 2)
        let arrivee = try centre(mt, "A", bureau: 3)
        XCTAssertGreaterThan(arrivee.x, depart.x)
        var vises: [UInt64] = []
        for x in stride(from: depart.x, through: arrivee.x, by: 1) {
            let point = CGPoint(x: x, y: arrivee.y)
            _ = interception.simuler(.glisse, en: point)
            XCTAssertEqual(mt.barres.pointFantome(point), point, "à \(x), l'objet reste sous la souris")
            let vise = try XCTUnwrap(mt.barres.geste.cible.bureauVise, "à \(x), une pastille est visée")
            if vises.last != vise {
                vises.append(vise)
            }
        }
        XCTAssertEqual(vises, [2, 3])
    }
}
