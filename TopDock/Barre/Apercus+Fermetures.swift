import AppKit

// MARK: - Fenêtres et bureaux qui vont se fermer

/// Ce qui se fermera à la fin du survol (`FermeturesEnAttente`) reste à sa place dans les aperçus, estompé avec
/// l'icône posée dessus ; un clic dessus l'annule. Rien ne s'y montre en taille réelle ni ne s'y choisit sans clic.
extension Apercus {
    /// Fenêtres des miniatures, sans les repères des bureaux vides.
    var fenetresMontrees: Set<CGWindowID> {
        Set(elements.map(\.fenetre).filter { !$0.estBureauVide }.map(\.id))
    }

    /// Fenêtres montrées ; aucune si toutes sont fermées : le panneau se ferme avec elles.
    func fenetresGardees(ouvertes: Set<CGWindowID>) -> Set<CGWindowID> {
        let resteUneCase = elements.contains { $0.fenetre.estBureauVide || ouvertes.contains($0.fenetre.id) }
        return resteUneCase ? fenetresMontrees : []
    }

    /// La miniature `rang` montre une fenêtre fermée, ou qui va l'être.
    func inerte(_ rang: Int) -> Bool {
        guard let id = elements[safe: rang]?.fenetre.id else { return false }
        return disparues.contains(id) || fermetures.estompees.contains(id)
    }

    /// Clic sur une miniature qui va se fermer : vrai, sa fenêtre reste ouverte, et la souris la survole comme si elle
    /// y arrivait.
    func annulerFermeture(_ rang: Int) -> Bool {
        guard let id = elements[safe: rang]?.fenetre.id, fermetures.annulables.contains(id) else { return false }
        fenetreGardee?(id)
        if panel.vue.survolee == rang {
            survolerMiniature(rang)
        }
        return true
    }

    /// Clic sur le fond d'un bureau qui va se fermer : vrai, il reste.
    func annulerFermeture(bureau: UInt64) -> Bool {
        guard fermetures.bureaux.contains(where: { $0.bureau == bureau }) else { return false }
        bureauGarde?(bureau)
        return true
    }

    /// Souris sur l'icône d'une fenêtre fermée : vrai si les aperçus ouverts la montrent encore. Ils restent alors
    /// ouverts tels quels, comme sous l'icône d'une fenêtre qu'ils montrent.
    func resterOuverts(sur fermee: CGWindowID) -> Bool {
        guard let ouverts, fenetresMontrees.contains(fermee) else { return false }
        annulerFermeture()
        changementApp?.cancel()
        changementApp = nil
        survolDiffere = nil
        logo = ouverts
        return true
    }

    /// Miniatures, icônes posées et fonds de bureaux prennent l'opacité de ce qu'ils montrent. Une fenêtre fermée
    /// s'efface tout à fait quand rien ne doit rester estompé (`fermeAussitot`). `anime` : faux à l'ouverture, tout
    /// naît à son opacité.
    func montrerFermetures(anime: Bool = true) {
        guard ouverts != nil else { return }
        let estompees = fermetures.estompees
        var opacites: [CGWindowID: Float] = [:]
        for id in fenetresMontrees {
            if disparues.contains(id) {
                opacites[id] = fermeAussitot ? 0 : FermeturesEnAttente.opacite
            } else if estompees.contains(id) {
                opacites[id] = FermeturesEnAttente.opacite
            }
        }
        // La fenêtre montrée en taille réelle, ou sur le point de l'être (miniature survolée).
        let survolee = panel.vue.survolee.flatMap { elements[safe: $0]?.fenetre.id }
        let avant = iconesAlignees.opacites
        if [reel.fenetre, survolee].compactMap(\.self).contains(where: { avant[$0] == nil && opacites[$0] != nil }) {
            cacherReel()
        }
        if let reperee = repere.fenetre, opacites[reperee] != nil {
            repere.cacher()
        }
        let bureaux = fermetures.bureauxEstompes
        if retenue.map({ opacites[$0.fenetre] != nil }) == true
            || bureauRetenu.map({ bureaux.contains($0.bureau) }) == true
        {
            oublierSansClic()
        }
        let ids = elements.map(\.fenetre.id)
        panel.vue.estomper(ids.map { opacites[$0] ?? 1 }, fermees: ids.map(disparues.contains), anime: anime)
        panel.vue.blocs.estomper(bureaux, anime: anime)
        panel.vue.groupe.estomper(ouverts.map { bureaux.contains($0.contenu.bureau) } == true, anime: anime)
        iconesAlignees.opacites = opacites
    }

    /// Cadres et titres des fenêtres à montrer, en une lecture de CGWindowList ; une fenêtre fermée pendant ce survol
    /// garde les derniers lus, à sa place parmi les autres.
    func lireFenetres(_ ids: [CGWindowID]) -> [CGWindowID: (cadre: CGRect, titre: String?)] {
        let gardees = dernieresLectures.filter { fermetures.parties.contains($0.key) }
        dernieresLectures = gardees.merging(dependances.fenetres.descriptionsEtTitres(ids)) { _, lue in lue }
        return dernieresLectures
    }
}

extension ApercusVue {
    /// Opacité de chaque miniature. `fermees` : sa fenêtre n'existe plus, elle n'est plus
    /// un bouton pour VoiceOver (son appui ne ferait rien).
    func estomper(_ opacites: [Float], fermees: [Bool], anime: Bool = true) {
        let changees = calquesMiniatures.enumerated().filter { rang, miniature in
            miniature.cadre.opacity != opacites[safe: rang] ?? 1
        }
        guard !changees.isEmpty else { return }
        changerCalques(anime: anime) {
            for (rang, miniature) in changees {
                miniature.cadre.opacity = opacites[safe: rang] ?? 1
            }
        }
        for (rang, bouton) in boutons.enumerated() {
            bouton.setAccessibilityElement(fermees[safe: rang] != true)
        }
        poster(self, .layoutChanged)
    }

    /// Miniatures estompées (tests).
    var miniaturesEstompees: [Int] {
        calquesMiniatures.indices.filter { calquesMiniatures[$0].cadre.opacity < 1 }
    }
}

extension IconesAligneesPanel {
    /// Opacité d'une icône posée sur la miniature de `fenetre`.
    func opacitePosee(_ fenetre: CGWindowID) -> Float {
        opacites[fenetre] ?? 1
    }

    /// Copie en route vers sa miniature : elle passe de l'opacité de son logo (`logo`, copie neuve), ou de la sienne, à
    /// celle de l'icône posée.
    func prendreOpacitePosee(_ calque: CALayer, _ fenetre: CGWindowID, logo: Float?) {
        let posee = opacitePosee(fenetre)
        if let logo, logo != posee {
            TrajetIcone.fondu(calque, de: logo, vers: posee, duree: TrajetIcone.duree)
        } else if logo == nil, calque.opacity != posee {
            TrajetIcone.fondu(calque, vers: posee)
        } else {
            calque.opacity = posee
        }
    }

    /// Les icônes posées prennent leur nouvelle opacité ; celles qu'on ramène dans la barre prennent celle de leur
    /// logo.
    func suivreOpacites() {
        guard alignement != nil else { return }
        for (id, calque) in icones where calque.opacity > 0 && calque.opacity != opacitePosee(id) {
            TrajetIcone.fondu(calque, vers: opacitePosee(id))
        }
    }
}
