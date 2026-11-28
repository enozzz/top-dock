import XCTest
@testable import TopDock

/// Groupes dans l'aperçu de toutes les fenêtres : une case superposée, ou côte à côte. Logique pure.
final class GroupesInclusApercusTests: XCTestCase {
    func testApercuDuBureau_montreLesFenetresDesIconesReunies() {
        var contenu = ContenuPastille(bureau: 1, numero: 1, fenetres: [fenetre(1), fenetre(4)])
        contenu.reunies = [1: [fenetre(1), fenetre(2), fenetre(3)]]
        let apercu = ApercuGroupe.bureau(contenu, nom: "Bureau 1")
        XCTAssertEqual(apercu.fenetres.map(\.fenetre.id), [1, 2, 3, 4])
    }

    private func fenetre(_ id: CGWindowID) -> Fenetre {
        Fenetre(id: id, pid: pid_t(id), bundle: "app\(id)")
    }

    private var groupe: ApercuGroupe {
        ApercuGroupe(
            id: UUID(),
            nom: "Travail",
            fenetres: [2, 3].map { FenetreDuGroupe(fenetre: fenetre($0), bureau: 1) },
            plans: [3, 2]
        )
    }

    func testOrdonner_leGroupeEnsemble_superposeDeDerriereADevant() {
        let fenetres = [fenetre(1), fenetre(2), fenetre(4), fenetre(3)]
        XCTAssertEqual(
            GroupesInclusApercus.ordonner(fenetres, groupes: [groupe], superposes: false).map(\.id),
            [1, 2, 3, 4]
        )
        XCTAssertEqual(
            GroupesInclusApercus.ordonner(fenetres, groupes: [groupe], superposes: true).map(\.id),
            [1, 2, 3, 4],
            "3 la plus en avant : dessinée en dernier"
        )
    }

    func testEntrees_uneCasePourLeGroupeSuperpose() {
        let fenetres = [fenetre(1), fenetre(2), fenetre(3), fenetre(4)]
        XCTAssertEqual(GroupesInclusApercus.entrees(fenetres, groupes: [groupe], superposes: true), [[0], [1, 2], [3]])
        XCTAssertEqual(
            GroupesInclusApercus.entrees(fenetres, groupes: [groupe], superposes: false),
            [[0], [1], [2], [3]]
        )
    }

    func testDeplier_superpose_lesFenetresALeurPlaceDansLaCase() throws {
        let fenetres = [fenetre(1), fenetre(2), fenetre(3)]
        let cadres: [CGRect?] = [
            CGRect(x: 0, y: 0, width: 800, height: 500),
            CGRect(x: 0, y: 0, width: 400, height: 400),
            CGRect(x: 400, y: 100, width: 400, height: 400),
        ]
        let entrees = GroupesInclusApercus.entrees(fenetres, groupes: [groupe], superposes: true)
        let proportions = entrees.map { GroupesInclusApercus.proportion($0, cadres: cadres) }
        XCTAssertEqual(proportions[1], 800 / 500, accuracy: 0.01, "le cadre qui englobe le groupe")
        let base = DispositionApercus.disposer(
            proportions: proportions,
            ancre: 600,
            haut: 870,
            ecran: CGRect(x: 0, y: 0, width: 1200, height: 900)
        )
        let depliee = base.deplier(entrees: entrees, fenetres: fenetres, cadres: cadres, groupes: [groupe])
        let inclus = try XCTUnwrap(depliee.groupesInclus.first)
        XCTAssertTrue(inclus.superpose)
        XCTAssertEqual(inclus.rangs, [1, 2])
        XCTAssertEqual(inclus.cadre, base.images[1], "la case du groupe")
        XCTAssertTrue(inclus.cadre.insetBy(dx: -1, dy: -1).contains(depliee.images[1]))
        XCTAssertTrue(inclus.cadre.insetBy(dx: -1, dy: -1).contains(depliee.images[2]))
        XCTAssertLessThan(depliee.images[1].minX, depliee.images[2].minX, "à leur place relative")
        XCTAssertGreaterThan(inclus.place.minY, inclus.cadre.maxY - 1, "le nom sous la case")
        XCTAssertEqual(depliee.cellules[0], base.cellules[0], "les autres fenêtres gardent leur case")
        XCTAssertEqual(depliee.groupeSuperpose(de: 2)?.nom, "Travail")
        XCTAssertNil(depliee.groupeSuperpose(de: 0))
    }

    func testDeplier_coteACote_fondAutourEtNomAuDessus() throws {
        let fenetres = [fenetre(1), fenetre(2), fenetre(3)]
        let base = DispositionApercus.disposer(
            proportions: [1.6, 1.6, 1.6],
            ancre: 600,
            haut: 870,
            ecran: CGRect(x: 0, y: 0, width: 1200, height: 900)
        )
        let depliee = base.deplier(
            entrees: [[0], [1], [2]],
            fenetres: fenetres,
            cadres: [nil, nil, nil],
            groupes: [groupe]
        )
        let inclus = try XCTUnwrap(depliee.groupesInclus.first)
        XCTAssertFalse(inclus.superpose)
        XCTAssertTrue(inclus.cadre.contains(base.cellules[1]) && inclus.cadre.contains(base.cellules[2]))
        XCTAssertFalse(inclus.cadre.contains(base.cellules[0]))
        XCTAssertLessThanOrEqual(inclus.place.maxY, inclus.cadre.minY, "le nom au-dessus")
    }

    func testDeplier_coteACoteSurDeuxRangees_pasDeFondCommun() {
        let fenetres = [fenetre(1), fenetre(2), fenetre(3)]
        let base = DispositionApercus.disposer(
            proportions: [1.6, 1.6, 1.6],
            ancre: 200,
            haut: 870,
            ecran: CGRect(x: 0, y: 0, width: 420, height: 900)
        )
        XCTAssertNotEqual(base.cellules[1].minY, base.cellules[2].minY, "le groupe est coupé en deux rangées")
        let depliee = base.deplier(
            entrees: [[0], [1], [2]],
            fenetres: fenetres,
            cadres: [nil, nil, nil],
            groupes: [groupe]
        )
        XCTAssertTrue(depliee.groupesInclus.isEmpty, "il recouvrirait la fenêtre 1")
    }

    func testSurvolDansLaCaseSuperposee_laFenetreDeDevantPuisSesCompagnes() {
        let fenetres = [fenetre(1), fenetre(2), fenetre(3)]
        let cadres: [CGRect?] = [
            CGRect(x: 0, y: 0, width: 800, height: 500),
            CGRect(x: 0, y: 0, width: 500, height: 400),
            CGRect(x: 300, y: 100, width: 500, height: 400),
        ]
        let entrees = GroupesInclusApercus.entrees(fenetres, groupes: [groupe], superposes: true)
        let base = DispositionApercus.disposer(
            proportions: entrees.map { GroupesInclusApercus.proportion($0, cadres: cadres) },
            ancre: 600,
            haut: 870,
            ecran: CGRect(x: 0, y: 0, width: 1200, height: 900)
        )
        let depliee = base.deplier(entrees: entrees, fenetres: fenetres, cadres: cadres, groupes: [groupe])
        let commun = depliee.images[1].intersection(depliee.images[2])
        let point = CGPoint(x: commun.midX, y: commun.midY)
        XCTAssertEqual(depliee.cellule(a: point), 2, "la plus en avant")
        XCTAssertEqual(depliee.cellule(a: point, devant: 1), 1, "celle remontée devant")
    }
}

/// Aperçu de toutes les fenêtres sur un logo groupé : le reste du bureau aussi, le groupe parmi elles.
@MainActor
final class GroupesInclusPanneauTests: XCTestCase {
    private func monter(_ mode: Reglages.ApercuDesGroupes) throws -> MontageApercus {
        let groupes = Groupes(memoire: nil)
        let mt = MontageApercus(groupes: groupes)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.regler {
            $0.apercusQuoi = .toutes
            $0.apercusGroupes = mode
        }
        groupes.creer([Fenetre(id: 10, pid: 1, bundle: "app"), Fenetre(id: 11, pid: 1, bundle: "app")], nom: "Travail")
        mt.barres.rafraichir(force: true)
        try mt.survolerLogo(10)
        return mt
    }

    func testUnCadre_leGroupeEnUneCaseParmiLesAutres() throws {
        let mt = try monter(.cadre)
        let apercus = try XCTUnwrap(mt.apercus)
        XCTAssertEqual(Set(apercus.fenetres.map(\.id)), [10, 11, 12], "le reste du bureau aussi")
        XCTAssertNil(apercus.ouverts?.groupe, "pas l'aperçu du groupe seul")
        let disposition = try XCTUnwrap(apercus.panel.vue.disposition)
        let inclus = try XCTUnwrap(disposition.groupesInclus.first)
        XCTAssertTrue(inclus.superpose)
        XCTAssertEqual(apercus.panel.vue.blocs.noms, ["Travail"])
        XCTAssertNil(disposition.cadreCommun)
    }

    func testCoteACote_leGroupeColleAvecSonFond() throws {
        let mt = try monter(.coteACote)
        let apercus = try XCTUnwrap(mt.apercus)
        XCTAssertEqual(Set(apercus.fenetres.map(\.id)), [10, 11, 12])
        let inclus = try XCTUnwrap(apercus.panel.vue.disposition?.groupesInclus.first)
        XCTAssertFalse(inclus.superpose)
        let ids = apercus.fenetres.map(\.id)
        let rangs = inclus.rangs.sorted()
        XCTAssertEqual(try XCTUnwrap(rangs.last) - XCTUnwrap(rangs.first), 1, "collées")
        XCTAssertEqual(Set(rangs.map { ids[$0] }), [10, 11])
        XCTAssertEqual(apercus.panel.vue.blocs.noms, ["Travail"])
    }

    func testAutreReglage_legroupeSeulCommeAvant() throws {
        let groupes = Groupes(memoire: nil)
        let mt = MontageApercus(groupes: groupes)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        groupes.creer(
            [Fenetre(id: 10, pid: 1, bundle: "app"), Fenetre(id: 12, pid: 2, bundle: "autre")],
            nom: "Travail"
        )
        mt.barres.rafraichir(force: true)
        try mt.survolerLogo(10)
        XCTAssertNotNil(mt.apercus?.ouverts?.groupe, "« Toutes celles de la même app » : l'aperçu du groupe")
        XCTAssertEqual(Set(mt.apercus?.fenetres.map(\.id) ?? []), [10, 12])
    }
}
