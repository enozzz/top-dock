import Foundation

// MARK: - Délai avant d'afficher le bureau

extension BarresController {
    /// « Délai avant d'afficher le bureau » : tant que le survol n'a montré aucun bureau, sur cet écran ou sur un
    /// autre (`visitait` : un bureau d'un autre écran montré par ce survol), l'entrée sur la pastille `index` attend.
    /// Le « + », lui, suit aussitôt les bureaux sous la souris : il ne change pas de bureau. Rend vrai si l'entrée
    /// est retardée.
    func retarderEntree(_ barre: Barre, index: Int, visitait: Bool) -> Bool {
        let identifiant = barre.ecran.identifiant
        guard survol?.bascule != true, !visitait, let delai = delaiEntree(identifiant),
              let bureau = barre.contenus[safe: index]?.bureau
        else {
            return false
        }
        // De retour sur une pastille : la sortie n'est plus à vérifier, et le « + » effacé avant la fin du survol
        // revient sans attendre.
        verificationSortie?.cancel()
        verificationSortie = nil
        barre.panel.vue.plusEstompes = false
        suivreAjout(identifiant: identifiant, index: index)
        differerEntree(identifiant: identifiant, index: index, bureau: bureau, delai: delai)
        return true
    }

    /// Délai de l'entrée sur une pastille de cet écran : celui réglé, et au moins
    /// `MasquageAutomatique.delaiPremierSurvol` pour la première après une apparition de la barre sous la souris
    /// (`masquage.premierSurvol`) : la quitter en redescendant, ou la traverser, ne change pas de bureau. `nil` :
    /// aucun.
    func delaiEntree(_ identifiant: String) -> Duration? {
        var secondes = reglages.delaiSurvolPastille
        if masquage.premierSurvol.contains(identifiant) {
            secondes = max(secondes, MasquageAutomatique.delaiPremierSurvol)
        }
        guard secondes > 0 else { return nil }
        return .milliseconds(Int((secondes * 1000).rounded()))
    }

    /// Le survol qui attendait son délai (ou le retour depuis le « + ») ne montrera pas son bureau.
    func oublierEntreeDifferee() {
        entreeDifferee?.cancel()
        entreeDifferee = nil
        outilsBureaux.entreeSuspendue = nil
    }

    /// Début d'un survol après `delai` (celui réglé par défaut), annulé si la souris quitte la pastille avant ; puis
    /// le logo sous la souris est relu (ses aperçus dépendent du bureau affiché).
    func differerEntree(identifiant: String, index: Int, bureau: UInt64, delai: Duration? = nil) {
        // Teintée tout de suite : le bureau, lui, attend le délai.
        surligner(identifiant: identifiant, bureau: bureau)
        entreeDifferee?.cancel()
        let delai = delai ?? Duration.milliseconds(Int((reglages.delaiSurvolPastille * 1000).rounded()))
        let attendre = dependances.attendre
        entreeDifferee = Task { [weak self] in
            do {
                try await attendre(delai)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            entreeDifferee = nil
            // Retrouvée par son bureau : une disposition a pu changer son rang pendant l'attente.
            guard let rang = barres[identifiant]?.contenus.firstIndex(where: { $0.bureau == bureau }) else { return }
            masquage.premierSurvol.remove(identifiant)
            entrer(identifiant: identifiant, index: rang, differee: true)
            if let suivi = barres[identifiant]?.panel.suiviLogos, let pastille = suivi.pastille {
                survolerLogo(identifiant: identifiant, index: pastille, fenetre: suivi.logo?.fenetre)
            }
        }
    }

    /// La souris passe sur le « + » en gardant survolée la pastille `index` qu'elle vient de quitter (`nil` : elle
    /// en repart). L'entrée qui attendait son délai attend son retour sur la pastille, sinon le bureau
    /// s'afficherait sous le « + » ; revenue sur elle, l'entrée reprend avec tout son délai. La pastille est
    /// retenue par son bureau : une disposition peut changer son rang.
    func garderSurLePlus(identifiant: String, index: Int?) {
        // La pastille gardée perd sa teinte sur le « + », la reprend en revenant (`etatCouleurs`).
        colorer(identifiant, espaces: dependances.espaces.lire(), anime: true)
        let outils = outilsBureaux
        let suspendue = outils.entreeSuspendue
        outils.entreeSuspendue = nil
        let barre = barres[identifiant]
        if let index {
            noter(.survol, "« + » de \(identifiant) : pastille \(index) gardée")
            guard entreeDifferee != nil, let bureau = barre?.contenus[safe: index]?.bureau else { return }
            entreeDifferee?.cancel()
            entreeDifferee = nil
            outils.entreeSuspendue = (identifiant, bureau)
            return
        }
        guard let suspendue, suspendue.identifiant == identifiant, let barre,
              let survolee = barre.panel.vue.survolee, barre.contenus[safe: survolee]?.bureau == suspendue.bureau
        else {
            return
        }
        entrer(identifiant: identifiant, index: survolee)
    }
}
