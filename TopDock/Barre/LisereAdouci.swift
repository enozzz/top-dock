import AppKit

/// Liseré du verre de la barre adouci. Le verre de macOS dessine tout autour de sa forme, un pixel au-dehors, un
/// trait sombre qu'aucun réglage n'atténue ; sur un fond clair, il marquait nettement les bouts de la barre (son haut
/// touche le bord de l'écran, son bas les fenêtres dessous : seuls les bouts se voyaient). Ce masque, posé sur le
/// conteneur de verre de la barre (`VerreVague`), le laisse à `opacite`, la matière du verre intacte.
///
/// Plein sur le verre (la barre et ses bosses, leurs formes affichées), à `opacite` partout ailleurs, où le verre ne
/// dessine que son liseré. Là où une bosse se fond dans la barre, le verre déborde des deux formes : ces plis
/// (`plis`) restent pleins, bords fondus sur `flou`, sinon le verre du pli y serait à moitié effacé (une couture) ;
/// le liseré y redevient plein peu à peu.
///
/// Posé une fois pour toutes sur le conteneur (un masque ajouté ou retiré fait recomposer tout le verre d'un coup),
/// il suit le verre à chaque changement, glissements compris. Il fait rendre le conteneur hors écran : coupé en mode
/// performance (`VerreVague.actualiserLisere`).
@MainActor
final class LisereAdouci {
    /// Forme affichée d'un verre : son cadre (repère du contenu) et le rayon de ses coins.
    struct Forme: Equatable {
        var cadre: CGRect
        var rayon: CGFloat
    }

    /// Ce que le masque montre : rien n'est réécrit tant que rien n'en change.
    private struct Entrees: Equatable {
        var taille: CGSize
        var verres: [Forme]
        var plis: [CGRect]
        var retourne: Bool
        var echelle: CGFloat
    }

    /// Opacité du liseré, autour du verre.
    nonisolated static let opacite: CGFloat = 0.5
    /// Largeur du fondu autour d'un pli.
    nonisolated static let flou: CGFloat = 4

    /// Le masque du conteneur de verre : ses calques sont posés dans le repère du contenu (y vers le bas).
    let masque = CALayer()
    /// Formes du verre, pleines.
    private(set) var formes: [CALayer] = []
    /// Plis entre la barre et ses bosses, pleins, bords fondus.
    private(set) var halos: [CALayer] = []
    /// Image du fondu d'un pli (étirée en son centre), à l'échelle de l'écran.
    private var fondu: (echelle: CGFloat, image: CGImage?)?
    /// Dernières entrées posées.
    private var posees: Entrees?

    init() {
        masque.anchorPoint = .zero
        masque.backgroundColor = CGColor(gray: 0, alpha: Self.opacite)
    }

    /// Plis où le verre de la bosse `bosse` se fond dans celui de la barre `barre` (repère du contenu ; `rayon`, celui
    /// des coins de la barre), de chaque côté où la bosse n'a pas le même bord que la barre. Chacun couvre ce que la
    /// fusion ajoute (`fusion`, distance de fusion du conteneur) :
    /// - bosse loin du bout (`aimant`, voir `VerreVague.bosse`) : sur le bas de la barre, jusqu'à 70 % de cette
    ///   distance avant le côté de la bosse, et sous lui, le creux du coin arrondi du haut de la bosse ;
    /// - bosse collée au bout mais pas tout à fait à son bord (glissements) : le coin du bas de la barre, entre son
    ///   côté et celui de la bosse.
    ///
    /// Collée au bord (même côté droit que la barre), pas de pli de ce côté.
    nonisolated static func plis(
        barre: CGRect,
        bosse: CGRect,
        rayon: CGFloat,
        fusion: CGFloat,
        aimant: CGFloat
    ) -> [CGRect] {
        guard !barre.isEmpty, !bosse.isEmpty, bosse.maxY > barre.maxY else { return [] }
        let dehors = (fusion * 0.7).rounded()
        let haut = barre.maxY - 1
        let hauteur = fusion + 1
        let hautCoin = barre.maxY - rayon
        var plis: [CGRect] = []
        let gauche = bosse.minX - barre.minX
        if gauche >= aimant / 2 {
            plis.append(CGRect(x: bosse.minX - dehors, y: haut, width: dehors + fusion, height: hauteur))
        } else if gauche > Self.memeBord {
            plis.append(CGRect(
                x: barre.minX,
                y: hautCoin,
                width: bosse.minX + fusion - barre.minX,
                height: barre.maxY + fusion - hautCoin
            ))
        }
        let droite = barre.maxX - bosse.maxX
        if droite >= aimant / 2 {
            plis.append(CGRect(x: bosse.maxX - fusion, y: haut, width: fusion + dehors, height: hauteur))
        } else if droite > Self.memeBord {
            plis.append(CGRect(
                x: bosse.maxX - fusion,
                y: hautCoin,
                width: barre.maxX - bosse.maxX + fusion,
                height: barre.maxY + fusion - hautCoin
            ))
        }
        return plis
    }

    /// En deçà, la bosse a le même bord que la barre (cadres posés sur les pixels).
    nonisolated static let memeBord: CGFloat = 0.25

    /// Recale le masque sur le conteneur de taille `taille` : `verres`, les formes affichées du verre (cadre et rayon,
    /// repère du contenu) ; `plis`, ceux à garder pleins ; `retourne`, vrai quand le conteneur n'est pas retourné
    /// (le contenu l'est) ; `echelle`, celle de l'écran. Rien de réécrit qui n'a pas changé : la loupe le recale à
    /// chaque mouvement de la souris.
    func poser(taille: CGSize, verres: [Forme], plis: [CGRect], retourne: Bool, echelle: CGFloat) {
        let entrees = Entrees(taille: taille, verres: verres, plis: plis, retourne: retourne, echelle: echelle)
        guard entrees != posees else { return }
        posees = entrees
        changerCalques(anime: false) {
            let cadre = CGRect(origin: .zero, size: taille)
            if masque.frame != cadre {
                masque.frame = cadre
            }
            if masque.isGeometryFlipped != retourne {
                masque.isGeometryFlipped = retourne
            }
            reserver(&formes, verres.count) { calque in
                calque.backgroundColor = .black
            }
            for (calque, verre) in zip(formes, verres) {
                if calque.frame != verre.cadre {
                    calque.frame = verre.cadre
                }
                if calque.cornerRadius != verre.rayon {
                    calque.cornerRadius = verre.rayon
                }
            }
            reserver(&halos, plis.count) { _ in }
            for (calque, pli) in zip(halos, plis) {
                let voulu = pli.insetBy(dx: -Self.flou, dy: -Self.flou)
                if calque.frame != voulu {
                    calque.frame = voulu
                }
                if calque.contents == nil || calque.contentsScale != echelle, let image = imageFondu(echelle) {
                    calque.contents = image
                    calque.contentsScale = echelle
                    // Seul le pixel central s'étire sur le pli : les bords gardent la largeur du fondu.
                    let centre = 1 / CGFloat(image.width)
                    let debut = (1 - centre) / 2
                    calque.contentsCenter = CGRect(x: debut, y: debut, width: centre, height: centre)
                }
            }
        }
    }

    /// Garde `nombre` calques visibles dans `calques` (ajoutés au masque, `preparer` à leur création) et cache les
    /// autres, gardés pour la suite (une bosse va et vient à chaque pastille survolée).
    private func reserver(_ calques: inout [CALayer], _ nombre: Int, preparer: (CALayer) -> Void) {
        while calques.count < nombre {
            let calque = CALayer()
            calque.anchorPoint = .zero
            preparer(calque)
            masque.addSublayer(calque)
            calques.append(calque)
        }
        for (rang, calque) in calques.enumerated() where calque.isHidden != (rang >= nombre) {
            calque.isHidden = rang >= nombre
        }
    }

    /// Fondu d'un pli : opaque au centre, transparent à `flou` du bord du pli (courbe douce), à l'échelle `echelle`.
    private func imageFondu(_ echelle: CGFloat) -> CGImage? {
        if let fondu, fondu.echelle == echelle {
            return fondu.image
        }
        let image = Self.fondu(flou: Self.flou, echelle: echelle)
        fondu = (echelle, image)
        return image
    }

    /// Image carrée de côté `2 × flou` points plus un pixel, noire : opaque sur son pixel central, qui s'étire sur le
    /// pli, de plus en plus transparente jusqu'à ses bords (courbe douce, coins arrondis).
    nonisolated static func fondu(flou: CGFloat, echelle: CGFloat) -> CGImage? {
        let bord = max(1, Int((flou * echelle).rounded()))
        let cote = 2 * bord + 1
        // Gris et alpha prémultiplié par pixel : le gris reste noir (0), seul l'alpha compte pour un masque.
        var octets = [UInt8](repeating: 0, count: cote * cote * 2)
        for y in 0 ..< cote {
            for x in 0 ..< cote {
                let dx = CGFloat(abs(x - bord))
                let dy = CGFloat(abs(y - bord))
                let distance = min(1, (dx * dx + dy * dy).squareRoot() / CGFloat(bord))
                let alpha = 1 - distance * distance * (3 - 2 * distance)
                octets[(y * cote + x) * 2 + 1] = UInt8((alpha * 255).rounded())
            }
        }
        guard let fournisseur = CGDataProvider(data: Data(octets) as CFData) else { return nil }
        return CGImage(
            width: cote,
            height: cote,
            bitsPerComponent: 8,
            bitsPerPixel: 16,
            bytesPerRow: cote * 2,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: fournisseur,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
}
