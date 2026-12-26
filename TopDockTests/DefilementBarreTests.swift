import XCTest
@testable import TopDock

/// Défilement sur une vraie barre, avec les doublures.
@MainActor
final class DefilementBarreTests: XCTestCase {
    private func monter() -> Montage {
        let mt = Montage()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.barres.rafraichir(force: true)
        return mt
    }

    func testDefilement_redistribueLaBarreSansSortirDeLEcran() throws {
        let mt = monter()
        for bureau in [UInt64(1), 2, 3] {
            mt.index.fenetresParBureau[bureau] = (0 ..< 60).map {
                Fenetre(id: CGWindowID(Int(bureau) * 1000 + $0), pid: 3, bundle: "app\($0)")
            }
        }
        mt.barres.rafraichir(force: true)
        let repos = try XCTUnwrap(mt.barres.barres["A"]?.disposition)
        // Sans survol (souris sur l'étagère, par exemple) : le défilement agit, la sortie ramène la barre au repos.
        try mt.sourisSurLaBarre("A")
        mt.barres.defiler(identifiant: "A", delta: -40)
        XCTAssertNotEqual(mt.barres.barres["A"]?.disposition, repos)
        mt.sourisAilleurs()
        mt.barres.sortir()
        XCTAssertEqual(mt.barres.barres["A"]?.disposition, repos)
        XCTAssertNil(mt.barres.barreDefilee)

        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        let etendue = try XCTUnwrap(mt.barres.barres["A"]?.disposition)
        // La place vide d'abord, puis la compression.
        for _ in 0 ..< 100 {
            mt.barres.defiler(identifiant: "A", delta: -40)
        }
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let apres = try XCTUnwrap(barre.disposition)
        XCTAssertLessThan(apres.pastilles[0].largeur, etendue.pastilles[0].largeur, "la gauche se comprime")
        XCTAssertGreaterThan(apres.pastilles[2].largeur, etendue.pastilles[2].largeur, "la droite se déploie")
        XCTAssertGreaterThanOrEqual(barre.cadre.minX, mt.ecranA.cadre.minX)
        XCTAssertLessThanOrEqual(barre.cadre.maxX, mt.ecranA.cadre.maxX)
        XCTAssertEqual(barre.panel.frame, barre.cadre, "aucun glissement : la fenêtre suit aussitôt")
        XCTAssertNil(barre.finAnimation)
    }

    /// Bureaux vides, donc déjà à leur largeur : rien d'autre ne bouge, mais ils doivent s'afficher.
    func testDefilement_bureauxCachesEntrentEtLaVueSuit() throws {
        let mt = monter()
        let ids = (UInt64(1) ... 20).map(\.self)
        mt.espaces.ecrans = [Fabrique.bureaux("A", ids, actif: 11), Fabrique.bureaux("B", [100, 101], actif: 100)]
        var reglages = mt.barres.reglages
        reglages.bureauxMontres = .courantPuisTousAuSurvol
        mt.barres.reglages = reglages
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 0, debutIcones: 1800)
        mt.barres.rafraichir(force: true)
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 0)
        let revelee = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertGreaterThan(revelee.contenus.count, 1, "ceux qui tiennent sont montrés")
        XCTAssertLessThan(revelee.contenus.count, 20)

        mt.barres.defiler(identifiant: "A", delta: 5)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertEqual(barre.contenus.map(\.bureau), ids)
        XCTAssertEqual(barre.panel.vue.ordre, ids, "la vue montre les mêmes bureaux")
        XCTAssertGreaterThanOrEqual(barre.cadre.minX, mt.ecranA.cadre.minX)
        XCTAssertLessThanOrEqual(barre.cadre.maxX, mt.ecranA.cadre.maxX)
        XCTAssertEqual(mt.barres.barreDefilee, "A")
    }

    /// Pastilles permanentes d'un écran posé à gauche : elles restent après celles de l'écran, comme au repos.
    func testDefilement_pastillesPermanentesRestentApresLaRangee() throws {
        let mt = monter()
        var reglages = mt.barres.reglages
        reglages.porteeBureaux = .unifie
        mt.barres.reglages = reglages
        mt.barres.rafraichir(force: true)
        let avant = try XCTUnwrap(mt.barres.barres["B"]?.contenus)
        try XCTSkipUnless(avant.contains { $0.ecranAutre != nil }, "pastilles permanentes absentes de ce montage")
        try mt.sourisSurLaBarre("B")
        mt.barres.defiler(identifiant: "B", delta: 5)
        XCTAssertEqual(mt.barres.barres["B"]?.contenus.map(\.bureau), avant.map(\.bureau))
    }

    func testDefilement_refuseQuandUneOperationTientLaBarre() {
        let mt = monter()
        mt.barres.menuOuvert = true
        mt.barres.defiler(identifiant: "A", delta: 5)
        XCTAssertNil(mt.barres.barreDefilee)
        mt.barres.menuOuvert = false
    }

    /// Bouton enfoncé sur une pastille : elle ne part pas sous la souris.
    func testDefilement_refuseBoutonEnfonce() throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        mt.barres.geste.decideur.appuyer(.pastille(ecran: "A", index: 0, bureau: 1), en: mt.ecrans.souris)
        mt.barres.defiler(identifiant: "A", delta: 5)
        XCTAssertNil(mt.barres.barreDefilee)
        mt.barres.geste.decideur.oublier()
        mt.barres.defiler(identifiant: "A", delta: 5)
        XCTAssertEqual(mt.barres.barreDefilee, "A")
    }

    func testRedisposition_oublieLaBarreDefilee() throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        mt.barres.defiler(identifiant: "A", delta: 5)
        XCTAssertEqual(mt.barres.barreDefilee, "A")
        mt.barres.rafraichir(force: true)
        XCTAssertNil(mt.barres.barreDefilee)
    }

    /// L'inertie du trackpad arrive encore à la vue une fois la souris partie : la barre ne se défile plus.
    func testDefilementSourisPartie_rienNeBouge() throws {
        let mt = monter()
        let repos = try XCTUnwrap(mt.barres.barres["A"]?.disposition)
        mt.sourisAilleurs()
        mt.barres.defiler(identifiant: "A", delta: -40)
        XCTAssertNil(mt.barres.barreDefilee)
        XCTAssertEqual(mt.barres.barres["A"]?.disposition, repos)
    }
}
