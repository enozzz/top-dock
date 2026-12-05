import XCTest
@testable import TopDock

/// Ranger plusieurs bureaux d'un coup : ⌘ + glisser une pastille sélectionnée emmène les autres pastilles
/// sélectionnées de son écran, serrées dans leur ordre, sous un seul cadre ; relâchées, leurs bureaux sont rangés un
/// après l'autre et la sélection reste. « Déplacer les bureaux à gauche » et « … à droite » du menu de la sélection
/// et de VoiceOver.
@MainActor
final class RangementBlocBureauxTests: BancRangementBureaux {
    /// Cinq bureaux sur l'écran A, le premier affiché.
    func monterCinq() -> Montage {
        let mt = monterRangement()
        mt.espaces.ecrans = [Fabrique.bureaux("A", [1, 2, 3, 4, 5], actif: 1), Fabrique.bureaux("B", [7, 8], actif: 7)]
        mt.barres.rafraichir(force: true)
        mt.barres.publierZones()
        XCTAssertEqual(numeros(mt), [1, 2, 3, 4, 5])
        return mt
    }

    /// ⌘ + clic sur les pastilles `index`.
    func choisir(_ mt: Montage, _ index: Int...) throws {
        for rang in index {
            let point = try pastille(mt, "A", rang)
            interception.modificateurs = .commande
            XCTAssertTrue(interception.simuler(.appui(.gauche), en: point))
            interception.modificateurs = []
            relacher(point)
        }
    }

    func choisis(_ mt: Montage) -> Set<UInt64> {
        Set(mt.barres.selection.contenu.bureaux.map(\.id))
    }

    func vue(_ mt: Montage) throws -> BarreVue {
        try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
    }

    func cadre(_ mt: Montage, _ bureau: UInt64) throws -> CGRect {
        try XCTUnwrap(vue(mt).calques(du: bureau)).fond.frame
    }

    /// Point au-delà du bord gauche de la première pastille, depuis la pastille `index`.
    func auDebut(_ mt: Montage, depuis index: Int) throws -> CGFloat {
        try pastille(mt, "A", 0).x - 200 - pastille(mt, "A", index).x
    }

    // MARK: - Geste

    /// Sélection dispersée : le bloc se serre contre la pastille prise, sous un seul cadre ; posé au début, les
    /// bureaux sont rangés un par un, les numéros suivent et la sélection reste.
    func testBlocDisperse_seSerreEtSeRangeAuDebut() async throws {
        let mt = monterCinq()
        try choisir(mt, 1, 3)
        XCTAssertEqual(choisis(mt), [2, 4])
        XCTAssertNotIdentical(try vue(mt).contour(bureau: 2), try vue(mt).contour(bureau: 4), "deux cadres")
        let ecart = try cadre(mt, 2).minX - cadre(mt, 1).maxX
        let debut = try cadre(mt, 1).minX
        let point = try emmener(mt, index: 3, dx: auDebut(mt, depuis: 3))
        XCTAssertEqual(mt.barres.geste.rangement?.bloc, [2, 4])
        XCTAssertEqual(try cadre(mt, 4).minX - cadre(mt, 2).maxX, ecart, accuracy: 0.01, "serrées")
        XCTAssertEqual(try cadre(mt, 2).minX, debut, accuracy: 0.01, "le bloc prend la place de 1")
        XCTAssertGreaterThan(try cadre(mt, 1).minX, try cadre(mt, 4).maxX, "1 s'écarte")
        XCTAssertIdentical(try vue(mt).contour(bureau: 2), try vue(mt).contour(bureau: 4), "un seul cadre")
        XCTAssertTrue(
            mt.barres.lignesDiagnostic().contains("Rangement (barre) A : bureaux 2, 4 du rang dispersés vers le rang 0")
        )

        relacher(point)
        let posees = try [2, 4, 1, 3, 5].map { try cadre(mt, $0).minX }
        await attendreQue("rangés") { numeros(mt) == [2, 4, 1, 3, 5] }
        XCTAssertEqual(gestion.rangements, [
            .init(bureau: 2, rang: 0, ecran: "A"),
            .init(bureau: 4, rang: 1, ecran: "A"),
        ])
        XCTAssertEqual(try [2, 4, 1, 3, 5].map { try cadre(mt, $0).minX }, posees, "rien ne saute")
        XCTAssertEqual(choisis(mt), [2, 4], "la sélection reste")
        XCTAssertEqual(annonces.last, "Bureaux déplacés, maintenant bureaux 1 et 2")
        XCTAssertNil(mt.barres.geste.rangement)
        XCTAssertFalse(mt.barres.operationExclusive)
        await attendreQue("plan rendu") { (try? self.vue(mt).blocRange.isEmpty) == true }
        XCTAssertIdentical(try vue(mt).contour(bureau: 2), try vue(mt).contour(bureau: 4), "toujours un seul cadre")
        XCTAssertEqual(try vue(mt).calques(du: 4)?.fond.zPosition, 0)
    }

    /// Un bloc qui se suit, posé au bout.
    func testBlocAuBout() async throws {
        let mt = monterCinq()
        try choisir(mt, 0, 1)
        try relacher(emmener(mt, index: 0, dx: milieu(mt, "A", 4).x + 60 - pastille(mt, "A", 0).x))
        await attendreQue("rangés") { numeros(mt) == [3, 4, 5, 1, 2] }
        XCTAssertEqual(gestion.rangements, [
            .init(bureau: 1, rang: 4, ecran: "A"),
            .init(bureau: 2, rang: 4, ecran: "A"),
        ])
        XCTAssertEqual(choisis(mt), [1, 2])
        XCTAssertEqual(annonces.last, "Bureaux déplacés, maintenant bureaux 4 et 5")
    }

    /// Le deuxième déplacement échoue : la suite s'arrête, la barre suit l'ordre lu (sans retour en arrière) et la
    /// bulle le dit.
    func testEchecAuMilieu_laBarreSuitLOrdreLu() async throws {
        let mt = monterCinq()
        try choisir(mt, 1, 3)
        gestion.pendantRangement = { [gestion] in
            if gestion.rangements.count == 2 {
                gestion.erreur = .pontSansEffet
            }
        }
        try relacher(emmener(mt, index: 3, dx: auDebut(mt, depuis: 3)))
        await attendreQue("fini") { !mt.barres.operationExclusive && mt.barres.geste.rangement == nil }
        XCTAssertEqual(gestion.rangements.map(\.bureau), [2, 4])
        XCTAssertEqual(numeros(mt), [2, 1, 3, 4, 5], "le premier est rangé, rien n'est défait")
        let abscisses = try [2, 1, 3, 4, 5].map { try cadre(mt, $0).minX }
        XCTAssertEqual(abscisses, abscisses.sorted(), "pastilles placées dans l'ordre lu")
        XCTAssertEqual(mt.barres.outilsBureaux.bulle.texte, OperationsBureaux.texteRangementPartiel)
        XCTAssertEqual(choisis(mt), [2, 4])
        XCTAssertFalse(annonces.contains { $0.hasPrefix("Bureaux déplacés") })
    }

    /// Une pastille hors de la sélection part seule, et la sélection est vidée.
    func testPastilleNonChoisie_partSeule() async throws {
        let mt = monterCinq()
        try choisir(mt, 1, 3)
        try relacher(emmener(mt, index: 0, dx: milieu(mt, "A", 4).x + 60 - pastille(mt, "A", 0).x))
        await attendreQue("rangé") { numeros(mt) == [2, 3, 4, 5, 1] }
        XCTAssertEqual(gestion.rangements, [.init(bureau: 1, rang: 4, ecran: "A")])
        XCTAssertTrue(choisis(mt).isEmpty)
    }

    /// Échap : les pastilles reviennent, rien n'est rangé, la sélection reste.
    func testEchap_leBlocRevient() throws {
        let mt = monterCinq()
        try choisir(mt, 1, 3)
        let repos = try [1, 2, 3, 4, 5].map { try cadre(mt, $0).minX }
        let point = try emmener(mt, index: 3, dx: auDebut(mt, depuis: 3))
        echap.appuyer()
        XCTAssertEqual(try [1, 2, 3, 4, 5].map { try cadre(mt, $0).minX }, repos)
        relacher(point)
        XCTAssertTrue(gestion.rangements.isEmpty)
        XCTAssertEqual(choisis(mt), [2, 4])
    }

    // MARK: - Menu et VoiceOver

    private func menuSelection(_ mt: Montage, _ index: Int) throws -> NSMenu {
        var ouvert: NSMenu?
        mt.barres.ouvrirMenuContextuel = { menu, _, _ in ouvert = menu }
        XCTAssertTrue(try interception.simuler(.appui(.droit), en: pastille(mt, "A", index)))
        return try XCTUnwrap(ouvert)
    }

    func testMenu_deplacerLesBureaux() async throws {
        let mt = monterCinq()
        try choisir(mt, 1, 2)
        let menu = try menuSelection(mt, 1)
        let gauche = try XCTUnwrap(menu.items.first { $0.title == "Déplacer 2 bureaux à gauche" })
        let droite = try XCTUnwrap(menu.items.first { $0.title == "Déplacer 2 bureaux à droite" })
        XCTAssertTrue(gauche.isEnabled)
        XCTAssertTrue(droite.isEnabled)
        mt.barres.selection.menu.choisir(droite)
        await attendreQue("rangés") { numeros(mt) == [1, 4, 2, 3, 5] }
        XCTAssertEqual(gestion.rangements, [
            .init(bureau: 2, rang: 3, ecran: "A"),
            .init(bureau: 3, rang: 3, ecran: "A"),
        ])
        XCTAssertEqual(choisis(mt), [2, 3])
    }

    /// Au bout de la rangée, ce côté est grisé ; des pastilles qui ne se suivent pas : grisés, l'infobulle dit de
    /// les réunir (seulement le constat sans glisser-déposer) ; toutes choisies, rien ne peut bouger : absents.
    func testMenu_griseAuBoutEtSiDisperses() throws {
        let mt = monterCinq()
        try choisir(mt, 0, 1)
        var menu = try menuSelection(mt, 0)
        XCTAssertEqual(menu.items.first { $0.title == "Déplacer 2 bureaux à gauche" }?.isEnabled, false)
        XCTAssertEqual(menu.items.first { $0.title == "Déplacer 2 bureaux à droite" }?.isEnabled, true)
        try choisir(mt, 1, 3)
        XCTAssertEqual(choisis(mt), [1, 4])
        menu = try menuSelection(mt, 0)
        let gauche = try XCTUnwrap(menu.items.first { $0.title == "Déplacer 2 bureaux à gauche" })
        XCTAssertFalse(gauche.isEnabled)
        XCTAssertEqual(gauche.toolTip, BarresController.aideBureauxDisperses(geste: true))
        mt.barres.reglages.glisserDeposer = false
        menu = try menuSelection(mt, 0)
        XCTAssertEqual(
            menu.items.first { $0.title == "Déplacer 2 bureaux à gauche" }?.toolTip,
            "Les bureaux sélectionnés ne se suivent pas."
        )
        mt.barres.reglages.glisserDeposer = true
        try choisir(mt, 1, 2, 4)
        XCTAssertEqual(choisis(mt), [1, 2, 3, 4, 5])
        menu = try menuSelection(mt, 0)
        XCTAssertFalse(menu.items.contains { $0.title.hasPrefix("Déplacer 5 bureaux") })
        XCTAssertNotNil(menu.items.first { $0.title == "Fermer 5 bureaux" })
    }

    /// Une pastille du bloc offre ses actions et celles du bloc, comme le menu ; hors de la sélection, la pastille
    /// seule.
    func testVoiceOver_actionsDuBloc() async throws {
        let mt = monterCinq()
        try choisir(mt, 1, 2)
        let vue = try vue(mt)
        XCTAssertEqual(vue.actionsRangement(bureau: 2).map(\.name), [
            "Déplacer le bureau à gauche",
            "Déplacer le bureau à droite",
            "Déplacer 2 bureaux à gauche",
            "Déplacer 2 bureaux à droite",
        ])
        XCTAssertEqual(
            vue.actionsRangement(bureau: 1).map(\.name),
            ["Déplacer le bureau à droite"],
            "hors de la sélection : la pastille seule"
        )
        let gauche = try XCTUnwrap(vue.actionsRangement(bureau: 3).first { $0.name == "Déplacer 2 bureaux à gauche" })
        XCTAssertTrue(try XCTUnwrap(gauche.handler)())
        await attendreQue("rangés") { numeros(mt) == [2, 3, 1, 4, 5] }
        XCTAssertEqual(annonces.last, "Bureaux déplacés, maintenant bureaux 1 et 2")
    }

    /// Trois bureaux : « 1 à 3 » ; l'action de la pastille seule ne range qu'elle, et la sélection reste.
    func testVoiceOver_troisBureaux_etPastilleSeule() async throws {
        let mt = monterCinq()
        try choisir(mt, 2, 3, 4)
        let vue = try vue(mt)
        let bloc = try XCTUnwrap(vue.actionsRangement(bureau: 4).first { $0.name == "Déplacer 3 bureaux à gauche" })
        XCTAssertTrue(try XCTUnwrap(bloc.handler)())
        await attendreQue("rangés") { numeros(mt) == [1, 3, 4, 5, 2] && !mt.barres.operationExclusive }
        XCTAssertEqual(annonces.last, "Bureaux déplacés, maintenant bureaux 2 à 4")
        let seule = try XCTUnwrap(vue.actionsRangement(bureau: 5).first { $0.name == "Déplacer le bureau à droite" })
        XCTAssertTrue(try XCTUnwrap(seule.handler)())
        await attendreQue("rangé") { numeros(mt) == [1, 3, 4, 2, 5] }
        XCTAssertEqual(choisis(mt), [3, 4, 5])
    }
}
