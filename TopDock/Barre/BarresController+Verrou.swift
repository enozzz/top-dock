import AppKit

// MARK: - Verrou après une action

/// Après un clic ou un dépôt, la souris restée sur la barre : seul l'élément de l'action est ignoré
/// (`VerrouAction`), le reste de la barre réagit dès que la souris bouge vers lui.
extension BarresController {
    /// Pastille et logo sous la souris, relevés au moment de l'action.
    func verrouSousLaSouris() -> VerrouAction {
        let souris = dependances.ecrans.souris
        let sous = barres.first { $0.value.visible && Self.contient($0.value.panel.frame, souris) }
        guard let identifiant = sous?.key, let barre = sous?.value else {
            return VerrouAction(souris: souris)
        }
        let vue = barre.panel.vue
        let point = vue.convert(barre.panel.convertPoint(fromScreen: souris), from: nil)
        let index = vue.pastille(a: point)
        return VerrouAction(
            souris: souris,
            ecran: identifiant,
            bureau: index.flatMap { barre.contenus[safe: $0]?.bureau },
            logo: index.flatMap { vue.fenetre(a: point, pastille: $0) }
        )
    }

    /// Vrai si l'entrée sur cette pastille est encore refusée après une action. Une autre pastille
    /// atteinte en bougeant lève le verrou : le survol reprend comme si la souris était sortie.
    func entreeVerrouillee(identifiant: String, bureau: UInt64) -> Bool {
        guard ignorerJusquaSortie else { return false }
        guard let verrou = verrouAction,
              verrou.pastilleLibre(ecran: identifiant, bureau: bureau, souris: dependances.ecrans.souris)
        else {
            return true
        }
        ignorerJusquaSortie = false
        return false
    }

    /// Vrai si les aperçus de ce logo sont encore refusés après une action : seulement le logo de
    /// l'action, tant que la souris ne l'a pas quitté en bougeant.
    func apercusVerrouilles(fenetre id: CGWindowID?) -> Bool {
        guard ignorerJusquaSortie else { return false }
        guard var verrou = verrouAction else { return true }
        let libre = verrou.logoLibre(id, souris: dependances.ecrans.souris)
        verrouAction = verrou
        return !libre
    }
}
