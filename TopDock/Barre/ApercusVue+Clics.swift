import AppKit

// MARK: - Clics

/// Clics sur le panneau des miniatures : reçus par sa fenêtre (sans interception), ou interceptés avant elle et
/// rendus à `cliquer(a:)`, `cliquerDroit(a:)` et `cliquerMilieu(a:)`.
extension ApercusVue {
    /// Clics reçus par la fenêtre (sans interception) ; les clics interceptés passent par `cliquer(a:)`.
    override func mouseDown(with evenement: NSEvent) {
        let point = convert(evenement.locationInWindow, from: nil)
        // Ctrl + clic vaut clic droit, comme ailleurs dans macOS.
        if evenement.modifierFlags.contains(.control) {
            cliquerDroit(a: point)
        } else {
            cliquer(a: point)
        }
    }

    override func rightMouseDown(with evenement: NSEvent) {
        cliquerDroit(a: convert(evenement.locationInWindow, from: nil))
    }

    /// Clic à `point` (coordonnées de la vue).
    func cliquer(a point: NSPoint) {
        if groupe.zoneCrayon?.contains(point) == true {
            edition?()
            return
        }
        guard !languettes.cliquer(point) else { return }
        if let rang = rangClic(a: point) {
            clic?(rang)
        } else if let bureau = bureau(a: point) {
            clicBureau?(bureau)
        }
    }

    func cliquerDroit(a point: NSPoint) {
        guard let rang = rangClic(a: point) else { return }
        clicDroit?(rang, point)
    }

    /// Le bouton du milieu seul : les boutons latéraux (« Précédent », « Suivant ») ne ferment rien.
    override func otherMouseDown(with evenement: NSEvent) {
        guard Int64(evenement.buttonNumber) == EvenementClic.numeroBoutonMilieu else { return }
        cliquerMilieu(a: convert(evenement.locationInWindow, from: nil))
    }

    func cliquerMilieu(a point: NSPoint) {
        if let rang = rangClic(a: point) {
            clicMilieu?(rang)
        } else if let bureau = bureau(a: point) {
            clicMilieuBureau?(bureau)
        }
    }

    /// Miniature d'un clic : une icône encore en route vers sa miniature compte, le clic étant voulu.
    private func rangClic(a point: NSPoint) -> Int? {
        guard languettes.cote(a: point) == nil else { return nil }
        return rangIcone?(point, true) ?? rang(a: point)
    }
}
