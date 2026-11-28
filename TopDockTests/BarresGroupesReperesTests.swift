import XCTest
@testable import TopDock

/// Repères des groupes et de la sélection sous la loupe, lisibilité sur un bureau non affiché, nom dans
/// la bulle de la loupe, fenêtres fantômes, sélection gardée par les actions d'un groupe.
@MainActor
final class BarresGroupesReperesTests: BancGroupes {
    // MARK: - Loupe

    func testLoupe_vingtPositionsPuisRetour_fondEtAnneauIntacts() throws {
        let mt = try monterGroupes()
        try grouper([f10, f12])
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        let vue = try vue(mt)
        let calques = try XCTUnwrap(vue.calques(du: 1))
        let fond = try XCTUnwrap(vue.repereGroupe(logo: 10, bureau: 1))
        let anneau = try XCTUnwrap(vue.repere(logo: 10, bureau: 1))
        let fondAvant = fond.frame
        let anneauAvant = anneau.frame
        let largeur = calques.fond.bounds.width
        for pas in 0 ..< 20 {
            let pointeur = 24.37 + CGFloat(pas) * (largeur - 30) / 19 + 0.013 * CGFloat(pas)
            calques.loupe(Loupe(), pointeur: pointeur)
            // Sous la loupe, les logos du groupe sont soudés et le fond les suit.
            let logo10 = try XCTUnwrap(calques.logos[10]?.frame)
            let logo12 = try XCTUnwrap(calques.logos[12]?.frame)
            XCTAssertEqual(logo10.width, logo12.width, accuracy: 0.001, "même agrandissement")
            XCTAssertEqual(logo12.minX - logo10.maxX, 3, accuracy: 0.001, "écart du repos gardé")
            let attendu = logo10.union(logo12).insetBy(dx: -1.5, dy: -1.5)
            XCTAssertEqual(fond.frame.minX, attendu.minX, accuracy: 0.001, "le fond suit les logos agrandis")
            XCTAssertEqual(fond.frame.maxX, attendu.maxX, accuracy: 0.001)
            XCTAssertEqual(fond.frame.maxY, attendu.maxY, accuracy: 0.001, "et grossit vers le bas avec eux")
            XCTAssertEqual(anneau.frame.width, logo10.width + 4, accuracy: 0.001)
        }
        calques.loupe(nil, pointeur: 0)
        XCTAssertEqual(fond.frame, fondAvant, "aucune erreur cumulée")
        XCTAssertEqual(anneau.frame, anneauAvant)
        XCTAssertEqual(anneau.frame, try XCTUnwrap(calques.logos[10]?.frame).insetBy(dx: -2, dy: -2))
    }

    func testLoupe_cadresDesClicsSurLeGroupeSoude() throws {
        let mt = try monterGroupes()
        try grouper([f10, f12])
        let calques = try XCTUnwrap(vue(mt).calques(du: 1))
        let repos = try XCTUnwrap(calques.logos[12]?.frame)
        let pointee = calques.loupe(Loupe(), pointeur: repos.midX)
        XCTAssertEqual(pointee?.0.id, 12)
        let agrandi = try XCTUnwrap(calques.logos[10]?.frame)
        XCTAssertEqual(
            calques.fenetre(a: CGPoint(x: agrandi.midX, y: agrandi.midY)),
            10,
            "le clic lit le cadre agrandi"
        )
        XCTAssertEqual(calques.zonesPrise().map(\.id), [10, 12, 11])
    }

    func testRepereDePastille_suitSaLargeurSansAutoresizing() throws {
        let mt = try monterGroupes()
        try cliquer(pastille(mt, "A", 1), .commande)
        let vue = try vue(mt)
        let anneau = try XCTUnwrap(vue.repere(bureau: 2))
        XCTAssertEqual(anneau.autoresizingMask, [])
        mt.barres.viderSelection()
        try cliquer(pastille(mt, "A", 1), .commande)
        let fond = try XCTUnwrap(vue.calques(du: 2)?.fond)
        XCTAssertEqual(vue.repere(bureau: 2)?.frame, fond.frame.insetBy(dx: -1.5, dy: -1.5))
    }

    // MARK: - Lisibilité

    func testFond_lisibleSurUnBureauNonAffiche() throws {
        let mt = try monterGroupes()
        try grouper([f10, f20])
        let vue = try vue(mt)
        _ = try XCTUnwrap(vue.calques(du: 2)?.logos[20])
        XCTAssertLessThan(try XCTUnwrap(vue.calques(du: 2)).opaciteAffichee(de: 20), 1, "atténué : non affiché")
        let fond = try XCTUnwrap(vue.repereGroupe(logo: 20, bureau: 2))
        XCTAssertTrue(fond.superlayer === vue.calques(du: 2)?.fond, "pas atténué avec le logo")
        XCTAssertEqual(fond.opacity, 1)
        XCTAssertGreaterThan(fond.backgroundColor?.alpha ?? 0, 0.05)
    }

    func testBulleDeLaLoupe_ajouteLeNomDuGroupe() throws {
        let mt = try monterGroupes()
        try grouper([f10, f20], nom: "Travail")
        let vue = try vue(mt)
        XCTAssertEqual(vue.titre?(f10), "App 4 · Travail")
        XCTAssertEqual(vue.titre?(f11), "App 4")
    }

    // MARK: - Fenêtres fantômes

    func testAppQuittee_sesFenetresQuittentLeurGroupe() throws {
        let mt = try monterGroupes()
        try grouper([f10, f11, f12, f20])
        mt.barres.appTerminee(4)
        XCTAssertEqual(groupes.etat.groupes.first?.ids, [12, 20])
        mt.barres.appTerminee(99)
        XCTAssertEqual(groupes.etat.groupes.first?.ids, [12, 20])
    }

    func testAbsenteDejaVerifiee_revueSiSonProcessusNExistePlus() throws {
        let mt = try monterGroupes()
        mt.fenetres.descriptions = [Fabrique.description(20, pid: 6)]
        try grouper([f10, f12, f20])
        mt.index.fenetresParBureau[2] = []
        mt.barres.rafraichir(force: true)
        XCTAssertNotNil(groupes.etat.groupe(de: 20), "vérifiée : elle existe")
        // L'app a quitté sans que la fin ait été vue.
        mt.actions.appsQuittees = [6]
        mt.barres.rafraichir(force: true)
        XCTAssertNil(groupes.etat.groupe(de: 20))
    }

    // MARK: - Glisser

    func testGlisserUnLogoGroupe_sonFondEstCacheAvecLui() async throws {
        let mt = try monterGroupes()
        try grouper([f10, f11])
        let vue = try vue(mt)
        let fond = try XCTUnwrap(vue.repereGroupe(logo: 10, bureau: 1))
        XCTAssertFalse(fond.isHidden)
        let depart = try logo(mt, "A", f10, bureau: 1)
        let arrivee = vers(depart, dy: 80)
        glisser([depart, vers(depart, dx: 5), arrivee])
        XCTAssertTrue(vue.logoCache(10, bureau: 1))
        XCTAssertTrue(fond.isHidden, "pas de fond sous la place vide")
        mt.barres.colorer()
        XCTAssertTrue(try XCTUnwrap(vue.repereGroupe(logo: 10, bureau: 1)).isHidden, "même après une coloration")
        relacher(arrivee)
        await finRangement(mt)
        vue.cacherLogo(10, bureau: 1, false)
        XCTAssertFalse(try XCTUnwrap(vue.repereGroupe(logo: 10, bureau: 1)).isHidden, "remontré avec le logo")
    }

    func testEchapApresLeGlissementDUneSelectionGroupee_logoEtFondRemontres() async throws {
        let mt = try monterGroupes()
        try grouper([f10, f11])
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        try cliquer(logo(mt, "A", f11, bureau: 1), .commande)
        let vue = try vue(mt)
        let depart = try logo(mt, "A", f10, bureau: 1)
        glisser([depart, vers(depart, dx: 5), vers(depart, dy: 80)])
        XCTAssertTrue(vue.logoCache(10, bureau: 1))
        let cadre10 = try XCTUnwrap(vue.calques(du: 1)?.logos[10]?.frame)
        let cadre11 = try XCTUnwrap(vue.calques(du: 1)?.logos[11]?.frame)
        let fond = try XCTUnwrap(vue.repereGroupe(logo: 10, bureau: 1))
        XCTAssertFalse(fond.frame.intersects(cadre10), "le fond n'englobe plus que le logo resté")
        XCTAssertTrue(fond.frame.contains(cadre11))
        echap.appuyer()
        await avancer(jusqua: "logo remontré") { !vue.logoCache(10, bureau: 1) }
        XCTAssertFalse(fond.isHidden)
        XCTAssertTrue(fond.frame.contains(cadre10), "fond rendu au logo remontré")
        XCTAssertTrue(rangement.demandes.isEmpty, "Échap : rien n'est fermé")
    }

    // MARK: - Sélection

    func testActionsDUnGroupe_laSelectionReste() async throws {
        let mt = try monterGroupes()
        let groupe = try grouper([f10, f20])
        try cliquer(logo(mt, "A", f12, bureau: 1), .commande)
        mt.barres.fermerGroupe(groupe.id, ecran: "A")
        XCTAssertEqual(choisies(mt), [12])
        await finRangement(mt)
        XCTAssertEqual(rangement.demandes.count, 2, "un bureau après l'autre")
    }

    // MARK: - Sélection

    func testSelection_unCadreParSerieContigue() throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        let vue = try vue(mt)
        let cadre = try XCTUnwrap(vue.repere(logo: 10, bureau: 1))
        XCTAssertNil(vue.repere(logo: 11, bureau: 1))
        try cliquer(logo(mt, "A", f11, bureau: 1), .commande)
        XCTAssertTrue(vue.repere(logo: 11, bureau: 1) === cadre, "contigus : un seul cadre")
        let calques = try XCTUnwrap(vue.calques(du: 1))
        let attendu = try XCTUnwrap(calques.logos[10]?.frame)
            .union(XCTUnwrap(calques.logos[11]?.frame))
            .insetBy(dx: -2, dy: -2)
        XCTAssertEqual(cadre.frame, attendu)
        XCTAssertEqual(cadre.superlayer, calques.fond, "dans la pastille, sous les logos")
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        XCTAssertEqual(calques.cadresSelection.count, 1, "un seul logo reste choisi")
        XCTAssertNotNil(vue.repere(logo: 11, bureau: 1))
        XCTAssertNil(vue.repere(logo: 10, bureau: 1))
    }

    func testSelection_discontinue_deuxCadres() throws {
        let mt = try monterSelection()
        let ids = try XCTUnwrap(vue(mt).calques(du: 1)).montrees.map(\.fenetre)
        try XCTSkipIf(ids.count < 3, "trois logos sur la pastille")
        try cliquer(logo(mt, "A", ids[0], bureau: 1), .commande)
        try cliquer(logo(mt, "A", ids[2], bureau: 1), .commande)
        XCTAssertEqual(try vue(mt).calques(du: 1)?.cadresSelection.count, 2)
    }

    func testSelection_pastillesContigues_unSeulCadre() throws {
        let mt = try monterSelection()
        try cliquer(pastille(mt, "A", 0), .commande)
        try cliquer(pastille(mt, "A", 1), .commande)
        let vue = try vue(mt)
        let cadre = try XCTUnwrap(vue.repere(bureau: 1))
        XCTAssertTrue(vue.repere(bureau: 2) === cadre)
        XCTAssertEqual(vue.cadresBureaux.count, 1)
        let (un, deux) = try (XCTUnwrap(vue.calques(du: 1)?.fond), XCTUnwrap(vue.calques(du: 2)?.fond))
        XCTAssertEqual(cadre.frame, un.frame.union(deux.frame).insetBy(dx: -1.5, dy: -1.5))
        XCTAssertEqual(cadre.superlayer, vue.rangee)
        XCTAssertTrue(deux.animation(forKey: Tremblement.cle) != nil)
        mt.barres.viderSelection()
        XCTAssertTrue(vue.cadresBureaux.isEmpty)
        XCTAssertNil(deux.animation(forKey: Tremblement.cle))
    }

    func testSelection_tremblementSeulementSurLesChoisis_arreteAuVidage() throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        let calques = try XCTUnwrap(vue(mt).calques(du: 1))
        XCTAssertEqual(calques.logosTremblants, [10])
        let animation = try XCTUnwrap(calques.logos[10]?.animation(forKey: Tremblement.cle) as? CABasicAnimation)
        XCTAssertTrue(animation.isAdditive, "jamais en valeurs absolues")
        mt.barres.colorer()
        XCTAssertEqual(calques.logosTremblants, [10])
        mt.barres.viderSelection()
        XCTAssertEqual(calques.logosTremblants, [])
    }

    func testSelection_groupeAvecUnLogoDehors_prisEntierEtCadreCommun() throws {
        let mt = try monterGroupes()
        try grouper([f10, f12])
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        XCTAssertEqual(Set(choisies(mt)), [10], "dans le groupe : logo par logo")
        try cliquer(logo(mt, "A", f11, bureau: 1), .commande)
        XCTAssertEqual(Set(choisies(mt)), [10, 11, 12], "avec un logo dehors : le groupe entier")
        let vue = try vue(mt)
        XCTAssertTrue(vue.repere(logo: 10, bureau: 1) === vue.repere(logo: 11, bureau: 1), "tous contigus")
        try cliquer(logo(mt, "A", f12, bureau: 1), .commande)
        XCTAssertEqual(Set(choisies(mt)), [11], "retiré entier")
    }

    func testSelection_regleDesGroupesTientApresUneColoration() throws {
        let mt = try monterGroupes()
        try grouper([f10, f12])
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        mt.barres.colorer()
        try cliquer(logo(mt, "A", f11, bureau: 1), .commande)
        XCTAssertEqual(Set(choisies(mt)), [10, 11, 12])
    }

    func testSelection_groupePrisEntier_memeSesFenetresSansLogo() throws {
        let mt = try monterGroupes()
        try grouper([f10, f12])
        // F12 n'a plus de logo sur cette pastille (comme sous « +N ») ; elle reste du groupe et de l'index.
        mt.index.fenetresParBureau[1] = [f10, f11]
        mt.index.fenetresParBureau[2, default: []].append(f12)
        mt.barres.rafraichir(force: true)
        XCTAssertNil(try vue(mt).calques(du: 1)?.logos[12])
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        try cliquer(logo(mt, "A", f11, bureau: 1), .commande)
        XCTAssertEqual(Set(choisies(mt)), [10, 11, 12])
    }

    func testSelection_diagnostic() throws {
        let mt = try monterSelection()
        try cliquer(logo(mt, "A", f10, bureau: 1), .commande)
        XCTAssertEqual(
            mt.barres.lignesCadresSelection(),
            ["Cadres de sélection A : bureau 1 logos 10 ; tremblement 10"]
        )
    }
}
