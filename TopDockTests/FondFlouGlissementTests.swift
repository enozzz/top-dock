import AppKit
import XCTest
@testable import TopDock

/// Glissement du verre (Liquid Glass) : il suit à chaque image le cadre affiché de la rangée, sans masque
/// sur son ancêtre (avant, le masque et l'union du départ et de l'arrivée faisaient se recomposer tout le
/// verre : spasme de la barre à l'apparition du « + »), et l'horloge d'images s'arrête toujours.
@MainActor
final class FondFlouGlissementTests: XCTestCase {
    private let tahoe = OperatingSystemVersion(majorVersion: 26, minorVersion: 0, patchVersion: 0)

    private func verre() throws -> FondFlou {
        guard #available(macOS 26, *) else { throw XCTSkip("Liquid Glass demande macOS 26") }
        return FondFlou(masque: CALayer(), version: tahoe, arguments: [])
    }

    /// Verre et rangée qu'il suit (glissements additifs des ressorts de la barre).
    private func verreEtRangee(_ depart: CGRect, ressorts: Ressorts) throws -> (fond: FondFlou, rangee: CALayer) {
        let fond = try verre()
        let rangee = CALayer.barre(ressorts)
        changerCalques(anime: false) { rangee.frame = depart }
        fond.calqueSuivi = rangee
        fond.placer(depart, anime: false)
        return (fond, rangee)
    }

    func testVerre_pendantUnGlissement_suitLaRangeeAfficheeSansMasque() throws {
        let ressorts = Ressorts()
        let depart = CGRect(x: 40, y: 3, width: 200, height: 18)
        let arrivee = CGRect(x: 20, y: 3, width: 300, height: 18)
        let (fond, rangee) = try verreEtRangee(depart, ressorts: ressorts)
        changerCalques(anime: true) { rangee.frame = arrivee }
        fond.placer(arrivee, anime: true)
        XCTAssertTrue(fond.glissementEnCours)
        XCTAssertNotNil(fond.lienImages, "horloge d'images pendant le glissement seulement")
        XCTAssertNil(fond.layer?.mask, "aucun masque sur l'ancêtre du verre : ombre et liseré seraient coupés")
        XCTAssertEqual(fond.effet.frame, depart, "le verre garde le cadre affiché jusqu'à l'image suivante")

        // Une image : le verre prend le cadre affiché de la rangée (ici sans présentation : son modèle).
        let maintenant = CACurrentMediaTime()
        fond.suivreImage(maintenant: maintenant, vise: maintenant + 1.0 / 60)
        XCTAssertTrue(fond.glissementEnCours)
        XCTAssertEqual(fond.effet.frame, (rangee.presentation() ?? rangee).frame)
        XCTAssertNil(fond.layer?.mask)

        // Décalage de la fenêtre pendant le glissement : le verre suit.
        let avant = fond.effet.frame
        fond.decaler(10)
        XCTAssertEqual(fond.effet.frame.minX, avant.minX + 10, accuracy: 0.01)

        // Plus de glissement sur la rangée : verre recalé, horloge arrêtée.
        rangee.removeAllAnimations()
        fond.suivreImage(maintenant: maintenant + 0.4, vise: maintenant + 0.41)
        XCTAssertFalse(fond.glissementEnCours)
        XCTAssertNil(fond.lienImages)
        XCTAssertNil(fond.layer?.mask)
        XCTAssertEqual(fond.effet.frame, arrivee.offsetBy(dx: 10, dy: 0), "verre recalé sur la rangée")
    }

    /// Verre de la barre dans une fenêtre : pendant un glissement vers une rangée posée entre deux pixels, après un
    /// décalage de la fenêtre, puis à la fin, ses bouts restent sur les pixels, un pixel en dedans de la rangée, et
    /// il finit sans saut là où il était.
    func testVerreDeLaBarre_glissementEtDecalage_unPixelEnDedans() throws {
        let fond = try verre()
        let fenetre = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 30),
            styleMask: .borderless,
            backing: .buffered,
            defer: true
        )
        fenetre.contentView?.addSubview(fond)
        fond.frame = NSRect(x: 0, y: 0, width: 400, height: 30)
        fond.verticale = 0 ... 29.5
        let echelle = fenetre.backingScaleFactor
        let pixel = 1 / echelle
        XCTAssertEqual(fond.retraitCotes, pixel)
        func surLesPixels(_ cadre: CGRect, _ etape: String) {
            for bord in [cadre.minX, cadre.maxX] {
                XCTAssertEqual((bord * echelle).rounded(), bord * echelle, accuracy: 0.001, etape)
            }
        }
        let ressorts = Ressorts()
        let rangee = CALayer.barre(ressorts)
        let depart = CGRect(x: 40, y: 0, width: 200, height: 30)
        changerCalques(anime: false) { rangee.frame = depart }
        fond.calqueSuivi = rangee
        fond.placer(depart, anime: false)
        XCTAssertEqual(fond.effet.frame, CGRect(x: 40 + pixel, y: 0, width: 200 - 2 * pixel, height: 29.5))

        let arrivee = CGRect(x: 30.3, y: 0, width: 260.6, height: 30)
        changerCalques(anime: true) { rangee.frame = arrivee }
        fond.placer(arrivee, anime: true)
        XCTAssertTrue(fond.glissementEnCours)
        let maintenant = CACurrentMediaTime()
        fond.suivreImage(maintenant: maintenant, vise: maintenant + 1.0 / 60)
        let enRoute = fond.effet.frame
        surLesPixels(enRoute, "pendant le glissement")
        let affichee = (rangee.presentation() ?? rangee).frame
        XCTAssertEqual(enRoute.minX, affichee.minX + pixel, accuracy: pixel / 2 + 0.001, "un pixel en dedans")
        XCTAssertEqual(enRoute.maxX, affichee.maxX - pixel, accuracy: pixel / 2 + 0.001, "un pixel en dedans")

        fond.decaler(3)
        XCTAssertEqual(fond.effet.frame, enRoute.offsetBy(dx: 3, dy: 0), "le retrait suit le décalage")
        surLesPixels(fond.effet.frame, "après le décalage")

        rangee.removeAllAnimations()
        fond.suivreImage(maintenant: maintenant + 0.4, vise: maintenant + 0.41)
        XCTAssertFalse(fond.glissementEnCours)
        XCTAssertEqual(fond.effet.frame, fond.cadreVerre(fond.cadre), "recalé sans saut")
        XCTAssertEqual(fond.effet.frame, enRoute.offsetBy(dx: 3, dy: 0), "arrivé là où il était")
    }

    func testVerre_glissementSansFin_recaleApresUneSeconde() throws {
        let ressorts = Ressorts()
        let depart = CGRect(x: 40, y: 3, width: 200, height: 18)
        let (fond, rangee) = try verreEtRangee(depart, ressorts: ressorts)
        changerCalques(anime: true) { rangee.frame = depart.insetBy(dx: -20, dy: 0) }
        fond.placer(rangee.frame, anime: true)
        let loin = CACurrentMediaTime() + FondFlou.dureeMaxSuivi + 0.1
        fond.suivreImage(maintenant: loin, vise: loin + 1.0 / 60)
        XCTAssertFalse(fond.glissementEnCours, "l'horloge d'images s'arrête toujours")
        XCTAssertNil(fond.lienImages)
    }

    func testVerre_glissementRemplace_memeHorlogeEtPlacementSansAnimationQuiTermine() throws {
        let ressorts = Ressorts()
        let (fond, rangee) = try verreEtRangee(CGRect(x: 40, y: 3, width: 200, height: 18), ressorts: ressorts)
        changerCalques(anime: true) { rangee.frame = CGRect(x: 30, y: 3, width: 250, height: 18) }
        fond.placer(rangee.frame, anime: true)
        let horloge = try XCTUnwrap(fond.lienImages)
        changerCalques(anime: true) { rangee.frame = CGRect(x: 10, y: 3, width: 320, height: 18) }
        fond.placer(rangee.frame, anime: true)
        XCTAssertTrue(fond.lienImages === horloge, "un glissement qui en remplace un autre garde l'horloge")
        XCTAssertNil(fond.layer?.mask)
        // Un placement sans animation termine le glissement aussitôt.
        fond.placer(CGRect(x: 10, y: 3, width: 320, height: 18), anime: false)
        XCTAssertFalse(fond.glissementEnCours)
        XCTAssertNil(fond.lienImages)
        XCTAssertEqual(fond.effet.frame, CGRect(x: 10, y: 3, width: 320, height: 18))
    }

    func testVerre_sansRangeeASuivre_pasDeGlissement() throws {
        let fond = try verre()
        fond.placer(CGRect(x: 40, y: 3, width: 200, height: 18), anime: false)
        fond.placer(CGRect(x: 40, y: 3, width: 240, height: 18), anime: true)
        XCTAssertFalse(fond.glissementEnCours)
        XCTAssertEqual(fond.effet.frame, CGRect(x: 40, y: 3, width: 240, height: 18))
    }

    func testCadreVise_prolongeLaVitesseSansDepasserLArrivee() {
        let precedent = (temps: 1.0, cadre: CGRect(x: 10, y: 3, width: 100, height: 18))
        let affiche = CGRect(x: 10, y: 3, width: 110, height: 18)
        let arrivee = CGRect(x: 10, y: 3, width: 130, height: 18)
        // 10 pt en 1/60 s : la prochaine image (1/60 s plus tard) en ajoute 10.
        let vise = FondFlou.cadreVise(
            affiche: affiche, precedent: precedent, maintenant: 1 + 1.0 / 60, vise: 1 + 2.0 / 60, arrivee: arrivee
        )
        XCTAssertEqual(vise.minX, 10, accuracy: 0.001, "le bord gauche immobile le reste")
        XCTAssertEqual(vise.maxX, 130, accuracy: 0.001)
        // Plus loin que l'arrivée : borné à l'arrivée (pas de rebond).
        let borne = FondFlou.cadreVise(
            affiche: affiche, precedent: precedent, maintenant: 1 + 1.0 / 60, vise: 1 + 5.0 / 60, arrivee: arrivee
        )
        XCTAssertEqual(borne.maxX, arrivee.maxX, accuracy: 0.001)
        // Première image : le cadre affiché tel quel.
        XCTAssertEqual(
            FondFlou.cadreVise(affiche: affiche, precedent: nil, maintenant: 2, vise: 2.1, arrivee: arrivee),
            affiche
        )
    }
}
