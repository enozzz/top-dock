import QuartzCore
import XCTest
@testable import TopDock

/// Le contour de sélection des pastilles image par image (temps figé, `RenduHorsEcran`) : pendant un glissement,
/// ses pièces sont là où la géométrie des formes affichées les met, rayons compris, et ses coins restent des
/// cercles.
@MainActor
final class ContourGlissementRenduTests: XCTestCase {
    private typealias Forme = ContourPastilles.Forme

    /// Gardé ici : le délégué d'un calque n'est pas retenu.
    private let ressorts = Ressorts()
    private let instants: [CFTimeInterval] = [0, 0.02, 0.05, 0.1, 0.2]

    private struct Scene {
        let rendu: RenduHorsEcran
        let formes: [CALayer]
        let contour: CalquesContour
    }

    /// Ce que le contour affiche (repère de la rangée).
    private struct Affiche {
        var boite: CGRect
        var fond: [Forme]
        var traits: [CGRect]
        var coins: [Forme]
        /// Cadres des cercles des coins.
        var cercles: [CGRect]
    }

    /// Une rangée avec des formes de pastilles (rayon glissant, comme `CalquesPastille`) et le contour qui les
    /// entoure, posés sans animation sur `depart`.
    private func scene(_ depart: [Forme]) throws -> Scene {
        let racine = CALayer()
        let rangee = CALayer.barre(ressorts)
        let formes = depart.map { _ in
            let forme = CALayer.barre(ressorts)
            forme.marquerRayonGlissant()
            return forme
        }
        let contour = CalquesContour(dans: rangee, ressorts: ressorts, nom: "contour", plan: -1)
        contour.peindre(.pour(sombre: true, contraste: false))
        changerCalques(anime: false) {
            racine.frame = CGRect(x: 0, y: 0, width: 200, height: 60)
            rangee.frame = racine.bounds
            racine.addSublayer(rangee)
            formes.forEach(rangee.addSublayer)
        }
        let scene = try Scene(rendu: RenduHorsEcran(racine), formes: formes, contour: contour)
        changerCalques(anime: false) { poser(depart, scene) }
        return scene
    }

    /// Pose les formes et le contour qui les suit, comme `ajusterCadresBureaux`, dans la transaction de l'appelant.
    private func poser(_ formes: [Forme], _ scene: Scene) {
        for (calque, forme) in zip(scene.formes, formes) {
            calque.frame = forme.cadre
            calque.cornerRadius = forme.rayon
        }
        if let geometrie = ContourPastilles.geometrie(formes, epaisseur: 1) {
            scene.contour.placer(geometrie)
        }
    }

    private func affiche(_ calque: CALayer) -> CALayer {
        calque.presentation() ?? calque
    }

    private func formesAffichees(_ scene: Scene) -> [Forme] {
        scene.formes.map { Forme(cadre: affiche($0).frame, rayon: affiche($0).cornerRadius) }
    }

    private func contourAffiche(_ contour: CalquesContour) -> Affiche {
        let boite = affiche(contour.calque).frame
        let fond = affiche(contour.fond).frame.offsetBy(dx: boite.minX, dy: boite.minY).origin
        let traits = affiche(contour.traits).frame.offsetBy(dx: boite.minX, dy: boite.minY).origin
        let dans = { (origine: CGPoint, cadre: CGRect) in cadre.offsetBy(dx: origine.x, dy: origine.y) }
        return Affiche(
            boite: boite,
            fond: contour.piecesFond
                .map { Forme(cadre: dans(fond, affiche($0).frame), rayon: affiche($0).cornerRadius) },
            traits: contour.piecesTraits.map { dans(traits, affiche($0).frame) },
            coins: contour.piecesCoins.map {
                Forme(cadre: dans(traits, affiche($0.boite).frame), rayon: affiche($0.cercle).cornerRadius)
            },
            cercles: contour.piecesCoins.map { affiche($0.cercle).frame }
        )
    }

    private func egaux(_ vu: CGRect, _ voulu: CGRect, _ message: String) {
        let paires = [(vu.minX, voulu.minX), (vu.minY, voulu.minY), (vu.width, voulu.width), (vu.height, voulu.height)]
        for (valeur, attendue) in paires {
            XCTAssertEqual(valeur, attendue, accuracy: 0.01, "\(message) : \(vu) au lieu de \(voulu)")
        }
    }

    /// Une pastille descendue qui remonte (loupe refermée) : à chaque image, le contour entoure la forme
    /// affichée, ses coins de son rayon.
    func testUnePastilleQuiRemonte_leContourSuitLaFormeAChaqueImage() throws {
        let depart = [Forme(cadre: CGRect(x: 20, y: 0, width: 60, height: 45), rayon: 12)]
        let arrivee = [Forme(cadre: CGRect(x: 30, y: 0, width: 40, height: 25), rayon: 7.5)]
        let scene = try scene(depart)
        changerCalques(anime: true) { poser(arrivee, scene) }
        for instant in instants {
            scene.rendu.instant = instant
            let formes = formesAffichees(scene)
            if instant == 0.05 {
                XCTAssertGreaterThan(formes[0].rayon, arrivee[0].rayon + 1, "encore en route")
            }
            let attendu = try XCTUnwrap(ContourPastilles.geometrie(formes, epaisseur: 1))
            let vu = contourAffiche(scene.contour)
            egaux(vu.boite, attendu.boite, "boîte à \(instant) s")
            for (piece, forme) in zip(vu.fond, attendu.fond) {
                egaux(piece.cadre, forme.cadre, "fond à \(instant) s")
                XCTAssertEqual(piece.rayon, forme.rayon, accuracy: 0.01, "rayon du fond à \(instant) s")
            }
            for (trait, cadre) in zip(vu.traits, attendu.traits) {
                egaux(trait, cadre, "trait à \(instant) s")
            }
            for (coin, attendu) in zip(vu.coins, attendu.coins) {
                egaux(coin.cadre, attendu.boite, "coin à \(instant) s")
                XCTAssertEqual(coin.rayon, attendu.boite.width, accuracy: 0.01, "rayon du coin à \(instant) s")
            }
        }
    }

    /// Une pastille de la série qui descend (marche qui grandit) : les coins du contour et les disques du fond
    /// restent des cercles à chaque image, et les coins extérieurs suivent les formes affichées.
    func testMarcheQuiGrandit_coinsRonds() throws {
        let repos = { (x: CGFloat) in Forme(cadre: CGRect(x: x, y: 0, width: 40, height: 25), rayon: 7.5) }
        let depart = [repos(10), repos(56)]
        let arrivee = [repos(10), Forme(cadre: CGRect(x: 56, y: 0, width: 50, height: 45), rayon: 12)]
        let scene = try scene(depart)
        changerCalques(anime: true) { poser(arrivee, scene) }
        for instant in instants {
            scene.rendu.instant = instant
            let vu = contourAffiche(scene.contour)
            for (coin, cercle) in zip(vu.coins, vu.cercles) {
                XCTAssertEqual(coin.rayon, coin.cadre.width, accuracy: 0.01, "coin de son rayon à \(instant) s")
                XCTAssertEqual(cercle.width, 2 * coin.rayon, accuracy: 0.01, "cercle à \(instant) s")
            }
            // Les disques du fond, de chaque côté de la jonction (après les pastilles et le pont).
            for disque in [vu.fond[3], vu.fond[5]] {
                XCTAssertEqual(disque.cadre.width, 2 * disque.rayon, accuracy: 0.01, "disque à \(instant) s")
            }
            let attendu = try XCTUnwrap(ContourPastilles.geometrie(formesAffichees(scene), epaisseur: 1))
            for (coin, attendu) in zip(vu.coins.prefix(4), attendu.coins.prefix(4)) {
                egaux(coin.cadre, attendu.boite, "coin extérieur à \(instant) s")
            }
        }
    }
}
