import AppKit

// MARK: - Prise

/// Ce qu'un appui sur une barre prend sous la souris pour le glisser-déposer (`BarresController+Geste`) : une
/// pastille ou un logo.
extension BarresController {
    /// Pastille ou logo sous `point` (coordonnées du haut).
    func prise(en point: CGPoint) -> PriseGeste? {
        for identifiant in barres.keys.sorted() {
            guard let barre = barres[identifiant], barre.visible else { continue }
            let origine = origineHaut(barre)
            let local = NSPoint(x: point.x - origine.x, y: point.y - origine.y)
            let taille = barre.panel.frame.size
            guard local.x >= 0, local.x < taille.width, local.y >= 0, local.y <= taille.height else { continue }
            let vue = barre.panel.vue
            guard let index = vue.pastille(a: local), barre.dansLaRangee(index) else { return nil }
            let contenu = barre.contenus[index]
            if let id = vue.fenetre(a: local, pastille: index),
               let fenetre = contenu.fenetres.first(where: { $0.id == id && contenu.placees[id] == nil })
            {
                return .logo(ecran: identifiant, index: index, bureau: contenu.bureau, fenetre: fenetre)
            }
            guard local.y <= vue.hauteurBarre else { return nil }
            return .pastille(ecran: identifiant, index: index, bureau: contenu.bureau)
        }
        return nil
    }

    /// Pastille relâchée après avoir bougé sans emmener la barre (elle ne se glisse pas) : un clic si elle
    /// est relâchée sur elle-même (un de ses logos compris), sinon rien.
    func cliquerPastilleBougee(_ prise: PriseGeste, depart: CGPoint, relache point: CGPoint) {
        let relachee = self.prise(en: point)
        guard relachee?.ecran == prise.ecran, relachee?.bureau == prise.bureau else {
            geste.journal.noter("pastille relâchée hors d'elle : rien")
            // Comme un logo revenu : la souris partie de la barre ramène au bureau de départ, restée
            // sur la barre, rien n'y est prévisualisé avant d'en sortir.
            if sourisSurUneBarre() {
                ignorerJusquaSortie = true
            } else if survol != nil {
                sortir()
            }
            rafraichir()
            return
        }
        cliquerBarre(clicRetenu(depart))
    }
}
