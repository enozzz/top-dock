import AppKit

// MARK: - Largeurs estimées des menus

extension MiseEnPage {
    /// Largeur des menus d'après leurs titres, comme macOS les dessine (police de la barre de menus,
    /// nom de l'app en gras), un peu large plutôt qu'étroite : 15 à 30 pt de plus que la vraie.
    static func largeurEstimee(_ titres: [String]) -> CGFloat {
        let normale = NSFont.menuBarFont(ofSize: 0)
        let grasse = NSFont.boldSystemFont(ofSize: normale.pointSize)
        // Marge avant le logo Apple, puis le logo (le premier titre, « Apple »).
        var largeur: CGFloat = 10 + 34
        for (rang, titre) in titres.enumerated().dropFirst() {
            let police = rang == 1 ? grasse : normale
            largeur += (titre as NSString).size(withAttributes: [.font: police]).width + 22
        }
        return largeur.rounded(.up)
    }

    /// Une largeur de menus estimée qui atteint l'encoche la saute, comme les menus eux-mêmes.
    static func apresEncoche(_ largeur: CGFloat, encoche: Encoche?) -> CGFloat {
        guard let encoche, largeur > encoche.debut else { return largeur }
        return largeur + encoche.largeur
    }

    static func largeurNom(_ nom: String) -> CGFloat {
        let largeur = (nom as NSString).size(withAttributes: [.font: NSFont.boldSystemFont(ofSize: 13)]).width
        return (largeur + 55).rounded(.up)
    }
}
