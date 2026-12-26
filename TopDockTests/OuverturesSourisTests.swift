import XCTest
@testable import TopDock

/// Fenêtre ouverte depuis la barre pendant que la souris y vise quelque chose : ce qu'elle vise ne bouge pas, et rien
/// de
/// ce qui est en cours (menu, taille réelle, fenêtre estompée) n'est coupé.
@MainActor
final class OuverturesSourisTests: XCTestCase {
    private func fenetre(_ id: CGWindowID, _ bundle: String, pid: pid_t = 1) -> Fenetre {
        Fenetre(id: id, pid: pid, bundle: bundle)
    }

    // MARK: Barre

    private func monter() -> Montage {
        let mt = Montage()
        mt.index.fenetresParBureau[1] = [fenetre(10, "a", pid: 4), fenetre(11, "b", pid: 5)]
        mt.barres.rafraichir(force: true)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return mt
    }

    private func abscisse(_ id: CGWindowID, _ mt: Montage) throws -> CGFloat {
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let cadre = try XCTUnwrap(barre.panel.vue.cadreLogo(id, bureau: 1))
        return mt.barres.origineHaut(barre).x + cadre.midX
    }

    /// La fenêtre demandée arrive en tête de la pastille, comme la plus récente.
    private func arriver(_ mt: Montage) {
        mt.barres.attendreOuverture(de: "c")
        mt.index.fenetresParBureau[1]?.insert(fenetre(12, "c", pid: 6), at: 0)
        mt.barres.rafraichir(deFond: true)
    }

    /// Après un clic gauche, il n'y a plus de survol en cours, mais la souris est toujours sur le logo.
    func testApresUnClic_leLogoSousLaSourisNeBougePas() throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        mt.ecrans.souris.x = try abscisse(11, mt)
        mt.barres.cliquerLogo(identifiant: "A", index: 0, fenetre: 11)
        XCTAssertNil(mt.barres.survol)
        let avant = try abscisse(11, mt)
        arriver(mt)
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.first?.fenetres.map(\.id), [12, 10, 11])
        XCTAssertEqual(try abscisse(11, mt), avant, accuracy: 0.5)
        XCTAssertFalse(mt.barres.ouvertures.enPose)
    }

    func testMenuOuvert_laFenetreEntreASaFermeture() throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 0)
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        let evenement = try XCTUnwrap(BarresController.evenementClicDroit(NSPoint(x: 20, y: 10), panel: barre.panel))
        var pendant: [CGWindowID]?
        mt.barres.ouvrirMenuContextuel = { [unowned self, unowned mt] _, _, _ in
            arriver(mt)
            pendant = mt.barres.barres["A"]?.contenus.first?.fenetres.map(\.id)
        }
        mt.barres.ouvrirMenu(identifiant: "A", index: 0, fenetre: 10, evenement: evenement)
        XCTAssertEqual(pendant, [10, 11], "rien ne change sous le menu")
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.first?.fenetres.map(\.id), [12, 10, 11])
    }

    /// « La plus récente » porte le badge : la fenêtre qui arrive le prend, l'ancienne le perd.
    func testBadge_passeALaFenetreQuiArrive() throws {
        let mt = monter()
        mt.barres.badgesApps = ["a": "3"]
        mt.barres.reglages.badgesApps = .plusRecente
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.first?.badges, [10: "3"])
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 0)
        mt.barres.attendreOuverture(de: "a")
        mt.index.fenetresParBureau[1]?.insert(fenetre(13, "a", pid: 4), at: 0)
        mt.barres.rafraichir(deFond: true)
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.first?.badges, [13: "3"])
    }

    /// Une icône placée au milieu d'un groupe y reste quand une autre fenêtre arrive.
    func testIconePlaceeDansUnGroupe_elleGardeSaPlace() throws {
        let groupe = UUID()
        let icone = IconePlacee(bundle: "p", lieu: .groupe(groupe))
        let placee = Fenetre(id: ContenuPastille.idPlacee(icone), pid: -1, bundle: "p")
        let membres = [fenetre(1, "a"), placee, fenetre(2, "b")]
        var vue = ContenuPastille(bureau: 1, numero: 1, fenetres: membres)
        vue.placees = [placee.id: icone]
        var neuve = ContenuPastille(bureau: 1, numero: 1, fenetres: membres + [fenetre(3, "c")])
        neuve.placees = vue.placees
        let complete = try XCTUnwrap(vue.recevant([3], de: neuve, groupeDe: [1: groupe, 2: groupe]))
        XCTAssertEqual(complete.fenetres.map(\.id), [1, placee.id, 2, 3])
    }

    // MARK: Aperçus

    private func monterApercus() -> MontageApercus {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return mt
    }

    private func arriver(_ mt: MontageApercus) {
        mt.barres.attendreOuverture(de: "app")
        mt.fenetres.descriptions.append(Fabrique.description(13, pid: 1))
        mt.index.fenetresParBureau[2]?.insert(fenetre(13, "app"), at: 1)
        mt.barres.rafraichir(deFond: true)
    }

    /// La nouvelle s'insère entre deux miniatures : celle sous la souris reste où elle est à l'écran.
    func testApercus_laMiniatureSousLaSourisNeBougePas() throws {
        let mt = monterApercus()
        try mt.survolerLogo(10)
        let apercus = try XCTUnwrap(mt.apercus)
        let vue = apercus.panel.vue
        func centre(_ id: CGWindowID) throws -> CGPoint {
            let rang = try XCTUnwrap(apercus.fenetres.firstIndex { $0.id == id })
            let cellule = try XCTUnwrap(vue.disposition?.cellules[rang])
            let ecran = vue.cadreEcran(cellule)
            return CGPoint(x: ecran.midX, y: ecran.midY)
        }
        let avant = try centre(11)
        mt.ecrans.souris = avant
        vue.sourisDedans = true
        vue.reprendreSouris()
        XCTAssertEqual(vue.viseeApercus.fenetre, apercus.fenetres.firstIndex { $0.id == 11 })
        arriver(mt)
        XCTAssertEqual(Set(apercus.fenetres.map(\.id)), [10, 11, 13])
        XCTAssertEqual(try centre(11).x, avant.x, accuracy: 0.5)
    }

    /// Une fenêtre fermée reste estompée à sa place : une arrivée ne refait pas les aperçus sous la souris.
    func testApercus_uneFenetreEstompeeGardeLaRangee() throws {
        let mt = monterApercus()
        try mt.survolerLogo(10)
        let apercus = try XCTUnwrap(mt.apercus)
        mt.index.fenetresParBureau[2]?.removeAll { $0.id == 11 }
        mt.barres.rafraichir(deFond: true)
        XCTAssertEqual(apercus.disparues, [11])
        arriver(mt)
        XCTAssertEqual(apercus.fenetres.map(\.id), [10, 11])
        XCTAssertEqual(apercus.disparues, [11])
    }

    /// Ailleurs que dans ces aperçus, une arrivée ne les refait pas.
    func testApercus_arriveeSurUnAutreBureau_rienNEstRefait() throws {
        let mt = monterApercus()
        try mt.survolerLogo(12)
        let apercus = try XCTUnwrap(mt.apercus)
        let ouvertures = apercus.mouvementsRangee
        arriver(mt)
        XCTAssertEqual(apercus.fenetres.map(\.id), [12])
        XCTAssertEqual("\(apercus.mouvementsRangee)", "\(ouvertures)")
    }

    /// Une fenêtre montrée en taille réelle le reste : la nouvelle entre quand la souris la quitte.
    func testApercus_tailleReelle_laFenetreAttendSaFin() async throws {
        let mt = monterApercus()
        mt.barres.reglages.delaiTailleReelle = 0
        try mt.survolerLogo(10)
        let apercus = try XCTUnwrap(mt.apercus)
        try await mt.finirCaptures()
        apercus.panel.vue.surligner(0)
        apercus.survolerMiniature(0)
        await attendreQue("aperçu réel") { apercus.reel.fenetre != nil }
        arriver(mt)
        XCTAssertNotNil(apercus.reel.fenetre)
        XCTAssertEqual(Set(apercus.fenetres.map(\.id)), [10, 11])
        apercus.cacherReel()
        await attendreQue("fenêtre entrée") { Set(apercus.fenetres.map(\.id)) == [10, 11, 13] }
    }
}
