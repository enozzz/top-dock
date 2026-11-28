import XCTest
@testable import TopDock

/// Déplacements de la rangée des aperçus notés avec leur cause : les pas d'un même geste réunis, un tampon fixe.
final class MouvementsRangeeTests: XCTestCase {
    private let debut = Date(timeIntervalSinceReferenceDate: 1000)

    func testPasDuSuiviReunis_puisUnDefilement() {
        var mouvements = MouvementsRangee()
        mouvements.noter(.ouverture, de: -2000, vers: -2000, quand: debut)
        mouvements.noter(.suivi(curseur: -984), de: -2000, vers: -2010, quand: debut.addingTimeInterval(0.1))
        mouvements.noter(.suivi(curseur: -970), de: -2010, vers: -2040, quand: debut.addingTimeInterval(0.2))
        mouvements.noter(.defilement, de: -2040, vers: -2100, quand: debut.addingTimeInterval(0.3))
        XCTAssertEqual(mouvements.mouvements.count, 3)
        XCTAssertEqual(mouvements.textes(maintenant: debut.addingTimeInterval(1.3)), [
            "défilement : -2040 → -2100, il y a 1.0 s",
            "suivi du curseur x -984 → -970 (2 pas) : -2000 → -2040, il y a 1.1 s",
            "ouverture : -2000 → -2000, il y a 1.3 s",
        ])
        XCTAssertEqual(mouvements.derniere, "défilement")
    }

    func testPauseDePlusDUneDemiSeconde_deuxGestes() {
        var mouvements = MouvementsRangee()
        mouvements.noter(.defilement, de: 0, vers: 10, quand: debut)
        XCTAssertTrue(mouvements.enCours(.defilement, quand: debut.addingTimeInterval(0.4)))
        XCTAssertFalse(mouvements.enCours(.defilement, quand: debut.addingTimeInterval(0.6)))
        XCTAssertFalse(mouvements.enCours(.suivi(curseur: 0), quand: debut.addingTimeInterval(0.1)))
        mouvements.noter(.defilement, de: 10, vers: 20, quand: debut.addingTimeInterval(0.6))
        XCTAssertEqual(mouvements.mouvements.count, 2)
    }

    func testTamponFixe_lesPlusAnciensPartent() {
        var mouvements = MouvementsRangee()
        for rang in 0 ..< 12 {
            mouvements.noter(.pastille(UInt64(rang)), de: 0, vers: 0, quand: debut.addingTimeInterval(Double(rang)))
        }
        XCTAssertEqual(mouvements.mouvements.count, MouvementsRangee.capacite)
        XCTAssertEqual(mouvements.mouvements.first?.cause, .pastille(4))
    }
}
