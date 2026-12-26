import AppKit

// MARK: - Mode sans clic

/// Une pause sur une miniature (`OptionsSansClic.duree`) retient sa fenêtre, en anneau de la couleur
/// d'accent ; quitter les aperçus la met alors au premier plan, comme un clic. Retour vers la barre : rien.
/// Avec la condition de mouvement, seule une sortie vers la fenêtre en taille réelle compte (`SansClic`).
/// La miniature retenue quittée vers le bas garde sa sélection ; vers le haut ou par les côtés, la
/// sélection tombe d'elle-même après `SansClic.margeChute`, sauf retour sur elle avant.
extension Apercus {
    /// Souris sur une miniature (ou entre elles) : la pause qui retient sa fenêtre commence, une autre
    /// pause en cours est oubliée. La fenêtre retenue le reste jusqu'à ce qu'une autre la remplace.
    func suivreSansClic(_ rang: Int?) {
        guard let sansClic else { return }
        suivreSortieRetenue(rang)
        // La pause reste celle du bureau, d'une fenêtre à l'autre comme sur son fond (`suivreSansClicBureau`).
        guard !bureauPlutotQueFenetre(rang) else {
            // Venue d'une fenêtre hors des bureaux (rangée mêlée) : sa pause ne continue pas ici.
            if enAttenteSansClic != nil {
                tacheSansClic?.cancel()
                tacheSansClic = nil
                enAttenteSansClic = nil
            }
            return
        }
        guard let rang, rang < elements.count else {
            tacheSansClic?.cancel()
            tacheSansClic = nil
            enAttenteSansClic = nil
            bureauEnAttente = nil
            return
        }
        let fenetre = elements[rang].fenetre.id
        guard retenue?.fenetre != fenetre, enAttenteSansClic != fenetre else { return }
        tacheSansClic?.cancel()
        bureauEnAttente = nil
        enAttenteSansClic = fenetre
        tacheSansClic = apres(sansClic.duree) { [weak self] in
            guard let self else { return }
            tacheSansClic = nil
            enAttenteSansClic = nil
            guard elements.indices.contains(rang), elements[rang].fenetre.id == fenetre, !inerte(rang) else {
                return
            }
            retenue = (rang, fenetre)
            panel.vue.armer(rang)
            bureauRetenu = nil
            panel.vue.armerBureau(nil)
        }
    }

    /// Vrai si la miniature `rang`, ou à défaut la souris, est dans un bureau montré et que seul le bureau
    /// se vise (`OptionsSansClic.bureauSeul`). Hors d'un aperçu de bureau, les fenêtres se retiennent.
    private func bureauPlutotQueFenetre(_ rang: Int?) -> Bool {
        guard sansClic?.bureauSeul == true else { return false }
        let bureau = rang.flatMap(panel.vue.bureau(deRang:)) ?? panel.vue.bureauVise
        return bureau.flatMap(caseMontree) != nil
    }

    /// La souris quitte le panneau : vrai si la fenêtre retenue passe au premier plan (tout est alors
    /// fermé). Rien vers la barre (souris au-dessus du panneau ou revenue sur un logo), ni, avec la
    /// condition de mouvement, hors du rail qui va de la miniature à la fenêtre.
    func confirmerSansClic() -> Bool {
        // La souris est partie : une pause en cours sur le fond d'un bureau ne le retient plus.
        if bureauEnAttente != nil {
            tacheSansClic?.cancel()
            tacheSansClic = nil
            bureauEnAttente = nil
        }
        // Sortie par le bord bas du panneau : vers le bas, la sélection est gardée (dernier déplacement).
        // Miniature retenue quittée par le haut ou les côtés : sa sélection tombe, elle ne passe pas devant.
        if dependances.ecrans.souris.y < basSous(dependances.ecrans.souris.x) {
            chuteSansClic?.cancel()
            chuteSansClic = nil
        } else {
            suivreSortieRetenue(nil)
            suivreSortieBureau(nil)
        }
        if let bureauRetenu {
            return confirmerBureau(bureauRetenu)
        }
        guard let sansClic, let retenue, chuteSansClic == nil, elements.indices.contains(retenue.rang),
              elements[retenue.rang].fenetre.id == retenue.fenetre, !inerte(retenue.rang), logo == nil, let ouverts
        else {
            return false
        }
        let souris = dependances.ecrans.souris
        if sansClic.mouvement {
            guard let cadreHaut = cadres[retenue.fenetre],
                  let cellule = panel.vue.disposition?.cellules[safe: retenue.rang],
                  SansClic.versLaFenetre(
                      souris,
                      miniature: panel.vue.cadreEcran(cellule),
                      fenetre: Self.cadreAppKit(cadreHaut, ecran: ouverts.ecran)
                  )
            else {
                return false
            }
        } else if souris.y >= panel.corps.maxY - 1 {
            return false
        }
        cliquer(retenue.rang)
        return true
    }

    /// La souris est sur la miniature `rang` (ou hors de toute) : revenue sur la retenue, sa chute est
    /// annulée ; partie par le haut ou les côtés, sa chute commence (une seule tâche, aucune au repos).
    private func suivreSortieRetenue(_ rang: Int?) {
        guard let retenue else { return }
        guard rang != retenue.rang else {
            chuteSansClic?.cancel()
            chuteSansClic = nil
            return
        }
        guard chuteSansClic == nil, let cadre = cadreMiniature(retenue.rang) else { return }
        let sortie = SansClic.sortie(dependances.ecrans.souris, de: cadre)
        guard sortie == .haut || sortie == .cotes else { return }
        let fenetre = retenue.fenetre
        chuteSansClic = apres(SansClic.margeChute) { [weak self] in
            guard let self else { return }
            chuteSansClic = nil
            guard let actuelle = self.retenue, actuelle.fenetre == fenetre else { return }
            // Revenue dessus sans que le changement ait été vu : rien ne tombe.
            if let cadre = cadreMiniature(actuelle.rang), cadre.contains(dependances.ecrans.souris) {
                return
            }
            self.retenue = nil
            panel.vue.armer(nil)
            journal?("sans clic : sélection de la fenêtre \(fenetre) tombée (sortie \(sortie.rawValue))")
        }
    }

    /// Cadre à l'écran de la miniature `rang` (coordonnées d'AppKit).
    private func cadreMiniature(_ rang: Int) -> CGRect? {
        panel.vue.disposition?.cellules[safe: rang].map { panel.vue.cadreEcran($0) }
    }

    /// Plus de fenêtre retenue (nouvelles miniatures, fermeture).
    func oublierSansClic() {
        tacheSansClic?.cancel()
        tacheSansClic = nil
        chuteSansClic?.cancel()
        chuteSansClic = nil
        enAttenteSansClic = nil
        bureauEnAttente = nil
        retenue = nil
        panel.vue.armer(nil)
        bureauRetenu = nil
        panel.vue.armerBureau(nil)
        reprendreAccueil()
    }
}

extension ApercusVue {
    /// Anneau de la couleur d'accent autour de la miniature `rang` retenue par le mode sans clic, ou aucun.
    func armer(_ rang: Int?) {
        changerCalques(anime: true) {
            for (index, miniature) in calquesMiniatures.enumerated() {
                miniature.anneau.opacity = index == rang ? 1 : 0
            }
        }
    }

    /// Miniature retenue par le mode sans clic (tests).
    var miniatureArmee: Int? {
        calquesMiniatures.firstIndex { $0.anneau.opacity > 0 }
    }
}
