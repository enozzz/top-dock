import AppKit

/// Couleurs de la bulle du titre sous la loupe, d'après le thème et l'accessibilité : fond opaque avec
/// « Réduire la transparence », et en plus une bordure de 1 pt avec « Augmenter le contraste ». Pur.
struct CouleursBulle {
    let texte: CGColor
    let fond: CGColor
    let bordure: CGColor?

    init(sombre: Bool, accessibilite: AccessibiliteAffichage) {
        let alpha: CGFloat = accessibilite.opaque ? 1 : sombre ? 0.92 : 0.95
        texte = sombre ? .white : .black
        fond = sombre ? CGColor(gray: 0.15, alpha: alpha) : CGColor(gray: 0.97, alpha: alpha)
        bordure = accessibilite.contrasteAugmente ? CGColor(gray: sombre ? 1 : 0, alpha: 0.9) : nil
    }
}

// MARK: - Bulle de la loupe et densité de l'écran

extension BarreVue {
    /// Couleurs de la bulle relues : à chaque affichage, au changement de thème et d'accessibilité.
    func colorerBulle() {
        coloriagesBulle += 1
        let sombre = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let couleurs = CouleursBulle(sombre: sombre, accessibilite: fond.accessibilite)
        changerCalques(anime: false) {
            bulle.foregroundColor = couleurs.texte
            bulle.backgroundColor = couleurs.fond
            bulle.borderWidth = couleurs.bordure == nil ? 0 : 1
            bulle.borderColor = couleurs.bordure
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        colorerBulle()
    }

    /// Densité de l'écran changée (résolution, écran Retina branché) : les textes suivent.
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let echelle = window?.backingScaleFactor ?? 2
        changerCalques(anime: false) {
            bulle.contentsScale = echelle
            pastilles.values.forEach { $0.changerEchelle(echelle) }
        }
        verre.actualiserLisere()
    }

    /// Menu contextuel ouvert : la bulle s'efface aussitôt (`geleeParMenu`).
    func effacerBullePourMenu() {
        if geleeParMenu, bulle.opacity > 0 {
            changerCalques(anime: false) { bulle.opacity = 0 }
        }
    }

    /// Bulle du titre sous la pastille étendue, centrée sous le logo pointé par la loupe, ou bulle effacée.
    func afficherBulle(_ pointee: (Fenetre, CGRect)?, calques: CalquesPastille?) {
        guard (window as? BarrePanel)?.bulleMasquee != true, !geleeParMenu, let (fenetre, cadre) = pointee, let calques,
              let couche = contenu.layer, let (titre, largeurTitre) = titreLoupe(fenetre)
        else {
            if bulle.opacity > 0 {
                changerCalques(anime: true) { bulle.opacity = 0 }
            }
            return
        }
        let largeurFenetre = couche.bounds.width
        let largeur = min(320, largeurFenetre, largeurTitre)
        let cadreLogo = couche.convert(cadre, from: calques.fond)
        let basPastille = couche.convert(calques.cadreForme, from: calques.fond).maxY
        // Centrée sous le logo, mais gardée dans la fenêtre (sinon coupée).
        let x = min(max(0, cadreLogo.midX - largeur / 2), largeurFenetre - largeur)
        changerCalques(anime: false) {
            if bulle.string as? String != titre {
                bulle.contentsScale = window?.backingScaleFactor ?? 2
                bulle.string = titre
                bulle.truncationMode = .end
                // Couleurs au changement de titre seulement, pas à chaque mouvement de la souris.
                colorerBulle()
            }
            bulle.frame = CGRect(
                x: x,
                y: basPastille + Loupe.ecartBulle,
                width: largeur,
                height: Loupe.hauteurBulle
            )
            bulle.opacity = 1
        }
    }

    /// Titre de la bulle et sa largeur, calculés une fois par fenêtre pendant le survol de la loupe.
    private func titreLoupe(_ fenetre: Fenetre) -> (String, CGFloat)? {
        if let connu = titresLoupe[fenetre.id] {
            return connu
        }
        guard let texte = titre?(fenetre) else { return nil }
        let largeur = (texte as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12)]).width + 16
        titresLoupe[fenetre.id] = (texte, largeur)
        return (texte, largeur)
    }
}
