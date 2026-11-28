import AppKit
import XCTest
@testable import TopDock

/// L'ombre des logos qui se chevauchent est dessinée dans leur image : aucune ombre de calque (recalculée
/// à chaque image de la loupe), et elle part dès qu'ils sont de nouveau côte à côte.
@MainActor
final class OmbreLogoTests: XCTestCase {
    private let parametres = ParametresMiseEnPage.standard
    private let fenetres = (0 ..< 3).map { Fenetre(id: CGWindowID(10 + $0), pid: 1, bundle: "app\($0)") }

    /// Carré plein de 40 pt au centre d'une image de 64 pt.
    private let icone = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { _ in
        NSColor.white.setFill()
        NSRect(x: 12, y: 12, width: 40, height: 40).fill()
        return true
    }

    private func placer(_ calques: CalquesPastille, positions: [CGFloat]) {
        let icone = icone
        calques.placerLogos(
            fenetres,
            disposition: DispositionLogos(positions: positions, reste: 0, positionReste: nil),
            parametres: parametres,
            icone: { _ in icone },
            anime: false
        )
    }

    private func images(_ calques: CalquesPastille) -> [NSImage?] {
        fenetres.map { calques.logos[$0.id]?.contents as? NSImage }
    }

    func testLogosQuiSeChevauchent_ombreDansLImage_puisRetireeCoteACote() {
        let calques = CalquesPastille(echelle: 2, ressorts: Ressorts())
        let taille = parametres.tailleLogo
        placer(calques, positions: [0, taille + 10, 2 * (taille + 10)])
        XCTAssertTrue(images(calques).allSatisfy { $0 === icone }, "côte à côte : l'icône seule")

        placer(calques, positions: [0, taille / 2, taille])
        XCTAssertTrue(images(calques).allSatisfy { $0 != nil && $0 !== icone }, "qui se chevauchent : image ombrée")
        XCTAssertTrue(
            calques.logos.values.allSatisfy { $0.shadowOpacity == 0 },
            "aucune ombre de calque, recalculée à chaque image de la loupe"
        )

        placer(calques, positions: [0, taille + 10, 2 * (taille + 10)])
        XCTAssertTrue(images(calques).allSatisfy { $0 === icone }, "de nouveau côte à côte : l'icône seule")
    }

    /// Icône d'une app éteinte (étagère, icône placée) : ni le gris ni l'ombre ne se perdent aux bascules.
    func testImagePosee_gardeeAuxBasculesDeLOmbre() {
        let calques = CalquesPastille(echelle: 2, ressorts: Ressorts())
        let taille = parametres.tailleLogo
        placer(calques, positions: [0, taille + 10, 2 * (taille + 10)])
        let grise = NSImage(size: NSSize(width: 64, height: 64))
        calques.poserImage(grise, pour: 10)
        XCTAssertTrue(images(calques)[0] === grise)

        placer(calques, positions: [0, taille / 2, taille])
        XCTAssertTrue(images(calques)[0] !== grise, "qui se chevauchent : image ombrée")
        XCTAssertTrue(images(calques)[0] !== icone, "composée depuis l'image grise, pas l'icône")
        calques.poserImage(grise, pour: 10)
        XCTAssertTrue(images(calques)[0] !== grise, "posée pendant un chevauchement : ombrée aussi")

        placer(calques, positions: [0, taille + 10, 2 * (taille + 10)])
        XCTAssertTrue(images(calques)[0] === grise, "de nouveau côte à côte : l'image grise, pas l'icône")
    }

    func testOmbre_aDroiteDuDessin() throws {
        let image = try XCTUnwrap(OmbreLogo.compose(icone, taille: 28))
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 64,
            pixelsHigh: 64,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: NSRect(x: 0, y: 0, width: 64, height: 64))
        NSGraphicsContext.restoreGraphicsState()
        let alpha = { (x: Int) in bitmap.colorAt(x: x, y: 32)?.alphaComponent ?? 0 }
        XCTAssertEqual(alpha(32), 1, accuracy: 0.01, "le dessin reste opaque")
        XCTAssertGreaterThan(alpha(54), 0.1, "ombre à droite du dessin")
        XCTAssertEqual(alpha(9), 0, accuracy: 0.05, "rien à gauche : l'ombre part vers la droite")
    }
}
