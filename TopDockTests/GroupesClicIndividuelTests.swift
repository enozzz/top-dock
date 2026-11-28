import XCTest
@testable import TopDock

/// « Le groupe est au premier plan » : sur ce bureau, toutes ses fenêtres sont au-dessus de toute fenêtre
/// hors groupe (ordre de CGWindowList, couche 0).
final class GroupeDevantTests: XCTestCase {
    func testGroupeDevant() {
        let groupe: Set<CGWindowID> = [10, 12]
        XCTAssertTrue(OrdreGroupes.groupeDevant(groupe, ordre: [12, 10, 11]))
        XCTAssertTrue(OrdreGroupes.groupeDevant(groupe, ordre: [10, 12]), "rien d'autre sur le bureau")
        XCTAssertTrue(OrdreGroupes.groupeDevant(groupe, ordre: [10, 11]), "12 sur un autre bureau")
        XCTAssertFalse(OrdreGroupes.groupeDevant(groupe, ordre: [12, 11, 10]), "une fenêtre étrangère entre elles")
        XCTAssertFalse(OrdreGroupes.groupeDevant(groupe, ordre: [11, 12, 10]), "une fenêtre étrangère devant")
        XCTAssertFalse(OrdreGroupes.groupeDevant(groupe, ordre: [11]), "aucune fenêtre du groupe")
        XCTAssertFalse(OrdreGroupes.groupeDevant(groupe, ordre: []))
    }

    func testClicSurLogoGroupe() {
        let groupe: Set<CGWindowID> = [10, 12]
        XCTAssertEqual(OrdreGroupes.clicSurLogoGroupe(10, groupe: groupe, ordre: [11, 10, 12]), .groupe)
        XCTAssertEqual(OrdreGroupes.clicSurLogoGroupe(10, groupe: groupe, ordre: [12, 10, 11]), .fenetre)
        XCTAssertEqual(OrdreGroupes.clicSurLogoGroupe(12, groupe: groupe, ordre: [12, 10, 11]), .rien)
    }
}

/// Clic sur un logo groupé : tout le groupe s'il n'est pas devant ; s'il y est, cette fenêtre seule (les
/// autres ne bougent pas), ou rien si elle est déjà en tête.
@MainActor
final class GroupesClicIndividuelTests: BancGroupes {
    private func monterGroupeDevant(_ ordre: [CGWindowID]) throws -> Montage {
        let mt = try monterGroupes()
        try grouper([f10, f12])
        mt.fenetres.affichage = ordre.map { Fabrique.description($0, pid: $0 == 12 ? 5 : 4) }
        return mt
    }

    func testGroupePasDevant_leClicAmeneToutLeGroupe() async throws {
        let mt = try monterGroupeDevant([11, 10, 12])
        mt.barres.cliquerLogo(identifiant: "A", index: 0, fenetre: 10)
        await avancer(jusqua: "groupe devant") { mt.actions.groupesDevant.count == 1 }
        XCTAssertEqual(mt.actions.groupesDevant, [[10, 12]], "tout le groupe, celui de gauche devant")
    }

    func testGroupeDevant_leClicNeMetDevantQueSaFenetre() async throws {
        let mt = try monterGroupeDevant([12, 10, 11])
        mt.barres.cliquerLogo(identifiant: "A", index: 0, fenetre: 10)
        await avancer(jusqua: "fenêtre devant") { !mt.actions.premierPlan.isEmpty }
        XCTAssertEqual(mt.actions.premierPlan.map(\.id), [10], "cette fenêtre seule")
        XCTAssertTrue(mt.actions.groupesDevant.isEmpty, "le groupe ne bouge pas")
    }

    func testMiniature_groupeDejaDevant_toutLeGroupeElleEnTete() async throws {
        let mt = try monterGroupeDevant([12, 10, 11])
        mt.barres.afficherOuGroupe(f10, identifiant: "A", index: 0, enTete: true)
        await avancer(jusqua: "groupe devant") { mt.actions.groupesDevant.count == 1 }
        XCTAssertEqual(mt.actions.groupesDevant, [[10, 12]], "tout le groupe, la fenêtre cliquée en tête")
    }

    func testMiniatureDUnAutreEcran_toutLeGroupeElleEnTete() async throws {
        let mt = try monterGroupeDevant([11, 10, 12])
        let bureau = try XCTUnwrap(mt.barres.barres["A"]?.contenus.first?.bureau)
        mt.barres.rejoindreEtAfficher(f12, bureau: bureau, enTete: true)
        await avancer(jusqua: "groupe devant") { mt.actions.groupesDevant.count == 1 }
        XCTAssertEqual(mt.actions.groupesDevant, [[12, 10]])
    }

    func testGroupeDevant_fenetreDejaEnTete_rienNeBouge() async throws {
        let mt = try monterGroupeDevant([12, 10, 11])
        mt.fenetres.pidAppDevant = 5
        mt.barres.cliquerLogo(identifiant: "A", index: 0, fenetre: 12)
        await avancer(jusqua: "décision prise") { mt.barres.groupesBarres.decisionClic == nil }
        await attente.avancer(.milliseconds(400))
        XCTAssertTrue(mt.actions.premierPlan.isEmpty)
        XCTAssertTrue(mt.actions.groupesDevant.isEmpty)
    }

    /// La fenêtre est déjà en tête, mais son app n'est pas au premier plan : elle y passe.
    func testGroupeDevant_fenetreEnTete_appPasDevant_saFenetreEtLeFocus() async throws {
        let mt = try monterGroupeDevant([12, 10, 11])
        mt.fenetres.pidAppDevant = 4
        mt.barres.cliquerLogo(identifiant: "A", index: 0, fenetre: 12)
        await avancer(jusqua: "fenêtre devant") { !mt.actions.premierPlan.isEmpty }
        XCTAssertEqual(mt.actions.premierPlan.map(\.id), [12])
        XCTAssertTrue(mt.actions.groupesDevant.isEmpty)
    }

    /// La lecture de l'ordre est lente ; un clic sur une pastille entre-temps l'abandonne.
    func testDecisionLente_unClicSurUnePastilleLAbandonne() async throws {
        let mt = try monterGroupeDevant([11, 10, 12])
        mt.fenetres.delaiAffichees = 0.3
        mt.barres.cliquerLogo(identifiant: "A", index: 0, fenetre: 10)
        XCTAssertNotNil(mt.barres.groupesBarres.decisionClic)
        mt.barres.cliquer(identifiant: "A", index: 1)
        XCTAssertNil(mt.barres.groupesBarres.decisionClic, "abandonnée")
        try await Task.sleep(for: .milliseconds(600))
        await attente.avancer(.milliseconds(400))
        XCTAssertTrue(mt.actions.groupesDevant.isEmpty, "le groupe ne passe pas devant après coup")
        XCTAssertTrue(mt.actions.premierPlan.isEmpty)
    }

    /// Décision lente, puis la souris sort de la barre ou entre sur une autre pastille. Le
    /// bureau est validé dès le clic (aucun clic perdu), et la décision ne change plus de bureau (ni
    /// aller-retour) : seul le groupe passe devant.
    func testDecisionLente_puisSortieOuAutrePastille_niAllerRetourNiClicPerdu() async throws {
        for autrePastille in [false, true] {
            let mt = try monterGroupeDevant([11, 10, 12])
            mt.fenetres.delaiAffichees = 0.3
            let bureau = try XCTUnwrap(mt.barres.barres["A"]?.contenus.first?.bureau)
            let avant = mt.demandes.count
            mt.barres.cliquerLogo(identifiant: "A", index: 0, fenetre: 10)
            XCTAssertNotNil(mt.barres.groupesBarres.decisionClic, "décision en cours")
            XCTAssertEqual(mt.barres.retenus["A"]?.bureau, bureau, "bureau validé tout de suite")
            if autrePastille {
                mt.barres.entrer(identifiant: "A", index: 1)
            }
            mt.sourisAilleurs()
            mt.barres.sortir()
            await avancer(jusqua: "groupe devant") { mt.actions.groupesDevant.count == 1 }
            await attente.avancer(.milliseconds(400))
            XCTAssertNil(mt.barres.groupesBarres.decisionClic, "décision finie")
            XCTAssertEqual(mt.actions.groupesDevant, [[10, 12]], "le clic n'est pas perdu")
            let suite = Array(mt.demandes.dropFirst(avant))
            XCTAssertTrue(suite.allSatisfy { $0 == bureau }, "autre pastille \(autrePastille) : bascules \(suite)")
            XCTAssertEqual(mt.barres.retenus["A"]?.bureau, bureau, "on reste sur le bureau du clic")
        }
    }

    /// Constaté : la fenêtre de droite, mise devant seule
    /// juste avant, est devenue la plus récente pendant le survol (disposition figée : ses logos ne bougent
    /// pas). Au clic, le survol finit et la barre se redispose avant la décision (lecture de l'ordre hors
    /// du fil principal) : l'ordre des logos lu ensuite mettait celle de droite tout devant, avec le focus.
    /// Celui de gauche est celui que la barre montrait au clic.
    func testClicPendantUnSurvol_logosReordonnesApres_leGaucheEstCeluiDuClic() async throws {
        let mt = try monterGroupeDevant([11, 10, 12])
        mt.fenetres.delaiAffichees = 0.1
        try mt.sourisSurLaBarre("A")
        // Le groupe vient de redisposer la barre sous la souris : on attend comme elle.
        mt.barres.barres["A"]?.ignorerJusqua = .distantPast
        mt.barres.entrer(identifiant: "A", index: 0)
        XCTAssertTrue(mt.barres.enSurvol)
        // 12 devient la plus récente pendant le survol : la disposition reste figée.
        mt.index.fenetresParBureau[1] = [f12, f10, f11]
        mt.barres.rafraichir()
        XCTAssertEqual(mt.barres.logosGaucheADroite("A").prefix(2), [10, 12], "logos figés sous la souris")
        mt.barres.cliquerLogo(identifiant: "A", index: 0, fenetre: 12)
        // Survol fini : la barre se redispose avant la fin de la décision.
        mt.barres.rafraichir()
        XCTAssertEqual(mt.barres.logosGaucheADroite("A").prefix(2), [12, 10], "logos redisposés")
        await avancer(jusqua: "groupe devant") { mt.actions.groupesDevant.count == 1 }
        XCTAssertEqual(mt.actions.groupesDevant, [[10, 12]], "celui de gauche au clic devant, avec le focus")
    }
}

/// Aperçu groupé : la miniature de la fenêtre visée (logo ou miniature sous la souris) passe au-dessus des
/// autres, avec la surbrillance, sans nouvelle capture ; elle redescend quand la souris s'en va.
@MainActor
final class ApercuGroupeDevantTests: XCTestCase {
    func testLaMiniatureDuLogoSurvoleRemonte_sansNouvelleCapture() throws {
        let groupes = Groupes(memoire: nil)
        let mt = MontageApercus(groupes: groupes)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        groupes.creer([Fenetre(id: 10, pid: 1, bundle: "app"), Fenetre(id: 11, pid: 1, bundle: "app")], nom: "Travail")
        try mt.survolerLogo(11)
        let vue = try XCTUnwrap(mt.apercus?.panel.vue)
        let rangDe = { (id: CGWindowID) in mt.apercus?.fenetres.firstIndex { $0.id == id } }
        let rang11 = try XCTUnwrap(rangDe(11))
        let rang10 = try XCTUnwrap(rangDe(10))
        XCTAssertEqual(vue.miniatureDevant, rang11, "11, sous 10 dans la superposition, remonte")
        XCTAssertEqual(vue.surbrillance(rang11), 1)
        let ouverts = mt.apercus?.ouverts
        let appels = mt.captureur.appels.count
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: 10)
        XCTAssertEqual(vue.miniatureDevant, rang10, "l'autre logo : sa miniature remonte")
        XCTAssertEqual(mt.apercus?.ouverts, ouverts, "même aperçu")
        XCTAssertEqual(mt.captureur.appels.count, appels, "aucune nouvelle capture")
        // Souris sur la miniature de 11 (hors de 10, qui est devant au repos) : elle remonte.
        let disposition = try XCTUnwrap(vue.disposition)
        let image11 = disposition.images[rang11]
        vue.suivre(point: CGPoint(x: image11.midX, y: image11.maxY - 2))
        XCTAssertEqual(vue.miniatureDevant, rang11)
        // Plus rien sous la souris : chacune à sa place.
        vue.suivre(point: CGPoint(x: -100, y: -100))
        mt.quitterLogo()
        XCTAssertNil(vue.miniatureDevant)
    }
}
