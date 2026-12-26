import AppKit

// MARK: - Fenêtres fermées

extension BarresController {
    /// Pendant un survol, la disposition ne change pas ; mais un logo fermé (depuis le menu) ou envoyé sur
    /// un autre bureau par la barre disparaît en fondu et les autres se resserrent dans leur pastille. Une fenêtre
    /// n'est retirée que si elle n'est
    /// plus sur aucun bureau (icônes seules : une pastille montre aussi celles des autres bureaux ; une
    /// fenêtre qui change de bureau attend la fin du survol) ; l'étagère (une app quittée y passe en app éteinte) et
    /// les icônes placées, qui ne sont pas des fenêtres, restent. La pastille garde tout ce qui la décrit (étagère,
    /// réunions, autre écran).
    func retirerLogosFermes() {
        let ouvertes = fenetresOuvertes
        for identifiant in Array(barres.keys) {
            // Pendant un tirage, chaque image repart de la barre de l'appui : la fin du survol les retirera. Une
            // barre emmenée non plus : elle ne glisse pas sous la souris. Ni des pastilles qui se rangent : elles
            // restent où on les voit jusqu'à la fin du rangement.
            guard reglages(de: identifiant).logosAffiches, !tirageEnCours || etatZones.tirage?.ecran != identifiant,
                  geste.deplacement?.ecran != identifiant, geste.rangement?.ecran != identifiant
            else { continue }
            let parametres = parametresMiseEnPage(de: identifiant)
            guard var barre = barres[identifiant], barre.visible, var disposition = barre.disposition,
                  disposition.pastilles.count == barre.contenus.count
            else { continue }
            var change = false
            let contenus = barre.contenus.enumerated().map { rang, lu in
                let contenu = lu.sansSecondairesFermees(ouvertes)
                change = change || contenu != lu
                guard !contenu.etagere else {
                    let etagere = sansAppsQuittees(contenu)
                    change = change || etagere != contenu
                    return etagere
                }
                // Une fenêtre envoyée par la barre quitte la pastille numérotée de son bureau de départ.
                let partie = { (id: CGWindowID) in
                    contenu.numero != 0 && self.geste.envoyees[id]?.depart == contenu.bureau
                }
                let vivante = { (fenetre: Fenetre) in ouvertes.contains(fenetre.id) && !partie(fenetre.id) }
                // Fermée, mais encore estompée dans les aperçus : son icône reste, estompée comme sa miniature.
                let garder = { (fenetre: Fenetre) in
                    vivante(fenetre) || self.fermetures.parties.contains(fenetre.id)
                        || contenu.placees[fenetre.id] != nil
                }
                let relaye = Self.relayerReunies(contenu, garder: garder, vivante: vivante)
                change = change || relaye != contenu
                let fenetres = relaye.fenetres.filter(garder)
                guard fenetres.count != relaye.fenetres.count else { return relaye }
                change = true
                // Cibles d'un glisser-déposer ouvertes : les logos restent entre elles.
                disposition.pastilles[rang].logos = parametres.disposerLogos(
                    fenetres.count,
                    dans: disposition.pastilles[rang]
                )
                var reste = relaye
                reste.fenetres = fenetres
                let montrees = Set(fenetres.map(\.id))
                reste.reunies = relaye.reunies.filter { montrees.contains($0.key) }.mapValues { $0.filter(garder) }
                return reste
            }
            guard change else { continue }
            barre.contenus = contenus
            barre.disposition = disposition
            // Par `animer` : le logo sous la souris ne bouge pas (`Ancrage`).
            barre.finAnimation?.cancel()
            animer(&barre, vers: barre.cadre, ignorer: false)
            barres[identifiant] = barre
            actualiserGeometrieGeste(ecran: identifiant)
        }
    }

    /// L'étagère, disposition figée : une app quittée depuis garde sa place, en app éteinte, jusqu'à la fin du survol
    /// (rien ne glisse sous la souris, et un second clic au même endroit n'atteint pas une autre app).
    private func sansAppsQuittees(_ etagere: ContenuPastille) -> ContenuPastille {
        guard let source = dependances.appsOuvertes else { return etagere }
        let ouvertes = Set(source.apps.map(\.bundle))
        var reste = etagere
        reste.fenetres = etagere.fenetres.map { app in
            // Relancée à l'instant, la liste des apps ne la compte pas encore.
            guard app.pid > 0, !ouvertes.contains(app.bundle), source.pid(de: app.bundle) == nil else { return app }
            return Fenetre(id: app.id, pid: 0, bundle: app.bundle)
        }
        return reste
    }

    /// Icônes réunies : leurs fenêtres parties en sortent ; si c'est la fenêtre montrée (fermée d'un clic du
    /// milieu, par exemple), la suivante encore là prend sa place, au même rang, pour que l'icône reste tant
    /// qu'une de ses fenêtres est ouverte et que rien ne glisse sous la souris. Seule, elle n'est plus réunie.
    /// `vivante` : une fenêtre fermée peut être gardée (`FermeturesEnAttente.parties`), jamais montrée à la place
    /// d'une fenêtre ouverte.
    static func relayerReunies(
        _ contenu: ContenuPastille,
        garder: (Fenetre) -> Bool,
        vivante: (Fenetre) -> Bool
    ) -> ContenuPastille {
        guard !contenu.reunies.isEmpty else { return contenu }
        var relaye = contenu
        for (rang, fenetre) in contenu.fenetres.enumerated() {
            guard let restantes = contenu.reunies[fenetre.id]?.filter(garder) else { continue }
            let montree = vivante(fenetre) ? fenetre
                : restantes.first(where: vivante) ?? (garder(fenetre) ? fenetre : restantes.first)
            relaye.reunies[fenetre.id] = nil
            guard let montree else { continue }
            relaye.fenetres[rang] = montree
            relaye.reunies[montree.id] = restantes.count > 1 ? restantes : nil
            if montree.id != fenetre.id {
                relaye.badges[montree.id] = relaye.badges.removeValue(forKey: fenetre.id) ?? relaye.badges[montree.id]
            }
        }
        return relaye
    }
}
