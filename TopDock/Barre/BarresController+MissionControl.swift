import AppKit

// MARK: - Survol sous Mission Control

/// Mission Control affiché, macOS anime chaque changement de cadre d'une fenêtre, celle de la barre comprise : la
/// fenêtre qui s'élargit (extension du survol, loupe, fondu levé, « + ») y est d'abord dessinée dans son ancien cadre,
/// rétrécie, puis glisse et grandit jusqu'au nouveau, et la barre semble bondir dans tous les sens à chaque mouvement
/// de la souris. Un survol commencé sous Mission Control garde donc la fenêtre telle quelle : ni loupe, ni extension,
/// ni « + », ni aperçus, ni fondu levé par le survol, ni défilement ; et il ne change pas de bureau (Mission Control
/// les montre déjà tous), comme en « clic seulement ». La pastille sous la souris prend sa teinte de survol ; les
/// clics, le rangement et les gestes restent ceux d'ailleurs. `survolSousMissionControl` : Mission Control lu à
/// l'arrivée de la souris sur une barre, oublié quand le survol peut finir (souris hors des barres et des aperçus,
/// aucun menu, geste ni tirage).
extension BarresController {
    /// Arrivée de la souris sur une barre, aucun survol en cours : Mission Control est lu une fois (CGWindowList),
    /// avant que la vue n'ouvre la loupe. Un survol déjà en cours garde ce qu'il a lu à son début.
    func noterArriveeSurUneBarre() {
        guard survol == nil, visiteAutreEcran == nil, apercus?.ouvert != true, !gesteEnCours else { return }
        changerSurvolSousMissionControl(dependances.fenetres.missionControlAffiche())
    }

    /// La souris a quitté les barres et les aperçus : le prochain survol relira Mission Control. Pas pendant un menu,
    /// un geste ou un tirage, que la souris peut mener hors de la barre sans finir le survol (qui y reviendrait sans
    /// relire Mission Control).
    func oublierSurvolSousMissionControl() {
        guard survolSousMissionControl, !menuOuvert, !gesteEnCours, !tirageEnCours, !sourisSurBarreOuApercus()
        else {
            return
        }
        changerSurvolSousMissionControl(false)
    }

    private func changerSurvolSousMissionControl(_ sous: Bool) {
        guard sous != survolSousMissionControl else { return }
        survolSousMissionControl = sous
        noter(.survol, sous ? "survol sous Mission Control : la barre garde sa taille" : "survol sans Mission Control")
        // La loupe suit l'autorisation (`loupeAutorisee`) dès le premier mouvement de la souris. Sous Mission Control,
        // aucune pastille de loupe ; après, celle du bureau affiché (bureaux lus une fois pour toutes les barres).
        let lus = sous ? nil : dependances.espaces.lire()
        for (identifiant, barre) in barres where barre.visible {
            let affiche = survol?.ecran == identifiant ? survol?.vu
                : lus.map { bureauAffiche(identifiant, actif: $0.pour(identifiant)?.actif ?? 0) }
            poserLoupe(barre, affiche: affiche)
        }
    }
}
