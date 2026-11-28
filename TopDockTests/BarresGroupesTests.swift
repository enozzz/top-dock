import XCTest
@testable import TopDock

/// Banc des groupes : barres montées par l'interception, avec le service des groupes (sans mémoire).
@MainActor
class BancGroupes: BancSelection {
    let groupes = Groupes(memoire: nil)
    let menusApps = MenusAppsFactices()

    func monterGroupes(menus: Bool = false, apps: DonneesApps? = nil) throws -> Montage {
        let mt = monter(menusApps: menus ? menusApps : nil, groupes: groupes, apps: apps)
        mt.barres.operationsBureaux.annoncer = { _ in }
        mt.index.fenetresParBureau[7] = [f70]
        mt.barres.rafraichir(force: true)
        try mt.sourisSurLaBarre("A")
        return mt
    }

    @discardableResult
    func grouper(_ fenetres: [Fenetre], nom: String? = nil) throws -> GroupeFenetres {
        try XCTUnwrap(groupes.creer(fenetres, nom: nom))
    }

    func choisir(_ mt: Montage, _ menu: NSMenu, _ titre: String) throws {
        try mt.barres.selection.menu.choisir(element(menu, titre))
    }

    /// Fait passer le temps par petits pas jusqu'à ce que la condition soit vraie (les lectures hors
    /// du fil principal ont le temps d'aboutir entre deux pas).
    func avancer(jusqua description: String, _ condition: @escaping () -> Bool) async {
        for _ in 0 ..< 400 where !condition() {
            await attente.avancer(.milliseconds(50))
            try? await Task.sleep(for: .milliseconds(2))
        }
        XCTAssertTrue(condition(), description)
    }
}

/// Groupes dans la barre : création depuis la sélection, regroupement et repère, glisser, menus,
/// premier plan, dissolution, renommage, nettoyage, VoiceOver.
@MainActor
final class BarresGroupesTests: BancGroupes {
    // MARK: - Créer

    func testGrouperDepuisLaSelection_unGroupeEtLaSelectionVidee() throws {
        let mt = try monterGroupes()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        try cliquer(logo(mt, "A", f12, bureau: 1), .commande)
        let menu = try menu(mt, en: logo(mt, "A", f12, bureau: 1))
        XCTAssertTrue(try element(menu, "Grouper 2 fenêtres").isEnabled)
        try choisir(mt, menu, "Grouper 2 fenêtres")
        XCTAssertEqual(groupes.etat.groupes.map(\.ids), [[10, 12]])
        XCTAssertTrue(mt.barres.selection.contenu.estVide, "l'action a consommé la sélection")
        XCTAssertEqual(annonces.last, "Groupe 1 créé, 2 fenêtres")
        let ligne = "Groupe « Groupe 1 » : fenêtres 10, 12 ; couleur automatique"
        XCTAssertTrue(mt.barres.lignesDiagnostic().contains(ligne))
    }

    func testUneSeuleFenetreSelectionnee_grouperGrise() throws {
        let mt = try monterGroupes()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        let menu = try menu(mt, en: logo(mt, "A", f10, bureau: 1))
        let grouper = try element(menu, "Grouper 1 fenêtre")
        XCTAssertFalse(grouper.isEnabled)
        XCTAssertEqual(grouper.toolTip, "Choisissez au moins deux fenêtres")
    }

    func testSansService_niGrouperNiSection() throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        try cliquer(logo(mt, "A", f20, bureau: 2), .commande)
        let menu = try menu(mt, en: logo(mt, "A", f20, bureau: 2))
        XCTAssertFalse(menu.items.contains { $0.title.hasPrefix("Grouper") })
        XCTAssertEqual(mt.barres.lignesGroupes(), [])
    }

    // MARK: - Disposition et repère

    func testLesLogosDuGroupeSontCoteACote_avecUnFondCommun() throws {
        let mt = try monterGroupes()
        try grouper([f10, f12])
        XCTAssertEqual(mt.barres.barres["A"]?.contenus[0].fenetres, [f10, f12, f11])
        let vue = try vue(mt)
        let fond = try XCTUnwrap(vue.repereGroupe(logo: 10, bureau: 1))
        XCTAssertTrue(vue.repereGroupe(logo: 12, bureau: 1) === fond, "un seul fond pour les deux logos")
        XCTAssertNil(vue.repereGroupe(logo: 11, bureau: 1))
        XCTAssertNil(vue.repere(logo: 10, bureau: 1), "pas le cadre de la sélection")
        let cadre10 = try XCTUnwrap(vue.calques(du: 1)?.logos[10]?.frame)
        let cadre12 = try XCTUnwrap(vue.calques(du: 1)?.logos[12]?.frame)
        XCTAssertEqual(fond.superlayer, vue.calques(du: 1)?.fond, "sous-calque de la pastille, pas du logo")
        XCTAssertEqual(fond.frame, cadre10.union(cadre12).insetBy(dx: -1.5, dy: -1.5), "englobe les logos du groupe")
        XCTAssertLessThan(fond.zPosition, 0, "sous les logos")
        XCTAssertEqual(fond.cornerRadius, 6)
        XCTAssertEqual(fond.borderWidth, 0)
        let attendue = TeinteFondGroupe.pour(.automatique, sombre: vue.fond.sombre, contraste: false)
        XCTAssertEqual(fond.backgroundColor, attendue.remplissage, "automatique : gris doux")
        XCTAssertEqual(mt.barres.barres["A"]?.panel.vue.calques(du: 1)?.fondsGroupes.count, 1)
    }

    func testRepere_bordeAvecAugmenterLeContraste() throws {
        let mt = try monterGroupes()
        try grouper([f10, f12])
        mt.apparence.couleurs.accessibilite.contrasteAugmente = true
        mt.barres.rafraichir(force: true)
        let fond = try XCTUnwrap(vue(mt).repereGroupe(logo: 12, bureau: 1))
        XCTAssertEqual(fond.borderWidth, 1)
        XCTAssertNotNil(fond.borderColor)
        let sombre = try vue(mt).fond.sombre
        let teinte = TeinteFondGroupe.pour(.automatique, sombre: sombre, contraste: true)
        XCTAssertEqual(fond.backgroundColor, teinte.remplissage)
    }

    func testCouleurDuGroupe_reposeLeFond() throws {
        let mt = try monterGroupes()
        let groupe = try grouper([f10, f12])
        let fond = try XCTUnwrap(vue(mt).repereGroupe(logo: 10, bureau: 1))
        let avant = fond.backgroundColor
        XCTAssertTrue(groupes.colorer(groupe.id, en: .vert))
        let apres = try XCTUnwrap(vue(mt).repereGroupe(logo: 10, bureau: 1))
        XCTAssertTrue(apres === fond, "le même calque, recoloré")
        XCTAssertNotEqual(apres.backgroundColor, avant)
        let sombre = try vue(mt).fond.sombre
        let teinte = TeinteFondGroupe.pour(.vert, sombre: sombre, contraste: false)
        XCTAssertEqual(apres.backgroundColor, teinte.remplissage)
    }

    func testRepereEtSelection_lesDeuxSurLeMemeLogo() throws {
        let mt = try monterGroupes()
        try grouper([f10, f12])
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        let vue = try vue(mt)
        XCTAssertNotNil(vue.repere(logo: 10, bureau: 1))
        XCTAssertNotNil(vue.repereGroupe(logo: 10, bureau: 1))
    }

    func testDissoudre_retireLeTraitEtGardeLesFenetres() throws {
        let mt = try monterGroupes()
        try grouper([f10, f20])
        let menu = try menu(mt, en: logo(mt, "A", f10, bureau: 1))
        try choisir(mt, menu, "Dissoudre le groupe")
        XCTAssertTrue(groupes.etat.estVide)
        XCTAssertNil(try vue(mt).repereGroupe(logo: 10, bureau: 1))
        XCTAssertEqual(annonces.last, "Groupe 1 dissous")
        XCTAssertTrue(mt.actions.fermees.isEmpty, "rien d'autre ne change")
        XCTAssertTrue(mt.barres.lignesDiagnostic().contains("Groupes : aucun"))
    }

    // MARK: - Glisser

    /// Un groupe est une seule unité : saisir l'un de ses logos l'emporte tout entier.
    func testGlisserUnLogoDuGroupe_emporteToutLeGroupe_horsDesCiblesRien() throws {
        let mt = try monterGroupes()
        try grouper([f10, f20])
        let depart = try logo(mt, "A", f10, bureau: 1)
        let arrivee = vers(depart, dy: 80)
        glisser([depart, vers(depart, dx: 5), arrivee])
        XCTAssertEqual(mt.barres.geste.fantome?.nombreMontre, 2, "×2")
        relacher(arrivee)
        XCTAssertTrue(rangement.demandes.isEmpty, "une fenêtre ne change pas de bureau par la barre")
        XCTAssertEqual(groupes.etat.groupes.count, 1, "le groupe reste")
    }

    /// Avec ⌥ tenu au début, un logo groupé part seul : jeté, il ne ferme que sa fenêtre (jamais celles de
    /// son app).
    func testGlisserAvecOption_unLogoGroupeNeFermeQueLui() async throws {
        let mt = try monterGroupes()
        try grouper([f10, f11, f20])
        modificateurs = .option
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dx: 5)])
        // Sur la poubelle, le curseur arrêté dessus : elle s'arme (voie rapide).
        let dessous = try cible(mt, .poubelle)
        _ = interception.simuler(.glisse, en: dessous)
        tenirSurLaCible(dessous)
        XCTAssertNil(mt.barres.geste.fantome?.nombreMontre, "ni le groupe, ni les fenêtres de son app")
        await attente.avancer(.milliseconds(800))
        XCTAssertEqual(mt.barres.geste.fantome?.texteEtiquette, "Relâcher pour fermer")
        relacher(dessous)
        await finRangement(mt)
        XCTAssertEqual(rangement.demandes, [.fermer([f10], bureau: 1, ecran: "A", retour: 1)])
    }

    func testGroupeJeteSurLaPoubelle_fermeToutLeGroupe() async throws {
        let mt = try monterGroupes()
        try grouper([f10, f70])
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dy: 6)])
        // Sur la poubelle, le curseur arrêté dessus : elle s'arme (voie rapide).
        let dessous = try cible(mt, .poubelle)
        _ = interception.simuler(.glisse, en: dessous)
        tenirSurLaCible(dessous)
        await attente.avancer(.milliseconds(800))
        XCTAssertEqual(mt.barres.geste.fantome?.texteEtiquette, "Relâcher pour fermer 2 fenêtres")
        relacher(dessous)
        await finRangement(mt)
        XCTAssertEqual(rangement.demandes, [
            .fermer([f10], bureau: 1, ecran: "A", retour: 1),
            .fermer([f70], bureau: 7, ecran: "B", retour: 7),
        ], "un groupe sur deux écrans se ferme, un écran après l'autre")
    }

    func testLogoHorsDuGroupe_seulEtSansNombre() async throws {
        let mt = try monterGroupes()
        try grouper([f10, f20])
        let depart = try logo(mt, "A", f12, bureau: 1)
        glisser([depart, vers(depart, dx: 5)])
        // Sur la poubelle, le curseur arrêté dessus : elle s'arme (voie rapide).
        let dessous = try cible(mt, .poubelle)
        _ = interception.simuler(.glisse, en: dessous)
        tenirSurLaCible(dessous)
        XCTAssertNil(mt.barres.geste.fantome?.nombreMontre)
        await attente.avancer(.milliseconds(800))
        relacher(dessous)
        await finRangement(mt)
        XCTAssertEqual(rangement.demandes, [.fermer([f12], bureau: 1, ecran: "A", retour: 1)])
    }

    // MARK: - Nettoyage et relancement

    func testFenetreFermee_retireeDuGroupe_puisLeGroupeVideDisparait() throws {
        let mt = try monterGroupes()
        try grouper([f10, f12, f20])
        mt.index.fenetresParBureau[2] = []
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(groupes.etat.groupes.first?.ids, [10, 12])
        mt.index.fenetresParBureau[1] = [f11]
        mt.barres.rafraichir(force: true)
        XCTAssertTrue(groupes.etat.estVide)
    }

    func testFenetreAbsenteDeLIndexMaisVivante_gardeeEtLueUneSeuleFois() throws {
        let mt = try monterGroupes()
        mt.fenetres.descriptions = [Fabrique.description(20, pid: 6)]
        mt.fenetres.bundles = [6: "app.c"]
        try grouper([f10, f20])
        mt.index.fenetresParBureau[2] = []
        mt.barres.rafraichir(force: true)
        let lectures = mt.fenetres.lectures
        mt.barres.rafraichir(force: true)
        XCTAssertNotNil(groupes.etat.groupe(de: 20), "réduite ou sur un bureau plein écran : gardée")
        XCTAssertEqual(mt.fenetres.lectures, lectures, "vérifiée une seule fois")
    }

    func testMemeNumeroAutreApp_retiree() throws {
        let mt = try monterGroupes()
        try grouper([f10, f20])
        mt.index.fenetresParBureau[2] = [Fenetre(id: 20, pid: 99, bundle: "autre")]
        mt.barres.rafraichir(force: true)
        XCTAssertNil(groupes.etat.groupe(de: 20))
    }

    func testRelancement_lesGroupesReviennentSiLesFenetresExistent() {
        let memoire = MemoireGroupesFactice()
        Groupes(memoire: memoire).creer([f10, f12, Fenetre(id: 55, pid: 3, bundle: "partie")], nom: "Travail")
        let relance = Groupes(memoire: memoire)
        let mt = monter(groupes: relance)
        XCTAssertEqual(mt.barres.barres["A"]?.contenus[0].fenetres, [f10, f12, f11], "regroupés dès le lancement")
        XCTAssertEqual(relance.etat.groupes.first?.ids, [10, 12], "la fenêtre disparue est retirée")
        XCTAssertEqual(relance.etat.groupes.first?.nom, "Travail")
    }

    // MARK: - VoiceOver

    func testVoiceOver_libelleEtActionsDuGroupe() throws {
        let mt = try monterGroupes()
        try grouper([f10, f20], nom: "Travail")
        let vue = try vue(mt)
        XCTAssertEqual(vue.libelleAccessible(logo: 10, bureau: 1)?.hasSuffix(", dans le groupe Travail"), true)
        XCTAssertEqual(vue.libelleAccessible(logo: 11, bureau: 1)?.contains("groupe"), false)
        let actions = vue.actionsGroupe(fenetre: 10)
        XCTAssertEqual(actions.map(\.name), ActionGroupeAccessible.allCases.map(\.titre))
        XCTAssertEqual(actions.map(\.name).last, "Dissoudre le groupe")
        XCTAssertTrue(vue.actionsGroupe(fenetre: 11).isEmpty)
        XCTAssertEqual(actions.last?.handler?(), true)
        XCTAssertTrue(groupes.etat.estVide)
        XCTAssertEqual(annonces.last, "Travail dissous")
    }

    func testVoiceOver_unChangementDeGroupeEstSignale() throws {
        let mt = try monterGroupes()
        let vue = try vue(mt)
        var titres: [CGWindowID] = []
        vue.accessibilite.voiceOverActif = { true }
        vue.accessibilite.poster = { element, notification in
            if notification == .titleChanged, let logo = element as? ElementLogo {
                titres.append(logo.fenetre)
            }
        }
        _ = vue.accessibilityChildren()
        try grouper([f10, f20])
        XCTAssertEqual(titres.sorted(), [10, 20])
        titres.removeAll()
        try groupes.renommer(XCTUnwrap(groupes.etat.groupes.first?.id), en: "Travail")
        XCTAssertEqual(titres.sorted(), [10, 20], "le nom fait partie du libellé")
    }
}
