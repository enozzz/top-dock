import XCTest
@testable import TopDock

/// Le cadre de sélection des pastilles suit leurs formes : la loupe qui fait descendre et s'élargir une pastille,
/// et le retour au repos, dans le même ressort qu'elles.
@MainActor
final class ContourSelectionPastillesTests: BancSelection {
    private func monterLoupe() throws -> (Montage, BarreVue) {
        let mt = try monterSelection()
        mt.barres.reglages.extensionAuSurvol = false
        mt.barres.rafraichir(force: true)
        mt.barres.finirGlissement("A")
        return try (mt, vue(mt))
    }

    /// La forme d'une pastille dans la rangée, élargie de la marge du cadre.
    private func forme(_ vue: BarreVue, _ bureau: UInt64) throws -> CGRect {
        let calques = try XCTUnwrap(vue.calques(du: bureau))
        let marge = StyleCadreSelection.margePastilles
        return vue.rangee.convert(calques.forme.frame, from: calques.fond).insetBy(dx: -marge, dy: -marge)
    }

    /// La souris sur le logo de `fenetre` : sa pastille descend sous la loupe.
    private func survoler(_ mt: Montage, _ vue: BarreVue, _ fenetre: Fenetre, bureau: UInt64) throws {
        try mt.sourisSurLaBarre("A")
        let cadre = try XCTUnwrap(vue.cadreReposLogo(fenetre.id, bureau: bureau))
        vue.suivre(point: CGPoint(x: cadre.midX, y: 12))
        XCTAssertTrue(vue.loupeActive)
    }

    private func glisse(_ calque: CALayer) -> Bool {
        calque.animationKeys()?.contains { $0.hasPrefix("glissement.") } == true
    }

    /// Une pastille choisie survolée : le cadre descend et s'élargit avec elle.
    func testPastilleSurvolee_leCadreSuitSaForme() throws {
        let (mt, vue) = try monterLoupe()
        try cliquer(pastille(mt, "A", 1), .commande)
        let repos = try XCTUnwrap(vue.repere(bureau: 2)).frame
        try survoler(mt, vue, f20, bureau: 2)
        let etendue = try forme(vue, 2)
        XCTAssertGreaterThan(etendue.height, repos.height, "la pastille est descendue")
        XCTAssertEqual(vue.repere(bureau: 2)?.frame, etendue, "le cadre suit sa forme")
        let contour = try XCTUnwrap(vue.contour(bureau: 2))
        XCTAssertEqual(
            contour.cadresTraits.last?.maxY,
            etendue.height,
            "le trait du bas est au bas de la forme (repère du cadre)"
        )
    }

    /// Deux pastilles choisies, la seconde survolée : un seul cadre, qui descend seulement sous elle.
    func testSerieAvecUnePastilleSurvolee_uneMarche() throws {
        let (mt, vue) = try monterLoupe()
        try cliquer(pastille(mt, "A", 0), .commande)
        try cliquer(pastille(mt, "A", 1), .commande)
        try survoler(mt, vue, f20, bureau: 2)
        let (un, deux) = try (forme(vue, 1), forme(vue, 2))
        XCTAssertGreaterThan(deux.maxY, un.maxY + 1, "seule la survolée descend")
        let contour = try XCTUnwrap(vue.contour(bureau: 1))
        XCTAssertTrue(vue.contour(bureau: 2) === contour, "un seul cadre pour la série")
        let geometrie = try XCTUnwrap(contour.geometrie)
        XCTAssertEqual(geometrie.boite, un.union(deux))
        let marge = StyleCadreSelection.margePastilles
        let attendue = try XCTUnwrap(ContourPastilles.geometrie(
            [
                ContourPastilles.Forme(cadre: un, rayon: XCTUnwrap(vue.calques(du: 1)).forme.cornerRadius + marge),
                ContourPastilles.Forme(cadre: deux, rayon: XCTUnwrap(vue.calques(du: 2)).forme.cornerRadius + marge),
            ],
            epaisseur: XCTUnwrap(contour.style).epaisseur
        ))
        XCTAssertEqual(geometrie, attendue)
        let local = un.offsetBy(dx: -geometrie.boite.minX, dy: -geometrie.boite.minY)
        XCTAssertTrue(
            contour.cadresTraits.contains { $0.maxY == local.maxY && $0.minX < local.maxX },
            "bas de la première"
        )
    }

    /// La loupe refermée : le cadre revient au repos dans le même glissement que la forme.
    func testLoupeFermee_leCadreGlisseAvecLaForme() throws {
        let (mt, vue) = try monterLoupe()
        try cliquer(pastille(mt, "A", 1), .commande)
        let repos = try XCTUnwrap(vue.repere(bureau: 2)).frame
        try survoler(mt, vue, f20, bureau: 2)
        vue.fermerLoupe()
        XCTAssertEqual(vue.repere(bureau: 2)?.frame, repos, "au repos")
        let calques = try XCTUnwrap(vue.calques(du: 2))
        XCTAssertTrue(glisse(calques.forme), "la forme glisse vers le repos")
        let contour = try XCTUnwrap(vue.contour(bureau: 2))
        XCTAssertTrue(contour.pieces.contains(where: glisse), "le cadre glisse avec elle")
    }

    /// « Réduire les animations » : ni la forme ni le cadre ne glissent.
    func testAnimationsReduites_aucunGlissement() throws {
        let (mt, vue) = try monterLoupe()
        mt.barres.ressorts.animationsReduites = true
        try cliquer(pastille(mt, "A", 1), .commande)
        try survoler(mt, vue, f20, bureau: 2)
        vue.fermerLoupe()
        let contour = try XCTUnwrap(vue.contour(bureau: 2))
        XCTAssertFalse(contour.pieces.contains(where: glisse))
    }

    /// Les pièces portent les ressorts de la rangée, et le contour est plus épais en contraste élevé.
    func testRessortsDeLaRangee_etContraste() throws {
        let (mt, vue) = try monterLoupe()
        try cliquer(pastille(mt, "A", 1), .commande)
        let standard = try XCTUnwrap(vue.contour(bureau: 2)?.style?.epaisseur)
        XCTAssertTrue(try XCTUnwrap(vue.contour(bureau: 2)).pieces.allSatisfy { $0.delegate === vue.rangee.delegate })
        mt.apparence.couleurs = Couleurs.palette(
            sombre: true,
            accessibilite: AccessibiliteAffichage(transparenceReduite: true, contrasteAugmente: true)
        )
        mt.barres.colorer()
        let contour = try XCTUnwrap(vue.contour(bureau: 2))
        XCTAssertGreaterThan(try XCTUnwrap(contour.style?.epaisseur), standard)
        XCTAssertEqual(contour.cadresTraits.first?.height, contour.style?.epaisseur, "traits à la nouvelle épaisseur")
    }
}
