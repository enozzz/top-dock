import XCTest
@testable import TopDock

/// Souris sur la barre ou sur les aperçus : rien de visible ne se réarrange tout seul (ordre, fenêtre
/// arrivée) ; le dernier état vient d'un coup quand la souris quitte la barre et les aperçus.
@MainActor
final class FigeSousLaSourisTests: XCTestCase {
    private func monter() -> MontageApercus {
        let montage = MontageApercus()
        addTeardownBlock { @MainActor in montage.barres.masquer() }
        return montage
    }

    private func logos(_ mt: MontageApercus) -> [CGWindowID]? {
        mt.barres.barres["A"]?.contenus[1].fenetres.map(\.id)
    }

    /// Ordre changé et fenêtre arrivée sur le bureau des aperçus.
    private func changerLeBureau(_ mt: MontageApercus) {
        mt.index.fenetresParBureau[2] = [
            Fenetre(id: 11, pid: 1, bundle: "app"), Fenetre(id: 13, pid: 1, bundle: "app"),
            Fenetre(id: 10, pid: 1, bundle: "app"), Fenetre(id: 12, pid: 2, bundle: "autre"),
        ]
        mt.fenetres.descriptions.append(Fabrique.description(13, pid: 1))
    }

    func testBarreDeMenusCacheeSousLesApercus_leurSouris_ilsRestentOuverts() throws {
        let mt = monter()
        try mt.survolerLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        try mt.sourisSurLePanneau()
        mt.barres.barresMenusCachees = ["A"]
        mt.barres.rafraichir(deFond: true)
        XCTAssertTrue(apercus.ouvert, "rien ne se ferme sous la souris")
    }

    func testSourisSurLePanneau_ordreEtNouvelleFenetre_rienNeBouge_puisToutALaSortie() throws {
        let mt = monter()
        try mt.survolerLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        let miniatures = apercus.fenetres.map(\.id)
        let disposition = apercus.panel.vue.disposition
        let avant = logos(mt)
        try mt.sourisSurLePanneau()
        changerLeBureau(mt)
        mt.barres.rafraichir(deFond: true)
        XCTAssertEqual(apercus.fenetres.map(\.id), miniatures, "panneau inchangé")
        XCTAssertEqual(apercus.panel.vue.disposition, disposition)
        XCTAssertTrue(apercus.panel.vue.miniaturesEstompees.isEmpty)
        XCTAssertEqual(logos(mt), avant, "barre inchangée")
        // La souris quitte la barre et les aperçus : le nouvel état d'un coup.
        mt.sourisAilleurs()
        mt.barres.verifierSouris()
        XCTAssertFalse(apercus.ouvert)
        XCTAssertEqual(Set(logos(mt) ?? []), [10, 11, 12, 13])
        XCTAssertNotEqual(logos(mt), avant)
    }

    func testApresUnClic_sourisRestee_changementDeFondRetenu_puisAppliqueALaSortie() throws {
        let mt = monter()
        try mt.sourisSurLaBarre()
        mt.barres.cliquer(identifiant: "A", index: 1, focus: false)
        XCTAssertNil(mt.barres.survol)
        let avant = logos(mt)
        changerLeBureau(mt)
        mt.barres.rafraichir(deFond: true)
        XCTAssertEqual(logos(mt), avant, "rien ne glisse sous la souris")
        XCTAssertEqual(
            mt.barres.ligneDisposition(),
            "Disposition (barre) : figée (souris sur la barre ou les aperçus)"
        )
        mt.sourisAilleurs()
        mt.barres.sortir()
        XCTAssertEqual(Set(logos(mt) ?? []), [10, 11, 12, 13])
        XCTAssertEqual(mt.barres.ligneDisposition(), "Disposition (barre) : libre")
    }

    func testActionDansLaBarre_appliqueeSousLaSouris() throws {
        let mt = monter()
        try mt.sourisSurLaBarre()
        mt.barres.cliquer(identifiant: "A", index: 1, focus: false)
        changerLeBureau(mt)
        // Une action de l'utilisateur (grouper, « + », menus) redispose tout de suite.
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(Set(logos(mt) ?? []), [10, 11, 12, 13])
    }

    func testFenetreFermeeSousLaSouris_estompee_lesAutresNeGlissentPas() throws {
        let mt = monter()
        try mt.survolerLogo()
        let apercus = try XCTUnwrap(mt.apercus)
        let disposition = apercus.panel.vue.disposition
        try mt.sourisSurLePanneau()
        mt.index.fenetresParBureau[2] = [
            Fenetre(id: 11, pid: 1, bundle: "app"),
            Fenetre(id: 12, pid: 2, bundle: "autre"),
        ]
        mt.barres.rafraichir(deFond: true)
        XCTAssertEqual(apercus.fenetres.map(\.id), [10, 11])
        XCTAssertEqual(apercus.panel.vue.disposition, disposition, "les autres miniatures restent en place")
        XCTAssertEqual(apercus.panel.vue.miniaturesEstompees, [0])
        apercus.cliquer(0)
        XCTAssertTrue(apercus.ouvert, "miniature estompée : inactive au clic")
    }
}
