import XCTest
@testable import TopDock

/// Ranger plusieurs bureaux d'un coup (pastilles sélectionnées emmenées avec ⌘) : calculs purs du bloc (places, rang
/// visé, course), ordre final de l'écran, et suite de déplacements qui y mène un bureau après l'autre.
final class RangementBlocPastillesTests: XCTestCase {
    /// Cinq pastilles de 40 pt, 6 pt entre elles, à partir de 10 : bords gauches 10, 56, 102, 148, 194.
    private let repos: [RangementPastilles.Place] = (0 ..< 5).map {
        RangementPastilles.Place(bureau: UInt64($0 + 1), x: 10 + CGFloat($0) * 46, largeur: 40)
    }

    private var visibles: [UInt64] {
        repos.map(\.bureau)
    }

    // MARK: - Places et rang visé

    /// Le bloc se place d'un tenant, dans son ordre, au rang voulu parmi les autres.
    func testPlaces_blocAuRang() {
        let places = RangementPastilles.places(repos: repos, bloc: [2, 4], rang: 0)
        XCTAssertEqual(places[2], 10)
        XCTAssertEqual(places[4], 56)
        XCTAssertEqual(places[1], 102)
        XCTAssertEqual(places[3], 148)
        XCTAssertEqual(places[5], 194)
        let auBout = RangementPastilles.places(repos: repos, bloc: [2, 4], rang: 3)
        XCTAssertEqual([1, 3, 5, 2, 4].map { auBout[$0] }, [10, 56, 102, 148, 194])
    }

    /// Le bloc vise la place de son bord gauche ; ses rangs vont de 0 au nombre des autres.
    func testRangVise_bloc() {
        XCTAssertEqual(RangementPastilles.rangVise(x: 10, repos: repos, bloc: [2, 4]), 0)
        XCTAssertEqual(RangementPastilles.rangVise(x: 60, repos: repos, bloc: [2, 4]), 1)
        XCTAssertEqual(RangementPastilles.rangVise(x: 148, repos: repos, bloc: [2, 4]), 3, "au bout")
        XCTAssertEqual(RangementPastilles.rangVise(x: 300, repos: repos, bloc: [2, 4]), 3)
        XCTAssertEqual(RangementPastilles.rangVise(x: 35, repos: repos, bloc: [2, 4]), 1)
        XCTAssertEqual(RangementPastilles.rangVise(x: 35, repos: repos, bloc: [2, 4], actuel: 0), 0, "gardé")
        XCTAssertEqual(RangementPastilles.rangVise(x: 10, repos: repos, bloc: [1, 2, 3, 4, 5]), 0, "tout le bloc")
    }

    /// Les pastilles du bloc se serrent contre la pastille prise, qui reste sous la souris ; le bloc ne sort pas
    /// des pastilles de l'écran.
    func testBloc_serreContreLaPrise_etBorne() throws {
        let serre = try XCTUnwrap(RangementPastilles.bloc(repos: repos, bloc: [2, 4], pris: 4, decalage: 0))
        XCTAssertEqual(serre.places[4], 148, "la prise ne bouge pas")
        XCTAssertEqual(serre.places[2], 102, "2 se serre à sa gauche")
        XCTAssertEqual(serre.bord, 102)
        let aGauche = try XCTUnwrap(RangementPastilles.bloc(repos: repos, bloc: [2, 4], pris: 4, decalage: -200))
        XCTAssertEqual(aGauche.bord, 10, "arrêté au bord gauche")
        XCTAssertEqual(aGauche.places[4], 56)
        let aDroite = try XCTUnwrap(RangementPastilles.bloc(repos: repos, bloc: [2, 4], pris: 2, decalage: 500))
        XCTAssertEqual(aDroite.places[4], 194, "arrêté au bord droit")
        XCTAssertEqual(aDroite.places[2], 148)
        XCTAssertNil(RangementPastilles.bloc(repos: repos, bloc: [2, 9], pris: 2, decalage: 0), "bureau absent")
    }

    func testDepart_seulementSiLesPastillesSeSuivent() {
        XCTAssertEqual(RangementPastilles.depart(repos: visibles, bloc: [2, 3]), 1)
        XCTAssertEqual(RangementPastilles.depart(repos: visibles, bloc: [4, 5]), 3)
        XCTAssertNil(RangementPastilles.depart(repos: visibles, bloc: [2, 4]))
        XCTAssertNil(RangementPastilles.depart(repos: visibles, bloc: [3, 2]), "pas dans leur ordre")
        XCTAssertEqual(RangementPastilles.depart(repos: visibles, bloc: [5]), 4)
    }

    func testVoisins_unePlaceDeChaqueCote() throws {
        let milieu = try XCTUnwrap(RangementPastilles.voisins(bloc: [2, 3], visibles: visibles))
        XCTAssertEqual(milieu.gauche, 0)
        XCTAssertEqual(milieu.droite, 2)
        let debut = try XCTUnwrap(RangementPastilles.voisins(bloc: [1, 2], visibles: visibles))
        XCTAssertNil(debut.gauche, "au bout")
        let fin = try XCTUnwrap(RangementPastilles.voisins(bloc: [4, 5], visibles: visibles))
        XCTAssertNil(fin.droite, "au bout")
        XCTAssertNil(RangementPastilles.voisins(bloc: [2, 4], visibles: visibles), "dispersés")
    }

    // MARK: - Ordre final

    func testOrdreFinal_blocAuBout() {
        XCTAssertEqual(
            RangementPastilles.ordreFinal(bloc: [1, 2], visibles: visibles, rangVisible: 3, tous: visibles),
            [3, 4, 5, 1, 2]
        )
        XCTAssertEqual(
            RangementPastilles.ordreFinal(bloc: [4, 5], visibles: visibles, rangVisible: 0, tous: visibles),
            [4, 5, 1, 2, 3]
        )
    }

    /// Une sélection qui ne se suit pas est réunie, dans son ordre, là où elle est posée ; même posée à la place de
    /// sa première pastille, l'ordre change.
    func testOrdreFinal_selectionNonContigue() {
        XCTAssertEqual(
            RangementPastilles.ordreFinal(bloc: [1, 3, 5], visibles: visibles, rangVisible: 1, tous: visibles),
            [2, 1, 3, 5, 4]
        )
        XCTAssertEqual(
            RangementPastilles.ordreFinal(bloc: [2, 4], visibles: visibles, rangVisible: 1, tous: visibles),
            [1, 2, 4, 3, 5]
        )
    }

    func testOrdreFinal_aSaPlace_nil() {
        XCTAssertNil(RangementPastilles.ordreFinal(bloc: [2, 3], visibles: visibles, rangVisible: 1, tous: visibles))
        XCTAssertNil(RangementPastilles.ordreFinal(bloc: [2, 9], visibles: visibles, rangVisible: 0, tous: visibles))
    }

    /// Bureaux cachés et plein écran gardent leur ordre ; le bloc va juste après sa voisine de gauche.
    func testOrdreFinal_bureauxSansPastilleGardentLeurPlace() {
        let tous: [UInt64] = [1, 7, 2, 3, 8, 4, 5]
        XCTAssertEqual(
            RangementPastilles.ordreFinal(bloc: [1, 2], visibles: visibles, rangVisible: 2, tous: tous),
            [7, 3, 8, 4, 1, 2, 5]
        )
        // Au début : juste avant la pastille de droite, après le bureau caché qui la précède.
        XCTAssertEqual(
            RangementPastilles.ordreFinal(bloc: [4, 5], visibles: visibles, rangVisible: 0, tous: [7, 1, 2, 3, 4, 5]),
            [7, 4, 5, 1, 2, 3]
        )
    }

    // MARK: - Un bureau après l'autre

    /// Rangés un par un dans l'ordre du bloc, chacun après celui qui le précède dans l'ordre final : l'ordre final.
    func testRangsUnParUn_menentALOrdreFinal() throws {
        struct Cas {
            let bloc: [UInt64]
            let rang: Int
            var tous: [UInt64] = [1, 2, 3, 4, 5]
        }
        let cas = [
            Cas(bloc: [1, 2], rang: 3),
            Cas(bloc: [4, 5], rang: 0),
            Cas(bloc: [1, 3, 5], rang: 1),
            Cas(bloc: [2, 4], rang: 3),
            Cas(bloc: [1, 2], rang: 2, tous: [1, 7, 2, 3, 8, 4, 5]),
            Cas(bloc: [2, 3], rang: 0),
        ]
        for essai in cas {
            let final = try XCTUnwrap(RangementPastilles.ordreFinal(
                bloc: essai.bloc,
                visibles: visibles,
                rangVisible: essai.rang,
                tous: essai.tous
            ))
            var courant = essai.tous
            for bureau in essai.bloc {
                let place = try XCTUnwrap(OrdreBureaux.rang(de: bureau, vers: final, dans: courant))
                courant = OrdreBureaux.attendu(courant, bureau: bureau, rang: place)
            }
            XCTAssertEqual(courant, final, "bloc \(essai.bloc) au rang \(essai.rang)")
        }
    }

    /// Un bureau arrivé entre deux déplacements (app passée en plein écran) ne change pas la place du bloc parmi
    /// les autres ; un voisin parti : après le précédent encore là, ou au début ; le bureau lui-même parti : `nil`.
    func testRang_bureauArriveOuParti() {
        let final: [UInt64] = [3, 1, 2, 4]
        XCTAssertEqual(OrdreBureaux.rang(de: 1, vers: final, dans: [9, 1, 2, 3, 4]), 3, "après 3, plein écran compté")
        XCTAssertEqual(OrdreBureaux.rang(de: 3, vers: [3, 1, 2], dans: [1, 2, 3]), 0, "premier : au début")
        XCTAssertEqual(OrdreBureaux.rang(de: 1, vers: final, dans: [1, 2, 4]), 0, "3 parti : au début")
        XCTAssertEqual(OrdreBureaux.rang(de: 2, vers: final, dans: [3, 4, 2]), 1, "1 parti : après 3")
        XCTAssertNil(OrdreBureaux.rang(de: 5, vers: final, dans: [1, 2, 3, 4]), "absent")
    }

    /// Un bureau est à sa place s'il est entre ses voisins attendus, quoi qu'il arrive aux autres ; un voisin pris
    /// par un autre changement ne trompe pas.
    func testPlace_parSesVoisins() {
        let attendu: [UInt64] = [4, 1, 2, 3, 5]
        XCTAssertTrue(OrdreBureaux.place(de: 4, attendu: attendu, dans: [4, 1, 3, 2, 5]), "2 et 3 échangés")
        XCTAssertTrue(OrdreBureaux.place(de: 4, attendu: attendu, dans: [4, 9, 1, 2, 3, 5]), "plein écran arrivé")
        XCTAssertTrue(OrdreBureaux.place(de: 4, attendu: attendu, dans: [4, 2, 3, 5]), "1 parti")
        XCTAssertFalse(OrdreBureaux.place(de: 4, attendu: attendu, dans: [1, 4, 2, 3, 5]), "pas déplacé")
        XCTAssertFalse(OrdreBureaux.place(de: 1, attendu: [2, 3, 1], dans: [3, 1, 2]), "voisin de gauche seul")
        XCTAssertFalse(OrdreBureaux.place(de: 6, attendu: attendu, dans: attendu), "absent")
    }
}
