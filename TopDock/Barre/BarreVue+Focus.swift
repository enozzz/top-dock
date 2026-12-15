import AppKit

// MARK: - Repère de la fenêtre au premier plan

/// Anneau, point ou soulignement sur le logo de la fenêtre qui a le focus, dans la couleur des textes
/// de la barre. Sous-calque du logo, recalé sur
/// son cadre comme les autres repères (`CalquesPastille.ajusterReperes`) : il suit la loupe.
extension BarreVue {
    static let nomRepereFocus = "focus"

    /// Pose le repère sur les logos `ids` (vide : nulle part), et le retire des autres.
    func marquerFocus(_ ids: Set<CGWindowID>, forme: Reglages.RepereFocus, contraste: Bool) {
        let couleur = CGColor(gray: fond.sombre ? 1 : 0, alpha: fond.sombre ? 0.9 : 0.75)
        changerCalques(anime: false) {
            for calques in pastilles.values {
                for (id, logo) in calques.logos {
                    let existant = logo.sublayers?.first { $0.name == Self.nomRepereFocus }
                    guard ids.contains(id), forme != .aucun else {
                        if let existant {
                            existant.removeFromSuperlayer()
                            logo.backgroundColor = nil
                        }
                        continue
                    }
                    let repere = existant ?? {
                        // Les mêmes ressorts que le logo.
                        let nouveau = (logo.delegate as? Ressorts).map(CALayer.barre) ?? CALayer()
                        nouveau.name = Self.nomRepereFocus
                        logo.addSublayer(nouveau)
                        return nouveau
                    }()
                    let style = StyleRepereFocus(forme: forme, contraste: contraste)
                    style.appliquer(repere, couleur: couleur, logo: logo)
                }
            }
        }
    }

    /// Logos qui portent le repère (pour `--diagnostic`).
    var logosAvecFocus: Set<CGWindowID> {
        Set(pastilles.values.flatMap { calques in
            calques.logos.filter { $0.value.sublayers?.contains { $0.name == Self.nomRepereFocus } == true }.map(\.key)
        })
    }
}

/// Forme et place du repère, en coordonnées du logo (y vers le bas, comme la barre). Pur.
struct StyleRepereFocus: Equatable {
    var forme: Reglages.RepereFocus
    var contraste: Bool

    static let cleForme = "formeFocus"
    static let cleContraste = "contrasteFocus"
    /// Le point et le soulignement descendent au plus de tant sous le logo : le point de pastille qui l'entoure au
    /// moins (`hauteurPastille`, la taille des logos plus 2).
    static let depassement: CGFloat = 1

    /// Cadre du repère pour un logo de `bornes` : l'anneau 1,5 pt dehors ; le point et le soulignement
    /// sous le dessin de l'icône, dans le vide du bas de son image (`hautSous`) : la pastille n'a qu'un point sous
    /// ses logos quand ils sont grands (26 pt dans une barre de menus de 30), un repère plus bas y était coupé à
    /// moitié par le bas de la barre.
    func cadre(_ bornes: CGRect) -> CGRect {
        let cote = bornes.width
        switch forme {
        case .aucun:
            return .zero
        case .anneau:
            return bornes.insetBy(dx: -1.5, dy: -1.5)
        case .point:
            let diametre = max(3, (cote * 0.1).rounded())
            let x = bornes.midX - diametre / 2
            return CGRect(x: x, y: Self.hautSous(bornes, hauteur: diametre), width: diametre, height: diametre)
        case .soulignement:
            let hauteur = contraste ? max(2.5, cote * 0.1) : max(1.5, cote * 0.08)
            return CGRect(
                x: bornes.midX - cote * 0.3,
                y: Self.hautSous(bornes, hauteur: hauteur),
                width: cote * 0.6,
                height: hauteur
            )
        case .plaque:
            // Dessinée par le fond du logo lui-même (derrière l'icône) : le repère ne sert que de marque.
            return .zero
        }
    }

    /// Haut d'un repère de `hauteur` sous un logo de `bornes` : juste sous le dessin de l'icône (le vide du bas de son
    /// image, `Reglages.videIcones`), au point près (net sur l'écran), sans descendre de plus de `depassement` sous le
    /// logo : il mord alors un peu le vide du dessin, jamais la pastille.
    static func hautSous(_ bornes: CGRect, hauteur: CGFloat) -> CGFloat {
        let sousLeDessin = (bornes.maxY - Reglages.videIcones * bornes.height).rounded(.up)
        return min(sousLeDessin, (bornes.maxY + depassement - hauteur).rounded(.down))
    }

    /// Fond du logo pour la plaque : la couleur du repère, adoucie, en coins arrondis proportionnels.
    static func couleurPlaque(_ couleur: CGColor) -> CGColor {
        couleur.copy(alpha: 0.3) ?? couleur
    }

    /// Remet le repère à la taille du logo (loupe, grands logos) : cadre, arrondis et épaisseur.
    func ajuster(_ repere: CALayer, logo: CALayer) {
        let cadre = cadre(logo.bounds)
        if repere.frame != cadre {
            repere.frame = cadre
        }
        let cote = logo.bounds.width
        switch forme {
        case .anneau:
            repere.cornerRadius = (cadre.height * 0.26).rounded()
            repere.borderWidth = contraste ? max(2, cote * 0.08) : max(1.5, cote * 0.06)
        case .point, .soulignement:
            repere.cornerRadius = cadre.height / 2
        case .plaque:
            logo.cornerRadius = (cote * 0.24).rounded()
        case .aucun:
            break
        }
    }

    func appliquer(_ repere: CALayer, couleur: CGColor, logo: CALayer) {
        repere.setValue(forme.rawValue, forKey: Self.cleForme)
        repere.setValue(contraste, forKey: Self.cleContraste)
        logo.backgroundColor = forme == .plaque ? Self.couleurPlaque(couleur) : nil
        if forme != .plaque, logo.cornerRadius != 0 {
            logo.cornerRadius = 0
        }
        switch forme {
        case .anneau:
            repere.backgroundColor = nil
            repere.borderColor = couleur
        case .point, .soulignement:
            repere.borderWidth = 0
            repere.backgroundColor = couleur
        case .aucun, .plaque:
            repere.borderWidth = 0
            repere.backgroundColor = nil
        }
        ajuster(repere, logo: logo)
    }

    /// Style d'un repère déjà posé, relu sur son calque.
    static func lu(_ repere: CALayer) -> StyleRepereFocus? {
        guard let brut = repere.value(forKey: cleForme) as? String, let forme = Reglages.RepereFocus(rawValue: brut)
        else {
            return nil
        }
        return StyleRepereFocus(forme: forme, contraste: repere.value(forKey: cleContraste) as? Bool ?? false)
    }
}
