import Foundation

/// Réglages de Réglages Système > Accessibilité > Affichage qui changent le fond et les pastilles.
struct AccessibiliteAffichage: Equatable, Sendable {
    /// « Réduire la transparence ».
    var transparenceReduite = false
    /// « Augmenter le contraste » (macOS réduit alors aussi la transparence).
    var contrasteAugmente = false
    /// « Réduire les animations » : dans le même état, pour qu'un changement publie `.apparence` tout
    /// de suite (les ressorts des barres le relisent au rafraîchissement).
    var animationsReduites = false

    static let standard = AccessibiliteAffichage()

    /// Fond opaque demandé.
    var opaque: Bool {
        transparenceReduite || contrasteAugmente
    }
}

/// Rendu du fond flou sous les pastilles, choisi selon la version de macOS et l'accessibilité.
///
/// Le fond est le flou de ce qu'il y a dessous, sans teinte ajoutée, pour se fondre dans la barre
/// de menus. Le givrage (plus opaque sur un contenu chargé ou
/// contrasté) n'est pas recalculé ici : c'est celui du verre standard de macOS.
enum VarianteFond: Equatable, Sendable {
    /// `NSGlassEffectView` (macOS 26 et plus), style standard (`.regular`) : macOS le givre de lui-même
    /// selon le contenu dessous. Le style `.clear` ne s'adapte pas au contenu : il n'est pas utilisé.
    /// Au repos, le verre a la forme de la rangée (arrondi, liseré, réfraction, ombre).
    case verreLiquide
    /// `NSVisualEffectView`, matériau des menus, flou de ce qu'il y a derrière la fenêtre : avant
    /// macOS 26, avec `--fond-repli`, ou quand la transparence est réduite (macOS le peint alors de
    /// la couleur de sa barre de menus opaque).
    case effetVisuel

    /// Première version de macOS avec Liquid Glass (`NSGlassEffectView`).
    static let versionVerre = OperatingSystemVersion(majorVersion: 26, minorVersion: 0, patchVersion: 0)
    /// Option de lancement qui force le repli (pour comparer les deux variantes sur le même Mac).
    static let optionRepli = "--fond-repli"

    /// Variante pour cette version de macOS, ces arguments de lancement et ces réglages (injectables).
    static func choisir(
        version: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion,
        arguments: [String] = CommandLine.arguments,
        accessibilite: AccessibiliteAffichage
    ) -> VarianteFond {
        guard version.majorVersion >= versionVerre.majorVersion, !arguments.contains(optionRepli),
              !accessibilite.opaque else { return .effetVisuel }
        return .verreLiquide
    }
}
