import XCTest
@testable import TopDock

/// Fenêtre qui a le focus, réglée à la main.
@MainActor
final class SuiviFocusFactice: SuiviFocus {
    var fenetre: CGWindowID?
    var changement: (@MainActor () -> Void)?
    private(set) var demarre = false

    func demarrer() {
        demarre = true
    }

    func arreter() {
        demarre = false
    }

    func changer(_ fenetre: CGWindowID?) {
        self.fenetre = fenetre
        changement?()
    }
}

/// Repère « Fenêtre au premier plan » : suivi démarré avec le réglage, repère qui suit le focus (et
/// l'icône réunie), icône au focus gardée hors du « +n ».
@MainActor
final class BarresFocusTests: XCTestCase {
    private let focus = SuiviFocusFactice()

    private func monter(repere: Reglages.RepereFocus = .anneau) -> Montage {
        let mt = Montage(focus: focus)
        mt.index.fenetresParBureau[1] = [
            Fenetre(id: 10, pid: 1, bundle: "a"),
            Fenetre(id: 11, pid: 1, bundle: "a"),
            Fenetre(id: 12, pid: 2, bundle: "b"),
        ]
        var reglages = mt.barres.reglages
        reglages.repereFocus = repere
        mt.barres.reglages = reglages
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return mt
    }

    private func vue(_ mt: Montage) throws -> BarreVue {
        try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
    }

    func testSuivi_demarreAvecLeReglage_arreteSansLui() {
        let mt = monter(repere: .aucun)
        XCTAssertFalse(focus.demarre, "aucun repère : rien ne tourne")
        var reglages = mt.barres.reglages
        reglages.repereFocus = .point
        mt.barres.reglages = reglages
        XCTAssertTrue(focus.demarre)
        mt.barres.masquer()
        XCTAssertFalse(focus.demarre, "barres masquées")
    }

    func testRepere_suitLeFocus() throws {
        let mt = monter()
        focus.changer(11)
        XCTAssertEqual(try vue(mt).logosAvecFocus, [11])
        focus.changer(12)
        XCTAssertEqual(try vue(mt).logosAvecFocus, [12])
        focus.changer(999)
        XCTAssertTrue(try vue(mt).logosAvecFocus.isEmpty, "fenêtre absente de la barre")
        XCTAssertTrue(mt.barres.ligneFocus().hasPrefix("Focus : fenêtre 999 ; repère anneau"))
    }

    /// Le fond passe du sombre au clair : le repère change de teinte avec les pastilles, sans attendre un
    /// changement de fenêtre.
    func testRepere_suitLApparenceDuFond() throws {
        let mt = monter(repere: .point)
        focus.changer(12)
        let vue = try vue(mt)
        func teinte() -> CGFloat? {
            let repere = vue.calques(du: 1)?.logos[12]?.sublayers?.first { $0.name == BarreVue.nomRepereFocus }
            return repere?.backgroundColor?.components?.first
        }
        for (apparence, gris) in [(NSAppearance.Name.darkAqua, 1.0), (.aqua, 0), (.darkAqua, 1)] {
            vue.fond.vueApparence.appearance = NSAppearance(named: apparence)
            let teint = expectation(description: "repère en \(apparence.rawValue)")
            attendre(teint) { teinte() == gris }
            wait(for: [teint], timeout: 2)
        }
    }

    func testRepere_surLIconeReunie() throws {
        let mt = monter()
        var reglages = mt.barres.reglages
        reglages.regrouperParApp = true
        mt.barres.reglages = reglages
        focus.changer(11)
        XCTAssertEqual(try vue(mt).logosAvecFocus, [10], "l'icône réunie qui la représente")
    }

    func testStyle_cadres() {
        let bornes = CGRect(x: 0, y: 0, width: 20, height: 20)
        let anneau = StyleRepereFocus(forme: .anneau, contraste: false).cadre(bornes)
        XCTAssertEqual(anneau, bornes.insetBy(dx: -1.5, dy: -1.5))
        let point = StyleRepereFocus(forme: .point, contraste: false).cadre(bornes)
        XCTAssertEqual(point.midX, bornes.midX)
        XCTAssertGreaterThan(point.maxY, bornes.maxY, "sous le logo")
        // Pastille d'un point plus haute que ses logos (grands logos) : le repère y tient, pas coupé par le bas.
        XCTAssertLessThanOrEqual(point.maxY, bornes.maxY + 1)
        let trait = StyleRepereFocus(forme: .soulignement, contraste: true).cadre(bornes)
        XCTAssertEqual(trait.width, 12)
        XCTAssertEqual(trait.height, 2.5)
        XCTAssertLessThanOrEqual(trait.maxY, bornes.maxY + 1)
    }

    /// Toutes les tailles de logos, loupe comprise : le point et le soulignement restent dans le point de pastille sous
    /// le logo, et ne mordent pas le dessin de l'icône (au plus un demi-point de son vide).
    func testStyle_sousLeDessinDeLIcone() {
        for cote in stride(from: Reglages.bornesTailleLogo.lowerBound, through: 120, by: 1) {
            let bornes = CGRect(x: 0, y: 0, width: cote, height: cote)
            let dessin = bornes.maxY - Reglages.videIcones * cote
            for style in [
                StyleRepereFocus(forme: .point, contraste: false),
                StyleRepereFocus(forme: .soulignement, contraste: false),
                StyleRepereFocus(forme: .soulignement, contraste: true),
            ] {
                let cadre = style.cadre(bornes)
                let cas = "\(style.forme), logo de \(cote)"
                XCTAssertLessThanOrEqual(cadre.maxY, bornes.maxY + StyleRepereFocus.depassement, cas)
                XCTAssertGreaterThanOrEqual(cadre.minY, dessin - 0.5, cas)
                XCTAssertEqual(cadre.minY, cadre.minY.rounded(), "au point près, \(cas)")
            }
        }
    }

    func testPlaqueEtGrandsLogos_leRepereSuitLaTailleDuLogo() {
        let logo = CALayer()
        logo.frame = CGRect(x: 0, y: 0, width: 26, height: 26)
        let repere = CALayer()
        logo.addSublayer(repere)
        let blanc = CGColor(gray: 1, alpha: 1)
        StyleRepereFocus(forme: .plaque, contraste: false).appliquer(repere, couleur: blanc, logo: logo)
        XCTAssertEqual(logo.backgroundColor?.alpha, 0.3, "fond derrière l'icône")
        XCTAssertEqual(logo.cornerRadius, 6)
        XCTAssertEqual(repere.frame, .zero)
        StyleRepereFocus(forme: .anneau, contraste: false).appliquer(repere, couleur: blanc, logo: logo)
        XCTAssertNil(logo.backgroundColor, "plus de plaque")
        // La loupe agrandit le logo : l'anneau suit, plus épais.
        logo.frame = CGRect(x: 0, y: 0, width: 52, height: 52)
        StyleRepereFocus.lu(repere)?.ajuster(repere, logo: logo)
        XCTAssertEqual(repere.frame, logo.bounds.insetBy(dx: -1.5, dy: -1.5))
        XCTAssertGreaterThan(repere.borderWidth, 3)
    }

    func testGarderFocus_laDernierePlaceMontree() {
        let fenetres = (1 ... 6).map { Fenetre(id: CGWindowID($0), pid: pid_t($0), bundle: "app\($0)") }
        let contenu = ContenuPastille(bureau: 1, numero: 1, fenetres: fenetres)
        let logos = DispositionLogos(positions: [0, 20, 40], reste: 3, positionReste: 60, decalage: 0)
        let pastille = DispositionPastille(x: 0, largeur: 100, logos: logos, cibles: nil)
        let disposition = DispositionBarre(x: 0, largeur: 100, pastilles: [pastille], marge: 0, boutonAjout: nil)
        let gardes = BarresController.garderFocus([contenu], disposition: disposition, focus: 5)
        XCTAssertEqual(gardes[0].fenetres.map(\.id), [1, 2, 5, 3, 4, 6])
        let montre = BarresController.garderFocus([contenu], disposition: disposition, focus: 2)
        XCTAssertEqual(montre, [contenu], "déjà montrée : rien ne bouge")
        XCTAssertEqual(BarresController.garderFocus([contenu], disposition: disposition, focus: nil), [contenu])
    }
}
