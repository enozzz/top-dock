import AppKit

// MARK: - Réglages par écran

/// Chaque barre lit les réglages de son écran (`Reglages.surchargesEcrans`). Ce qui ne se surcharge pas
/// (actions, délais, groupes) reste lu directement dans `reglages`.
extension BarresController {
    /// Réglages vus par un écran (calculés une fois par changement de réglages).
    func reglages(de identifiant: String) -> Reglages {
        reglagesEcrans[identifiant] ?? reglages
    }

    /// Paramètres de mise en page d'un écran : ceux du service, sauf si l'écran change la disposition.
    /// Les places des parties sont celles de l'écran (`reglages(de:)`), ou, pendant le tirage d'un endroit de resize
    /// de la barre au repos, celles qu'il donne (`placesTirees`).
    func parametresMiseEnPage(de identifiant: String) -> ParametresMiseEnPage {
        var parametres = if reglages.surchargesEcrans[identifiant]?.changeDisposition == true,
                            let propres = reglagesEcrans[identifiant]
        {
            propres.parametres
        } else {
            dependances.miseEnPage.parametres
        }
        let propres = reglages(de: identifiant)
        parametres.placesParties = propres.zones.parties
        // Bureaux qui changent avec le bureau affiché : leur place posée ne vaut pas (aucun endroit ne la tire).
        if propres.bureauxMontres != .tous {
            parametres.placesParties.bureaux = nil
        }
        placesTirees(&parametres, ecran: identifiant)
        return parametres
    }

    /// Vrai si le réglage général ou celui d'au moins un écran remplit la condition (pour les services
    /// communs à toutes les barres : suivi du focus, des apps lancées).
    func quelquePart(_ condition: (Reglages) -> Bool) -> Bool {
        condition(reglages) || reglagesEcrans.values.contains(where: condition)
    }

    /// « Réduire les animations » de macOS, ou le mode performance.
    var animationsReduites: Bool {
        dependances.apparence.animationsReduites || reglages.modePerformance
    }
}
