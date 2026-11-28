import XCTest
@testable import TopDock

/// Ordre des actions faites hors du fil principal (doublure différée) : premier plan, attente de la
/// file, ordres aux menus, annonces ; abandon d'une mise au premier plan devenue inutile.
@MainActor
final class ActionsOrdreTests: BancGroupes {
    private typealias Evenement = JournalActions.Evenement

    /// Barres avec les menus des apps, actions différées, un journal commun ; les annonces y sont notées.
    private func monterDifferees() throws -> Montage {
        let mt = try monterGroupes(menus: true)
        mt.actions.differee = true
        menusApps.journal = mt.actions.journal
        let journal = mt.actions.journal
        mt.barres.geste.annoncer = { [unowned self] texte in
            journal.noter(.autre(texte))
            annonces.append(texte)
        }
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return mt
    }

    private func evenements(_ mt: Montage) -> [Evenement] {
        mt.actions.journal.evenements
    }

    // MARK: - « Nouvelle fenêtre »

    func testNouvelleFenetre_premierPlanPuisAttentePuisMenu() async throws {
        menusApps.menus = [2: [ElementMenuApp("Nouvelle fenêtre", touche: "N")]]
        let mt = try monterDifferees()
        let moyen = try XCTUnwrap(ChoixNouvelleFenetre.choisir(dans: menusApps, pid: 4))
        mt.barres.ouvrirNouvelleFenetre(f10, moyen: moyen, identifiant: "A")
        XCTAssertEqual(mt.actions.nombreEnAttente, 1, "premier plan demandé, pas encore fait")
        await avancer(jusqua: "ordre donné") { self.menusApps.actives.count == 1 }
        XCTAssertEqual(evenements(mt), [.premierPlan(10), .attente, .menu(4)])
    }

    /// Un clic ailleurs (jeton changé) pendant les 200 ms qui précèdent l'ordre : rien n'est ouvert.
    func testNouvelleFenetre_clicAilleursAvantLOrdre_rienNEstOuvert() async throws {
        menusApps.menus = [2: [ElementMenuApp("Nouvelle fenêtre", touche: "N")]]
        let mt = try monterDifferees()
        let moyen = try XCTUnwrap(ChoixNouvelleFenetre.choisir(dans: menusApps, pid: 4))
        mt.barres.ouvrirNouvelleFenetre(f10, moyen: moyen, identifiant: "A")
        mt.actions.annulerPremiersPlansEnAttente()
        for _ in 0 ..< 20 {
            await attente.avancer(.milliseconds(50))
            try? await Task.sleep(for: .milliseconds(2))
        }
        XCTAssertTrue(menusApps.actives.isEmpty, "pas d'ordre au menu après un clic ailleurs")
        XCTAssertTrue(menusApps.commandesN.isEmpty)
    }

    /// Un autre bureau affiché entre-temps : rien n'est ouvert sur le mauvais bureau.
    func testNouvelleFenetre_autreBureauAfficheAvantLOrdre_rienNEstOuvert() async throws {
        menusApps.menus = [2: [ElementMenuApp("Nouvelle fenêtre", touche: "N")]]
        let mt = try monterDifferees()
        let moyen = try XCTUnwrap(ChoixNouvelleFenetre.choisir(dans: menusApps, pid: 4))
        mt.barres.ouvrirNouvelleFenetre(f10, moyen: moyen, identifiant: "A")
        mt.espaces.afficher(2, ecran: "A")
        for _ in 0 ..< 20 {
            await attente.avancer(.milliseconds(50))
            try? await Task.sleep(for: .milliseconds(2))
        }
        XCTAssertTrue(menusApps.actives.isEmpty)
        XCTAssertTrue(menusApps.commandesN.isEmpty)
    }

    // MARK: - Premier plan d'un groupe

    func testPremierPlanDuGroupe_annonceApresLesActivations() async throws {
        let mt = try monterDifferees()
        try grouper([f10, f11, f12])
        mt.fenetres.affichage = [12, 10, 11].map { Fabrique.description($0) }
        try mt.barres.premierPlanGroupe(XCTUnwrap(groupes.etat.groupes.first?.id), identifiant: "A", fenetre: 10)
        await avancer(jusqua: "annonce") { self.annonces.last?.contains("premier plan") == true }
        // Une seule demande à la file : levées de droite à gauche (logos 10, 11, 12), puis l'annonce.
        XCTAssertEqual(evenements(mt), [
            .premierPlan(12), .premierPlan(11), .premierPlan(10), .attente,
            .autre("Groupe 1 au premier plan, 3 fenêtres"),
        ])
        XCTAssertEqual(mt.actions.groupesDevant, [[10, 11, 12]])
    }

    /// Lance le premier plan du groupe et attend que la première fenêtre soit dans la file, retenue
    /// (app lente).
    private func premierPlanRetenu() async throws -> (Montage, GroupeFenetres) {
        let mt = try monterDifferees()
        let groupe = try grouper([f10, f11])
        mt.fenetres.affichage = [10, 11].map { Fabrique.description($0) }
        mt.actions.retenir = true
        mt.barres.premierPlanGroupe(groupe.id, identifiant: "A", fenetre: 10)
        await avancer(jusqua: "file occupée") { mt.actions.attentesRetenues == 1 }
        return (mt, groupe)
    }

    private func toutLiberer(_ mt: Montage) async {
        mt.actions.retenir = false
        for _ in 0 ..< 20 {
            mt.actions.liberer()
            await attente.avancer(.milliseconds(100))
            try? await Task.sleep(for: .milliseconds(2))
        }
    }

    func testPremierPlanDuGroupe_nouvelleDemande_lAncienneEstAbandonnee() async throws {
        let (mt, groupe) = try await premierPlanRetenu()
        mt.barres.premierPlanGroupe(groupe.id, identifiant: "A", fenetre: 11)
        await toutLiberer(mt)
        XCTAssertEqual(evenements(mt).first, .abandon(10), "la première demande ne passe pas devant")
        XCTAssertEqual(annonces.filter { $0.contains("premier plan") }.count, 1, "seule la nouvelle demande s'annonce")
    }

    func testPremierPlanDuGroupe_barresMasquees_abandonSansAnnonce() async throws {
        let (mt, _) = try await premierPlanRetenu()
        mt.barres.masquer()
        await toutLiberer(mt)
        XCTAssertEqual(evenements(mt), [.abandon(10), .abandon(11), .attente])
        XCTAssertTrue(annonces.isEmpty)
    }

    func testPremierPlanDuGroupe_clicSurUnAutreBureau_abandonSansAnnonce() async throws {
        let (mt, _) = try await premierPlanRetenu()
        mt.barres.cliquer(identifiant: "A", index: 2, focus: false)
        await toutLiberer(mt)
        XCTAssertEqual(evenements(mt).prefix(2), [.abandon(10), .abandon(11)])
        XCTAssertFalse(evenements(mt).contains(.premierPlan(10)), "le groupe ne passe pas devant")
        XCTAssertFalse(annonces.contains { $0.contains("premier plan") })
    }

    func testClicSurUnLogo_puisSurvolDUnAutreBureau_lePremierPlanEstAbandonne() async throws {
        let mt = try monterDifferees()
        mt.barres.afficher(f10, identifiant: "A", index: 0)
        await attente.avancer(.milliseconds(200))
        XCTAssertEqual(mt.actions.nombreEnAttente, 1)
        mt.barres.ignorerJusquaSortie = false
        mt.barres.entrer(identifiant: "A", index: 1)
        mt.actions.executer()
        XCTAssertEqual(evenements(mt), [.abandon(10)])
    }

    // MARK: - Jeton lu au clic

    func testClicSurUnLogoPuisSurUnePastilleAvant150ms_laFenetreNePassePasDevant() async throws {
        let mt = try monterDifferees()
        mt.barres.afficher(f10, identifiant: "A", index: 0)
        await attente.avancer(.milliseconds(100))
        mt.barres.cliquer(identifiant: "A", index: 1)
        await attente.avancer(.milliseconds(500))
        mt.actions.executer()
        XCTAssertFalse(mt.actions.premierPlan.contains(f10), "le clic sur le bureau 2 l'emporte")
        XCTAssertTrue(evenements(mt).contains(.abandon(10)))
    }

    func testClicSurUnePastillePuisSurUnLogoDeCeBureau_laFenetreDuLogoPasseDevant() async throws {
        let mt = try monterDifferees()
        mt.barres.cliquer(identifiant: "A", index: 1)
        mt.espaces.afficher(2, ecran: "A")
        await attente.avancer(.milliseconds(300))
        XCTAssertEqual(mt.actions.focalisations, 1, "focus de la pastille demandé à 150 ms")
        mt.barres.afficher(f20, identifiant: "A", index: 1)
        await attente.avancer(.milliseconds(500))
        mt.actions.executer()
        XCTAssertEqual(mt.actions.focalisations, 1, "le second focus (450 ms) est annulé par le clic sur le logo")
        XCTAssertEqual(mt.actions.premierPlan, [f20], "la fenêtre du logo, pas une autre")
    }

    func testEntreeSurLaPastilleDuBureauAffiche_rienNEstAnnule() throws {
        let mt = try monterDifferees()
        mt.barres.entrer(identifiant: "A", index: 0)
        XCTAssertEqual(mt.actions.annulations, 0, "bureau 1 déjà affiché")
        mt.barres.entrer(identifiant: "A", index: 1)
        XCTAssertEqual(mt.actions.annulations, 1, "vers le bureau 2")
        mt.barres.entrer(identifiant: "A", index: 1)
        XCTAssertEqual(mt.actions.annulations, 1, "bureau 2 déjà visité")
    }

    // MARK: - Duplication

    func testDuplication_premierPlanAttenteMenu_dansLOrdre() async throws {
        menusApps.menus = [2: [ElementMenuApp("Nouvelle fenêtre", touche: "N")]]
        let mt = try monterDifferees()
        let groupe = try grouper([f10, f20])
        mt.barres.dupliquerGroupe(groupe.id, identifiant: "A")
        await avancer(jusqua: "duplication finie") { mt.barres.groupesBarres.duplication == nil }
        // App 4 sur le bureau affiché : devant avant l'ordre ; app 6 ailleurs : l'ordre seul.
        XCTAssertEqual(evenements(mt), [
            .premierPlan(10), .attente, .menu(4), .menu(6),
        ])
    }
}
