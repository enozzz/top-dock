import XCTest
@testable import TopDock

/// Logos : confinés à leur pastille, cibles ouvertes (poubelle, dupliquer), ⌥, autre écran.
@MainActor
final class BarresGesteLogosTests: BancGeste {
    /// Une fenêtre ne change pas de bureau par la barre : le logo ne sort pas de sa pastille, son centre
    /// collé au bord qu'il suit ; rien n'est lancé, le logo revient, sans bulle.
    func testLogoVersUneAutrePastille_resteDansLaSienne() async throws {
        let mt = monter()
        let depart = try logo(mt, "A", f10, bureau: 1)
        let arrivee = try milieu(mt, "A", 1)
        glisser([depart, vers(depart, dx: 5), vers(arrivee, dy: 80)])
        let pastille = try XCTUnwrap(mt.barres.geste.geometrie?.pastille)
        let fantome = try XCTUnwrap(mt.barres.geste.fantome)
        XCTAssertEqual(fantome.position.x, pastille.maxX, accuracy: 0.01, "collé au bord droit")
        XCTAssertEqual(fantome.position.y, pastille.maxY, accuracy: 0.01, "et au bord bas")
        XCTAssertNil(
            mt.barres.etatCouleurs(identifiant: "A", actif: 1, ecranActif: nil, couleurs: .sombre).vu,
            "aucune pastille visée"
        )
        _ = interception.simuler(.glisse, en: vers(depart, dx: 1, dy: 1))
        XCTAssertEqual(mt.barres.geste.fantome?.position, vers(depart, dx: 1, dy: 1), "sous la souris dans la pastille")
        let neutre = vers(depart, dy: 80)
        _ = interception.simuler(.glisse, en: neutre)
        relacher(neutre)
        XCTAssertTrue(rangement.demandes.isEmpty)
        XCTAssertFalse(mt.barres.operationEnCours)
        XCTAssertTrue(bulles.isEmpty, "plus d'indice")
        await attendreQue("logo revenu") { mt.barres.barres["A"]?.panel.vue.logoCache(10, bureau: 1) == false }
    }

    /// Les cibles s'ouvrent dans la pastille d'origine, qui s'élargit sans déplacer ses logos ; elles
    /// disparaissent à la fin du geste et la pastille reprend sa largeur.
    func testCibles_ouvertesPendantLeGeste_puisRefermees() throws {
        let menusApps = MenusAppsFactices()
        let mt = monter(menusApps: menusApps)
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let largeur = try XCTUnwrap(vue.cadrePastille(bureau: 1)).width
        let voisin = try logo(mt, "A", f11, bureau: 1)
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dy: 6)])
        XCTAssertEqual(vue.ciblesMontrees(bureau: 1), [.dupliquer, .poubelle])
        XCTAssertTrue(vue.ciblesMontrees(bureau: 2).isEmpty, "seulement la pastille d'origine")
        let ouverte = try XCTUnwrap(vue.cadrePastille(bureau: 1)).width
        let parametres = ParametresMiseEnPage.standard
        XCTAssertEqual(ouverte, largeur + parametres.placeGauche(1) + parametres.placeDroite(1))
        XCTAssertEqual(try logo(mt, "A", f11, bureau: 1), voisin, "les logos restent en place")
        let lignes = mt.barres.lignesDiagnostic().filter { $0.hasPrefix("Cible A ") }
        XCTAssertEqual(lignes.count, 2, "\(lignes)")
        XCTAssertTrue(lignes.contains { $0.hasPrefix("Cible A poubelle : x ") })
        let fantome = try XCTUnwrap(mt.barres.lignesDiagnostic().first { $0.hasPrefix("Fantôme A : centre x ") })
        XCTAssertEqual(fantome.split(separator: " ")[8], "pastille", fantome)
        XCTAssertTrue(fantome.hasSuffix(" cible nulle part (l'objet revient)"), fantome)
        relacher(vers(depart, dy: 6))
        XCTAssertTrue(vue.ciblesMontrees(bureau: 1).isEmpty)
        XCTAssertEqual(try XCTUnwrap(vue.cadrePastille(bureau: 1)).width, largeur)
        XCTAssertTrue(mt.barres.lignesDiagnostic().filter { $0.hasPrefix("Cible ") || $0.hasPrefix("Fantôme") }.isEmpty)
    }

    func testSansMenusDesApps_niDupliquer() throws {
        let mt = monter()
        let depart = try logo(mt, "A", f20, bureau: 2)
        glisser([depart, vers(depart, dy: 6)])
        XCTAssertEqual(mt.barres.barres["A"]?.panel.vue.ciblesMontrees(bureau: 2), [.poubelle])
    }

    func testPoubelle_fermeLaFenetre() async throws {
        let mt = monter()
        let depart = try logo(mt, "A", f20, bureau: 2)
        let poubelle = try glisserSur(mt, depart, .poubelle)
        XCTAssertEqual(mt.barres.geste.cible, .cible(.poubelle))
        XCTAssertEqual(mt.barres.barres["A"]?.panel.vue.cibleAllumee(bureau: 2), .poubelle, "allumée au survol")
        XCTAssertEqual(mt.barres.geste.fantome?.texteEtiquette, "Relâcher pour fermer")
        XCTAssertEqual(mt.barres.geste.fantome?.surLaPoubelle, true)
        relacher(poubelle)
        await finRangement(mt)
        XCTAssertEqual(rangement.demandes, [.fermer([f20], bureau: 2, ecran: "A", retour: 1)])
        XCTAssertEqual(annonces.last, "Fenêtre de App 6 fermée")
    }

    /// La souris poussée loin à droite, hors de la pastille : le fantôme reste collé au bord, sur la
    /// poubelle, mais c'est le geste « vers un autre bureau » : aucun chargement, même longtemps.
    func testPoubelle_parLeBordDroit_aucunChargement() throws {
        let mt = monter()
        let depart = try logo(mt, "A", f10, bureau: 1)
        let loin = vers(depart, dx: 2000, dy: 300)
        glisser([depart, vers(depart, dy: 6), loin])
        let pastille = try XCTUnwrap(mt.barres.geste.geometrie?.pastille)
        XCTAssertEqual(mt.barres.geste.fantome?.position.x, pastille.maxX, "collé au bord, sur la poubelle")
        horloge.date = horloge.date.addingTimeInterval(2)
        _ = interception.simuler(.glisse, en: loin)
        XCTAssertEqual(mt.barres.geste.cible, .aucune)
        XCTAssertEqual(mt.barres.geste.etatChargement, .aucun)
    }

    func testOptionVisible_nombreSurLeFantome_poubelleFermeToutesLesFenetresDeLApp() async throws {
        let mt = monter()
        let depart = try logo(mt, "A", f11, bureau: 1)
        glisser([depart, vers(depart, dx: 5)])
        XCTAssertNil(mt.barres.geste.fantome?.nombreMontre)
        modificateurs = .option
        let poubelle = try cible(mt, .poubelle)
        _ = interception.simuler(.glisse, en: poubelle)
        XCTAssertEqual(mt.barres.geste.fantome?.nombreMontre, 2, "lu à chaque glissement")
        XCTAssertEqual(mt.barres.geste.fantome?.texteEtiquette, "Maintenir pour fermer 2 fenêtres")
        tenirSurLaCible(poubelle)
        relacher(poubelle)
        await finRangement(mt)
        XCTAssertEqual(
            rangement.demandes,
            [.fermer([f10, f11], bureau: 1, ecran: "A", retour: 1)],
            "les deux fenêtres de l'app 4, pas celle de l'app 5"
        )
    }

    /// Lâché aussitôt sur la poubelle, avant qu'elle soit armée : rien n'est fermé, le logo revient.
    func testLacherRapideSurLaPoubelle_rienNEstFerme() async throws {
        let mt = monter()
        let depart = try logo(mt, "A", f20, bureau: 2)
        _ = interception.simuler(.appui(.gauche), en: depart)
        _ = interception.simuler(.glisse, en: vers(depart, dy: 6))
        let poubelle = try cible(mt, .poubelle)
        _ = interception.simuler(.glisse, en: poubelle)
        relacher(poubelle)
        await finRangement(mt)
        XCTAssertTrue(rangement.demandes.isEmpty)
    }

    func testConfirmationDeLApp_bulle() async throws {
        let mt = monter()
        rangement.bilan = BilanRangement(reussis: 0, total: 1, enAttente: 1)
        let depart = try logo(mt, "A", f20, bureau: 2)
        try relacher(glisserSur(mt, depart, .poubelle))
        await finRangement(mt)
        XCTAssertEqual(bulles.last, "App 6 demande une confirmation")
    }

    /// « Dupliquer » d'un logo : une nouvelle fenêtre de son app, par le chemin du menu.
    func testDupliquer_nouvelleFenetreDeLApp() async throws {
        let menusApps = MenusAppsFactices()
        menusApps.menus = [2: [ElementMenuApp("Nouvelle fenêtre", touche: "N")]]
        let mt = monter(menusApps: menusApps)
        let depart = try logo(mt, "A", f10, bureau: 1)
        let point = try glisserSur(mt, depart, .dupliquer)
        XCTAssertEqual(mt.barres.geste.fantome?.texteEtiquette, "Relâcher pour ouvrir une nouvelle fenêtre")
        XCTAssertEqual(mt.barres.geste.fantome?.surLaPoubelle, false)
        relacher(point)
        await attendreQue("premier plan demandé") { mt.actions.premierPlan == [self.f10] }
        await attente.avancer(.milliseconds(200))
        await attendreQue("élément activé") {
            menusApps.actives == [CheminMenu(menu: 2, elements: [0], titre: "Nouvelle fenêtre")]
        }
        XCTAssertTrue(rangement.demandes.isEmpty)
    }

    func testDupliquer_sansNouvelleFenetre_laBulleLeDit() async throws {
        let menusApps = MenusAppsFactices()
        let mt = monter(menusApps: menusApps)
        let depart = try logo(mt, "A", f10, bureau: 1)
        try relacher(glisserSur(mt, depart, .dupliquer))
        await attendreQue("bulle") { !self.bulles.isEmpty }
        XCTAssertEqual(bulles, ["App 4 ne propose pas de nouvelle fenêtre"])
        XCTAssertTrue(menusApps.actives.isEmpty)
    }

    /// Vers l'autre écran (à droite) : le logo reste collé au bord droit de sa pastille, sur la poubelle ;
    /// ramené hors des cibles et lâché, rien.
    func testLogoVersLAutreEcran_resteSurSonEcran() throws {
        let mt = monter()
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dy: 6), vers(depart, dx: -300)])
        XCTAssertEqual(mt.barres.geste.cible, .aucune, "sans menus des apps, rien à gauche")
        _ = try interception.simuler(.glisse, en: milieu(mt, "B", 1))
        XCTAssertEqual(mt.barres.geste.cible, .aucune, "souris hors de la pastille : la poubelle ne s'arme pas")
        let pastille = try XCTUnwrap(mt.barres.geste.geometrie?.pastille)
        XCTAssertEqual(mt.barres.geste.fantome?.position.x, pastille.maxX, "sur l'écran A")
        let neutre = vers(depart, dy: 80)
        _ = interception.simuler(.glisse, en: neutre)
        relacher(neutre)
        XCTAssertTrue(rangement.demandes.isEmpty)
        XCTAssertTrue(bulles.isEmpty)
    }

    func testFantomeGardeJusquALaFinDeSonAnimation() async throws {
        let mt = monter()
        let depart = try logo(mt, "A", f10, bureau: 1)
        let ailleurs = vers(depart, dy: 50)
        glisser([depart, vers(depart, dy: 6), ailleurs])
        let fantome = try XCTUnwrap(mt.barres.geste.fantome)
        relacher(ailleurs)
        XCTAssertEqual(mt.barres.geste.fantomesSortants.count, 1, "gardé pendant son retour")
        await attendreQue("fantôme retiré") { mt.barres.geste.fantomesSortants.isEmpty }
        XCTAssertFalse(fantome.panel.isVisible)
    }

    /// Lâché nulle part, la souris restée sur la barre : pas de prévisualisation avant une sortie.
    func testLacheNullePart_pasDePrevisualisationAvantLaSortie() throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        let depart = try logo(mt, "A", f10, bureau: 1)
        let arrivee = vers(depart, dy: 80)
        glisser([depart, vers(depart, dy: 6), arrivee])
        relacher(arrivee)
        XCTAssertTrue(mt.barres.ignorerJusquaSortie)
        mt.barres.entrer(identifiant: "A", index: 2)
        XCTAssertTrue(mt.demandes.isEmpty, "pas de bascule vers le bureau 3")
    }

    /// « Icônes seules » : la pastille unique mêle les bureaux, la fenêtre est fermée sur le sien.
    func testIconesSeules_poubelle_fermeSurLeBureauDeLaFenetre() async throws {
        let mt = monter()
        mt.barres.reglages.contenu = .iconesSeules
        mt.barres.rafraichir(force: true)
        mt.barres.publierZones()
        let bureau = try XCTUnwrap(mt.barres.barres["A"]?.contenus.first?.bureau)
        let depart = try logo(mt, "A", f20, bureau: bureau)
        try relacher(glisserSur(mt, depart, .poubelle))
        await finRangement(mt)
        XCTAssertEqual(rangement.demandes, [.fermer([f20], bureau: 2, ecran: "A", retour: 1)])
    }

    /// Les fenêtres de deux bureaux d'un coup : chacune sur le sien.
    func testIconesSeules_menu_fermeChaqueFenetreSurSonBureau() async {
        let mt = monter()
        mt.barres.reglages.contenu = .iconesSeules
        mt.barres.rafraichir(force: true)
        mt.barres.fermerFenetres([f10, f20], bureau: 1)
        await finRangement(mt)
        XCTAssertEqual(rangement.demandes, [
            .fermer([f10], bureau: 1, ecran: "A", retour: nil),
            .fermer([f20], bureau: 2, ecran: "A", retour: 1),
        ])
        XCTAssertTrue(mt.actions.fermees.isEmpty)
    }

    /// Unifiées, elles mêlent aussi les autres écrans : une fenêtre d'un bureau caché du B y est fermée, et l'écran B
    /// revient à son bureau.
    func testIconesSeulesUnifiees_fenetreDUnAutreEcran_fermeeSurSonBureau() async throws {
        let mt = monter()
        let f80 = Fenetre(id: 80, pid: 7, bundle: "app.d")
        mt.index.fenetresParBureau[8] = [f80]
        mt.barres.reglages.contenu = .iconesSeules
        mt.barres.reglages.porteeIconesSeules = .unifie
        mt.barres.rafraichir(force: true)
        mt.barres.publierZones()
        let depart = try logo(mt, "A", f80, bureau: 1)
        try relacher(glisserSur(mt, depart, .poubelle))
        await finRangement(mt)
        XCTAssertEqual(rangement.demandes, [.fermer([f80], bureau: 8, ecran: "B", retour: 7)])

        let deja = rangement.demandes.count
        mt.barres.fermerFenetres([f10, f80, f20], bureau: 1)
        await finRangement(mt)
        XCTAssertEqual(Array(rangement.demandes.dropFirst(deja)), [
            .fermer([f10], bureau: 1, ecran: "A", retour: nil),
            .fermer([f20], bureau: 2, ecran: "A", retour: 1),
            .fermer([f80], bureau: 8, ecran: "B", retour: 7),
        ])
        XCTAssertTrue(mt.actions.fermees.isEmpty)
    }

    /// Une fenêtre seule pas fermée : au singulier.
    func testMessageDeFermeture_uneSeuleFenetre() {
        let echec = BarresController.messageFermetureGroupee(BilanRangement(total: 1), attente: nil, nom: "Notes")
        XCTAssertEqual(echec.texte, "La fenêtre n'a pas pu être fermée")
        let deux = BarresController.messageFermetureGroupee(BilanRangement(total: 2), attente: nil, nom: "Notes")
        XCTAssertEqual(deux.texte, "Les fenêtres n'ont pas pu être fermées")
    }

    /// Une opération a commencé pendant le geste (bureau créé, fermeture au clavier) : le dépôt n'en lance pas une
    /// seconde, l'objet revient.
    func testDepotPendantUneOperation_rien() async throws {
        let mt = monter()
        var bips = 0
        mt.barres.geste.bip = { bips += 1 }
        let depart = try logo(mt, "A", f20, bureau: 2)
        let poubelle = try glisserSur(mt, depart, .poubelle)
        rangement.immediat = false
        lancerFermeture(mt)
        await attendreQue("fermeture en cours") { self.rangement.enCours }
        let demandes = rangement.demandes
        relacher(poubelle)
        XCTAssertEqual(rangement.demandes, demandes)
        XCTAssertEqual(bips, 1)
        rangement.finir()
        await finRangement(mt)
        XCTAssertEqual(rangement.demandes, demandes)
    }

    /// Survol en attente de son délai : l'appui le remplace, le bureau ne change pas sous la main.
    func testAppuiPendantLeDelaiDuSurvol_leBureauNeChangePas() async throws {
        let mt = monter()
        mt.barres.reglages.survol = .basculeInstantanee
        mt.barres.reglages.delaiSurvolPastille = 0.3
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        XCTAssertNotNil(mt.barres.entreeDifferee)
        let depart = try logo(mt, "A", f20, bureau: 2)
        XCTAssertTrue(interception.simuler(.appui(.gauche), en: depart))
        await attente.avancer(.milliseconds(400))
        XCTAssertEqual(mt.demandes, [])
        XCTAssertNil(mt.barres.entreeDifferee)
    }

    /// « Aller au bureau 3 » tapé pendant le délai du survol : la pastille sous la souris ne reprend pas l'écran.
    func testRaccourciPendantLeDelaiDuSurvol_onResteSurLeBureauDemande() async throws {
        let mt = monter()
        mt.barres.reglages.survol = .basculeInstantanee
        mt.barres.reglages.delaiSurvolPastille = 0.3
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        XCTAssertNotNil(mt.barres.entreeDifferee)
        mt.barres.allerAuBureau(numero: 3)
        await attente.avancer(.milliseconds(400))
        XCTAssertEqual(mt.demandes, [3])
    }
}
