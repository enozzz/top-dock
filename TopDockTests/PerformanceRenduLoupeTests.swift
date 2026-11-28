import Metal
import QuartzCore
import XCTest
@testable import TopDock

/// Ce que coûte à la composition (le travail du serveur de fenêtres, pas celui de Top Dock) chaque image de la
/// loupe : la rangée de la barre rendue hors écran (`CARenderer`, Metal) après chaque pas de la souris, avec
/// de vraies icônes. Temps mural du rendu, attente du processeur graphique comprise ; mesures affichées
/// (`Performance rendu de la loupe …`).
@MainActor
final class PerformanceRenduLoupeTests: XCTestCase {
    /// Ombre des logos qui se chevauchent : aucune, posée sur le calque (l'ancienne façon), ou dessinée
    /// dans l'image (`OmbreLogo`).
    private enum Ombre: String, CaseIterable {
        case aucune
        case calque = "sur le calque"
        case image = "dans l'image"
    }

    /// Rendu hors écran d'un calque à la densité d'un écran Retina (deux pixels par point), chronométré.
    @MainActor
    private final class Rendu {
        private let file: any MTLCommandQueue
        private let rendu: CARenderer

        init(_ calque: CALayer, zone: CGRect, sens: Bool) throws {
            guard let device = MTLCreateSystemDefaultDevice() else {
                throw XCTSkip("Metal indisponible : rendu réel non mesuré")
            }
            let racine = CALayer()
            changerCalques(anime: false) {
                racine.anchorPoint = .zero
                racine.frame = zone
                racine.isGeometryFlipped = sens
                racine.addSublayer(calque)
                racine.transform = CATransform3DMakeScale(2, 2, 1)
            }
            let description = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm,
                width: max(1, Int(zone.width * 2)),
                height: max(1, Int(zone.height * 2)),
                mipmapped: false
            )
            description.usage = [.renderTarget, .shaderRead]
            description.storageMode = .private
            file = try XCTUnwrap(device.makeCommandQueue())
            let texture = try XCTUnwrap(device.makeTexture(descriptor: description))
            rendu = CARenderer(mtlTexture: texture, options: [kCARendererMetalCommandQueue: file])
            rendu.layer = racine
            rendu.bounds = CGRect(x: 0, y: 0, width: zone.width * 2, height: zone.height * 2)
        }

        /// Durée d'une image, processeur graphique compris, en millisecondes.
        func image() -> Double {
            CATransaction.flush()
            let debut = ContinuousClock.now
            rendu.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
            rendu.addUpdate(rendu.bounds)
            rendu.render()
            rendu.endFrame()
            let fin = file.makeCommandBuffer()
            fin?.commit()
            fin?.waitUntilCompleted()
            let duree = ContinuousClock.now - debut
            return Double(duree.components.seconds) * 1000 + Double(duree.components.attoseconds) / 1e15
        }
    }

    /// Logos qui se chevauchent (pastille serrée), quelle que soit la place de la barre d'essai.
    private func ombrer(_ calques: CalquesPastille, _ ombre: Ombre, icone: NSImage, taille: CGFloat) {
        changerCalques(anime: false) {
            for logo in calques.logos.values {
                switch ombre {
                case .aucune:
                    break
                case .calque:
                    logo.shadowColor = CGColor(gray: 0, alpha: 1)
                    logo.shadowRadius = 1.5
                    logo.shadowOffset = CGSize(width: 1.5, height: 0)
                    logo.shadowOpacity = 0.45
                case .image:
                    logo.contents = OmbreLogo.compose(icone, taille: taille)
                }
            }
        }
    }

    /// Médiane et 99e centile du rendu d'une image de la loupe sur une pastille de `nombre` logos.
    private func mesurer(_ nombre: Int, ombre: Ombre) throws -> (mediane: Double, centile: Double) {
        let mt = Montage()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.barres.reglages.logosAutresBureauxActifs = true
        let icone = NSWorkspace.shared.icon(forFile: "/System/Applications/Calculator.app")
        mt.index.fenetresParBureau = [2: (0 ..< nombre).map {
            Fenetre(id: CGWindowID(200 + $0), pid: pid_t(10 + $0), bundle: "app\($0)")
        }]
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        vue.icone = { _ in icone }
        mt.barres.rafraichir(force: true)
        try mt.sourisSurLaBarre("A")
        mt.barres.entrer(identifiant: "A", index: 1)
        mt.barres.finirGlissement("A")
        let premier = try XCTUnwrap(vue.cadreReposLogo(200, bureau: 2))
        let dernier = try XCTUnwrap(vue.cadreReposLogo(CGWindowID(200 + nombre - 1), bureau: 2))
        try ombrer(XCTUnwrap(vue.calques(du: 2)), ombre, icone: icone, taille: premier.width)
        let contenu = try XCTUnwrap(vue.contenu.layer)
        let rendu = try Rendu(vue.rangee, zone: contenu.bounds, sens: contenu.isGeometryFlipped)
        var pas = 0
        let image = {
            pas += 1
            let x = premier.minX + CGFloat(pas % 40) * (dernier.maxX - premier.minX) / 40
            vue.suivre(point: CGPoint(x: x, y: premier.midY))
            return rendu.image()
        }
        for _ in 0 ..< 10 {
            _ = image()
        }
        let durees = (0 ..< 200).map { _ in image() }.sorted()
        XCTAssertTrue(vue.loupeActive)
        return (durees[durees.count / 2], durees[(durees.count - 1) * 99 / 100])
    }

    func testRenduDeLaLoupe_selonLeNombreDeLogos() throws {
        var lignes: [String] = []
        var medianes: [Ombre: [Double]] = [:]
        for nombre in [4, 8, 12, 20] {
            for ombre in Ombre.allCases {
                let mesure = try mesurer(nombre, ombre: ombre)
                medianes[ombre, default: []].append(mesure.mediane)
                lignes.append(String(
                    format: "%d logos, ombre %@ : médiane %.2f ms, 99e centile %.2f ms",
                    nombre,
                    ombre.rawValue,
                    mesure.mediane,
                    mesure.centile
                ))
            }
        }
        for ligne in lignes {
            print("Performance rendu de la loupe : \(ligne)")
        }
        // Dessinée dans l'image, l'ombre ne coûte pas plus qu'aucune ombre (marge pour le bruit de mesure).
        let sans = medianes[.aucune]?.reduce(0, +) ?? 0
        let image = medianes[.image]?.reduce(0, +) ?? 0
        XCTAssertLessThan(image, sans * 1.5 + 0.2, "ombre dans l'image : \(image) ms contre \(sans) ms sans ombre")
    }
}
