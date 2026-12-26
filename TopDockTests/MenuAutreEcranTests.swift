import XCTest
@testable import TopDock

/// Clic droit sur le logo d'un bureau d'un autre écran (bureaux unifiés) : le même menu que sur la barre de son
/// écran, et ses actions y vont.
@MainActor
final class MenuAutreEcranTests: XCTestCase {
    private func monter() -> Montage {
        let mt = Montage()
        mt.index.fenetresParBureau = [
            1: [Fenetre(id: 10, pid: 4, bundle: "a")],
            7: [Fenetre(id: 70, pid: 7, bundle: "d")],
            8: [Fenetre(id: 80, pid: 8, bundle: "e")],
        ]
        var reglages = mt.barres.reglages
        reglages.porteeBureaux = .unifie
        mt.barres.reglages = reglages
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return mt
    }

    private func titres(_ menu: NSMenu) -> [String] {
        menu.items.map { $0.isSeparatorItem ? "—" : $0.title }
    }

    /// Le menu ouvert, puis ses titres.
    private func menu(_ mt: Montage, ecran: String, bureau: UInt64, fenetre: CGWindowID?) throws -> NSMenu {
        let barre = try XCTUnwrap(mt.barres.barres[ecran])
        let index = try XCTUnwrap(barre.contenus.firstIndex { $0.bureau == bureau })
        if let fenetre {
            XCTAssertTrue(barre.contenus[index].fenetres.contains { $0.id == fenetre }, "logo \(fenetre) sur \(ecran)")
        }
        let evenement = try XCTUnwrap(BarresController.evenementClicDroit(NSPoint(x: 20, y: 10), panel: barre.panel))
        var ouvert: NSMenu?
        mt.barres.ouvrirMenuContextuel = { menu, _, _ in ouvert = menu }
        mt.barres.ouvrirMenu(identifiant: ecran, index: index, fenetre: fenetre, evenement: evenement)
        return try XCTUnwrap(ouvert)
    }

    func testMenuDUnLogoDUnAutreEcran_leMemeQueSurSonEcran() throws {
        let mt = monter()
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.first { $0.bureau == 7 }?.ecranAutre, "B")
        let surSonEcran = try titres(menu(mt, ecran: "B", bureau: 7, fenetre: 70))
        let depuisLAutre = try titres(menu(mt, ecran: "A", bureau: 7, fenetre: 70))
        XCTAssertEqual(depuisLAutre, surSonEcran)
        XCTAssertEqual(Array(depuisLAutre.prefix(4)), ["Fermer la fenêtre", "—", "Masquer", "Quitter"])
        XCTAssertFalse(depuisLAutre.contains("Aller au bureau"), "plus le menu réduit")
    }

    /// Le fond de la pastille aussi : le menu de la pastille sur son écran, et ses actions de bureaux y vont.
    func testMenuDuFondDUnePastilleDUnAutreEcran_leMemeQueSurSonEcran() throws {
        let mt = monter()
        let surSonEcran = try titres(menu(mt, ecran: "B", bureau: 7, fenetre: nil))
        let depuisLAutre = try titres(menu(mt, ecran: "A", bureau: 7, fenetre: nil))
        XCTAssertEqual(depuisLAutre, surSonEcran)
        XCTAssertFalse(depuisLAutre.contains("Écran 2 · Bureau 1"), "plus le menu réduit : \(depuisLAutre)")
        XCTAssertTrue(depuisLAutre.contains("Sélectionner"))
        let menu = try menu(mt, ecran: "A", bureau: 7, fenetre: nil)
        try mt.barres.menus.choisir(XCTUnwrap(menu.items.first { $0.title.hasPrefix("Aller au bureau") }))
        XCTAssertTrue(mt.bascule.demandes.contains { $0 == (7, "B") }, "son écran passe sur ce bureau")
    }

    /// Le bureau montré par le survol de sa pastille (visite) : « Afficher la fenêtre » y laisse son écran,
    /// la sortie de la souris ne le ramène pas au bureau de départ.
    func testAfficherLaFenetrePendantLaVisite_lEcranResteSurCeBureau() throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        let rang = try XCTUnwrap(mt.barres.barres["A"]?.contenus.firstIndex { $0.bureau == 8 })
        mt.barres.entrer(identifiant: "A", index: rang)
        XCTAssertEqual(mt.barres.visiteAutreEcran?.vu, 8)
        let menu = try menu(mt, ecran: "A", bureau: 8, fenetre: 80)
        try mt.barres.menus.choisir(XCTUnwrap(menu.items.first { $0.title == "Afficher la fenêtre" }))
        XCTAssertNil(mt.barres.visiteAutreEcran, "visite finie sur ce bureau")
        let demandes = mt.bascule.demandes.count
        mt.sourisAilleurs()
        mt.barres.sortir()
        XCTAssertFalse(
            mt.bascule.demandes.dropFirst(demandes).contains { $0 == (7, "B") },
            "B reste sur le bureau 8"
        )
    }

    /// Chaque barre a ses réglages : A réunit les fenêtres d'une app en une icône, B non. Le menu suit l'icône
    /// qu'on a cliquée sur A, et « Fermer la fenêtre » ferme celle de la miniature visée, pas celle que l'icône
    /// montre.
    func testRegroupementDifferent_leMenuSuitLIconeCliquee() throws {
        let mt = monter()
        mt.index.fenetresParBureau[7] = [Fenetre(id: 70, pid: 7, bundle: "d"), Fenetre(id: 71, pid: 7, bundle: "d")]
        var reglages = mt.barres.reglages
        reglages.regrouperParApp = true
        var surcharges = SurchargesEcran()
        surcharges.regrouperParApp = false
        reglages.surchargesEcrans["B"] = surcharges
        mt.barres.reglages = reglages
        let barreA = try XCTUnwrap(mt.barres.barres["A"])
        let rang = try XCTUnwrap(barreA.contenus.firstIndex { $0.bureau == 7 })
        let icone = try XCTUnwrap(barreA.contenus[rang].fenetres.first)
        let reunies = barreA.contenus[rang].representees(par: icone)
        XCTAssertEqual(reunies.count, 2, "réunies sur A")
        let visee = try XCTUnwrap(reunies.first { $0.id != icone.id })
        XCTAssertEqual(mt.barres.barres["B"]?.contenus.first { $0.bureau == 7 }?.fenetres.count, 2, "pas sur B")
        let evenement = try XCTUnwrap(BarresController.evenementClicDroit(NSPoint(x: 20, y: 10), panel: barreA.panel))
        var ouvert: NSMenu?
        mt.barres.ouvrirMenuContextuel = { menu, _, _ in ouvert = menu }
        mt.barres.ouvrirMenu(identifiant: "A", index: rang, fenetre: icone.id, evenement: evenement, cible: visee)
        let menu = try XCTUnwrap(ouvert)
        XCTAssertTrue(menu.items.contains { $0.title == "Fermer les 2 fenêtres de l'icône" })
        try mt.barres.menus.choisir(XCTUnwrap(menu.items.first))
        XCTAssertEqual(mt.actions.fermees.map(\.id), [visee.id])
    }

    /// Barre de B cachée (plein écran, place trop réduite) : ses contenus sont ceux d'avant, le menu réduit.
    func testBarreDeSonEcranCachee_menuReduit() throws {
        let mt = monter()
        mt.barres.barres["B"]?.visible = false
        let titres = try titres(menu(mt, ecran: "A", bureau: 7, fenetre: 70))
        XCTAssertTrue(titres.contains("Aller au bureau"))
    }

    /// Logo absent de la barre de son écran (ici : barre de B sans logos) : le menu réduit, faute de mieux.
    func testLogoAbsentDeSaBarre_menuReduit() throws {
        let mt = monter()
        let barreB = try XCTUnwrap(mt.barres.barres["B"])
        let rangB = try XCTUnwrap(barreB.contenus.firstIndex { $0.bureau == 7 })
        mt.barres.barres["B"]?.contenus[rangB].fenetres = []
        let titres = try titres(menu(mt, ecran: "A", bureau: 7, fenetre: 70))
        XCTAssertTrue(titres.contains("Aller au bureau"))
    }

    /// B montre un bureau survolé depuis la barre de A : une fermeture lancée là ramène B au bureau d'avant la
    /// visite, pas à celui qu'elle montrait.
    func testFermeturePendantUneVisite_retourAuBureauDAvant() async throws {
        let rangement = RangementFactice()
        let mt = Montage(depot: DependancesDepot(rangement: rangement, echap: EchapFactice()))
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.index.fenetresParBureau = [8: [Fenetre(id: 80, pid: 8, bundle: "e")]]
        mt.espaces.ecrans = [Fabrique.bureaux("A", [1, 2, 3], actif: 1), Fabrique.bureaux("B", [7, 8, 9], actif: 9)]
        mt.barres.visiteAutreEcran = .init(source: "A", ecran: "B", origine: 7, vu: 9)
        let fenetre = try XCTUnwrap(mt.index.fenetresParBureau[8]?.first)
        mt.barres.fermerFenetres([fenetre], bureau: 8)
        await attendreQue("fermeture finie") { !mt.barres.operationEnCours }
        XCTAssertEqual(rangement.demandes, [.fermer([fenetre], bureau: 8, ecran: "B", retour: 7)])
        XCTAssertNil(mt.barres.visiteAutreEcran, "le rangement ramène l'écran")
        XCTAssertFalse(mt.bascule.demandes.contains { $0 == (7, "B") }, "pas de second changement de bureau")
    }
}
