import AppKit

// MARK: - Étagère des apps sans fenêtre

/// Rendu de l'étagère (`ContenuPastille.etagere`) : sans fond de pastille, un séparateur fin à gauche ;
/// une app ouverte sans fenêtre est atténuée, avec un point dessous ; une app éteinte est en gris, sans
/// point. Reposé après chaque coloration.
extension BarreVue {
    static let nomSeparateurEtagere = CalquesPastille.nomSeparateur
    static let nomPointEtagere = "pointEtagere"
    private static let cleEteinte = "eteinte"

    func marquerEtagere(_ contenus: [ContenuPastille], contraste: Bool) {
        let sombre = fond.sombre
        let couleur = CGColor(gray: sombre ? 1 : 0, alpha: sombre ? 0.9 : 0.75)
        changerCalques(anime: false) {
            for (rang, contenu) in contenus.enumerated() {
                guard let calques = calques(du: contenu.bureau) else { continue }
                // Icônes placées sans fenêtre : le même état visuel que l'étagère.
                for (id, icone) in contenu.placees {
                    let eteinte = !contenu.placeesOuvertes.contains(id)
                    marquer(id, dans: calques, bundle: icone.bundle, eteinte: eteinte, style: (couleur, contraste))
                }
                // Bureaux des autres écrans : un séparateur fin entre eux et ceux de l'écran.
                if contenu.ecranAutre != nil || !contenu.etagere {
                    let precedente = rang > 0 ? contenus[rang - 1] : nil
                    let premier = precedente.map { ($0.ecranAutre != nil) != (contenu.ecranAutre != nil) } == true
                    let trait = calques.fond.sublayers?.first { $0.name == Self.nomSeparateurEtagere }
                    if premier, !rangementEnCours || contenu.ecranAutre != nil {
                        poserSeparateur(calques, couleur: couleur.copy(alpha: contraste ? 0.8 : 0.35) ?? couleur)
                    } else {
                        trait?.removeFromSuperlayer()
                    }
                }
                guard contenu.etagere else { continue }
                calques.forme.backgroundColor = nil
                calques.forme.borderWidth = 0
                poserSeparateur(calques, couleur: couleur.copy(alpha: contraste ? 0.8 : 0.35) ?? couleur)
                for fenetre in contenu.fenetres {
                    let eteinte = fenetre.pid == 0
                    marquer(
                        fenetre.id,
                        dans: calques,
                        bundle: fenetre.bundle,
                        eteinte: eteinte,
                        style: (couleur, contraste)
                    )
                }
            }
        }
        // Un séparateur nouveau part entier : il rejoint le fondu.
        reposerDetails()
    }

    /// Au bord gauche affiché de la pastille : poussée par la loupe, elle n'est plus à sa place du repos, et les
    /// couleurs sont reposées à chaque pastille survolée (sa teinte) sans que la loupe change.
    private func poserSeparateur(_ calques: CalquesPastille, couleur: CGColor) {
        let fond = calques.fond
        let trait = fond.sublayers?.first { $0.name == Self.nomSeparateurEtagere } ?? {
            // Animé par les ressorts de la barre : il suit le bord de la pastille en glissement additif.
            let nouveau = CALayer.barre(ressorts)
            nouveau.name = Self.nomSeparateurEtagere
            fond.addSublayer(nouveau)
            return nouveau
        }()
        let hauteur = fond.bounds.height
        trait.frame = CGRect(
            x: calques.etendue?.decalage ?? 0,
            y: (hauteur * 0.2).rounded(),
            width: 1,
            height: (hauteur * 0.6).rounded()
        )
        trait.backgroundColor = couleur
    }

    private func marquer(
        _ id: CGWindowID,
        dans calques: CalquesPastille,
        bundle: String,
        eteinte: Bool,
        style: (couleur: CGColor, contraste: Bool)
    ) {
        guard let logo = calques.logos[id] else { return }
        let (couleur, contraste) = style
        if logo.value(forKey: Self.cleEteinte) as? Bool != eteinte {
            logo.setValue(eteinte, forKey: Self.cleEteinte)
            let icone = icone?(bundle)
            calques.poserImage(eteinte ? IconeEteinte.compose(icone) : icone, pour: id)
        }
        logo.opacity = eteinte ? 0.55 : 0.6
        let point = logo.sublayers?.first { $0.name == Self.nomPointEtagere }
        guard !eteinte else {
            point?.removeFromSuperlayer()
            return
        }
        let repere = point ?? {
            let nouveau = (logo.delegate as? Ressorts).map(CALayer.barre) ?? CALayer()
            nouveau.name = Self.nomPointEtagere
            logo.addSublayer(nouveau)
            return nouveau
        }()
        StyleRepereFocus(forme: .point, contraste: contraste).appliquer(repere, couleur: couleur, logo: logo)
    }
}

/// Icône d'une app éteinte : en gris (désaturée), de la même forme.
enum IconeEteinte {
    static func compose(_ icone: NSImage?) -> NSImage? {
        guard let icone else { return nil }
        return NSImage(size: NSSize(width: 64, height: 64), flipped: false) { cadre in
            icone.draw(in: cadre)
            // Teinte et saturation du gris, luminosité de l'icône ; puis la forme de l'icône seule.
            NSColor.gray.setFill()
            cadre.fill(using: .color)
            icone.draw(in: cadre, from: .zero, operation: .destinationIn, fraction: 1)
            return true
        }
    }
}
