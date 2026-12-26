import AppKit

// MARK: - Étagère des apps sans fenêtre

/// Rendu de l'étagère (`ContenuPastille.etagere`) : sans fond de pastille, un séparateur fin à gauche ;
/// une app ouverte sans fenêtre est atténuée (`opacite`, réglage), avec un point dessous ; une app éteinte est
/// en gris (ou en couleur, réglage), sans point, un peu plus atténuée. Reposé après chaque coloration.
extension BarreVue {
    static let nomSeparateurEtagere = CalquesPastille.nomSeparateur
    static let nomPointEtagere = "pointEtagere"
    private static let cleGris = "gris"
    /// Opacité d'une app éteinte rapportée à celle d'une app ouverte : 0,55 pour 0,6 par défaut.
    static let attenuationEteinte: Float = 11 / 12

    func marquerEtagere(_ contenus: [ContenuPastille], contraste: Bool, opacite: CGFloat, enCouleur: Bool) {
        let sombre = fond.sombre
        let couleur = CGColor(gray: sombre ? 1 : 0, alpha: sombre ? 0.9 : 0.75)
        let style = StyleEtagere(couleur: couleur, contraste: contraste, opacite: Float(opacite), enCouleur: enCouleur)
        changerCalques(anime: false) {
            for (rang, contenu) in contenus.enumerated() {
                guard let calques = calques(du: contenu.bureau) else { continue }
                // Icônes placées sans fenêtre : le même état visuel que l'étagère.
                for (id, icone) in contenu.placees {
                    let eteinte = !contenu.placeesOuvertes.contains(id)
                    marquer(id, dans: calques, bundle: icone.bundle, eteinte: eteinte, style: style)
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
                    marquer(fenetre.id, dans: calques, bundle: fenetre.bundle, eteinte: eteinte, style: style)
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
        style: StyleEtagere
    ) {
        guard let logo = calques.logos[id] else { return }
        let (couleur, contraste) = (style.couleur, style.contraste)
        let gris = eteinte && !style.enCouleur
        if logo.value(forKey: Self.cleGris) as? Bool != gris {
            logo.setValue(gris, forKey: Self.cleGris)
            // Par les caches de la vue : un calque neuf (étagère revenue au survol) ne relit pas le disque.
            calques.poserImage(gris ? iconeEteinte(bundle) : iconeEnCache(bundle), pour: id)
        }
        calques.poserOpacitePropre(eteinte ? style.opacite * Self.attenuationEteinte : style.opacite, pour: id)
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

/// Couleur du point et du séparateur, contraste augmenté, opacité des icônes de l'étagère et apps éteintes en
/// couleur plutôt qu'en gris.
struct StyleEtagere {
    let couleur: CGColor
    let contraste: Bool
    let opacite: Float
    let enCouleur: Bool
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
