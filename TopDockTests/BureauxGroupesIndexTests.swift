import XCTest
@testable import TopDock

/// Un groupe vit sur un seul bureau : ce que l'index lit (plein écran, réduite, deux écrans) et le
/// branchement du coordinateur.
extension BureauxGroupesTests {
    // MARK: - Lecture de l'index

    private func indexLu(
        ecrans: [BureauxEcran],
        fenetres parBureau: [UInt64: [CGWindowID]]
    ) async -> [LectureBureauxGroupes] {
        let espaces = EspacesFactices(ecrans: ecrans, fenetres: parBureau)
        let fenetres = FenetresFactices()
        let ids = Set(parBureau.values.joined())
        fenetres.descriptions = ids.sorted().map { Fabrique.description($0, pid: 100) }
        fenetres.bundles = [100: "com.apple.Notes"]
        let index = IndexFenetres(
            espaces: espaces,
            systeme: fenetres,
            evenements: Evenements(),
            monBundle: "io.github.enozzz.topdock"
        )
        var instant = 0.0
        index.instantLecture = {
            instant += 3
            return instant
        }
        var lues: [LectureBureauxGroupes] = []
        index.apresLecture = { [unowned index] lecture in
            XCTAssertFalse(index.fenetresParBureau.isEmpty, "appelé après la mise à jour de l'index")
            lues.append(lecture)
        }
        for _ in 0 ..< 3 {
            index.rafraichir()
            await index.attendreLecture()
        }
        return lues
    }

    func testIndex_chaqueLectureMemeSansChangement() async {
        let lues = await indexLu(ecrans: [Fabrique.bureaux("A", [1, 2], actif: 1)], fenetres: [1: [10], 2: [11]])
        XCTAssertEqual(lues.count, 3, "trois lectures, même identiques : trois appels")
        XCTAssertEqual(lues.last?.parBureau, [1: [10], 2: [11]])
        XCTAssertEqual(lues.last?.ordinaires, [1, 2])
        XCTAssertEqual(lues.last?.ecrans, ["A"])
        XCTAssertEqual(lues.map(\.instant), [3, 6, 9])
    }

    func testIndex_pleinEcranEtAutreExclus() async throws {
        let ecran = BureauxEcran(
            identifiant: "A",
            tous: [Bureau(id: 1, genre: .utilisateur), Bureau(id: 5, genre: .pleinEcran), Bureau(id: 6, genre: .autre)],
            actif: 1
        )
        let lues = await indexLu(ecrans: [ecran], fenetres: [1: [10], 5: [11], 6: [12]])
        XCTAssertEqual(try XCTUnwrap(lues.last).parBureau, [1: [10]], "plein écran et autres ne comptent pas")
        XCTAssertEqual(lues.last?.ordinaires, [1])
        // Elles ne sortent donc pas de leur groupe.
        let (service, groupe) = try monterService([f10, f11, f12])
        lues.forEach(service.suivreBureaux)
        XCTAssertEqual(service.etat.groupe(id: groupe.id)?.ids, [10, 11, 12])
    }

    func testIndex_fenetreReduite_surAucunBureau_resteDansSonGroupe() async throws {
        // 11 réduite : sur aucun bureau, absente de la lecture.
        let lues = await indexLu(ecrans: [Fabrique.bureaux("A", [1, 2], actif: 1)], fenetres: [1: [10], 2: []])
        let (service, groupe) = try monterService([f10, f11])
        lues.forEach(service.suivreBureaux)
        XCTAssertEqual(service.etat.groupe(id: groupe.id)?.ids, [10, 11])
    }

    func testIndex_deuxEcransSepares_laFenetreDeLAutreEcranSort() async throws {
        let ecrans = [Fabrique.bureaux("A", [1, 2], actif: 1), Fabrique.bureaux("B", [3], actif: 3)]
        let (service, groupe) = try monterService([f10, f11, f12])
        service.suivreBureaux(lecture([1: [10, 11, 12]], a: 0, ordinaires: [1, 2, 3], ecrans: ["A", "B"]))
        // 12 glissée sur l'autre écran : un autre bureau.
        let lues = await indexLu(ecrans: ecrans, fenetres: [1: [10, 11], 3: [12]])
        lues.forEach(service.suivreBureaux)
        XCTAssertEqual(service.etat.groupe(id: groupe.id)?.ids, [10, 11])
    }

    func testIndex_ecransPartages_rienNeSort() async throws {
        // Bureaux partagés (« Main ») : les deux écrans montrent le même bureau.
        let lues = await indexLu(ecrans: [Fabrique.bureaux("Main", [1, 2], actif: 1)], fenetres: [1: [10, 11, 12]])
        let (service, groupe) = try monterService([f10, f11, f12])
        lues.forEach(service.suivreBureaux)
        XCTAssertEqual(service.etat.groupe(id: groupe.id)?.ids, [10, 11, 12])
    }

    func testCoordinateur_brancheLesGroupesSurLIndex() async throws {
        let espaces = EspacesFactices(ecrans: [Fabrique.bureaux("A", [1, 2], actif: 1)], fenetres: [1: [10, 11]])
        let fenetres = FenetresFactices()
        fenetres.descriptions = [Fabrique.description(10, pid: 100), Fabrique.description(11, pid: 100)]
        fenetres.bundles = [100: "com.apple.Notes"]
        let index = IndexFenetres(espaces: espaces, systeme: fenetres, evenements: Evenements(), monBundle: "x")
        var instant = 0.0
        index.instantLecture = {
            instant += 3
            return instant
        }
        let notes = [
            Fenetre(id: 10, pid: 100, bundle: "com.apple.Notes"),
            Fenetre(id: 11, pid: 100, bundle: "com.apple.Notes"),
        ]
        let (service, _) = try monterService(notes)
        Coordinateur.brancher(service, sur: index)
        index.rafraichir()
        await index.attendreLecture()
        espaces.changerFenetres([1: [10], 2: [11]])
        for _ in 0 ..< 2 {
            index.rafraichir()
            await index.attendreLecture()
        }
        XCTAssertTrue(service.etat.estVide, "11 partie sur le bureau 2 : groupe dissous")
    }
}
