import XCTest
@testable import TopDock

/// Menus d'apps par processus : « Nouvelle fenêtre » pour certains seulement, activations notées.
final class MenusParApp: MenusApps, @unchecked Sendable {
    private let verrou = NSLock()
    private var _actives: [pid_t] = []
    let avecNouvelleFenetre: Set<pid_t>

    init(avecNouvelleFenetre: Set<pid_t>) {
        self.avecNouvelleFenetre = avecNouvelleFenetre
    }

    var actives: [pid_t] {
        verrou.withLock { _actives }
    }

    var autorise: Bool {
        true
    }

    private struct Barre: BarreMenusApp {
        let elements: [ElementMenuApp]

        func elements(menu: Int) -> [ElementMenuApp] {
            menu == 2 ? elements : []
        }

        func sousElements(menu _: Int, elements _: [Int]) -> [ElementMenuApp] {
            []
        }
    }

    func barre(pid: pid_t) -> (any BarreMenusApp)? {
        Barre(elements: avecNouvelleFenetre.contains(pid) ? [ElementMenuApp("Nouvelle fenêtre", touche: "N")] : [])
    }

    func titre(menu: Int, elements: [Int], pid: pid_t) -> String? {
        menu == 2 && elements == [0] && avecNouvelleFenetre.contains(pid) ? "Nouvelle fenêtre" : nil
    }

    func activer(_: CheminMenu, pid: pid_t) -> Bool {
        verrou.withLock { _actives.append(pid) }
        return true
    }

    func envoyerCommandeN(pid _: pid_t) {}
}

/// Cas limites des groupes : ⌥ figé, nombres comptés sur les
/// fenêtres retrouvées, écran à barre cachée, duplication interrompue, premier plan, bureau fermé.
@MainActor
final class BarresGroupesRobustesseTests: BancGroupes {
    private let nouvelleFenetre = [2: [ElementMenuApp("Nouvelle fenêtre", touche: "N")]]

    // MARK: - Glisser

    /// Glissements, le bouton déjà appuyé.
    private func glisserSansAppui(_ points: [CGPoint]) {
        for point in points {
            _ = interception.simuler(.glisse, en: point)
        }
    }

    /// Fenêtres des demandes de fermeture, triées.
    private func fermees() -> [CGWindowID] {
        rangement.demandes.flatMap { demande -> [CGWindowID] in
            if case let .fermer(fenetres, _, _, _) = demande {
                return fenetres.map(\.id)
            }
            return []
        }.sorted()
    }

    /// ⌥ pris en route ne compte pas : le groupe saisi reste emporté, et ⌥ ne veut jamais dire les
    /// fenêtres de l'app pour un logo groupé.
    func testOption_priseEnRoute_leGroupeResteEmporte() async throws {
        let mt = try monterGroupes()
        try grouper([f10, f20])
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dx: 20), vers(depart, dx: 30)])
        let dessous = try cible(mt, .poubelle)
        XCTAssertTrue(mt.barres.gesteEnCours)
        modificateurs = .option
        glisserSansAppui([vers(depart, dx: 40), dessous])
        tenirSurLaCible(dessous)
        XCTAssertEqual(mt.barres.geste.fantome?.nombreMontre, 2)
        XCTAssertEqual(mt.barres.geste.fantome?.texteEtiquette, "Relâcher pour fermer 2 fenêtres")
        relacher(dessous)
        await finRangement(mt)
        XCTAssertEqual(fermees(), [10, 20])
    }

    /// ⌥ tenu au début : ce logo seul, jusqu'au dépôt (⌥ lâché en route n'y change rien).
    func testOption_tenueAuDebut_leLogoResteSeul() async throws {
        let mt = try monterGroupes()
        try grouper([f10, f20])
        modificateurs = .option
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dx: 20), vers(depart, dx: 30)])
        let dessous = try cible(mt, .poubelle)
        XCTAssertTrue(mt.barres.gesteEnCours)
        modificateurs = []
        glisserSansAppui([vers(depart, dx: 40), dessous])
        tenirSurLaCible(dessous)
        XCTAssertNil(mt.barres.geste.fantome?.nombreMontre, "ni le groupe, ni les fenêtres de son app")
        XCTAssertEqual(mt.barres.geste.fantome?.texteEtiquette, "Relâcher pour fermer")
        relacher(dessous)
        await finRangement(mt)
        XCTAssertEqual(rangement.demandes, [.fermer([f10], bureau: 1, ecran: "A", retour: 1)])
    }

    func testPartieSurUnEcranABarreCachee_horsDesCibles_rienSansRefus() throws {
        let mt = try monterGroupes()
        try grouper([f10, f70])
        mt.espaces.ecrans = [
            Fabrique.bureaux("A", [1, 2, 3], actif: 1),
            BureauxEcran(
                identifiant: "B",
                tous: [Bureau(id: 7, genre: .utilisateur), Bureau(id: 9, genre: .pleinEcran)],
                actif: 9
            ),
        ]
        mt.barres.rafraichir(force: true)
        let depart = try logo(mt, "A", f10, bureau: 1)
        let arrivee = vers(depart, dy: 80)
        glisser([depart, vers(depart, dx: 5), arrivee])
        XCTAssertEqual(mt.barres.geste.cible, .aucune)
        XCTAssertNil(mt.barres.geste.fantome?.texteEtiquette)
        relacher(arrivee)
        XCTAssertTrue(rangement.demandes.isEmpty, "rien ne part, pas même la fenêtre de l'écran A")
        XCTAssertEqual(bulles, [EtatGeste.indiceOption], "l'indice de ⌥ seulement, aucun refus")
    }

    func testNombre_unMembreReduitNeComptePas() async throws {
        let mt = try monterGroupes()
        mt.fenetres.descriptions = [Fabrique.description(11, pid: 4)]
        try grouper([f10, f11, f20])
        // La fenêtre 11 est réduite : hors de l'index, mais toujours là.
        mt.index.fenetresParBureau[1] = [f10, f12]
        mt.barres.rafraichir(force: true)
        XCTAssertNotNil(groupes.etat.groupe(de: 11))
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dy: 6)])
        // Sur la poubelle, le curseur arrêté dessus : elle s'arme (voie rapide).
        let dessous = try cible(mt, .poubelle)
        _ = interception.simuler(.glisse, en: dessous)
        tenirSurLaCible(dessous)
        XCTAssertEqual(mt.barres.geste.fantome?.nombreMontre, 2)
        await attente.avancer(.milliseconds(800))
        XCTAssertEqual(mt.barres.geste.fantome?.texteEtiquette, "Relâcher pour fermer 2 fenêtres")
        relacher(dessous)
        await finRangement(mt)
        XCTAssertEqual(fermees(), [10, 20])
    }

    func testLogoGroupeSurSaProprePastille_revientSansRienFaire() throws {
        let mt = try monterGroupes()
        try grouper([f10, f20])
        let depart = try logo(mt, "A", f10, bureau: 1)
        let arrivee = vers(depart, dy: 80)
        glisser([depart, vers(depart, dx: 20), arrivee])
        relacher(arrivee)
        XCTAssertTrue(rangement.demandes.isEmpty, "sa propre pastille n'est pas une cible : l'objet revient")
        XCTAssertEqual(groupes.etat.groupes.first?.ids, [10, 20])
        XCTAssertNil(mt.barres.geste.fantome)
    }

    // MARK: - Fermer par le menu

    func testEchapPendantFermerLeGroupe_arretApresLeBureauEnCours() async throws {
        let mt = try monterGroupes()
        let groupe = try grouper([f10, f20])
        rangement.immediat = false
        mt.barres.entrer(identifiant: "A", index: 1)
        XCTAssertEqual(mt.demandes, [2])
        mt.barres.fermerGroupe(groupe.id, ecran: "A")
        await avancer(jusqua: "rangement lancé") { self.rangement.enCours }
        XCTAssertEqual(rangement.demandes.count, 1, "un bureau à la fois")
        echap.appuyer()
        XCTAssertEqual(rangement.arretsApresEtape, 1)
        XCTAssertEqual(bulles.last, EtatGeste.arretFenetres)
        rangement.finir(BilanRangement(reussis: 1, total: 1))
        await finRangement(mt)
        XCTAssertEqual(rangement.demandes.count, 1, "le bureau suivant n'est pas fermé")
    }

    // MARK: - Duplication interrompue

    func testDuplication_ecranDebranche_arretEntreDeuxApps() async throws {
        menusApps.menus = nouvelleFenetre
        let mt = try monterGroupes(menus: true)
        let groupe = try grouper([f10, f12, f20])
        mt.barres.dupliquerGroupe(groupe.id, identifiant: "A")
        await avancer(jusqua: "première app") { self.menusApps.actives.count == 1 }
        mt.fenetres.affichage.append(Fabrique.description(40, pid: 4))
        mt.ecrans.ecrans = [mt.ecranB]
        mt.barres.rafraichir(force: true)
        await avancer(jusqua: "duplication finie") { mt.barres.groupesBarres.duplication == nil }
        XCTAssertEqual(menusApps.actives.count, 1, "plus aucun ordre après l'écran retiré")
        XCTAssertEqual(groupes.etat.groupes.count, 1)
    }

    func testDuplication_masqueeApresUnePremiereApp_niGroupeNiOrdre() async throws {
        menusApps.menus = nouvelleFenetre
        let mt = try monterGroupes(menus: true)
        let groupe = try grouper([f10, f12, f20])
        mt.barres.dupliquerGroupe(groupe.id, identifiant: "A")
        await avancer(jusqua: "première app") { self.menusApps.actives.count == 1 }
        mt.fenetres.affichage.append(Fabrique.description(40, pid: 4))
        mt.fenetres.descriptions.append(Fabrique.description(40, pid: 4))
        mt.barres.masquer()
        await avancer(jusqua: "duplication finie") { mt.barres.groupesBarres.duplication == nil }
        await attente.avancer(.seconds(5))
        XCTAssertEqual(menusApps.actives.count, 1)
        XCTAssertEqual(groupes.etat.groupes.count, 1, "pas de groupe")
    }

    func testDuplication_masqueePendantLAttenteDuBureau_arreteeEtNonPasArrivee() async throws {
        menusApps.menus = nouvelleFenetre
        let mt = try monterGroupes(menus: true)
        let groupe = try grouper([f10, f20])
        var messages: [String] = []
        mt.barres.geste.signaler = { messages.append($0.texte) }
        mt.barres.entrer(identifiant: "A", index: 1)
        mt.espaces.ecrans = [Fabrique.bureaux("A", [1, 2, 3], actif: 2), Fabrique.bureaux("B", [7, 8], actif: 7)]
        mt.barres.dupliquerGroupe(groupe.id, identifiant: "A")
        echap.appuyer()
        await avancer(jusqua: "duplication finie") { mt.barres.groupesBarres.duplication == nil }
        XCTAssertEqual(messages.last, "Duplication arrêtée")
        XCTAssertFalse(messages.contains(BarresController.duplicationSansArrivee))
    }

    func testDuplication_deuxFenetresDansLeMemeReleve_lesDeuxSontGroupees() async throws {
        menusApps.menus = nouvelleFenetre
        let mt = try monterGroupes(menus: true)
        let groupe = try grouper([f10, f11])
        mt.barres.dupliquerGroupe(groupe.id, identifiant: "A")
        await avancer(jusqua: "app activée") { self.menusApps.actives.count == 1 }
        let nouvelles = [Fabrique.description(40, pid: 4), Fabrique.description(41, pid: 4)]
        mt.fenetres.affichage += nouvelles
        mt.fenetres.descriptions += nouvelles
        await avancer(jusqua: "duplication finie") { mt.barres.groupesBarres.duplication == nil }
        XCTAssertEqual(groupes.etat.groupes.last?.ids, [40, 41])
        XCTAssertEqual(groupes.etat.groupes.last?.nom, "Groupe 1 copie")
    }

    func testDuplication_appSansNouvelleFenetreEntreDeuxAutres() async {
        let menus = MenusParApp(avecNouvelleFenetre: [4, 6])
        let fenetres = FenetresFactices()
        let duplication = DuplicationGroupe(
            menusApps: menus,
            fenetres: fenetres,
            actions: ActionsFactices(),
            attendre: { [attente] in try await attente.attendre($0) }
        )
        let apps = [f10, f12, f20].map { AppADupliquer(fenetre: $0, nom: "App \($0.pid)", surBureauAffiche: false) }
        var bilan: BilanDuplication?
        Task { bilan = await duplication.dupliquer(apps) }
        await avancer(jusqua: "app 4 activée") { menus.actives == [4] }
        fenetres.affichage.append(Fabrique.description(40, pid: 4))
        await avancer(jusqua: "app 6 activée") { menus.actives == [4, 6] }
        fenetres.affichage.append(Fabrique.description(60, pid: 6))
        await avancer(jusqua: "bilan") { bilan != nil }
        XCTAssertEqual(bilan?.nouvelles.map(\.id), [40, 60])
        XCTAssertEqual(bilan?.sansNouvelleFenetre, ["App 5"], "sautée, la suivante est dupliquée")
    }

    // MARK: - Premier plan

    func testClicSurUnLogoGroupe_toutLeGroupeDevant_laPlusAGaucheAvecLeFocus() async throws {
        let mt = try monterGroupes()
        try grouper([f10, f12])
        mt.fenetres.affichage = [10, 11, 12].map { Fabrique.description($0) }
        let logos = try XCTUnwrap(mt.barres.barres["A"]?.contenus[0].fenetres.map(\.id))
        XCTAssertEqual(logos.prefix(2), [10, 12], "côte à côte")
        mt.barres.cliquerLogo(identifiant: "A", index: 0, fenetre: 12)
        await avancer(jusqua: "groupe devant") { mt.actions.groupesDevant.count == 1 }
        XCTAssertEqual(mt.actions.groupesDevant, [[10, 12]], "même en cliquant le logo de droite")
        XCTAssertEqual(mt.actions.premierPlan.map(\.id), [12, 10], "la plus à gauche finit devant")
        XCTAssertFalse(mt.actions.premierPlan.contains(f11), "rien hors du groupe")
    }

    func testPremierPlan_fermeeOuAppQuitteeEnRoute_saFenetreSauteeEtNonComptee() async throws {
        let mt = try monterGroupes()
        try grouper([f10, f11, f12])
        mt.actions.differee = true
        mt.actions.retenir = true
        try choisir(mt, menu(mt, en: logo(mt, "A", f12, bureau: 1)), "Mettre le groupe au premier plan")
        await avancer(jusqua: "file occupée") { mt.actions.attentesRetenues == 1 }
        // L'app 4 quitte pendant que la demande attend : ses fenêtres 10 et 11 disparaissent.
        mt.index.fenetresParBureau[1] = [f12]
        mt.actions.appsQuittees = [4]
        mt.actions.retenir = false
        mt.actions.liberer()
        await avancer(jusqua: "annonce") { self.annonces.last?.contains("premier plan") == true }
        XCTAssertEqual(mt.actions.premierPlan.map(\.id), [12], "sautées par la file")
        XCTAssertEqual(annonces.last, "Groupe 1 au premier plan, 1 fenêtre", "seule celle qui reste est comptée")
    }

    func testClicSurUnLogoGroupe_videLaSelection_commeUnLogoSeul() async throws {
        let mt = try monterGroupes()
        try grouper([f10, f12])
        mt.barres.selection.contenu.basculer(fenetre: f11.id, bureau: 1, ecran: "A")
        mt.barres.selectionChangee(annoncer: false)
        XCTAssertTrue(mt.barres.selectionActive)
        mt.barres.cliquerLogo(identifiant: "A", index: 0, fenetre: 10)
        XCTAssertFalse(mt.barres.selectionActive)
        await avancer(jusqua: "groupe devant") { mt.actions.groupesDevant.count == 1 }
    }

    func testVoiceOverAppuyerSurUnLogoGroupe_toutLeGroupe() async throws {
        let mt = try monterGroupes()
        try grouper([f10, f12])
        XCTAssertTrue(try vue(mt).appuyerAccessible(logo: 12, bureau: 1))
        await avancer(jusqua: "groupe devant") { mt.actions.groupesDevant.count == 1 }
        XCTAssertEqual(mt.actions.groupesDevant, [[10, 12]], "comme le clic : celui de gauche devant")
    }

    func testClicSurUnLogoNonGroupe_saFenetreSeule() async throws {
        let mt = try monterGroupes()
        try grouper([f10, f12])
        mt.barres.cliquerLogo(identifiant: "A", index: 0, fenetre: 11)
        await avancer(jusqua: "fenêtre devant") { !mt.actions.premierPlan.isEmpty }
        XCTAssertEqual(mt.actions.premierPlan.map(\.id), [11])
        XCTAssertTrue(mt.actions.groupesDevant.isEmpty)
    }

    // MARK: - Bureau fermé

    func testGroupeSurUnBureauFerme_sesFenetresLeSuiventSurLeVoisin() throws {
        let mt = try monterGroupes()
        try grouper([f10, f20])
        // Le bureau 2 est fermé : macOS met sa fenêtre sur le bureau 1.
        mt.espaces.ecrans = [Fabrique.bureaux("A", [1, 3], actif: 1), Fabrique.bureaux("B", [7, 8], actif: 7)]
        mt.index.fenetresParBureau = [1: [f10, f11, f12, f20], 3: [], 7: [f70]]
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(groupes.etat.groupes.first?.ids, [10, 20], "le groupe reste entier")
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.first?.fenetres, [f10, f20, f11, f12], "regroupés")
        XCTAssertNotNil(try vue(mt).repereGroupe(logo: 20, bureau: 1))
    }

    func testGroupeSurUnBureauFerme_fenetrePasEncoreRelue_gardee() throws {
        let mt = try monterGroupes()
        mt.fenetres.descriptions = [Fabrique.description(20, pid: 6)]
        try grouper([f10, f20])
        mt.espaces.ecrans = [Fabrique.bureaux("A", [1, 3], actif: 1), Fabrique.bureaux("B", [7, 8], actif: 7)]
        mt.index.fenetresParBureau = [1: [f10, f11, f12], 3: [], 7: [f70]]
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(groupes.etat.groupes.first?.ids, [10, 20], "toujours dans CGWindowList : gardée")
    }
}
