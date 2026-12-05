import XCTest
@testable import TopDock

/// Ranger plusieurs bureaux, cas limites dans la barre : sélection sur deux écrans, pastille d'un autre écran pour
/// VoiceOver, bloc ramené à son départ, prise par un logo, plans et cadre pendant et après le geste.
@MainActor
final class RangementBlocCasTests: BancRangementBureaux {
    private func monterCinq(unifie: Bool = false) -> Montage {
        let mt = monterRangement()
        mt.espaces.ecrans = [Fabrique.bureaux("A", [1, 2, 3, 4, 5], actif: 1), Fabrique.bureaux("B", [7, 8], actif: 7)]
        if unifie {
            mt.barres.reglages.porteeBureaux = .unifie
        }
        mt.barres.rafraichir(force: true)
        mt.barres.publierZones()
        return mt
    }

    /// ⌘ + clic sur la pastille `index` de la barre `ecran`.
    private func choisir(_ mt: Montage, _ ecran: String, _ index: Int...) throws {
        for rang in index {
            let point = try pastille(mt, ecran, rang)
            interception.modificateurs = .commande
            XCTAssertTrue(interception.simuler(.appui(.gauche), en: point))
            interception.modificateurs = []
            relacher(point)
        }
    }

    private func choisis(_ mt: Montage) -> Set<UInt64> {
        Set(mt.barres.selection.contenu.bureaux.map(\.id))
    }

    private func vue(_ mt: Montage, _ ecran: String = "A") throws -> BarreVue {
        try XCTUnwrap(mt.barres.barres[ecran]?.panel.vue)
    }

    private func auDebut(_ mt: Montage, depuis index: Int) throws -> CGFloat {
        try pastille(mt, "A", 0).x - 200 - pastille(mt, "A", index).x
    }

    // MARK: - Deux écrans

    /// Sélection sur deux écrans : seules les pastilles de l'écran de la pastille prise partent ; celles de l'autre
    /// écran ne bougent pas et restent sélectionnées.
    func testSelectionSurDeuxEcrans_seulesCellesDeLEcranPartent() async throws {
        let mt = monterCinq()
        try choisir(mt, "A", 1, 3)
        try choisir(mt, "B", 0)
        XCTAssertEqual(choisis(mt), [2, 4, 7])
        let autre = try XCTUnwrap(vue(mt, "B").calques(du: 7)).fond.frame
        let point = try emmener(mt, index: 3, dx: auDebut(mt, depuis: 3))
        XCTAssertEqual(mt.barres.geste.rangement?.bloc, [2, 4])
        XCTAssertEqual(try XCTUnwrap(vue(mt, "B").calques(du: 7)).fond.frame, autre)
        relacher(point)
        await attendreQue("rangés") { numeros(mt) == [2, 4, 1, 3, 5] && !mt.barres.operationExclusive }
        XCTAssertEqual(gestion.rangements.map(\.bureau), [2, 4])
        XCTAssertEqual(choisis(mt), [2, 4, 7])
    }

    /// Une pastille d'un autre écran montrée dans la barre n'offre à VoiceOver aucun rangement, même sélectionnée
    /// avec un bloc de cet écran : le bloc ne se range pas depuis elle.
    func testVoiceOver_pastilleDUnAutreEcran_aucunRangement() throws {
        let mt = monterCinq(unifie: true)
        try choisir(mt, "A", 1, 2)
        try choisir(mt, "B", 0)
        XCTAssertEqual(choisis(mt), [2, 3, 7])
        XCTAssertNotNil(try vue(mt).calques(du: 7), "7 est montrée dans la barre A")
        XCTAssertTrue(try vue(mt).actionsRangement(bureau: 7).isEmpty)
        XCTAssertFalse(try vue(mt).actionsRangement(bureau: 2).isEmpty)
    }

    // MARK: - Geste

    /// Un bloc emmené puis ramené près de son départ : rien ne change, la sélection reste (pas de ⌘ + clic).
    func testBlocRamenePresDeSonDepart_laSelectionReste() throws {
        let mt = monterCinq()
        try choisir(mt, "A", 1, 3)
        let depart = try pastille(mt, "A", 3)
        glisserAvecCommande([depart, vers(depart, dx: -12), vers(depart, dx: -60), vers(depart, dx: 3)])
        XCTAssertEqual(mt.barres.geste.rangement?.bloc, [2, 4])
        relacher(vers(depart, dx: 3))
        XCTAssertNil(mt.barres.geste.rangement)
        XCTAssertEqual(choisis(mt), [2, 4])
        XCTAssertTrue(gestion.rangements.isEmpty)
    }

    /// ⌘ + glisser une icône d'une pastille sélectionnée emmène le bloc, comme son fond.
    func testCommandeGlisserUnLogo_emmeneLeBloc() async throws {
        let mt = monterCinq()
        try choisir(mt, "A", 0, 2)
        let depart = try logo(mt, "A", f10, bureau: 1)
        let arrivee = try vers(depart, dx: milieu(mt, "A", 4).x + 60 - depart.x)
        glisserAvecCommande([depart, vers(depart, dx: 6), vers(depart, dx: 12), arrivee])
        XCTAssertEqual(mt.barres.geste.rangement?.bloc, [1, 3])
        XCTAssertNil(mt.barres.geste.prise, "le logo ne glisse pas")
        relacher(arrivee)
        await attendreQue("rangés") { numeros(mt) == [2, 4, 5, 1, 3] }
        XCTAssertEqual(choisis(mt), [1, 3])
    }

    // MARK: - Plans et cadre

    /// Le cadre du bloc passe au-dessus des pastilles qu'il croise, sous celles du bloc ; après, il revient dessous.
    func testCadreDuBloc_auDessusDesAutresPendantLeGeste() async throws {
        let mt = monterCinq()
        try choisir(mt, "A", 1, 3)
        let point = try emmener(mt, index: 3, dx: auDebut(mt, depuis: 3))
        let plan = try XCTUnwrap(vue(mt).contour(bureau: 2)).calque.zPosition
        XCTAssertGreaterThan(plan, 0, "au-dessus des pastilles croisées")
        XCTAssertLessThan(plan, BarresController.planRangement, "sous celles du bloc")
        echap.appuyer()
        relacher(point)
        await attendreQue("plan rendu") { (try? self.vue(mt).blocRange.isEmpty) == true }
        XCTAssertLessThan(try XCTUnwrap(vue(mt).contour(bureau: 2)).calque.zPosition, 0)
    }

    /// Une pastille du bloc remise plus bas (la loupe rouverte juste après le geste) : le cadre redescend avec elle,
    /// sans passer au-dessus de ses propres pastilles.
    func testCadreDuBloc_redescendAvecSesPastilles() throws {
        let mt = monterCinq()
        try choisir(mt, "A", 1, 3)
        let point = try emmener(mt, index: 3, dx: auDebut(mt, depuis: 3))
        let vue = try vue(mt)
        XCTAssertGreaterThan(try XCTUnwrap(vue.contour(bureau: 2)).calque.zPosition, 0)
        vue.calques(du: 2)?.fond.zPosition = 0.5
        vue.ajusterCadresBureaux()
        XCTAssertLessThan(try XCTUnwrap(vue.contour(bureau: 2)).calque.zPosition, 0)
        echap.appuyer()
        relacher(point)
    }

    /// Un nouveau geste commencé pendant le retour du précédent : les pastilles de l'ancien bloc reprennent leur
    /// plan, celle du nouveau garde le sien.
    func testNouveauGestePendantLeRetour_ancienBlocRemisAPlat() async throws {
        let mt = monterCinq()
        try choisir(mt, "A", 1, 3)
        let premier = try emmener(mt, index: 3, dx: auDebut(mt, depuis: 3))
        echap.appuyer()
        relacher(premier)
        let second = try emmener(mt, index: 0, dx: 80)
        XCTAssertEqual(mt.barres.geste.rangement?.bloc, [1])
        let fond = { (bureau: UInt64) in try XCTUnwrap(self.vue(mt).calques(du: bureau)).fond }
        await attendreQue("ancien bloc à plat") {
            (try? fond(2).zPosition) == 0 && (try? fond(4).zPosition) == 0
        }
        XCTAssertEqual(try fond(1).zPosition, BarresController.planRangement, "la pastille emmenée reste au-dessus")
        echap.appuyer()
        relacher(second)
    }
}
