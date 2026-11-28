import AppKit

/// Ombre légère des logos qui se chevauchent, dessinée dans l'image du logo plutôt que posée sur son
/// calque : une ombre de calque sans `shadowPath` est recalculée d'après la transparence de l'image à chaque
/// image où le logo change de taille (loupe), dans une passe de rendu de plus par logo ; dessinée dans
/// l'image, elle ne coûte rien de plus qu'un logo sans ombre (`PerformanceRenduLoupeTests`). Elle grossit
/// avec la loupe, comme la pile d'une icône réunie.
enum OmbreLogo {
    /// Côté de l'image composée, comme `BadgeNombre`.
    static let cote: CGFloat = 64
    /// Décalage vers la droite et flou de l'ombre au repos, en points du logo.
    static let decalage: CGFloat = 1.5
    static let flou: CGFloat = 1.5
    static let opacite: CGFloat = 0.45

    /// `icone` avec son ombre, pour un logo de `taille` points au repos ; `nil` sans icône.
    static func compose(_ icone: NSImage?, taille: CGFloat) -> NSImage? {
        guard let icone, taille > 0 else { return icone }
        let echelle = cote / taille
        return NSImage(size: NSSize(width: cote, height: cote), flipped: false) { cadre in
            let ombre = NSShadow()
            ombre.shadowColor = NSColor(white: 0, alpha: opacite)
            ombre.shadowOffset = NSSize(width: decalage * echelle, height: 0)
            ombre.shadowBlurRadius = flou * echelle
            ombre.set()
            icone.draw(in: cadre)
            return true
        }
    }
}
