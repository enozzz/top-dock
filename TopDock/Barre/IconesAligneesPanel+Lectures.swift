import AppKit

// MARK: - Trajets

extension IconesAligneesPanel {
    /// La copie de la miniature `id` est encore en route depuis sa pastille : elle passe sous la souris
    /// sans y être posée, et son survol ne vaut pas celui de sa fenêtre. Une horloge qui recule (heure
    /// recalée) ne la garde pas en route plus longtemps qu'un trajet (à l'arrondi près des grandes heures).
    func enRoute(_ id: CGWindowID) -> Bool {
        guard let arrivee = arrivees[id] else { return false }
        let reste = arrivee - horloge()
        return reste > 0 && reste <= TrajetIcone.duree + 0.001
    }
}

// MARK: - Lectures (survol, diagnostic, tests)

extension IconesAligneesPanel {
    /// La copie de la miniature `id` est montrée (pas effacée hors du cadre).
    func iconeVisible(_ id: CGWindowID) -> Bool {
        (icones[id]?.opacity ?? 0) > 0
    }

    /// Copie d'icône de la miniature `id`.
    func copie(_ id: CGWindowID) -> CALayer? {
        icones[id]
    }

    /// Côté voulu de la copie d'icône de la miniature `id` (tests).
    func coteIcone(_ id: CGWindowID) -> CGFloat? {
        icones[id]?.bounds.width
    }

    /// Cadre affiché de la copie d'icône de la miniature `id`, à l'écran (survol, tests, diagnostic).
    func cadreIcone(_ id: CGWindowID) -> CGRect? {
        guard let calque = icones[id] else { return nil }
        let cadre = (calque.presentation() ?? calque).frame
        return CGRect(x: frame.minX + cadre.minX, y: frame.maxY - cadre.maxY, width: cadre.width, height: cadre.height)
    }

    /// Calque de la copie de la miniature `id`.
    func calqueIcone(_ id: CGWindowID) -> CALayer? {
        copie(id)
    }

    /// Cadre d'arrivée (modèle) de la copie de la miniature `id`, à l'écran.
    func cadreModele(_ id: CGWindowID) -> CGRect? {
        copie(id).map { calque in
            let cadre = calque.frame
            return CGRect(
                x: frame.minX + cadre.minX,
                y: frame.maxY - cadre.maxY,
                width: cadre.width,
                height: cadre.height
            )
        }
    }
}
