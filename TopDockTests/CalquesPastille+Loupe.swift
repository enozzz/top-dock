import CoreGraphics
@testable import TopDock

extension CalquesPastille {
    /// La vague d'une loupe sur cette seule pastille, souris à `pointeur` (abscisse dans la pastille) ;
    /// `nil` : retour au repos. Renvoie la fenêtre pointée et son cadre agrandi (tests).
    @discardableResult
    func loupe(_ loupe: Loupe?, pointeur: CGFloat) -> (Fenetre, CGRect)? {
        guard let loupe else {
            etendre(nil, anime: true)
            return nil
        }
        let lue = vague(active: true)
        let vague = VagueLoupe(loupe: loupe, taille: tailleLogo, ecart: ecartLogos, haut: hautLogos)
        etendre(vague.etendre([lue], pointeur: lue.debut + pointeur, sous: 0).first, anime: false)
        return pointee(pointeur)
    }
}
