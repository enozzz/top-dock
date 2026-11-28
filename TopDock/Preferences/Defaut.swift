import SwiftUI

/// Repère de la valeur par défaut dans les Réglages : un cran sous chaque curseur (avec un léger aimant).
enum Defaut {
    /// Retrait du rail d'un curseur de macOS de chaque côté (le centre du bouton y va au plus loin).
    static let retrait: CGFloat = 9

    /// La valeur ramenée sur `defaut` si elle en est à moins d'un pas (ou de 2 % de la course). Pur.
    static func aimanter(_ valeur: CGFloat, defaut: CGFloat, pas: CGFloat, bornes: ClosedRange<CGFloat>) -> CGFloat {
        let attraction = max(pas * 0.5, (bornes.upperBound - bornes.lowerBound) * 0.02)
        return abs(valeur - defaut) < attraction ? defaut : valeur
    }

    /// Cran sous le rail, à la valeur par défaut.
    static func repere(_ defaut: CGFloat, bornes: ClosedRange<CGFloat>) -> some View {
        GeometryReader { geometrie in
            let etendue = max(bornes.upperBound - bornes.lowerBound, .ulpOfOne)
            let part = min(max((defaut - bornes.lowerBound) / etendue, 0), 1)
            Capsule()
                .fill(.secondary)
                .frame(width: 2, height: 5)
                .offset(x: retrait - 1 + part * (geometrie.size.width - 2 * retrait), y: geometrie.size.height - 1)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
