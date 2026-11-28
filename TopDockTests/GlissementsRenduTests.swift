import QuartzCore
import XCTest
@testable import TopDock

/// Glissements des cadres tels que Core Animation les dessine (rendu hors écran, `RenduCalques`) : à la
/// première image d'un changement, une rangée garde la place qu'elle avait, quel que soit le changement de
/// `bounds` (origine, élargissements successifs, élargie puis rétrécie en cours de route, hauteur). Temps
/// figé sous la racine (`RenduHorsEcran`) : la première image est celle du début des glissements, pas celle
/// du temps réel écoulé jusqu'au rendu.
@MainActor
final class GlissementsRenduTests: XCTestCase {
    /// Gardé ici : le délégué d'un calque n'est pas retenu.
    private let ressorts = Ressorts()

    /// Rangée (ancrage en bas à gauche) à x 50, de 100 × 20, avec un repère rouge de 10 × 20 à son bord
    /// gauche, dans une racine noire de 400 × `hauteur` (40 laisse la place à une hauteur qui grandit).
    private func scene(hauteur: CGFloat = 20) throws -> (rendu: RenduHorsEcran, rangee: CALayer) {
        let racine = CALayer()
        let rangee = CALayer.barre(ressorts)
        let repere = CALayer()
        changerCalques(anime: false) {
            racine.frame = CGRect(x: 0, y: 0, width: 400, height: hauteur)
            racine.backgroundColor = .black
            rangee.anchorPoint = .zero
            rangee.frame = CGRect(x: 50, y: 0, width: 100, height: 20)
            repere.frame = CGRect(x: 0, y: 0, width: 10, height: 20)
            repere.backgroundColor = CGColor(red: 1, green: 0, blue: 0, alpha: 1)
            rangee.addSublayer(repere)
            racine.addSublayer(rangee)
        }
        return try (RenduHorsEcran(racine), rangee)
    }

    /// Colonnes du repère sur la ligne du milieu du rendu.
    private func repere(_ rendu: RenduHorsEcran) throws -> [Int] {
        try rendu.rendre().colonnesRouges()
    }

    func testBoundsAvecUneAutreOrigine_premiereImageALaPlaceDeDepart() throws {
        let (rendu, rangee) = try scene()
        // Origine 20 : à l'arrivée, le repère est dessiné à 30 ; à la première image, encore à 50.
        changerCalques(anime: true) { rangee.bounds = CGRect(x: 20, y: 0, width: 130, height: 20) }
        let cles = rangee.animationKeys() ?? []
        XCTAssertTrue(cles.contains { $0.hasPrefix("glissement.bounds.origin.") }, "origine glissée à part")
        XCTAssertTrue(cles.contains { $0.hasPrefix("glissement.bounds.size.") }, "taille glissée à part")
        XCTAssertEqual(try repere(rendu).first, 50)
    }

    func testElargissementsSuccessifs_premiereImageALaPlaceDeDepart() throws {
        let (rendu, rangee) = try scene()
        changerCalques(anime: true) { rangee.frame = CGRect(x: 50, y: 0, width: 130, height: 20) }
        XCTAssertEqual(try repere(rendu).first, 50)
        changerCalques(anime: true) { rangee.frame = CGRect(x: 50, y: 0, width: 160, height: 20) }
        XCTAssertEqual(try repere(rendu).first, 50, "deux glissements additifs en cours, aucun saut")
    }

    func testElargiePuisRetrecieEnCoursDeRoute_premiereImageALaPlaceDeDepart() throws {
        let (rendu, rangee) = try scene()
        changerCalques(anime: true) { rangee.frame = CGRect(x: 50, y: 0, width: 130, height: 20) }
        changerCalques(anime: true) { rangee.frame = CGRect(x: 50, y: 0, width: 90, height: 20) }
        let rouges = try repere(rendu)
        XCTAssertEqual(rouges.first, 50)
        XCTAssertEqual(rouges.last, 59)
    }

    func testHauteurQuiGrandit_repereAuxMemesLignes() throws {
        let (rendu, rangee) = try scene(hauteur: 40)
        let lignes = { (rendu: RenduCalques) in
            (0 ..< rendu.hauteur).filter { !rendu.colonnesRouges(ligne: $0).isEmpty }
        }
        let avant = try lignes(rendu.rendre())
        XCTAssertEqual(avant.count, 20, "repère dessiné")
        changerCalques(anime: true) { rangee.frame = CGRect(x: 50, y: 0, width: 100, height: 30) }
        XCTAssertEqual(try lignes(rendu.rendre()), avant, "repère dessiné aux mêmes lignes")
    }
}
