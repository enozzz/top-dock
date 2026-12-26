import XCTest
@testable import TopDock

/// Fermer depuis les aperçus : la miniature, l'icône posée dessus et l'icône de la barre s'estompent ensemble, tant que
/// la souris n'a pas quitté la barre et les aperçus ; « Tout de suite » ne laisse rien d'estompé.
@MainActor
final class FermetureApercusTests: XCTestCase {
    private let rangement = RangementFactice()

    private func monter(_ reglage: (inout Reglages) -> Void = { _ in }) throws -> (MontageApercus, Apercus) {
        let mt = MontageApercus(depot: DependancesDepot(rangement: rangement, echap: EchapFactice()))
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.regler(reglage)
        try mt.survolerLogo()
        mt.espaces.afficher(2, ecran: "A")
        return try (mt, XCTUnwrap(mt.apercus))
    }

    private func point(_ apercus: Apercus, rang: Int) throws -> NSPoint {
        let cellule = try XCTUnwrap(apercus.panel.vue.disposition?.cellules[rang])
        return NSPoint(x: cellule.midX, y: cellule.midY)
    }

    private func opaciteLogo(_ mt: MontageApercus, _ fenetre: CGWindowID) -> Float? {
        mt.barres.barres["A"]?.panel.vue.calques(du: 2)?.opacite(de: fenetre)
    }

    private func logos(_ mt: MontageApercus) -> [CGWindowID]? {
        mt.barres.barres["A"]?.contenus[1].fenetres.map(\.id)
    }

    func testClicDuMilieu_toutSEstompe_rienNeSeFermeAvantLaSortie() async throws {
        let (mt, apercus) = try monter()
        try mt.sourisSurLePanneau()
        apercus.entrerPanneau()
        try apercus.panel.vue.cliquerMilieu(a: point(apercus, rang: 1))
        XCTAssertTrue(mt.actions.fermees.isEmpty)
        XCTAssertEqual(apercus.panel.vue.miniaturesEstompees, [1])
        XCTAssertEqual(apercus.iconesAlignees.opacitePosee(11), FermeturesEnAttente.opacite)
        XCTAssertEqual(apercus.iconesAlignees.opacitePosee(10), 1)
        XCTAssertEqual(opaciteLogo(mt, 11), FermeturesEnAttente.opacite)
        // Retour sur la barre : rien ne change.
        try mt.sourisSurLaBarre()
        mt.barres.rafraichir(deFond: true)
        XCTAssertEqual(opaciteLogo(mt, 11), FermeturesEnAttente.opacite)
        XCTAssertEqual(apercus.panel.vue.miniaturesEstompees, [1])
        mt.sourisAilleurs()
        mt.barres.verifierSouris()
        await attendreQue("fermeture lancée") { !self.rangement.demandes.isEmpty }
        let visee = Fenetre(id: 11, pid: 1, bundle: "app")
        XCTAssertEqual(rangement.demandes, [.fermer([visee], bureau: 2, ecran: "A", retour: 1)])
    }

    func testApercusRouverts_miniatureToujoursEstompee() throws {
        let (mt, apercus) = try monter()
        try apercus.panel.vue.cliquerMilieu(a: point(apercus, rang: 1))
        apercus.fermer()
        try mt.survolerLogo()
        XCTAssertEqual(apercus.panel.vue.miniaturesEstompees, [1])
    }

    func testClicGauche_annule_etLesApercusRestent() throws {
        let (mt, apercus) = try monter()
        try apercus.panel.vue.cliquerMilieu(a: point(apercus, rang: 1))
        try apercus.panel.vue.cliquer(a: point(apercus, rang: 1))
        XCTAssertTrue(apercus.ouvert)
        XCTAssertTrue(apercus.panel.vue.miniaturesEstompees.isEmpty)
        XCTAssertEqual(opaciteLogo(mt, 11), 1)
        XCTAssertTrue(mt.actions.premierPlan.isEmpty)
        try apercus.panel.vue.cliquerMilieu(a: point(apercus, rang: 1))
        try apercus.panel.vue.cliquerMilieu(a: point(apercus, rang: 1))
        XCTAssertFalse(mt.barres.fermetures.aSuivre, "le clic du milieu aussi")
    }

    /// Fermée pour de bon pendant le survol (menu « Fermer », app qui la ferme) : l'icône reste estompée comme la
    /// miniature, et ne disparaît qu'à la fin du survol.
    func testFenetreFermee_iconeEstompeeJusquALaSortie() throws {
        let (mt, apercus) = try monter()
        XCTAssertEqual(logos(mt), [10, 12, 11])
        try mt.sourisSurLePanneau()
        mt.index.fenetresParBureau[2]?.removeAll { $0.id == 11 }
        mt.barres.rafraichir(deFond: true)
        XCTAssertEqual(apercus.panel.vue.miniaturesEstompees, [1])
        XCTAssertEqual(apercus.iconesAlignees.opacitePosee(11), FermeturesEnAttente.opacite)
        XCTAssertEqual(logos(mt), [10, 12, 11])
        XCTAssertEqual(opaciteLogo(mt, 11), FermeturesEnAttente.opacite)
        try mt.sourisSurLaBarre()
        mt.barres.rafraichir(deFond: true)
        XCTAssertEqual(logos(mt), [10, 12, 11], "revenir sur la barre n'y change rien")
        // Un clic dessus ne fait rien : il n'y a plus de fenêtre.
        XCTAssertTrue(mt.barres.annulerFermeture(identifiant: "A", index: 1, logo: 11))
        mt.sourisAilleurs()
        mt.barres.verifierSouris()
        XCTAssertEqual(logos(mt), [10, 12])
        XCTAssertTrue(mt.barres.fermetures.parties.isEmpty)
    }

    func testFenetreFermee_apercusRouverts_elleGardeSaPlace() throws {
        let (mt, apercus) = try monter()
        let cadre = apercus.cadres[11]
        XCTAssertNotNil(cadre)
        mt.index.fenetresParBureau[2]?.removeAll { $0.id == 11 }
        mt.fenetres.descriptions.removeAll { $0.id == 11 }
        mt.barres.rafraichir(deFond: true)
        apercus.fermer()
        try mt.survolerLogo(10)
        XCTAssertEqual(apercus.fenetres.map(\.id), [10, 11])
        XCTAssertEqual(apercus.panel.vue.miniaturesEstompees, [1])
        XCTAssertEqual(apercus.cadres[11], cadre, "à sa dernière place connue")
    }

    func testMiniatureEnAttente_niTailleReelleNiChoixSansClic() throws {
        let (_, apercus) = try monter()
        try apercus.panel.vue.cliquerMilieu(a: point(apercus, rang: 1))
        XCTAssertTrue(apercus.inerte(1))
        XCTAssertFalse(apercus.inerte(0))
        apercus.panel.vue.surligner(1)
        apercus.survolerMiniature(1)
        XCTAssertNil(apercus.tacheReelle)
        XCTAssertNil(apercus.reel.fenetre)
    }

    /// Cliquée avant la fin de la pause : la taille réelle attendue n'arrive pas ensuite sous la souris.
    func testClicPendantLaPause_pasDeTailleReelle() throws {
        let (_, apercus) = try monter { $0.apercusCourant.tailleReelle = true }
        apercus.panel.vue.surligner(1)
        apercus.survolerMiniature(1)
        XCTAssertNotNil(apercus.tacheReelle)
        try apercus.panel.vue.cliquerMilieu(a: point(apercus, rang: 1))
        XCTAssertNil(apercus.tacheReelle)
    }

    /// La souris revient sur l'icône estompée d'une fenêtre fermée : les aperçus qui la montrent restent ouverts.
    func testRetourSurLIconeDUneFenetreFermee_lesApercusRestent() throws {
        let (mt, apercus) = try monter()
        try mt.sourisSurLePanneau()
        mt.index.fenetresParBureau[2]?.removeAll { $0.id == 11 }
        mt.barres.rafraichir(deFond: true)
        try mt.sourisSurLaBarre()
        apercus.fermerBientot()
        mt.barres.survolerLogo(identifiant: "A", index: 1, fenetre: 11)
        XCTAssertNil(apercus.fermeture)
        XCTAssertTrue(apercus.ouvert)
        mt.barres.survolerLogo(identifiant: "A", index: nil, fenetre: nil)
        XCTAssertNotNil(apercus.fermeture, "hors des pastilles, ils se ferment")
    }

    func testBureauEnMiniature_quiVaSeFermer_sonFondSEstompe() throws {
        let (mt, apercus) = try monter {
            $0.apercusCourant.mode = .bureau
            $0.apercusAutres.mode = .bureau
        }
        for rang in apercus.elements.indices {
            mt.barres.fermerParClic(apercus.elements[rang].fenetre, identifiant: "A", bureau: 2)
        }
        mt.barres.fermerBureauParClic(2, identifiant: "A")
        XCTAssertEqual(apercus.panel.vue.miniaturesEstompees.count, 3)
        XCTAssertEqual(apercus.panel.vue.groupe.fondCommun.opacity, FermeturesEnAttente.opacite)
        apercus.cliquerFond(2)
        XCTAssertTrue(apercus.ouvert, "le clic annule, il n'y va pas")
        XCTAssertEqual(apercus.panel.vue.groupe.fondCommun.opacity, 1)
        XCTAssertEqual(apercus.panel.vue.miniaturesEstompees.count, 3, "ses fenêtres se ferment toujours")
    }

    func testToutDeSuite_laMiniatureDisparait_sansTransparence() async throws {
        let (mt, apercus) = try monter { $0.momentFermeture = .aussitot }
        try mt.sourisSurLePanneau()
        try apercus.panel.vue.cliquerMilieu(a: point(apercus, rang: 1))
        XCTAssertEqual(mt.actions.fermees.map(\.id), [11])
        XCTAssertTrue(apercus.panel.vue.miniaturesEstompees.isEmpty)
        mt.index.fenetresParBureau[2]?.removeAll { $0.id == 11 }
        mt.barres.rafraichir(deFond: true)
        XCTAssertEqual(logos(mt), [10, 12])
        XCTAssertEqual(apercus.panel.vue.calquesMiniatures[1].cadre.opacity, 0, "retirée aussitôt")
        await attendreQue("les autres reprennent sa place") { apercus.fenetres.map(\.id) == [10] }
        XCTAssertTrue(apercus.panel.vue.miniaturesEstompees.isEmpty)
        XCTAssertTrue(apercus.ouvert)
    }
}
