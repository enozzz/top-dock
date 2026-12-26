import XCTest
@testable import TopDock

/// Fenêtres hors de l'écran et réduites, pour `SuiviReduites`.
private final class HorsEcranFactice: FenetresSysteme, @unchecked Sendable {
    var hors: [DescriptionFenetre] = []
    var reduites: Set<CGWindowID> = []
    /// Réponse pour toutes les fenêtres, à la place de `reduites`.
    var reponse: ReductionFenetre?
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

    func reduction(de fenetre: CGWindowID, pid _: pid_t) -> ReductionFenetre {
        demandes.append(fenetre)
        return reponse ?? (reduites.contains(fenetre) ? .reduite : .pasReduite)
    }
}

/// Fenêtres réduites : gardées dans la pastille de leur bureau, l'accessibilité demandée une fois.
final class FenetresReduitesTests: XCTestCase {
    private func fenetre(_ id: CGWindowID) -> DescriptionFenetre {
        DescriptionFenetre(id: id, pid: 5, couche: 0, cadre: CGRect(x: 0, y: 0, width: 400, height: 300), opacite: 1)
    }

    private func lire(
        _ suivi: SuiviReduites,
        _ espaces: EspacesFactices,
        _ systeme: HorsEcranFactice,
        instant: Double = 0
    ) -> (parBureau: [UInt64: [DescriptionFenetre]], suivi: SuiviReduites) {
        suivi.lire(presentes: [4], bureaux: [1, 2], espaces: espaces, systeme: systeme, instant: instant)
    }

    /// Accessibilité pas encore accordée, ou app masquée : la fenêtre est redemandée à la lecture suivante.
    func testReponseImpossible_redemandeeALaLectureSuivante() {
        let systeme = HorsEcranFactice()
        systeme.hors = [fenetre(1)]
        let espaces = EspacesFactices(bureauxDesFenetres: [1: [2]])
        systeme.reponse = .inconnue
        let avant = lire(SuiviReduites(), espaces, systeme)
        XCTAssertTrue(avant.parBureau.isEmpty)
        XCTAssertTrue(avant.suivi.ecartees.isEmpty, "pas écartée sans réponse")
        systeme.reponse = .reduite
        XCTAssertEqual(lire(avant.suivi, espaces, systeme).parBureau[2]?.map(\.id), [1])
    }

    func testReponse_dApresLEchecDeLaDemande() {
        XCTAssertNil(ReductionFenetre(echec: .success))
        XCTAssertEqual(ReductionFenetre(echec: .cannotComplete), .muette, "l'app ne répond pas : redemandée")
        XCTAssertEqual(ReductionFenetre(echec: .apiDisabled), .inconnue, "Accessibilité pas accordée : redemandée")
        XCTAssertEqual(ReductionFenetre(echec: .attributeUnsupported), .pasReduite)
    }

    /// App occupée : une seule demande par lecture, puis redemandée après un délai qui double.
    func testAppMuette_redemandeeApresUnDelaiQuiDouble() {
        let systeme = HorsEcranFactice()
        systeme.hors = [fenetre(1), fenetre(2)]
        let espaces = EspacesFactices(bureauxDesFenetres: [1: [2], 2: [2]])
        systeme.reponse = .muette
        var suivi = lire(SuiviReduites(), espaces, systeme).suivi
        XCTAssertEqual(systeme.demandes, [1], "la seconde fenêtre de l'app n'attend pas à son tour")
        suivi = lire(suivi, espaces, systeme, instant: 3).suivi
        XCTAssertEqual(systeme.demandes, [1], "pas avant 5 s")
        suivi = lire(suivi, espaces, systeme, instant: 6).suivi
        XCTAssertEqual(systeme.demandes, [1, 1])
        suivi = lire(suivi, espaces, systeme, instant: 12).suivi
        XCTAssertEqual(systeme.demandes, [1, 1], "le délai a doublé")
        systeme.reponse = .reduite
        let apres = lire(suivi, espaces, systeme, instant: 17)
        XCTAssertEqual(apres.parBureau[2]?.map(\.id), [1, 2])
        XCTAssertTrue(apres.suivi.muettes.isEmpty)
    }

    func testReduite_surSonBureau_lesAutresEcartees_uneSeuleDemande() {
        let systeme = HorsEcranFactice()
        // 1 : réduite du bureau 2 ; 2 : gardée hors de l'écran ; 3 : sur deux bureaux ; 4 : déjà dans une liste.
        systeme.hors = [fenetre(1), fenetre(2), fenetre(3), fenetre(4)]
        systeme.reduites = [1]
        let espaces = EspacesFactices(bureauxDesFenetres: [1: [2], 2: [2], 3: [1, 2], 4: [2]])
        let premiere = lire(SuiviReduites(), espaces, systeme)
        XCTAssertEqual(premiere.parBureau[2]?.map(\.id), [1])
        XCTAssertEqual(premiere.suivi.ecartees, [2])
        XCTAssertEqual(systeme.demandes, [1, 2])
        let seconde = lire(premiere.suivi, espaces, systeme)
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
