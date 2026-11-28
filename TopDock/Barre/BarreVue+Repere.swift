import AppKit

// MARK: - Repère

extension BarreVue {
    /// Décale la rangée (la fenêtre change de taille autour d'elle). Les glissements en cours sont
    /// additifs : ils suivent le décalage sans saut.
    func decaler(_ dx: CGFloat) {
        guard dx != 0 else { return }
        changerCalques(anime: false) {
            rangee.position.x += dx
            etendueRangee.position.x += dx
        }
        // La souris n'a pas bougé à l'écran : dans la vue, elle s'est décalée avec la rangée.
        pointLoupe?.x += dx
        rythmeMouvements.decaler(dx)
        lissageLoupe.decaler(dx)
        bordsLoupe = bordsLoupe.map { ($0.lowerBound + dx) ... ($0.upperBound + dx) }
        fond.decaler(dx)
        verre.decaler(dx)
        zones = zones.map { ($0.lowerBound + dx) ... ($0.upperBound + dx) }
        zonesChangees?()
    }

    /// Fenêtre agrandie ou réduite (loupe, place) : le verre la couvre, le fond flou suit sa largeur.
    override func setFrameSize(_ taille: NSSize) {
        super.setFrameSize(taille)
        verre.couvrir(taille)
        if fond.frame.width != taille.width {
            fond.frame.size.width = taille.width
        }
    }

    /// Fond flou sous les pastilles (réglage « Fond flou ») ; changé sans animation, comme le flou.
    var fondVisible: Bool {
        get { !fond.isHidden }
        set {
            guard fond.isHidden == newValue else { return }
            fond.isHidden = !newValue
            verre.actualiser()
        }
    }
}
