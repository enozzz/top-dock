import XCTest
@testable import TopDock

/// Fenêtre ouverte depuis la barre pendant un survol : elle entre aussitôt dans sa pastille et dans les aperçus,
/// sans attendre que la souris en sorte ; les autres changements attendent.
@MainActor
final class OuverturesTests: XCTestCase {
    private func fenetre(_ id: CGWindowID, _ bundle: String, pid: pid_t = 1) -> Fenetre {
        Fenetre(id: id, pid: pid, bundle: bundle)
    }

    // MARK: Attente

    func testAttente_seulesLesFenetresDemandeesPuisPlusRien() {
        let debut = Date(timeIntervalSince1970: 1000)
        var attendues = OuverturesAttendues()
        attendues.attendre("mail", fenetres: [fenetre(1, "mail"), fenetre(2, "notes")], maintenant: debut)
        let lues = [fenetre(1, "mail"), fenetre(2, "notes"), fenetre(3, "mail"), fenetre(4, "notes")]
        XCTAssertEqual(attendues.arrivees(lues, maintenant: debut), [3])
        // Une seconde demande avant la fin de la première : la fenêtre déjà arrivée reste demandée.
        attendues.attendre("mail", fenetres: lues, maintenant: debut.addingTimeInterval(1))
        XCTAssertEqual(attendues.arrivees(lues + [fenetre(5, "mail")], maintenant: debut.addingTimeInterval(2)), [3, 5])
        let tard = debut.addingTimeInterval(OuverturesAttendues.duree + 2)
        XCTAssertTrue(attendues.arrivees(lues, maintenant: tard).isEmpty)
        XCTAssertTrue(attendues.apps(maintenant: tard).isEmpty)
    }

    // MARK: Pastille

    private func pastille(_ fenetres: [Fenetre]) -> ContenuPastille {
        ContenuPastille(bureau: 1, numero: 1, fenetres: fenetres)
    }

    func testPastille_laNouvelleVientApresCelleQuElleSuit() throws {
        let vue = pastille([fenetre(1, "a"), fenetre(2, "b"), fenetre(3, "c")])
        // Recalculée : l'ordre a changé, une fenêtre venue d'ailleurs (9) est là aussi.
        let neuve = pastille([fenetre(9, "z"), fenetre(3, "c"), fenetre(1, "a"), fenetre(4, "d"), fenetre(2, "b")])
        let complete = try XCTUnwrap(vue.recevant([4], de: neuve))
        XCTAssertEqual(complete.fenetres.map(\.id), [1, 4, 2, 3], "rien d'autre ne change de place, la 9 attend")
        XCTAssertNil(complete.recevant([4], de: neuve), "déjà là")
        XCTAssertNil(vue.recevant([], de: neuve))
    }

    func testPastille_appReunie_laFenetreEntreDansSonIcone() throws {
        var vue = pastille([fenetre(1, "a"), fenetre(2, "b")])
        vue.badges = [2: "3"]
        var neuve = pastille([fenetre(5, "b"), fenetre(1, "a")])
        neuve.reunies = [5: [fenetre(5, "b"), fenetre(2, "b")]]
        let complete = try XCTUnwrap(vue.recevant([5], de: neuve))
        XCTAssertEqual(complete.fenetres.map(\.id), [1, 5], "l'icône reste à sa place")
        XCTAssertEqual(complete.reunies[5]?.map(\.id), [5, 2])
        XCTAssertNil(complete.reunies[2])
        XCTAssertEqual(complete.badges, [5: "3"])
    }

    func testPastille_iconePlacee_laFenetrePrendSaPlace() throws {
        let icone = IconePlacee(bundle: "a", lieu: .bureau(ecran: "A", numero: 1))
        let placee = Fenetre(id: ContenuPastille.idPlacee(icone), pid: -1, bundle: "a")
        var vue = pastille([placee, fenetre(2, "b")])
        vue.placees = [placee.id: icone]
        vue.placeesOuvertes = [placee.id]
        let neuve = pastille([fenetre(2, "b"), fenetre(7, "a")])
        let complete = try XCTUnwrap(vue.recevant([7], de: neuve))
        XCTAssertEqual(complete.fenetres.map(\.id), [7, 2])
        XCTAssertTrue(complete.placees.isEmpty)
        XCTAssertTrue(complete.placeesOuvertes.isEmpty)
        XCTAssertTrue(complete.reunies.isEmpty)
    }

    // MARK: Barre

    private let source = AppsOuvertesFactices()
    private let donnees = DonneesApps()

    private func monter(attente: AttenteFactice? = nil) -> Montage {
        let mt = Montage(attente: attente, apps: donnees, appsOuvertes: source)
        mt.index.fenetresParBureau[1] = [fenetre(10, "app.a", pid: 4)]
        source.apps = [AppOuverte(bundle: "app.a", pid: 4)]
        donnees.garder("com.garde")
        mt.barres.reglages.appsSansFenetre = .ouvertesEtGardees
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return mt
    }

    func testEtagere_laFenetreEntreDansLaPastillePendantLeSurvol() throws {
        let mt = monter()
        let montree = try XCTUnwrap(mt.barres.barres["A"]?.contenus.last)
        XCTAssertTrue(montree.etagere)
        let app = try XCTUnwrap(montree.fenetres.first { $0.bundle == "com.garde" })
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 0)
        XCTAssertNotNil(mt.barres.survol)

        mt.barres.ouvrirDepuisEtagere(app)
        XCTAssertEqual(source.rouvertes, ["com.garde"])
        source.changer([AppOuverte(bundle: "app.a", pid: 4), AppOuverte(bundle: "com.garde", pid: 7)])
        XCTAssertEqual(
            mt.barres.barres["A"]?.contenus.last?.fenetres.first { $0.bundle == "com.garde" }?.pid, 7,
            "lancée : elle prend le point d'une app ouverte"
        )
        mt.index.fenetresParBureau[1] = [
            fenetre(21, "com.garde", pid: 7), fenetre(22, "ailleurs", pid: 8), fenetre(10, "app.a", pid: 4),
        ]
        mt.barres.rafraichir(deFond: true)
        let contenus = try XCTUnwrap(mt.barres.barres["A"]?.contenus)
        XCTAssertEqual(contenus.first?.fenetres.map(\.id), [21, 10], "la fenêtre demandée, pas l'autre")
        XCTAssertEqual(mt.barres.barres["A"]?.disposition?.pastilles.first?.logos.positions.count, 2)
        XCTAssertEqual(
            contenus.last?.fenetres.map(\.bundle),
            montree.fenetres.map(\.bundle),
            "l'étagère reste en place"
        )

        // La souris partie : la disposition complète, où l'app n'est plus dans l'étagère.
        mt.ecrans.souris = CGPoint(x: -10000, y: -10000)
        mt.barres.sortir()
        mt.barres.rafraichir()
        let apres = try XCTUnwrap(mt.barres.barres["A"]?.contenus)
        XCTAssertEqual(Set(apres.first?.fenetres.map(\.id) ?? []), [21, 22, 10])
        XCTAssertFalse(apres.contains { $0.etagere && $0.fenetres.contains { $0.bundle == "com.garde" } })
    }

    func testSansDemande_uneFenetreVenueDAilleursAttendLaSortie() throws {
        let mt = monter()
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 0)
        mt.index.fenetresParBureau[1] = [fenetre(22, "ailleurs", pid: 8), fenetre(10, "app.a", pid: 4)]
        mt.barres.rafraichir(deFond: true)
        XCTAssertEqual(mt.barres.barres["A"]?.contenus.first?.fenetres.map(\.id), [10])
    }

    /// La fenêtre arrive souvent entre deux lectures de l'index : quelques lectures de plus, puis plus rien.
    func testLectures_rapprocheesPuisFinies() async {
        let attente = AttenteFactice()
        let mt = monter(attente: attente)
        let avant = mt.index.lectures
        mt.barres.attendreOuverture(de: "com.garde")
        await attente.avancer(.milliseconds(450))
        XCTAssertEqual(mt.index.lectures, avant + 1)
        await attente.avancer(.seconds(20), par: .milliseconds(100))
        XCTAssertEqual(mt.index.lectures, avant + OuverturesAttendues.lectures.count)
    }

    // MARK: Aperçus

    func testApercus_laFenetreDemandeeSAjouteSansDeplacerLesAutres() throws {
        let mt = MontageApercus()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        try mt.survolerLogo(10)
        let apercus = try XCTUnwrap(mt.apercus)
        XCTAssertEqual(Set(apercus.fenetres.map(\.id)), [10, 11])
        mt.barres.attendreOuverture(de: "app")
        mt.fenetres.descriptions.append(Fabrique.description(13, pid: 1))
        mt.index.fenetresParBureau[2]?.append(fenetre(13, "app"))
        mt.index.fenetresParBureau[2]?.append(fenetre(14, "autre", pid: 2))
        mt.barres.rafraichir(deFond: true)
        XCTAssertEqual(Set(apercus.fenetres.map(\.id)), [10, 11, 13])
        XCTAssertTrue(apercus.ouvert)
    }
}
