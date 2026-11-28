import CoreGraphics
import XCTest
@testable import TopDock

/// Touches envoyées pour un raccourci des bureaux : aucun modificateur ne reste posé après coup
/// (constaté : relâchement de la souris à 0x40000 après une bascule emportée).
@MainActor
final class ToucheEnvoyeeTests: XCTestCase {
    func testCtrlFleche_appuiEtRelachementDuCtrl() {
        let sequence = Raccourci.droiteParDefaut.sequence()
        XCTAssertEqual(sequence, [
            ToucheEnvoyee(touche: 59, appui: true, flags: .maskControl),
            ToucheEnvoyee(touche: 124, appui: true, flags: [.maskControl, .maskSecondaryFn]),
            ToucheEnvoyee(touche: 124, appui: false, flags: [.maskControl, .maskSecondaryFn]),
            ToucheEnvoyee(touche: 59, appui: false, flags: []),
        ])
    }

    func testPlusieursModificateurs_relachesDansLOrdreInverse_derniersVides() {
        let raccourci = Raccourci(touche: 2, modificateurs: [.maskCommand, .maskControl, .maskAlternate])
        let sequence = raccourci.sequence()
        XCTAssertEqual(sequence.map(\.touche), [59, 58, 55, 2, 2, 55, 58, 59])
        XCTAssertEqual(sequence.map(\.appui), [true, true, true, true, false, false, false, false])
        XCTAssertEqual(sequence[3].flags, [.maskControl, .maskAlternate, .maskCommand], "pas de Fn hors flèches")
        XCTAssertEqual(sequence.last?.flags, [])
        XCTAssertEqual(sequence[5].flags, [.maskControl, .maskAlternate])
    }

    func testSansModificateur_toucheSeule() {
        let sequence = Raccourci(touche: 123, modificateurs: []).sequence()
        XCTAssertEqual(sequence.count, 2)
        XCTAssertEqual(sequence.last, ToucheEnvoyee(touche: 123, appui: false, flags: .maskSecondaryFn))
    }

    func testJamaisDAppuiDeFn() {
        let raccourci = Raccourci(touche: 124, modificateurs: [.maskControl, .maskSecondaryFn])
        XCTAssertFalse(raccourci.sequence().contains { $0.touche == 63 }, "kVK_Function jamais envoyé")
        XCTAssertEqual(raccourci.sequence().last?.flags, [])
    }

    func testClavierSysteme_posteLaSequenceComplete() {
        var postees: [[ToucheEnvoyee]] = []
        let clavier = ClavierSysteme(tenus: { [] }, poster: { postees.append($0) })
        clavier.envoyer(.gaucheParDefaut)
        XCTAssertEqual(postees, [Raccourci.gaucheParDefaut.sequence()])
        XCTAssertEqual(postees.first?.last, ToucheEnvoyee(touche: 59, appui: false, flags: []))
    }

    func testCtrlDejaTenu_niAppuiNiRelachement_finSurLeCtrlTenu() {
        let sequence = Raccourci.droiteParDefaut.sequence(tenus: .maskControl)
        XCTAssertEqual(sequence, [
            ToucheEnvoyee(touche: 124, appui: true, flags: [.maskControl, .maskSecondaryFn]),
            ToucheEnvoyee(touche: 124, appui: false, flags: [.maskControl, .maskSecondaryFn]),
        ])
    }

    func testCommandeTenue_porteeParChaqueEvenement_etDrapeauxDeFin() {
        let sequence = Raccourci.droiteParDefaut.sequence(tenus: [.maskCommand, .maskNonCoalesced])
        XCTAssertEqual(sequence, [
            ToucheEnvoyee(touche: 59, appui: true, flags: [.maskControl, .maskCommand]),
            ToucheEnvoyee(touche: 124, appui: true, flags: [.maskControl, .maskCommand, .maskSecondaryFn]),
            ToucheEnvoyee(touche: 124, appui: false, flags: [.maskControl, .maskCommand, .maskSecondaryFn]),
            ToucheEnvoyee(touche: 59, appui: false, flags: .maskCommand),
        ], "seuls les quatre modificateurs comptent ; ⌘ n'est ni appuyé ni relâché")
    }

    func testClavierSysteme_litLesModificateursTenus() {
        var postees: [[ToucheEnvoyee]] = []
        let clavier = ClavierSysteme(tenus: { .maskCommand }, poster: { postees.append($0) })
        clavier.envoyer(.gaucheParDefaut)
        XCTAssertEqual(postees, [Raccourci.gaucheParDefaut.sequence(tenus: .maskCommand)])
        XCTAssertEqual(postees.first?.last?.flags, .maskCommand)
    }

    // MARK: - Repli de BasculeBureau

    func testRepliFleches_raccourcisDeLUtilisateur_unParBureau() {
        let clavier = ClavierFactice()
        let commutateur = CommutateurISS(clavier: clavier)
        commutateur.fleches(de: 1, vers: 3)
        commutateur.fleches(de: 3, vers: 2)
        XCTAssertEqual(clavier.envoyes, [.droiteParDefaut, .droiteParDefaut, .gaucheParDefaut])
    }

    func testRepliFleches_reaffectes() {
        let clavier = ClavierFactice()
        let droite = Raccourci(touche: 124, modificateurs: [.maskControl, .maskAlternate])
        clavier.lus = RaccourcisEspaces(gauche: .gaucheParDefaut, droite: droite)
        CommutateurISS(clavier: clavier).fleches(de: 0, vers: 1)
        XCTAssertEqual(clavier.envoyes, [droite])
        XCTAssertEqual(droite.sequence().last?.flags, [])
    }

    func testRepliFleches_desactivesOuDejaLa_rien() {
        let clavier = ClavierFactice()
        clavier.lus = RaccourcisEspaces(gauche: nil, droite: nil)
        let commutateur = CommutateurISS(clavier: clavier)
        commutateur.fleches(de: 0, vers: 2)
        commutateur.fleches(de: 2, vers: 0)
        clavier.lus = .parDefaut
        commutateur.fleches(de: 1, vers: 1)
        XCTAssertTrue(clavier.envoyes.isEmpty)
    }
}
