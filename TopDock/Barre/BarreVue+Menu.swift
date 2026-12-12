import AppKit

// MARK: - Menu contextuel

extension BarreVue {
    /// Sous cette distance depuis la fermeture du menu, la souris n'a pas bougé : un clic droit au trackpad la fait
    /// trembler (de même, sous 4 pt, un appui reste un clic).
    static let seuilApresMenu: CGFloat = 4

    /// Voile de l'icône d'un menu ouvert : léger, comme dans le Dock.
    static let opaciteVoile: Float = 0.3

    /// La souris à `point` (repère de la vue) n'a pas bougé depuis la fermeture du menu : rien ne la suit. Un clic
    /// droit sur une autre icône referme le menu, puis en ouvre un autre ; entre les deux, la loupe rejoignait la
    /// souris ou non, selon l'ordre où arrivaient le clic et les mouvements. Au-delà du seuil, la barre suit.
    func retenueApresMenu(_ point: NSPoint) -> Bool {
        guard let depart = pointApresMenu else { return false }
        let ecran = window.map { $0.convertPoint(toScreen: convert(point, to: nil)) } ?? point
        guard hypot(ecran.x - depart.x, ecran.y - depart.y) < Self.seuilApresMenu else {
            pointApresMenu = nil
            return false
        }
        return true
    }

    /// Assombrit le logo de la fenêtre `id` dans la pastille du bureau `bureau` le temps de son menu (`nil` : plus
    /// aucun). Un voile noir à la forme de l'icône : son vide transparent ne s'assombrit pas. Sans animation, comme
    /// dans le Dock.
    func assombrir(_ id: CGWindowID?, bureau: UInt64? = nil) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        assombri?.voile.removeFromSuperlayer()
        assombri = nil
        guard let id, let bureau, let logo = calques(du: bureau)?.logos[id],
              let image = logo.contents as? NSImage
        else {
            return
        }
        // Préparé comme un logo (même filtre de réduction : bords nets au repos) et avec ses ressorts (aucune
        // animation implicite en valeurs absolues).
        let voile = (logo.delegate as? Ressorts).map(CALayer.barre) ?? CALayer()
        voile.preparerCommeLogo()
        voile.contents = Self.silhouette(image)
        voile.contentsScale = logo.contentsScale
        voile.opacity = Self.opaciteVoile
        voile.frame = logo.bounds
        // Le logo garde sa taille tant que la barre est figée par le menu ; le voile le suivrait sinon.
        voile.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        logo.addSublayer(voile)
        assombri = (id, voile)
    }

    /// L'icône en noir, à sa forme (dessinée à la demande, à la densité de l'écran, sur le fil où l'image est
    /// dessinée : hors du fil principal).
    private nonisolated static func silhouette(_ image: NSImage) -> NSImage {
        NSImage(size: image.size, flipped: false) { cadre in
            image.draw(in: cadre)
            NSColor.black.setFill()
            cadre.fill(using: .sourceAtop)
            return true
        }
    }
}
