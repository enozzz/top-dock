import AppKit

/// Couleurs système de la palette des groupes, et teinte du fond commun dans la barre.
extension CouleurGroupe {
    /// Couleur système (`nil` pour « automatique », un gris neutre qui suit le fond de la barre).
    var couleurSysteme: NSColor? {
        switch self {
        case .automatique: nil
        case .rouge: .systemRed
        case .orange: .systemOrange
        case .jaune: .systemYellow
        case .vert: .systemGreen
        case .bleu: .systemBlue
        case .violet: .systemPurple
        case .rose: .systemPink
        case .gris: .systemGray
        }
    }

    /// Couleur d'une pastille de la palette, sur un fond sombre ou clair.
    func echantillon(sombre: Bool) -> NSColor {
        couleurSysteme ?? (sombre ? NSColor(white: 1, alpha: 0.35) : NSColor(white: 0, alpha: 0.2))
    }
}

extension TeinteFondGroupe {
    /// Opacités du remplissage : douces, pour que les logos restent lisibles sur Liquid Glass comme sur
    /// le fond de repli ; plus marquées avec « Augmenter le contraste », qui ajoute une bordure.
    static let opaciteNeutre = (sombre: CGFloat(0.18), clair: CGFloat(0.1))
    static let opaciteNeutreContraste = (sombre: CGFloat(0.3), clair: CGFloat(0.2))
    static let opaciteCouleur = (sombre: CGFloat(0.42), clair: CGFloat(0.32))
    static let opaciteCouleurContraste = (sombre: CGFloat(0.55), clair: CGFloat(0.45))
    static let opaciteJauneClair: CGFloat = 0.45

    /// Teinte d'un groupe de cette couleur sur le fond de la barre (`sombre` : le verre sombre).
    static func pour(_ couleur: CouleurGroupe, sombre: Bool, contraste: Bool) -> TeinteFondGroupe {
        guard let systeme = couleur.couleurSysteme else {
            let opacite = contraste ? opaciteNeutreContraste : opaciteNeutre
            let gris: CGFloat = sombre ? 1 : 0
            return TeinteFondGroupe(
                remplissage: CGColor(gray: gris, alpha: sombre ? opacite.sombre : opacite.clair),
                bordure: contraste ? CGColor(gray: gris, alpha: 0.75) : nil
            )
        }
        let opacite = contraste ? opaciteCouleurContraste : opaciteCouleur
        // Le jaune, pâle sur le verre clair, y est un peu plus marqué.
        let clair = couleur == .jaune && !contraste ? opaciteJauneClair : opacite.clair
        return TeinteFondGroupe(
            remplissage: resoudre(systeme, sombre: sombre, alpha: sombre ? opacite.sombre : clair),
            bordure: contraste ? resoudre(systeme, sombre: sombre, alpha: 1) : nil
        )
    }

    /// Une couleur système (dynamique) dans l'apparence du fond de la barre, pas dans celle de l'app.
    private static func resoudre(_ couleur: NSColor, sombre: Bool, alpha: CGFloat) -> CGColor {
        var resultat = couleur.withAlphaComponent(alpha).cgColor
        NSAppearance(named: sombre ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            resultat = couleur.withAlphaComponent(alpha).cgColor
        }
        return resultat
    }
}

/// Teintes déjà résolues, par couleur, fond et contraste (une coloration ne les recalcule pas).
struct TeintesGroupes {
    private struct Cle: Hashable {
        let couleur: CouleurGroupe
        let sombre: Bool
        let contraste: Bool
    }

    private var connues: [Cle: TeinteFondGroupe] = [:]

    mutating func teinte(_ couleur: CouleurGroupe, sombre: Bool, contraste: Bool) -> TeinteFondGroupe {
        let cle = Cle(couleur: couleur, sombre: sombre, contraste: contraste)
        if let connue = connues[cle] {
            return connue
        }
        let teinte = TeinteFondGroupe.pour(couleur, sombre: sombre, contraste: contraste)
        connues[cle] = teinte
        return teinte
    }
}
