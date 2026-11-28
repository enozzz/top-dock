import XCTest
@testable import TopDock

/// Fenêtres hors de l'écran et réduites, pour `SuiviReduites`.
private final class HorsEcranFactice: FenetresSysteme, @unchecked Sendable {
    var hors: [DescriptionFenetre] = []
    var reduites: Set<CGWindowID> = []
    private(set) var demandes: [CGWindowID] = []

    func decrire(_: [CGWindowID]) -> [DescriptionFenetre] {
        []
    }

    func affichees() -> [DescriptionFenetre] {
        []
    }

    func titres(_: [CGWindowID]) -> [CGWindowID: String] {
        [:]
    }

    func bundle(de _: pid_t) -> String? {
        "app"
    }

    var pidAppDevant: pid_t? {
        nil
    }

    func toutes(de _: pid_t) -> [DescriptionFenetre] {
        []
    }

    func lireAffichage() -> AffichageFenetres {
        AffichageFenetres(fenetres: [], missionControl: false)
    }

    func horsEcran() -> [DescriptionFenetre] {
        hors
    }

    func estReduite(_ fenetre: CGWindowID, pid _: pid_t) -> Bool {
        demandes.append(fenetre)
        return reduites.contains(fenetre)
    }
}

/// Fenêtres réduites : gardées dans la pastille de leur bureau, l'accessibilité demandée une fois.
final class FenetresReduitesTests: XCTestCase {
    private func fenetre(_ id: CGWindowID) -> DescriptionFenetre {
        DescriptionFenetre(id: id, pid: 5, couche: 0, cadre: CGRect(x: 0, y: 0, width: 400, height: 300), opacite: 1)
    }

    func testReduite_surSonBureau_lesAutresEcartees_uneSeuleDemande() {
        let systeme = HorsEcranFactice()
        // 1 : réduite du bureau 2 ; 2 : app masquée ; 3 : sur deux bureaux ; 4 : déjà dans une liste.
        systeme.hors = [fenetre(1), fenetre(2), fenetre(3), fenetre(4)]
        systeme.reduites = [1]
        let espaces = EspacesFactices(bureauxDesFenetres: [1: [2], 2: [2], 3: [1, 2], 4: [2]])
        let premiere = SuiviReduites().lire(presentes: [4], bureaux: [1, 2], espaces: espaces, systeme: systeme)
        XCTAssertEqual(premiere.parBureau[2]?.map(\.id), [1])
        XCTAssertEqual(premiere.suivi.ecartees, [2])
        XCTAssertEqual(systeme.demandes, [1, 2])
        let seconde = premiere.suivi.lire(presentes: [4], bureaux: [1, 2], espaces: espaces, systeme: systeme)
        XCTAssertEqual(seconde.parBureau, premiere.parBureau)
        XCTAssertEqual(systeme.demandes, [1, 2], "réponses gardées : rien redemandé")
    }

    func testMarqueReduite_dessineeEtEstompee() throws {
        let icone = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { cadre in
            NSColor.red.setFill()
            cadre.fill()
            return true
        }
        let marques = MarquesLogos(reduites: [7])
        let marque = try XCTUnwrap(marques.marque(7, contraste: false))
        XCTAssertNil(marques.marque(8, contraste: false), "sans marque : l'icône seule")
        XCTAssertNotNil(marque.composer(icone))
        XCTAssertLessThan(MarqueReduite.opacite, 1)
    }
}
