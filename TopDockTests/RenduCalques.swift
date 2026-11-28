import Metal
import QuartzCore
import XCTest
@testable import TopDock

/// Rendu réel d'un arbre de calques hors écran (`CARenderer`, Metal), sans fenêtre ni serveur de fenêtres :
/// ce que Core Animation dessine vraiment à un instant posé, animations comprises (`presentation()` peut en
/// différer : glissement additif de `bounds` de largeur négative, normalisé au rendu, pas dans la
/// présentation ; la saccade de la rangée à l'apparition du « + »).
///
/// La racine reste confiée au rendu tant qu'il vit, son temps figé (`speed` 0, `timeOffset`) : rien ne
/// dépend du temps réel. Un calque confié à aucun contexte (ni fenêtre ni rendu) perd ses animations à la
/// validation qui suit leur ajout, quel que soit son temps : la racine n'était confiée que le temps d'une
/// image, et une animation validée entre deux rendus (un tour de la boucle du fil principal pendant
/// `AttenteFactice.avancer`, plus ou moins tôt selon la charge) était retirée avant d'être lue (« fondu
/// compris : [] »). Confiée et figée, chaque animation ajoutée sous la racine prend `tempsFige`
/// pour début et n'est jamais retirée : chaque image est rendue à `tempsFige + instant`.
@MainActor
final class RenduHorsEcran {
    /// Temps local de la racine à l'instant 0 (secondes, quelconque mais non nul).
    static let tempsFige: CFTimeInterval = 1000

    let racine: CALayer
    private let zone: CGRect
    private let file: any MTLCommandQueue
    private let texture: any MTLTexture
    private let rendu: CARenderer
    private let largeur: Int
    private let hauteur: Int

    /// Fige le temps de `racine` et la confie au rendu (zone `zone` de son repère, `bounds` par défaut, un
    /// pixel par point). À créer avant les changements à rendre : une animation ajoutée avant serait déjà
    /// partie avec le temps réel.
    init(_ racine: CALayer, zone: CGRect? = nil) throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            // Machine virtuelle sans Metal (intégration continue) : test sauté, pas en échec.
            throw XCTSkip("Metal indisponible : rendu réel non vérifié")
        }
        let zone = zone ?? racine.bounds
        let largeur = max(1, Int(zone.width.rounded(.up)))
        let hauteur = max(1, Int(zone.height.rounded(.up)))
        let description = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: largeur,
            height: hauteur,
            mipmapped: false
        )
        description.usage = [.renderTarget, .shaderRead]
        description.storageMode = .managed
        let file = try XCTUnwrap(device.makeCommandQueue())
        let texture = try XCTUnwrap(device.makeTexture(descriptor: description))
        self.racine = racine
        self.zone = zone
        self.file = file
        self.texture = texture
        self.largeur = largeur
        self.hauteur = hauteur
        rendu = CARenderer(mtlTexture: texture, options: [kCARendererMetalCommandQueue: file])
        changerCalques(anime: false) {
            racine.speed = 0
            racine.timeOffset = Self.tempsFige
        }
        rendu.layer = racine
        rendu.bounds = zone
        CATransaction.flush()
    }

    /// Instant rendu, en secondes après `tempsFige` (le début des animations ajoutées depuis). Les
    /// changements en attente sont validés avant : une animation encore non validée prendrait le nouvel
    /// instant pour début.
    var instant: CFTimeInterval {
        get { racine.timeOffset - Self.tempsFige }
        set {
            CATransaction.flush()
            changerCalques(anime: false) { racine.timeOffset = Self.tempsFige + newValue }
        }
    }

    /// Rend la racine à `instant`, juste après avoir validé les changements en attente (le rendu ne voit
    /// les calques et leurs animations qu'après une validation).
    func rendre() throws -> RenduCalques {
        CATransaction.flush()
        // Une seule file : la texture est effacée, puis rendue, puis copiée, dans cet ordre.
        let effacement = try XCTUnwrap(file.makeCommandBuffer())
        let passe = MTLRenderPassDescriptor()
        passe.colorAttachments[0].texture = texture
        passe.colorAttachments[0].loadAction = .clear
        passe.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        passe.colorAttachments[0].storeAction = .store
        try XCTUnwrap(effacement.makeRenderCommandEncoder(descriptor: passe)).endEncoding()
        effacement.commit()
        rendu.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
        rendu.addUpdate(zone)
        rendu.render()
        rendu.endFrame()
        let copie = try XCTUnwrap(file.makeCommandBuffer())
        let blit = try XCTUnwrap(copie.makeBlitCommandEncoder())
        blit.synchronize(resource: texture)
        blit.endEncoding()
        copie.commit()
        copie.waitUntilCompleted()
        var pixels = [UInt8](repeating: 0, count: largeur * hauteur * 4)
        texture.getBytes(
            &pixels,
            bytesPerRow: largeur * 4,
            from: MTLRegionMake2D(0, 0, largeur, hauteur),
            mipmapLevel: 0
        )
        return RenduCalques(largeur: largeur, hauteur: hauteur, pixels: pixels)
    }

    /// Retire les animations de `calque` et de ses sous-calques.
    static func retirerAnimations(_ calque: CALayer) {
        calque.removeAllAnimations()
        calque.sublayers?.forEach(retirerAnimations)
    }

    /// Animations de `calque` et de ses sous-calques : clé et début (posé à la validation).
    static func animations(_ calque: CALayer) -> [(cle: String, debut: CFTimeInterval)] {
        let ici = (calque.animationKeys() ?? []).compactMap { cle in
            calque.animation(forKey: cle).map { (cle: cle, debut: $0.beginTime) }
        }
        return ici + (calque.sublayers ?? []).flatMap(animations)
    }
}

/// Image rendue par `RenduHorsEcran`.
struct RenduCalques {
    let largeur: Int
    let hauteur: Int
    /// Pixels BGRA, ligne par ligne depuis le haut.
    let pixels: [UInt8]

    /// Pixels des colonnes `colonnes` (toutes les lignes) qui diffèrent de ceux de `autre` (même taille) de
    /// plus de `tolerance` sur une composante.
    func pixelsDifferents(de autre: RenduCalques, colonnes: Range<Int>, tolerance: Int = 2) -> Int {
        let colonnes = max(0, colonnes.lowerBound) ..< min(largeur, colonnes.upperBound)
        var compte = 0
        for y in 0 ..< hauteur {
            for x in colonnes {
                let debut = (y * largeur + x) * 4
                if (0 ..< 4)
                    .contains(where: { abs(Int(pixels[debut + $0]) - Int(autre.pixels[debut + $0])) > tolerance })
                {
                    compte += 1
                }
            }
        }
        return compte
    }

    /// Colonnes de la ligne `y` (le milieu par défaut) où le rouge domine.
    func colonnesRouges(ligne y: Int? = nil) -> [Int] {
        let debut = (y ?? hauteur / 2) * largeur * 4
        return (0 ..< largeur).filter { pixels[debut + $0 * 4 + 2] > 128 && pixels[debut + $0 * 4] < 128 }
    }

    /// Intensité d'une colonne (somme des composantes, alpha compris) : son profil sert de repère.
    func profil(colonnes: Range<Int>) -> [Int] {
        colonnes.map { x in
            guard x >= 0, x < largeur else { return 0 }
            return (0 ..< hauteur).reduce(0) { somme, y in
                let debut = (y * largeur + x) * 4
                return somme + Int(pixels[debut]) + Int(pixels[debut + 1]) + Int(pixels[debut + 2]) +
                    Int(pixels[debut + 3])
            }
        }
    }

    /// Décalage horizontal (pixels, dans `-amplitude ... amplitude`) qui superpose le mieux les colonnes
    /// `colonnes` de `avant` à celles de ce rendu (corrélation des profils de colonnes) : 0 si rien n'a bougé.
    func decalage(depuis avant: RenduCalques, colonnes: Range<Int>, amplitude: Int = 40) -> Int {
        let reference = avant.profil(colonnes: colonnes)
        var meilleur = (ecart: Int.max, dx: 0)
        for dx in -amplitude ... amplitude {
            let ici = profil(colonnes: (colonnes.lowerBound + dx) ..< (colonnes.upperBound + dx))
            let ecart = zip(reference, ici).reduce(0) { $0 + abs($1.0 - $1.1) }
            if ecart < meilleur.ecart || (ecart == meilleur.ecart && abs(dx) < abs(meilleur.dx)) {
                meilleur = (ecart, dx)
            }
        }
        return meilleur.dx
    }
}
