import XCTest
@testable import TopDock

/// Grouper par glisser-déposer (un logo lâché sur un autre) ; un groupe saisi tout entier (cisaille,
/// dupliquer, poubelle) ; ⌥ au début : le logo seul, pour le sortir du groupe.
@MainActor
final class BarresGesteGroupesTests: BancGroupes {
    func testLogoSurUnAutreLogo_creeUnGroupeDesDeux() async throws {
        let mt = try monterGroupes()
        let depart = try logo(mt, "A", f10, bureau: 1)
        let point = try await glisserSur(mt, depart, logo: f12, bureau: 1)
        XCTAssertEqual(mt.barres.geste.cible, .logo(12))
        XCTAssertEqual(try vue(mt).logoEnEvidence(bureau: 1), 12, "le logo visé est mis en évidence")
        XCTAssertEqual(mt.barres.geste.fantome?.texteEtiquette, "Grouper avec App 5")
        XCTAssertEqual(annonces.last, "Grouper avec App 5", "VoiceOver annonce le logo armé")
        relacher(point)
        XCTAssertEqual(groupes.etat.groupe(de: 10)?.ids.sorted(), [10, 12])
        XCTAssertNil(try vue(mt).logoEnEvidence(bureau: 1), "plus de mise en évidence")
        XCTAssertTrue(rangement.demandes.isEmpty)
        XCTAssertEqual(annonces.last, "Groupe 1 créé, 2 fenêtres")
    }

    func testLogoSurUnLogoGroupe_rejointSonGroupe() async throws {
        let mt = try monterGroupes()
        try grouper([f11, f12], nom: "Travail")
        let depart = try logo(mt, "A", f10, bureau: 1)
        try await relacher(glisserSur(mt, depart, logo: f12, bureau: 1))
        XCTAssertEqual(groupes.etat.groupes.count, 1)
        XCTAssertEqual(groupes.etat.groupe(de: 10)?.nom, "Travail")
        XCTAssertEqual(annonces.last, "1 fenêtre ajoutée à Travail")
    }

    func testEtiquette_entrerDansLeGroupeVise() async throws {
        let mt = try monterGroupes()
        try grouper([f11, f12], nom: "Travail")
        let depart = try logo(mt, "A", f10, bureau: 1)
        try await glisserSur(mt, depart, logo: f11, bureau: 1)
        XCTAssertEqual(mt.barres.geste.fantome?.texteEtiquette, "Entrer dans Travail")
    }

    /// Un logo groupé pris seul (⌥) : les logos de son propre groupe ne sont pas des cibles.
    func testLogoGroupeSeul_sonGroupeNEstPasUneCible() async throws {
        let mt = try monterGroupes()
        try grouper([f10, f11])
        modificateurs = .option
        let depart = try logo(mt, "A", f10, bureau: 1)
        try await glisserSur(mt, depart, logo: f11, bureau: 1)
        XCTAssertEqual(mt.barres.geste.cible, .aucune)
        _ = try interception.simuler(.glisse, en: logo(mt, "A", f12, bureau: 1))
        await attente.avancer(EtatGeste.arretSurLogo)
        XCTAssertEqual(mt.barres.geste.cible, .logo(12))
        XCTAssertEqual(try vue(mt).ciblesMontrees(bureau: 1), [.sortir, .poubelle], "ni cisaille")
    }

    /// ⌥ : le logo sort de son groupe pour rejoindre le logo visé.
    func testOption_logoGroupeLacheSurUnAutre_quitteSonGroupe() async throws {
        let mt = try monterGroupes()
        try grouper([f10, f11, f20])
        modificateurs = .option
        let depart = try logo(mt, "A", f10, bureau: 1)
        try await relacher(glisserSur(mt, depart, logo: f12, bureau: 1))
        XCTAssertEqual(groupes.etat.groupe(de: 10)?.ids.sorted(), [10, 12])
        XCTAssertEqual(groupes.etat.groupe(de: 11)?.ids.sorted(), [11, 20], "l'ancien groupe garde les autres")
    }

    /// ⌥ : « sortir du groupe » retire la fenêtre de son groupe, sans rien fermer.
    func testOption_sortirDuGroupe() throws {
        let mt = try monterGroupes()
        try grouper([f10, f11, f20], nom: "Travail")
        modificateurs = .option
        let depart = try logo(mt, "A", f10, bureau: 1)
        let point = try glisserSur(mt, depart, .sortir)
        XCTAssertEqual(mt.barres.geste.fantome?.texteEtiquette, "Retirer de Travail")
        relacher(point)
        XCTAssertNil(groupes.etat.groupe(de: 10))
        XCTAssertEqual(groupes.etat.groupe(de: 11)?.ids.sorted(), [11, 20])
        XCTAssertEqual(annonces.last, "Fenêtre retirée de Travail")
        XCTAssertTrue(rangement.demandes.isEmpty)
    }

    /// Le fantôme montre le groupe : ses logos de la pastille partent ensemble, et reviennent ensemble.
    func testGroupeSaisi_sesLogosPartentEnsemble() async throws {
        let mt = try monterGroupes()
        try grouper([f10, f11])
        let vue = try vue(mt)
        let seul = try XCTUnwrap(vue.copieLogo(10, bureau: 1)).bounds.width
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dy: 6)])
        XCTAssertTrue(vue.logoCache(10, bureau: 1))
        XCTAssertTrue(vue.logoCache(11, bureau: 1), "le logo voisin du groupe part avec lui")
        XCTAssertFalse(vue.logoCache(12, bureau: 1))
        let fantome = try XCTUnwrap(mt.barres.geste.fantome)
        XCTAssertGreaterThan(fantome.panel.frame.width, seul + 2 * FantomeGeste.marge, "un fantôme de deux logos")
        relacher(vers(depart, dy: 80))
        await attendreQue("logos revenus") { !vue.logoCache(10, bureau: 1) && !vue.logoCache(11, bureau: 1) }
    }

    /// Lâché aussitôt sur un voisin : un clic tremblé, pas un groupe.
    func testLacherRapideSurUnLogo_clicTremble() async throws {
        let mt = try monterGroupes()
        let depart = try logo(mt, "A", f10, bureau: 1)
        _ = interception.simuler(.appui(.gauche), en: depart)
        _ = interception.simuler(.glisse, en: vers(depart, dy: 6))
        let voisin = try logo(mt, "A", f12, bureau: 1)
        _ = interception.simuler(.glisse, en: voisin)
        relacher(voisin)
        XCTAssertTrue(groupes.etat.estVide)
        await attente.avancer(.milliseconds(200))
        XCTAssertEqual(mt.actions.premierPlan.map(\.id), [10], "un clic sur le logo")
    }

    func testGroupeEmporte_cibles() throws {
        menusApps.menus = [2: [ElementMenuApp("Nouvelle fenêtre", touche: "N")]]
        let mt = try monterGroupes(menus: true)
        try grouper([f10, f20])
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dy: 6)])
        XCTAssertEqual(try vue(mt).ciblesMontrees(bureau: 1), [.dupliquer, .cisaille, .poubelle])
        _ = try interception.simuler(.glisse, en: logo(mt, "A", f12, bureau: 1))
        XCTAssertEqual(mt.barres.geste.cible, .aucune, "un groupe ne se lâche pas sur un logo")
    }

    /// ⌥ porté par les drapeaux des événements (souris imitée, clavier sans ⌥) : le logo part seul.
    func testOptionDansLesDrapeaux_logoSeul() throws {
        let mt = try monterGroupes()
        try grouper([f10, f20])
        interception.option = true
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dy: 6)])
        interception.option = false
        XCTAssertEqual(try vue(mt).ciblesMontrees(bureau: 1), [.sortir, .poubelle])
        XCTAssertNil(mt.barres.geste.fantome?.nombreMontre)
    }

    func testCisaille_dissoutSansFermer() throws {
        let mt = try monterGroupes()
        try grouper([f10, f20])
        let depart = try logo(mt, "A", f10, bureau: 1)
        let cisaille = try glisserSur(mt, depart, .cisaille)
        XCTAssertEqual(mt.barres.geste.fantome?.texteEtiquette, "Relâcher pour dissoudre Groupe 1")
        XCTAssertEqual(try vue(mt).cibleAllumee(bureau: 1), .cisaille)
        relacher(cisaille)
        XCTAssertTrue(groupes.etat.estVide)
        XCTAssertTrue(rangement.demandes.isEmpty, "aucune fenêtre fermée")
        XCTAssertTrue(mt.actions.fermees.isEmpty)
        XCTAssertEqual(annonces.last, "Groupe 1 dissous")
    }

    func testDupliquer_duGroupe() throws {
        menusApps.menus = [2: [ElementMenuApp("Nouvelle fenêtre", touche: "N")]]
        let mt = try monterGroupes(menus: true)
        let groupe = try grouper([f10, f11])
        let depart = try logo(mt, "A", f10, bureau: 1)
        let point = try glisserSur(mt, depart, .dupliquer)
        XCTAssertEqual(mt.barres.geste.fantome?.texteEtiquette, "Relâcher pour dupliquer Groupe 1")
        relacher(point)
        XCTAssertEqual(mt.barres.groupesBarres.duplication, groupe.id, "le chemin de « Dupliquer le groupe »")
    }

    func testPoubelle_duGroupe_fermeSesFenetres() async throws {
        let mt = try monterGroupes()
        try grouper([f10, f20])
        let depart = try logo(mt, "A", f10, bureau: 1)
        let poubelle = try glisserSur(mt, depart, .poubelle)
        XCTAssertEqual(mt.barres.geste.fantome?.texteEtiquette, "Relâcher pour fermer 2 fenêtres")
        relacher(poubelle)
        await finRangement(mt)
        XCTAssertEqual(rangement.demandes, [
            .fermer([f10], bureau: 1, ecran: "A", retour: nil),
            .fermer([f20], bureau: 2, ecran: "A", retour: 1),
        ], "les fenêtres du groupe, pas la voisine f11 de la même app")
    }

    /// ⌥ sur un logo groupé : la poubelle ne ferme que sa fenêtre.
    func testPoubelle_optionSurUnLogoGroupe_saFenetreSeule() async throws {
        let mt = try monterGroupes()
        try grouper([f10, f20])
        modificateurs = .option
        let depart = try logo(mt, "A", f10, bureau: 1)
        try relacher(glisserSur(mt, depart, .poubelle))
        await finRangement(mt)
        XCTAssertEqual(rangement.demandes, [.fermer([f10], bureau: 1, ecran: "A", retour: 1)])
    }

    /// Un logo de la sélection : la poubelle seule, ni dupliquer, ni logos visés.
    func testSelection_poubelleSeule() async throws {
        menusApps.menus = [2: [ElementMenuApp("Nouvelle fenêtre", touche: "N")]]
        let mt = try monterGroupes(menus: true)
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        try cliquer(logo(mt, "A", f11, bureau: 1), .commande)
        let depart = try logo(mt, "A", f10, bureau: 1)
        try await glisserSur(mt, depart, logo: f12, bureau: 1)
        XCTAssertEqual(try vue(mt).ciblesMontrees(bureau: 1), [.poubelle])
        XCTAssertEqual(mt.barres.geste.cible, .aucune)
    }

    /// « Réduire les animations » : les cibles apparaissent quand même (en fondu).
    func testAnimationsReduites_ciblesMontrees() async throws {
        let mt = try monterGroupes()
        mt.apparence.animationsReduites = true
        mt.barres.rafraichir(force: true)
        let depart = try logo(mt, "A", f10, bureau: 1)
        try await glisserSur(mt, depart, logo: f12, bureau: 1)
        XCTAssertEqual(try vue(mt).ciblesMontrees(bureau: 1), [.poubelle])
        XCTAssertEqual(try vue(mt).logoEnEvidence(bureau: 1), 12)
    }
}
