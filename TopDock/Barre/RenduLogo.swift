import AppKit

/// Netteté des logos sous la loupe. Core Animation tire l'image d'une `NSImage` posée sur un calque de sa
/// taille en points : une icône d'app (32 points pour macOS) y perdait ses grandes représentations, et
/// la loupe l'étirait au-delà de ses pixels. À `cote` points, comme les images composées (`OmbreLogo`,
/// `BadgeNombre`), elle couvre le logo agrandi par défaut ; le travail reste celui du processeur graphique,
/// la loupe ne redessine rien.
enum RenduLogo {
    /// Côté en points de l'icône posée sur un calque.
    static let cote: CGFloat = 64
    /// Réduction des mipmaps vers les plus détaillées : sans elle, le logo au repos perd en netteté sur un
    /// écran non Retina ; à -1, des franges apparaissent sur les bords.
    static let biaisReduction: Float = -0.5

    /// `icone` à la taille qui la garde nette sous la loupe (mêmes représentations, sans rien dessiner).
    static func pourCalque(_ icone: NSImage) -> NSImage {
        let copie = icone.copy() as? NSImage ?? icone
        copie.size = NSSize(width: cote, height: cote)
        return copie
    }
}

extension CALayer {
    /// Calque de logo : image entière, sans déformation, réduite sans crénelage quand elle dépasse le logo.
    func preparerCommeLogo() {
        contentsGravity = .resizeAspect
        minificationFilter = .trilinear
        minificationFilterBias = RenduLogo.biaisReduction
    }
}
