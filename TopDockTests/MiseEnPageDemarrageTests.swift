import XCTest
@testable import TopDock

/// Mesure des icônes au démarrage : tant qu'aucune mesure n'est allée au bout sur un écran, la place
/// prudente reste réservée et rien n'est supposé sous la barre.
@MainActor
final class MiseEnPageDemarrageTests: XCTestCase {
    private let grand = Fabrique.ecran("GRAND", x: 0, largeur: 2560)
    private let petit = Fabrique.ecran("PETIT", x: 2560, largeur: 1920)

    private func service(_ accessibilite: AccessibiliteFactice) -> MiseEnPage {
        let service = MiseEnPage(
            accessibilite: accessibilite,
            fenetres: FenetresFactices(),
            ecrans: EcransFactices(ecrans: [grand, petit]),
            evenements: Evenements()
        )
        service.icones.sondesMax = 200
        return service
    }

    /// Constaté : accessibilité lente au démarrage, quelques sondes par mesure. Tant
    /// qu'aucune mesure n'est allée au bout, la place prudente reste réservée ; la mesure complète la
    /// remplace aussitôt, même plus étroite.
    func testInterrompueAuDemarrage_placePrudente_puisCompletePlaceReelle() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.icones = 1900 ... 2560
        let service = service(accessibilite)
        XCTAssertEqual(service.place(pour: grand).debutIcones, 1024, "avant toute mesure")
        service.icones.sondesMax = 3
        service.mesurerIcones()
        XCTAssertTrue(service.icones.incomplete)
        XCTAssertLessThan(service.debutIcones["GRAND"] ?? 0, 670, "minimum trouvé")
        XCTAssertEqual(service.place(pour: grand).debutIcones, MiseEnPage.placeReduite(largeurEcran: 2560))
        service.icones.sondesMax = 200
        XCTAssertTrue(service.mesurerIcones())
        XCTAssertTrue(service.icones.completes.contains("GRAND"))
        XCTAssertEqual(service.place(pour: grand).debutIcones, 670, accuracy: 4, "place réelle, sans attente")
    }

    /// Constaté au second lancement : les premières sondes depuis la droite tombent sur des
    /// icônes illisibles et la mesure s'arrête au plafond. Pas de conclusion « aucune icône » : la borne
    /// de l'icône de Top Dock (802 pt) ne remplace pas la place prudente.
    func testInterrompueSurDesIllisibles_pasDeConclusion() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.rien = 1500 ... 2560
        let service = service(accessibilite)
        service.cadreIconeTopDock = { CGRect(x: 1758, y: 1056, width: 24, height: 24) }
        service.icones.sondesMax = 3
        service.mesurerIcones()
        XCTAssertFalse(service.icones.completes.contains("GRAND"))
        XCTAssertTrue(service.icones.incomplete, "suite demandée")
        XCTAssertEqual(service.place(pour: grand).debutIcones, MiseEnPage.placeReduite(largeurEcran: 2560))
    }

    /// Avant la première mesure complète, des icônes collées à la barre ne la font ni reculer ni cacher :
    /// la place prudente est gardée. Après, la règle habituelle (icônes supposées sous la barre) revient.
    func testBarreToucheeAuDemarrage_pasDIconesSupposees() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.icones = 4000 ... 4480
        accessibilite.notrePanneau = 3700 ... 3999
        let service = service(accessibilite)
        service.cadresBarres = { [CGRect(x: 3700, y: 0, width: 300, height: 30)] }
        service.mesurerIcones()
        XCTAssertFalse(service.icones.completes.contains("PETIT"))
        XCTAssertEqual(service.place(pour: petit).debutIcones, MiseEnPage.placeReduite(largeurEcran: 1920))
        XCTAssertNotNil(ParametresMiseEnPage.standard.disposer(logos: [2], place: service.place(pour: petit)))
        // Barre partie : la mesure va au bout et prend la place réelle.
        accessibilite.notrePanneau = nil
        service.mesurerIcones()
        XCTAssertTrue(service.icones.completes.contains("PETIT"))
        XCTAssertEqual(service.place(pour: petit).debutIcones, 490, accuracy: 4)
        // Désormais, des icônes collées à la barre la font reculer (supposées dessous).
        accessibilite.icones = 3990 ... 4480
        accessibilite.notrePanneau = 3700 ... 3989
        service.cadresBarres = { [CGRect(x: 3700, y: 0, width: 290, height: 30)] }
        XCTAssertTrue(service.mesurerIcones())
        XCTAssertEqual(service.place(pour: petit).debutIcones, 4480 - 3700 + MesureIcones.marge, accuracy: 4)
    }

    /// Dernière largeur complète gardée d'un lancement à l'autre : au démarrage, elle s'ajoute à la place
    /// prudente (768 pt sur le petit écran, plus étroite que ses icônes) ; la mesure complète la remplace et la garde.
    func testDerniereLargeurGardee_auDemarrage_puisRemplacee() {
        let accessibilite = AccessibiliteFactice()
        accessibilite.icones = 3500 ... 4480
        var gardees: [String: CGFloat] = ["PETIT": 1006]
        let service = service(accessibilite)
        service.memoireIcones = MemoireIcones(lire: { gardees }, ecrire: { gardees = $0 })
        XCTAssertEqual(service.place(pour: petit).debutIcones, 1006, "avant toute mesure")
        service.icones.sondesMax = 2
        service.mesurerIcones()
        XCTAssertEqual(service.place(pour: petit).debutIcones, 1006, "mesure interrompue")
        service.icones.sondesMax = 200
        for _ in 0 ..< 3 {
            service.mesurerIcones()
        }
        XCTAssertTrue(service.icones.completes.contains("PETIT"))
        XCTAssertEqual(service.place(pour: petit).debutIcones, 990, accuracy: 4)
        XCTAssertEqual(gardees["PETIT"] ?? 0, 990, accuracy: 4, "nouvelle largeur gardée")
    }
}
