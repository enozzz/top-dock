import AppKit

/// Trajets d'une copie de logo (`IconesAligneesPanel`), en repère local : le modèle du calque est déjà à
/// l'arrivée, ces animations additives portent seulement l'écart avec le cadre de départ. Clés uniques :
/// elles s'ajoutent à celles en cours, l'état affiché reste continu.
@MainActor
enum TrajetIcone {
    /// Durée d'un trajet : toutes les copies partent et arrivent ensemble.
    static let duree: CFTimeInterval = 0.4
    /// Fin d'un retour : la copie se dissout sur le vrai logo, déjà remontré dessous.
    static let dissolution: CFTimeInterval = 0.2
    /// Ombre d'une copie posée : elle la détache de la capture ; le logo de la barre n'en a pas.
    static let ombre: Float = 0.35
    /// Début de la clé des animations d'un trajet (une clé par animation : elles s'additionnent).
    static let prefixe = "trajet"
    /// Courbe des trajets : les copies restent groupées au départ et se posent sans s'attarder.
    private static let courbe = CAMediaTimingFunction(controlPoints: 0.3, 0.1, 0.15, 1)

    /// Aller : de `depart` au modèle `fin`, en ligne droite, la taille qui suit.
    static func aller(_ calque: CALayer, de depart: CGRect, vers fin: CGRect) {
        animer(calque, de: depart, vers: fin, duree: duree)
        fondreOmbre(calque, vers: ombre, duree: duree)
    }

    /// Retour : de la miniature vers la pastille, le même chemin à l'envers. Même durée que l'aller : un retour
    /// qui suit de près un aller interrompu ne dépasse pas le logo et ne finit pas avant lui.
    static func retour(_ calque: CALayer, de depart: CGRect, vers fin: CGRect) {
        animer(calque, de: depart, vers: fin, duree: duree)
        fondreOmbre(calque, vers: 0, duree: duree)
    }

    /// L'ombre apparaît ou s'efface avec le trajet.
    private static func fondreOmbre(_ calque: CALayer, vers fin: Float, duree: CFTimeInterval) {
        let depart = (calque.presentation() ?? calque).shadowOpacity
        calque.shadowOpacity = fin
        let fondu = CABasicAnimation(keyPath: "shadowOpacity")
        fondu.fromValue = depart
        fondu.toValue = fin
        fondu.duration = duree
        calque.add(fondu, forKey: "ombre")
    }

    /// Fondu vers `fin`, depuis `depart` ou ce qui est affiché.
    static func fondu(_ calque: CALayer, de depart: Float? = nil, vers fin: Float, duree: CFTimeInterval = 0.15) {
        let depart = depart ?? (calque.presentation() ?? calque).opacity
        calque.opacity = fin
        let fondu = CABasicAnimation(keyPath: "opacity")
        fondu.fromValue = depart
        fondu.toValue = fin
        fondu.duration = duree
        calque.add(fondu, forKey: "fondu")
    }

    /// L'écart entre `depart` et le modèle `fin` revient à zéro en ligne droite. Toutes les copies d'un même
    /// mouvement ont la même durée et le même début : la rangée s'étire ou se resserre d'un seul tenant.
    private static func animer(_ calque: CALayer, de depart: CGRect, vers fin: CGRect, duree: CFTimeInterval) {
        let position = CABasicAnimation(keyPath: "position")
        position.fromValue = NSValue(point: CGPoint(x: depart.midX - fin.midX, y: depart.midY - fin.midY))
        position.toValue = NSValue(point: .zero)
        let taille = CABasicAnimation(keyPath: "bounds.size")
        taille.fromValue = NSValue(size: NSSize(width: depart.width - fin.width, height: depart.height - fin.height))
        taille.toValue = NSValue(size: .zero)
        for animation in [position, taille] {
            animation.isAdditive = true
            animation.duration = duree
            animation.timingFunction = courbe
            calque.add(animation, forKey: "\(prefixe).\(UUID().uuidString)")
        }
    }
}
