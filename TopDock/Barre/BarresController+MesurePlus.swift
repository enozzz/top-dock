import AppKit

// MARK: - Mesure de l'apparition du « + »

/// Branchement de `MesureApparitionPlus` : relevé commencé juste avant une disposition qui ajoute le
/// « + » (seul ou avec l'extension des logos), images lues sur la barre de cet écran.
extension BarresController {
    /// Avant d'appliquer `etendue` à la barre `identifiant` : si elle fait apparaître le « + » et que la
    /// mesure est active, l'image 0 est relevée et l'horloge des images part.
    func commencerMesurePlus(_ etendue: DispositionBarre, identifiant: String) {
        guard mesurePlus.active, etendue.boutonAjout != nil, let barre = barres[identifiant], barre.visible,
              let avant = barre.disposition, avant.boutonAjout == nil
        else {
            return
        }
        // Ce qui suit la pastille que le « + » suit glisse de sa place : seules les pastilles jusqu'à elle comptent.
        let apres = etendue.boutonAjout?.apres
        let jusqua = (apres ?? etendue.pastilles.count - 1) + 1
        let seul = avant.x == etendue.x && avant.pastilles.count == etendue.pastilles.count
            && avant.pastilles.prefix(jusqua).map(\.x) == etendue.pastilles.prefix(jusqua).map(\.x)
            && avant.pastilles.map(\.largeur) == etendue.pastilles.map(\.largeur)
        mesurePlus.commencer(ecran: identifiant, seul: seul, apres: apres, vue: barre.panel.vue) { [weak self] in
            self?.imageMesurePlus(identifiant)
        }
    }

    /// Fenêtre et cadres affichés de la barre `identifiant`, en coordonnées du haut.
    func imageMesurePlus(_ identifiant: String) -> MesureApparitionPlus.Image? {
        guard let barre = barres[identifiant], barre.visible else { return nil }
        let origine = origineHaut(barre)
        return MesureApparitionPlus.Image(
            fenetre: CGRect(origin: origine, size: barre.panel.frame.size),
            cadres: barre.panel.vue.cadresAffiches().decales(de: origine)
        )
    }
}
