import AppKit

// MARK: - VoiceOver

extension BarresController {
    /// Noms des apps, titres des fenêtres et « appuyer » sur un logo pour VoiceOver
    /// (`BarreVue+Accessibilite`) : lus seulement quand un client d'accessibilité les demande.
    func brancherAccessibilite(_ vue: BarreVue, identifiant: String) {
        let actions = dependances.actions
        let fenetres = dependances.fenetres
        vue.accessibilite.nomApp = { [weak self] fenetre in
            // Une app éteinte de l'étagère n'a pas de processus : le nom de son paquet.
            actions.nomApp(fenetre.pid) ?? self?.nomEtagere(fenetre) ?? fenetre.bundle
        }
        vue.accessibilite.titres = { fenetres.titres($0.map(\.id)) }
        vue.accessibilite.menuOuvert = { [weak self] in self?.menuOuvert ?? false }
        // Comme une fenêtre choisie dans le menu de la pastille : son bureau, puis au premier plan.
        vue.accessibilite.afficherFenetre = { [weak self] index, id in
            guard let self, let barre = barres[identifiant], index < barre.contenus.count,
                  let fenetre = barre.contenus[index].fenetres.first(where: { $0.id == id })
            else {
                return
            }
            // App sans fenêtre (étagère, icône placée) : ouverte, comme au clic.
            guard !barre.contenus[index].etagere, barre.contenus[index].placees[id] == nil else {
                cliquerLogo(identifiant: identifiant, index: index, fenetre: id)
                return
            }
            // Un logo groupé amène tout son groupe, comme le clic.
            afficherOuGroupe(fenetre, identifiant: identifiant, index: index)
        }
    }
}
