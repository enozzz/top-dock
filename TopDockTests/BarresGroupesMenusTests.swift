import XCTest
@testable import TopDock

/// Demande de nom factice : ce qui a été demandé, ramené et fini.
@MainActor
final class DemandeNomFactice: DemandeNom {
    let groupe: UUID
    let actuel: String
    let reponse: (String?) -> Void
    var ramenee = 0
    var finie: String??
    let numeroFenetre: CGWindowID? = nil
    var etat: String {
        "fenêtre factice"
    }

    init(groupe: UUID, actuel: String, reponse: @escaping (String?) -> Void) {
        self.groupe = groupe
        self.actuel = actuel
        self.reponse = reponse
    }

    func ramener() {
        ramenee += 1
    }

    func finir(_ nom: String?) {
        guard finie == nil else { return }
        finie = .some(nom)
        reponse(nom)
    }

    /// Palette proposée : couleur cochée à l'ouverture, et de quoi choisir comme un clic.
    var couleurProposee: CouleurGroupe?
    var choisirCouleur: (@MainActor (CouleurGroupe) -> Void)?
    var placeePres: CGRect?

    func proposerCouleurs(_ actuelle: CouleurGroupe, choisir: @escaping @MainActor (CouleurGroupe) -> Void) {
        couleurProposee = actuelle
        choisirCouleur = choisir
    }

    func placer(pres cadre: CGRect) {
        placeePres = cadre
    }
}

/// Menus d'un logo groupé ou seul (section du groupe, grouper avec, ajouter au groupe, fermer,
/// retirer), renommage et premier plan.
@MainActor
final class BarresGroupesMenusTests: BancGroupes {
    private var demandes: [DemandeNomFactice] = []

    private func brancherRenommage(_ mt: Montage) {
        mt.barres.groupesBarres.demanderNom = { [unowned self] groupe, actuel, _, reponse in
            let demande = DemandeNomFactice(groupe: groupe, actuel: actuel, reponse: reponse)
            demandes.append(demande)
            return demande
        }
    }

    // MARK: - Section du groupe

    func testMenuDUnLogoGroupe_laSectionDuGroupe() throws {
        let mt = try monterGroupes()
        try grouper([f10, f12, f20], nom: "Travail")
        let menu = try menu(mt, en: logo(mt, "A", f10, bureau: 1))
        let titres = menu.items.map(\.title)
        let attendus = [
            "Travail", "Mettre le groupe au premier plan", "Dupliquer le groupe", "Modifier le groupe…",
            "Retirer la fenêtre du groupe", "", "Dissoudre le groupe", "Fermer 3 fenêtres",
        ]
        let debut = try XCTUnwrap(titres.lastIndex(of: "Travail"), "en-tête au nom seul")
        XCTAssertEqual(
            Array(titres[debut...].prefix(attendus.count)),
            attendus,
            "« Fermer » en dernier, près de « Dissoudre »"
        )
        let selectionner = try XCTUnwrap(titres.firstIndex(of: BarresController.texteSelectionner))
        XCTAssertLessThan(selectionner, debut, "« Sélectionner » avec les actions du logo, avant la section du groupe")
        XCTAssertEqual(
            titres.suffix(4),
            ["Afficher la fenêtre", "", "Top Dock", "Activer le masquage"],
            "la fenêtre du logo en bas, comme dans le Dock retourné, puis le masquage de Top Dock"
        )
        XCTAssertFalse(titres.contains { $0.hasPrefix("Déplacer") }, "une fenêtre ne change pas de bureau d'ici")
        let dupliquer = try element(menu, "Dupliquer le groupe")
        XCTAssertFalse(dupliquer.isEnabled, "sans les menus des apps")
        XCTAssertEqual(dupliquer.toolTip, MenusContextuels.sansAccessibilite)
    }

    func testGroupeDeDeuxFenetres_pasDeRetirer() throws {
        let mt = try monterGroupes()
        try grouper([f10, f20])
        let titres = try menu(mt, en: logo(mt, "A", f10, bureau: 1)).items.map(\.title)
        XCTAssertFalse(titres.contains(BarresController.texteRetirerDuGroupe), "ce serait dissoudre")
    }

    func testMenuDUnLogoGroupeSelectionne_actionsDeLaSelectionPuisDuGroupe() throws {
        let mt = try monterGroupes()
        try grouper([f10, f20])
        try cliquer(logo(mt, "A", f12, bureau: 1), .commande)
        try cliquer(logo(mt, "A", f11, bureau: 1), .commande)
        let menu = try menu(mt, en: logo(mt, "A", f11, bureau: 1))
        let titres = menu.items.map(\.title)
        XCTAssertTrue(titres.contains("Grouper 2 fenêtres"))
        XCTAssertFalse(titres.contains(BarresController.texteGrouperAvec), "pas pour un logo de la sélection")
    }

    /// « Grouper N fenêtres », séparateur, « Fermer N fenêtres », séparateur, « Tout désélectionner ».
    func testMenuDeLaSelection_ordreDesActions() throws {
        let mt = try monterGroupes()
        try cliquer(logo(mt, "A", f12, bureau: 1), .commande)
        try cliquer(logo(mt, "A", f11, bureau: 1), .commande)
        let titres = try menu(mt, en: logo(mt, "A", f11, bureau: 1)).items.map(\.title)
        XCTAssertEqual(
            Array(titres.prefix(5)),
            ["Grouper 2 fenêtres", "", "Fermer 2 fenêtres", "", "Tout désélectionner"]
        )
    }

    func testSelectionQuiContientUnGroupe_ajouteAuGroupe() throws {
        let mt = try monterGroupes()
        let travail = try grouper([f10, f20], nom: "Travail")
        for (fenetre, bureau) in [(f10, 1), (f20, 2), (f12, 1)] {
            try cliquer(logo(mt, "A", fenetre, bureau: UInt64(bureau)), .commande)
        }
        let menu = try menu(mt, en: logo(mt, "A", f12, bureau: 1))
        try choisir(mt, menu, "Ajouter 1 fenêtre à Travail")
        XCTAssertEqual(groupes.etat.groupes.count, 1)
        XCTAssertEqual(groupes.etat.groupes.first?.id, travail.id)
        XCTAssertEqual(groupes.etat.groupes.first?.ids, [10, 20, 12])
        XCTAssertEqual(annonces.last, "1 fenêtre ajoutée à Travail")
    }

    func testSelectionEgaleAuGroupe_grise() throws {
        let mt = try monterGroupes()
        try grouper([f10, f12], nom: "Travail")
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        try cliquer(logo(mt, "A", f12, bureau: 1), .commande)
        let grouper = try element(menu(mt, en: logo(mt, "A", f10, bureau: 1)), "Grouper 2 fenêtres")
        XCTAssertFalse(grouper.isEnabled)
        XCTAssertEqual(grouper.toolTip, "Ces fenêtres forment déjà Travail")
    }

    func testGrouperAvec_lesAutresFenetresDeLaPastille() throws {
        let mt = try monterGroupes()
        mt.fenetres.titresConnus = [12: "Notes"]
        let menu = try menu(mt, en: logo(mt, "A", f10, bureau: 1))
        let avec = try XCTUnwrap(element(menu, BarresController.texteGrouperAvec).submenu)
        XCTAssertEqual(avec.items.map(\.title), ["App 4", "App 5 — Notes"])
        XCTAssertFalse(menu.items.contains { $0.title == BarresController.texteAjouterAuGroupe }, "aucun groupe")
        try choisir(mt, avec, "App 5 — Notes")
        XCTAssertEqual(groupes.etat.groupes.map(\.ids), [[10, 12]])
        XCTAssertEqual(annonces.last, "Groupe 1 créé, 2 fenêtres")
    }

    func testGrouperAvecUneFenetreGroupee_rejointSonGroupe() throws {
        let mt = try monterGroupes()
        try grouper([f12, f20], nom: "Travail")
        let menu = try menu(mt, en: logo(mt, "A", f10, bureau: 1))
        let avec = try XCTUnwrap(element(menu, BarresController.texteGrouperAvec).submenu)
        try choisir(mt, avec, "App 5 (Travail)")
        XCTAssertEqual(groupes.etat.groupes.map(\.ids), [[12, 20, 10]])
        XCTAssertEqual(annonces.last, "1 fenêtre ajoutée à Travail")
    }

    func testAjouterAuGroupe() throws {
        let mt = try monterGroupes()
        try grouper([f12, f20], nom: "Travail")
        let menu = try menu(mt, en: logo(mt, "A", f11, bureau: 1))
        let ajouter = try XCTUnwrap(element(menu, BarresController.texteAjouterAuGroupe).submenu)
        try choisir(mt, ajouter, "Travail")
        XCTAssertEqual(groupes.etat.groupes.first?.ids, [12, 20, 11])
    }

    // MARK: - Fermer, retirer

    func testMenuFermerLeGroupe() async throws {
        let mt = try monterGroupes()
        try grouper([f10, f20])
        try choisir(mt, menu(mt, en: logo(mt, "A", f10, bureau: 1)), "Fermer 2 fenêtres")
        await finRangement(mt)
        XCTAssertEqual(rangement.demandes, [
            .fermer([f10], bureau: 1, ecran: "A", retour: nil),
            .fermer([f20], bureau: 2, ecran: "A", retour: 1),
        ])
    }

    func testFermerLeGroupe_compteLesFenetresRetrouvees_barreCacheeComprise() async throws {
        let mt = try monterGroupes()
        try grouper([f10, f20, f70])
        // Une app en plein écran sur l'écran B : sa barre est cachée, la fenêtre 70 compte encore.
        mt.espaces.ecrans = [
            Fabrique.bureaux("A", [1, 2, 3], actif: 1),
            BureauxEcran(
                identifiant: "B",
                tous: [Bureau(id: 7, genre: .utilisateur), Bureau(id: 9, genre: .pleinEcran)],
                actif: 9
            ),
        ]
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(mt.barres.barres["B"]?.visible, false)
        try choisir(mt, menu(mt, en: logo(mt, "A", f10, bureau: 1)), "Fermer 3 fenêtres")
        await finRangement(mt)
        XCTAssertEqual(rangement.demandes.count, 3)
    }

    func testRetirerLaFenetreDuGroupe() throws {
        let mt = try monterGroupes()
        try grouper([f10, f12, f20])
        try choisir(mt, menu(mt, en: logo(mt, "A", f12, bureau: 1)), "Retirer la fenêtre du groupe")
        XCTAssertEqual(groupes.etat.groupes.first?.ids, [10, 20])
        XCTAssertNil(try vue(mt).repereGroupe(logo: 12, bureau: 1))
        XCTAssertEqual(annonces.last, "Fenêtre retirée de Groupe 1")
    }

    func testFenetreFermee_groupeDeDeux_dissousAvecUneAnnonce() throws {
        let mt = try monterGroupes()
        try grouper([f10, f20], nom: "Travail")
        mt.index.fenetresParBureau[2] = []
        mt.barres.rafraichir(force: true)
        XCTAssertTrue(groupes.etat.estVide)
        XCTAssertEqual(annonces.last, "Travail dissous : une seule fenêtre restait")
    }

    // MARK: - Exclusions

    func testPendantUneOperation_niFermerNiDupliquerNiPremierPlan() throws {
        let mt = try monterGroupes(menus: true)
        try grouper([f10, f20])
        mt.barres.geste.operation = Task {}
        defer { mt.barres.geste.operation = nil }
        // Pendant une opération, la barre n'ouvre plus de menu : celui qu'elle montrerait, construit ici.
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let menu = mt.barres.menuAvecSelection(identifiant: "A", index: 0, contenu: barre.contenus[0], fenetre: 10)
        for titre in [
            "Fermer 2 fenêtres",
            "Dupliquer le groupe",
            "Mettre le groupe au premier plan",
        ] {
            let element = try element(menu, titre)
            XCTAssertFalse(element.isEnabled, titre)
            XCTAssertEqual(element.toolTip, "Une autre opération est en cours", titre)
        }
        try mt.barres.premierPlanGroupe(XCTUnwrap(groupes.etat.groupes.first?.id), identifiant: "A", fenetre: 10)
        XCTAssertEqual(bulles.last, "Une autre opération est en cours")
        XCTAssertTrue(mt.demandes.isEmpty)
    }

    // MARK: - Renommer

    func testRenommer_parLaPetiteFenetre() throws {
        let mt = try monterGroupes()
        try grouper([f10, f20])
        brancherRenommage(mt)
        try choisir(mt, menu(mt, en: logo(mt, "A", f10, bureau: 1)), "Modifier le groupe…")
        let demande = try XCTUnwrap(demandes.last)
        XCTAssertEqual(demande.actuel, "Groupe 1")
        XCTAssertNotNil(mt.barres.groupesBarres.renommage)
        demande.finir("  Travail ")
        XCTAssertEqual(groupes.etat.groupes.first?.nom, "Travail")
        XCTAssertEqual(annonces.last, "Groupe renommé : Travail")
        XCTAssertNil(mt.barres.groupesBarres.renommage)
    }

    func testRenommer_annuleOuMemeNom_rienNeChange() throws {
        let mt = try monterGroupes()
        let groupe = try grouper([f10, f20])
        brancherRenommage(mt)
        mt.barres.renommerGroupe(groupe.id, identifiant: "A")
        demandes.last?.finir(nil)
        mt.barres.renommerGroupe(groupe.id, identifiant: "A")
        demandes.last?.finir("Groupe 1")
        XCTAssertEqual(groupes.etat.groupes.first?.nom, "Groupe 1")
        XCTAssertNil(annonces.last { $0.hasPrefix("Groupe renommé") })
    }

    func testRenommer_uneSeuleFenetreAlaFois() throws {
        let mt = try monterGroupes()
        let premier = try grouper([f10, f11])
        let second = try grouper([f12, f20])
        brancherRenommage(mt)
        mt.barres.renommerGroupe(premier.id, identifiant: "A")
        mt.barres.renommerGroupe(premier.id, identifiant: "A")
        XCTAssertEqual(demandes.count, 1, "même groupe : ramenée devant")
        XCTAssertEqual(demandes.first?.ramenee, 2, "le clavier à l'ouverture, puis de nouveau")
        mt.barres.renommerGroupe(second.id, identifiant: "A")
        XCTAssertEqual(demandes.count, 2)
        XCTAssertEqual(demandes.first?.finie, .some(nil), "l'ancienne est fermée sans rien changer")
        XCTAssertEqual(mt.barres.groupesBarres.renommage?.groupe, second.id)
    }

    func testRenommer_fermeeQuandLesBarresSontMasquees() throws {
        let mt = try monterGroupes()
        let groupe = try grouper([f10, f20])
        brancherRenommage(mt)
        mt.barres.renommerGroupe(groupe.id, identifiant: "A")
        mt.barres.masquer()
        XCTAssertEqual(demandes.first?.finie, .some(nil))
        XCTAssertNil(mt.barres.groupesBarres.renommage)
        XCTAssertEqual(groupes.etat.groupes.first?.nom, "Groupe 1")
    }

    // MARK: - Premier plan

    func testPremierPlan_dansLOrdreDesLogos_laPlusAGaucheDevant() async throws {
        let mt = try monterGroupes()
        try grouper([f10, f11, f12])
        mt.fenetres.affichage = [12, 99, 10, 11].map { Fabrique.description($0) }
        try choisir(mt, menu(mt, en: logo(mt, "A", f11, bureau: 1)), "Mettre le groupe au premier plan")
        XCTAssertEqual(mt.demandes, [1], "le bureau du logo")
        await avancer(jusqua: "trois fenêtres devant") { mt.actions.premierPlan.count == 3 }
        let logos = try XCTUnwrap(mt.barres.barres["A"]?.contenus[0].fenetres.map(\.id))
        XCTAssertEqual(mt.actions.groupesDevant, [logos], "une seule demande, de gauche à droite")
        XCTAssertEqual(mt.actions.premierPlan.map(\.id), logos.reversed(), "la plus à gauche levée en dernier")
        await avancer(jusqua: "annonce") { self.annonces.last?.hasPrefix("Groupe 1 au premier plan") == true }
        XCTAssertEqual(annonces.last, "Groupe 1 au premier plan, 3 fenêtres")
    }

    func testPremierPlan_laSelectionReste() async throws {
        let mt = try monterGroupes()
        let groupe = try grouper([f10, f11])
        mt.barres.selection.contenu.basculer(fenetre: f12.id, bureau: 1, ecran: "A")
        mt.barres.selectionChangee(annoncer: false)
        mt.fenetres.affichage = [10, 11].map { Fabrique.description($0) }
        mt.barres.premierPlanGroupe(groupe.id, identifiant: "A", fenetre: 10)
        XCTAssertTrue(mt.barres.selectionActive, "les actions d'un groupe ne vident pas la sélection")
        await avancer(jusqua: "deux fenêtres devant") { mt.actions.premierPlan.count == 2 }
        XCTAssertTrue(mt.barres.selectionActive)
    }

    func testPremierPlan_surUnAutreBureau_seulesLesFenetresAffichees() async throws {
        let mt = try monterGroupes()
        try grouper([f10, f20])
        try choisir(mt, menu(mt, en: logo(mt, "A", f20, bureau: 2)), "Mettre le groupe au premier plan")
        XCTAssertEqual(mt.demandes, [2])
        await attente.avancer(.milliseconds(100))
        XCTAssertTrue(mt.actions.premierPlan.isEmpty, "pas avant l'arrivée")
        mt.espaces.ecrans = [Fabrique.bureaux("A", [1, 2, 3], actif: 2), Fabrique.bureaux("B", [7, 8], actif: 7)]
        await avancer(jusqua: "annonce") { self.annonces.last?.contains("premier plan") == true }
        XCTAssertEqual(mt.actions.premierPlan.map(\.id), [20])
        XCTAssertEqual(annonces.last, "Groupe 1 au premier plan, 1 fenêtre ; 1 fenêtre est sur un autre bureau")
    }

    func testPremierPlan_sansArrivee_rienNeBougeEtLAnnonceLeDit() async throws {
        let mt = try monterGroupes()
        try grouper([f10, f20])
        try mt.barres.premierPlanGroupe(XCTUnwrap(groupes.etat.groupes.first?.id), identifiant: "A", fenetre: 20)
        await avancer(jusqua: "bulle") { self.bulles.last == BarresController.sansArrivee }
        XCTAssertTrue(mt.actions.premierPlan.isEmpty)
    }

    func testPremierPlan_uneNouvelleDemandeAnnuleLaPrecedente() async throws {
        let mt = try monterGroupes()
        let groupe = try grouper([f10, f20])
        mt.barres.premierPlanGroupe(groupe.id, identifiant: "A", fenetre: 20)
        let precedente = mt.barres.groupesBarres.premierPlan
        mt.barres.premierPlanGroupe(groupe.id, identifiant: "A", fenetre: 10)
        XCTAssertEqual(precedente?.isCancelled, true)
        await avancer(jusqua: "annonce") { self.annonces.last?.contains("premier plan") == true }
        XCTAssertEqual(mt.actions.premierPlan.map(\.id), [10], "seule la dernière demande agit")
    }

    func testPremierPlan_surDeuxEcrans_lesFenetresAfficheesDeChacun() async throws {
        let mt = try monterGroupes()
        try grouper([f70, f10])
        try choisir(mt, menu(mt, en: logo(mt, "A", f10, bureau: 1)), "Mettre le groupe au premier plan")
        await avancer(jusqua: "deux fenêtres") { mt.actions.premierPlan.count == 2 }
        XCTAssertEqual(Set(mt.actions.premierPlan.map(\.id)), [10, 70])
    }
}
