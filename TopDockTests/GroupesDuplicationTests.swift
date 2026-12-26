import XCTest
@testable import TopDock

/// Duplication d'un groupe (doublures de « Nouvelle fenêtre » et de CGWindowList), et aperçu groupé.
@MainActor
final class GroupesDuplicationTests: BancGroupes {
    private let nouvelleFenetre = [2: [ElementMenuApp("Nouvelle fenêtre", touche: "N")]]

    // MARK: - Dupliquer

    func testDupliquer_uneNouvelleFenetreParAppEtUnNouveauGroupe() async throws {
        menusApps.menus = nouvelleFenetre
        let mt = try monterGroupes(menus: true)
        let groupe = try grouper([f10, f11, f12])
        groupes.colorer(groupe.id, en: .vert)
        mt.fenetres.affichage = [
            Fabrique.description(10, pid: 4),
            Fabrique.description(11, pid: 4),
            Fabrique.description(12, pid: 5),
        ]
        let menu = try menu(mt, en: logo(mt, "A", f10, bureau: 1))
        XCTAssertTrue(try element(menu, "Dupliquer le groupe").isEnabled)
        try choisir(mt, menu, "Dupliquer le groupe")
        XCTAssertEqual(mt.barres.groupesBarres.duplication, groupe.id)
        // Pendant la duplication, plus de menu sur la barre (un clic droit l'arrêterait) ; l'élément serait grisé.
        XCTAssertNotNil(mt.barres.refusDuplication, "une duplication à la fois")

        // App 4 : sa fenêtre passe devant, l'élément de menu est activé, une fenêtre 40 apparaît.
        await avancer(jusqua: "élément de menu activé pour l'app 4") { self.menusApps.actives.count == 1 }
        XCTAssertEqual(mt.actions.premierPlan.first?.id, 10, "sur le bureau affiché, comme « Nouvelle fenêtre »")
        XCTAssertEqual(mt.actions.attentesActions, 1, "premier plan fait (hors du fil principal) avant l'ordre")
        mt.fenetres.affichage.append(Fabrique.description(40, pid: 4))
        mt.fenetres.descriptions.append(Fabrique.description(40, pid: 4))
        // App 5 : une fenêtre 50.
        await avancer(jusqua: "élément de menu activé pour l'app 5") { self.menusApps.actives.count == 2 }
        mt.fenetres.affichage.append(Fabrique.description(50, pid: 5))
        mt.fenetres.descriptions.append(Fabrique.description(50, pid: 5))
        await avancer(jusqua: "duplication finie") { mt.barres.groupesBarres.duplication == nil }

        XCTAssertEqual(groupes.etat.groupes.count, 2)
        XCTAssertEqual(groupes.etat.groupes.last?.ids, [40, 50])
        XCTAssertEqual(groupes.etat.groupes.last?.nom, "Groupe 1 copie")
        XCTAssertEqual(groupes.etat.groupes.last?.couleur, .vert, "la copie reprend la couleur")
        XCTAssertEqual(groupes.etat.groupes.first?.ids, [10, 11, 12], "le groupe d'origine ne change pas")
        XCTAssertEqual(annonces.last, "Groupe 1 copie créé, 2 fenêtres")
        XCTAssertGreaterThan(mt.index.lectures, 0, "l'index est relu")
    }

    func testDupliquer_appSansNouvelleFenetre_sauteeAvecUnMessage() async throws {
        menusApps.menus = [2: [ElementMenuApp("Enregistrer", touche: "S")]]
        let mt = try monterGroupes(menus: true)
        let groupe = try grouper([f10, f12])
        mt.barres.dupliquerGroupe(groupe.id, identifiant: "A")
        await avancer(jusqua: "duplication finie") { mt.barres.groupesBarres.duplication == nil }
        XCTAssertTrue(menusApps.actives.isEmpty && menusApps.commandesN.isEmpty, "jamais de ⌘N à l'aveugle")
        XCTAssertEqual(groupes.etat.groupes.count, 1)
        XCTAssertEqual(bulles.last, "Aucune nouvelle fenêtre ouverte ; sans « Nouvelle fenêtre » : App 4, App 5")
    }

    func testDupliquer_aucuneFenetreVue_echeanceBornee() async throws {
        menusApps.menus = nouvelleFenetre
        let mt = try monterGroupes(menus: true)
        let groupe = try grouper([f10, f20])
        mt.barres.dupliquerGroupe(groupe.id, identifiant: "A")
        await avancer(jusqua: "duplication finie") { mt.barres.groupesBarres.duplication == nil }
        XCTAssertEqual(menusApps.actives.count, 2)
        XCTAssertEqual(groupes.etat.groupes.count, 1, "pas de groupe vide")
        XCTAssertEqual(bulles.last, "Aucune nouvelle fenêtre ouverte ; pas de nouvelle fenêtre vue : App 4, App 6")
        XCTAssertLessThanOrEqual(attente.ecoule, .seconds(8), "3 s au plus par app")
        XCTAssertEqual(mt.actions.premierPlan.map(\.id), [10], "la fenêtre d'un bureau non affiché ne passe pas devant")
    }

    func testDupliquer_pendantUnSurvol_surLeBureauDeDepart() async throws {
        menusApps.menus = nouvelleFenetre
        let mt = try monterGroupes(menus: true)
        let groupe = try grouper([f10, f20])
        mt.barres.entrer(identifiant: "A", index: 1)
        XCTAssertEqual(mt.demandes, [2])
        mt.barres.dupliquerGroupe(groupe.id, identifiant: "A")
        XCTAssertEqual(mt.demandes, [2, 1], "retour au bureau de départ, le bureau affiché")
        mt.barres.masquer()
        await attente.avancer(.seconds(1))
        XCTAssertNil(mt.barres.groupesBarres.duplication, "barres masquées : la duplication s'arrête")
    }

    func testDupliquer_uneSeuleNouvelleFenetre_pasDeGroupe() async throws {
        menusApps.menus = nouvelleFenetre
        let mt = try monterGroupes(menus: true)
        let groupe = try grouper([f10, f11])
        mt.barres.dupliquerGroupe(groupe.id, identifiant: "A")
        await avancer(jusqua: "élément activé") { self.menusApps.actives.count == 1 }
        mt.fenetres.affichage.append(Fabrique.description(40, pid: 4))
        await avancer(jusqua: "duplication finie") { mt.barres.groupesBarres.duplication == nil }
        XCTAssertEqual(menusApps.actives.count, 1, "une seule app : une seule nouvelle fenêtre")
        XCTAssertEqual(groupes.etat.groupes.count, 1)
        XCTAssertEqual(bulles.last, "1 nouvelle fenêtre ouverte, pas de groupe pour une seule fenêtre")
    }

    func testDupliquer_uneFenetreDejaLaMaisReduite_nEstPasPriseCommeNouvelle() async throws {
        menusApps.menus = nouvelleFenetre
        let mt = try monterGroupes(menus: true)
        let groupe = try grouper([f10, f11])
        // La fenêtre 45 de l'app 4 existe (réduite, ou sur un autre bureau) : pas dans l'affichage.
        mt.fenetres.descriptions = [Fabrique.description(45, pid: 4)]
        mt.barres.dupliquerGroupe(groupe.id, identifiant: "A")
        await avancer(jusqua: "élément activé") { self.menusApps.actives.count == 1 }
        mt.fenetres.affichage.append(Fabrique.description(45, pid: 4))
        await avancer(jusqua: "duplication finie") { mt.barres.groupesBarres.duplication == nil }
        XCTAssertEqual(bulles.last, "Aucune nouvelle fenêtre ouverte ; pas de nouvelle fenêtre vue : App 4")
    }

    func testDupliquer_Echap_arreteEntreDeuxApps() async throws {
        menusApps.menus = nouvelleFenetre
        let mt = try monterGroupes(menus: true)
        let groupe = try grouper([f10, f12, f20])
        mt.barres.dupliquerGroupe(groupe.id, identifiant: "A")
        XCTAssertTrue(echap.active, "Échap surveillé pendant la duplication")
        await avancer(jusqua: "élément activé pour l'app 4") { self.menusApps.actives.count == 1 }
        echap.appuyer()
        XCTAssertEqual(bulles.last, BarresController.arretDuplication)
        mt.fenetres.affichage.append(Fabrique.description(40, pid: 4))
        await avancer(jusqua: "duplication finie") { mt.barres.groupesBarres.duplication == nil }
        XCTAssertEqual(menusApps.actives.count, 1, "l'app en cours finit, les suivantes ne partent pas")
        XCTAssertEqual(bulles.last, "Duplication arrêtée : 1 fenêtre déjà ouverte")
        XCTAssertEqual(groupes.etat.groupes.count, 1)
    }

    func testDupliquer_sansArriveeSurLeBureau_annulee() async throws {
        menusApps.menus = nouvelleFenetre
        let mt = try monterGroupes(menus: true)
        let groupe = try grouper([f10, f20])
        mt.barres.entrer(identifiant: "A", index: 1)
        // Le retour au bureau 1 n'arrive jamais : macOS reste sur le bureau 2.
        mt.espaces.ecrans = [Fabrique.bureaux("A", [1, 2, 3], actif: 2), Fabrique.bureaux("B", [7, 8], actif: 7)]
        mt.barres.dupliquerGroupe(groupe.id, identifiant: "A")
        await avancer(jusqua: "duplication finie") { mt.barres.groupesBarres.duplication == nil }
        XCTAssertTrue(menusApps.actives.isEmpty)
        XCTAssertEqual(bulles.last, BarresController.duplicationSansArrivee)
    }

    func testDupliquer_exclusions() throws {
        menusApps.menus = nouvelleFenetre
        let mt = try monterGroupes(menus: true)
        let groupe = try grouper([f10, f20])
        mt.barres.geste.operation = Task {}
        XCTAssertEqual(mt.barres.refusDuplication, "Une autre opération est en cours")
        mt.barres.dupliquerGroupe(groupe.id, identifiant: "A")
        XCTAssertNil(mt.barres.groupesBarres.duplication, "pas pendant un rangement")
        mt.barres.geste.operation = nil
        mt.barres.dupliquerGroupe(groupe.id, identifiant: "A")
        XCTAssertNotNil(mt.barres.groupesBarres.duplication)
        mt.barres.fermerGroupe(groupe.id, ecran: "A")
        XCTAssertTrue(rangement.demandes.isEmpty, "pas de fermeture pendant une duplication")
        XCTAssertEqual(bulles.last, "Une autre opération est en cours")
    }

    func testDupliquer_sansAccessibilite_grise() throws {
        menusApps.autorise = false
        let mt = try monterGroupes(menus: true)
        try grouper([f10, f20])
        let dupliquer = try element(menu(mt, en: logo(mt, "A", f10, bureau: 1)), "Dupliquer le groupe")
        XCTAssertFalse(dupliquer.isEnabled)
        XCTAssertEqual(dupliquer.toolTip, MenusContextuels.sansAccessibilite)
    }

    // MARK: - Aperçu groupé

    func testApercuGroupe_toutesLesFenetresDuGroupeSousSonNom() throws {
        let groupes = Groupes(memoire: nil)
        let mt = MontageApercus(groupes: groupes)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        groupes.creer([
            Fenetre(id: 12, pid: 2, bundle: "autre"),
            Fenetre(id: 30, pid: 1, bundle: "app"),
            Fenetre(id: 10, pid: 1, bundle: "app"),
        ], nom: "Travail")
        try mt.survolerLogo(12)
        // Superposées de la plus en arrière à la plus en avant (ordre d'usage récent de l'index : 10, 12, 30).
        XCTAssertEqual(mt.apercus?.fenetres.map(\.id), [30, 12, 10], "toutes ses fenêtres de l'écran, pas la 11")
        XCTAssertEqual(mt.apercus?.panel.vue.texteEntete, "Travail")
        XCTAssertEqual(mt.apercus?.bureauDe[30], 3, "chaque miniature garde son bureau")
        XCTAssertEqual(mt.apercus?.panel.vue.accessibilityLabel(), "Fenêtres du groupe Travail")
        // Un autre logo du groupe, sur une autre pastille : les mêmes miniatures.
        let ouverts = mt.apercus?.ouverts
        mt.barres.survolerLogo(identifiant: "A", index: 2, fenetre: 30)
        XCTAssertEqual(mt.apercus?.ouverts?.groupe?.id, ouverts?.groupe?.id)
        XCTAssertEqual(mt.apercus?.fenetres.map(\.id), [30, 12, 10])
    }

    func testApercuGroupe_unSeulCadre_fenetresASaPlace() throws {
        let groupes = Groupes(memoire: nil)
        let mt = MontageApercus(groupes: groupes)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        groupes.creer([Fenetre(id: 10, pid: 1, bundle: "app"), Fenetre(id: 11, pid: 1, bundle: "app")], nom: "Travail")
        try mt.survolerLogo(10)
        let vue = try XCTUnwrap(mt.apercus?.panel.vue)
        let disposition = try XCTUnwrap(vue.disposition)
        let commun = try XCTUnwrap(disposition.cadreCommun, "un seul cadre")
        // 10 : (50100, 100, 800 × 500) ; 11 : (50200, 150, 400 × 600) ; englobant 800 × 650.
        XCTAssertEqual(mt.apercus?.fenetres.map(\.id), [11, 10], "10 la plus en avant, dessinée en dernier")
        XCTAssertEqual(commun.width / commun.height, 800 / 650, accuracy: 0.01, "proportions gardées")
        let image11 = disposition.images[0]
        let image10 = disposition.images[1]
        XCTAssertEqual(image10.minX, commun.minX, accuracy: 1)
        XCTAssertEqual(image10.minY, commun.minY, accuracy: 1)
        XCTAssertEqual(image10.width / commun.width, 1, accuracy: 0.01)
        XCTAssertEqual(image11.minX - commun.minX, 100 * commun.width / 800, accuracy: 1, "à sa place")
        XCTAssertEqual(image11.height, 600 * commun.width / 800, accuracy: 1, "à l'échelle")
        XCTAssertTrue(vue.calquesMiniatures.allSatisfy(\.titre.isHidden), "les titres vont dans la légende")
        // Un point couvert par les deux : la plus en avant (10).
        let commun10et11 = CGPoint(x: image11.midX, y: image10.maxY - 2)
        XCTAssertEqual(disposition.cellule(a: commun10et11), 1)
        // 11 remontée au-dessus des autres est dessinée devant : c'est elle qui est prise.
        XCTAssertEqual(disposition.cellule(a: commun10et11, devant: 0), 0, "la miniature remontée")
        let seule10 = CGPoint(x: image10.maxX - 2, y: image10.minY + 2)
        XCTAssertEqual(disposition.cellule(a: seule10, devant: 0), 1, "hors de la remontée : celle sous le point")
        XCTAssertEqual(vue.groupe.texteLegende, "Document 1", "la fenêtre du logo survolé")
        vue.suivre(point: CGPoint(x: image11.midX, y: image11.maxY - 2))
        XCTAssertEqual(vue.groupe.texteLegende, "App 1", "le titre de la fenêtre survolée (11 n'en a pas)")
        XCTAssertEqual(vue.accessibilityChildren()?.count, 3, "le bouton « Modifier le groupe » et deux fenêtres")
        XCTAssertEqual(
            (vue.accessibilityChildren()?.first as? NSAccessibilityElement)?.accessibilityLabel(),
            "Modifier le groupe"
        )
    }

    func testApercuGroupe_boutonModifier_ouvreLeRenommageAvecLaPalette() throws {
        let groupes = Groupes(memoire: nil)
        let mt = MontageApercus(groupes: groupes)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        var demandes: [UUID] = []
        mt.barres.groupesBarres.demanderNom = { groupe, _, _, _ in
            demandes.append(groupe)
            return nil
        }
        let groupe = try XCTUnwrap(groupes.creer(
            [Fenetre(id: 10, pid: 1, bundle: "app"), Fenetre(id: 11, pid: 1, bundle: "app")],
            nom: "Travail"
        ))
        try mt.survolerLogo(10)
        let vue = try XCTUnwrap(mt.apercus?.panel.vue)
        let crayon = try XCTUnwrap(vue.groupe.zoneCrayon)
        XCTAssertLessThan(crayon.maxY, DispositionApercus.hauteurEntete + 8, "dans l'en-tête")
        // VoiceOver le trouve là où il est, même déplacé avec le bord du panneau.
        vue.groupe.recalerCrayon(largeur: 400)
        XCTAssertEqual(vue.groupe.bouton.accessibilityFrame(), vue.cadreEcran(vue.groupe.crayon.frame))
        vue.groupe.recalerCrayon(largeur: vue.bounds.width)
        vue.cliquer(a: CGPoint(x: crayon.midX, y: crayon.midY))
        XCTAssertEqual(demandes, [groupe.id])
        XCTAssertNil(mt.apercus?.ouverts, "le panneau laisse la place au renommage")
        XCTAssertTrue(mt.actions.premierPlan.isEmpty, "pas un clic sur une fenêtre")
    }

    func testApercuGroupe_clicSurUneFenetre_toutLeGroupeEtElleDevant() async throws {
        let groupes = Groupes(memoire: nil)
        let mt = MontageApercus(groupes: groupes)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        groupes.creer([Fenetre(id: 10, pid: 1, bundle: "app"), Fenetre(id: 11, pid: 1, bundle: "app")], nom: "Travail")
        try mt.survolerLogo(10)
        let rang = try XCTUnwrap(mt.apercus?.fenetres.firstIndex { $0.id == 11 })
        mt.apercus?.cliquer(rang)
        mt.espaces.ecrans = [Fabrique.bureaux("A", [1, 2, 3], actif: 2), Fabrique.bureaux("B", [7, 8], actif: 7)]
        let limite = Date().addingTimeInterval(3)
        while mt.actions.groupesDevant.isEmpty, Date() < limite {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(mt.actions.groupesDevant.first?.first, 11, "la fenêtre cliquée en tête : devant, avec le focus")
        XCTAssertEqual(Set(mt.actions.groupesDevant.first ?? []), [10, 11], "tout le groupe")
    }

    func testApercuDUneApp_niCadreCommunNiBouton() throws {
        let groupes = Groupes(memoire: nil)
        let mt = MontageApercus(groupes: groupes)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        try mt.survolerLogo(11)
        let vue = try XCTUnwrap(mt.apercus?.panel.vue)
        XCTAssertNil(vue.disposition?.cadreCommun)
        XCTAssertNil(vue.groupe.zoneCrayon)
        XCTAssertFalse(vue.calquesMiniatures.contains { $0.titre.isHidden })
    }

    func testApercuGroupe_unLogoHorsDuGroupe_lesAppercusHabituels() throws {
        let groupes = Groupes(memoire: nil)
        let mt = MontageApercus(groupes: groupes)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        groupes.creer([Fenetre(id: 12, pid: 2, bundle: "autre"), Fenetre(id: 30, pid: 1, bundle: "app")], nom: nil)
        try mt.survolerLogo(11)
        XCTAssertEqual(mt.apercus?.fenetres.map(\.id), [10, 11])
        XCTAssertEqual(mt.apercus?.panel.vue.texteEntete, "")
    }

    func testApercuGroupe_fenetreFermee_lesMiniaturesSuivent() throws {
        let groupes = Groupes(memoire: nil)
        let mt = MontageApercus(groupes: groupes)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        groupes.creer([
            Fenetre(id: 10, pid: 1, bundle: "app"),
            Fenetre(id: 12, pid: 2, bundle: "autre"),
            Fenetre(id: 30, pid: 1, bundle: "app"),
        ], nom: nil)
        try mt.survolerLogo(10)
        mt.index.fenetresParBureau[3] = []
        // Souris sur la barre : rien ne glisse, la fenêtre fermée est estompée.
        mt.barres.rafraichir()
        XCTAssertEqual(mt.apercus?.fenetres.map(\.id), [30, 12, 10])
        XCTAssertEqual(mt.apercus?.panel.vue.miniaturesEstompees, [0])
        mt.sourisAilleurs()
        mt.barres.verifierSouris()
        try mt.survolerLogo(10)
        XCTAssertEqual(mt.apercus?.fenetres.map(\.id), [12, 10], "prochaine ouverture : à neuf")
    }
}
