import CoreGraphics

/// Effet loupe façon Dock : ses réglages (les logos grossissent selon leur distance à la souris, jusqu'à
/// `agrandissementMax` pour le logo pointé, sur un rayon de deux à trois logos) et la place qu'elle prend sous la
/// barre de menus. Ce que devient la rangée sous elle : `VagueLoupe`.
struct Loupe: Equatable, Sendable {
    var agrandissementMax: CGFloat = 2
    /// Rayon d'influence, en nombre de logos.
    var rayonLogos: CGFloat = 2.5
    /// La loupe suit la souris sur toutes les pastilles (réglage « Logos des autres bureaux actifs »),
    /// pas seulement celle du bureau affiché.
    var surToutes = false

    /// Écart entre le bas d'un logo agrandi et la bulle du titre.
    static let ecartBulle: CGFloat = 4
    /// Hauteur de la bulle du titre.
    static let hauteurBulle: CGFloat = 18
    /// Marge sous la bulle, dans la fenêtre agrandie.
    static let margeSousBulle: CGFloat = 4

    /// Décalage qui garde `rangee` dans `bornes` si elle y tient, ou qui lui fait couvrir `bornes`
    /// si elle est plus large ; nul si c'est déjà le cas. Continu : pas de saut quand la souris bouge.
    static func garder(_ rangee: ClosedRange<CGFloat>, dans bornes: ClosedRange<CGFloat>) -> CGFloat {
        let versLaGauche = bornes.upperBound - rangee.upperBound
        let versLaDroite = bornes.lowerBound - rangee.lowerBound
        return min(max(0, min(versLaGauche, versLaDroite)), max(versLaGauche, versLaDroite))
    }

    /// Place à ajouter sous la barre de menus pour la pastille étendue par la loupe (ses logos agrandis
    /// et le verre autour d'elle), puis la bulle du titre.
    /// Reprend le placement vertical de `BarreVue.appliquer` (`ParametresMiseEnPage.verticale`, au pixel près sur un
    /// écran de densité `echelle`), logos centrés dans leur pastille, qui descend de leur agrandissement
    /// (`VagueLoupe.descenteMax`).
    /// `avecBulle` faux : sans la place de la bulle (masquée tant que le panneau des aperçus est ouvert).
    static func hauteurSousBarre(
        parametres: ParametresMiseEnPage,
        agrandissement: CGFloat,
        hauteurBarre: CGFloat,
        echelle: CGFloat,
        avecBulle: Bool = true
    ) -> CGFloat {
        let bas = basPastilleEtendue(
            parametres: parametres,
            agrandissement: agrandissement,
            hauteurBarre: hauteurBarre,
            echelle: echelle
        ) + (avecBulle ? ecartBulle + hauteurBulle + margeSousBulle : ParametresMiseEnPage.bordInterieur)
        return max(0, (bas - hauteurBarre).rounded(.up))
    }

    /// Bas de la pastille sous la souris, étendue par la loupe, depuis le haut de la barre de menus.
    static func basPastilleEtendue(
        parametres: ParametresMiseEnPage,
        agrandissement: CGFloat,
        hauteurBarre: CGFloat,
        echelle: CGFloat
    ) -> CGFloat {
        parametres.verticale(hauteurBarre: hauteurBarre, echelle: echelle).hautPastilles
            + parametres.hauteurPastille + parametres.tailleLogo * max(0, agrandissement - 1)
    }
}
