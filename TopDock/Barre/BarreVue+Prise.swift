import AppKit

// MARK: - Prise d'un logo

/// Ce que l'appui, le clic droit, le glisser-déposer et les aperçus prennent sous la souris.
extension BarreVue {
    /// Fenêtre dont le logo est sous `point` (coordonnées de la vue). Sur la hauteur de la barre (bord haut
    /// de l'écran compris), un logo se prend jusqu'à la moitié de l'écart avec ses voisins ; dessous, seul
    /// un logo agrandi par la loupe compte. Clic, clic droit, glisser-déposer et aperçus passent tous ici.
    /// Pendant un glissement de la barre, la pastille est celle vue sous la souris (`zonesAffichees`) : le
    /// point est alors pris dans la pastille telle qu'elle est affichée, pas à sa place d'arrivée (sinon un
    /// appui sur un logo visible tombait à côté de ses logos d'arrivée et prenait la pastille).
    func fenetre(a point: NSPoint, pastille index: Int) -> CGWindowID? {
        guard index < ordre.count, let calques = pastilles[ordre[index]], let couche = contenu.layer else {
            return nil
        }
        let hauteurEntiere = point.y <= hauteurBarre
        // Pendant un glissement : la pastille et ses logos tels qu'ils sont affichés (les logos bougent aussi
        // dans leur pastille : cibles refermées, redisposition, fenêtre fermée, extension).
        guard enGlissement, let fond = calques.fond.presentation(), let rangeeAffichee = rangee.presentation() else {
            return calques.fenetre(a: calques.fond.convert(point, from: couche), hauteurEntiere: hauteurEntiere)
        }
        let local = Self.pointDansPastille(point, rangee: rangeeAffichee.frame, fond: fond.frame)
        return calques.fenetre(a: local, hauteurEntiere: hauteurEntiere, cadre: Self.cadreAffiche)
    }

    /// Cadre affiché d'un calque (sa présentation), sinon celui du modèle.
    nonisolated static func cadreAffiche(_ calque: CALayer) -> CGRect {
        (calque.presentation() ?? calque).frame
    }

    /// Les pastilles glissent vers une nouvelle disposition (les cadres du modèle sont déjà ceux d'arrivée).
    var enGlissement: Bool {
        Date() < finGlissement
    }

    /// Point de la vue dans le repère d'une pastille de cadre `fond` (repère de la rangée), la rangée de
    /// cadre `rangee` (repère de la vue). Pur.
    nonisolated static func pointDansPastille(_ point: CGPoint, rangee: CGRect, fond: CGRect) -> CGPoint {
        CGPoint(x: point.x - rangee.minX - fond.minX, y: point.y - rangee.minY - fond.minY)
    }
}
