import AppKit

// MARK: - Passage sous la barre

extension BarresController {
    /// Appui dans le passage entre une barre et ses aperçus ouverts (`Apercus.passage`), laissé passer à ce qui
    /// est dessous (une fenêtre saisie par son bord haut, un bouton d'une barre d'outils) : l'interface de Top Dock
    /// se referme aussitôt, aperçus et loupe, et l'écran reste sur le bureau affiché, celui où l'appui agit (comme
    /// un clic sur sa pastille, mais sans donner le focus : l'appui le donne à ce qu'il touche).
    func traverser(_ point: CGPoint) {
        guard let apercus, apercus.ouvert, let passage = apercus.passage, FiltreClics.contient(passage.cadre, point)
        else {
            return
        }
        noterClicAvantFermetures()
        let ecran = passage.ecran
        var texte = "appui sous la barre de \(ecran) en x \(Int(point.x)) y \(Int(point.y)) : laissé passer"
        if let survol {
            verificationSortie?.cancel()
            verificationSortie = nil
            if survol.bascule {
                retenir(survol.vu, ecran: survol.ecran)
                texte += ", bureau \(survol.vu) de \(survol.ecran) gardé"
            }
            self.survol = nil
        }
        noter(.clic, texte + ", aperçus et loupe refermés")
        oublierPastilleSurvolee()
        fermerApercus()
        for (identifiant, barre) in barres where barre.panel.vue.loupeActive || barre.loupeOuverte {
            refermerLoupe(identifiant)
        }
        colorer()
        dependances.miseEnPage.prendreBorneIcones()
        rafraichir()
        finSurvol?()
    }
}
