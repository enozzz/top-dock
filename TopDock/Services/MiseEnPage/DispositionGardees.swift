import CoreGraphics

// MARK: - Logos ajoutés sans bouger les autres

extension ParametresMiseEnPage {
    /// `nombre` logos ajoutés au bout de la pastille `rang`, sans déplacer ceux qu'elle montre déjà (la
    /// souris peut être sur l'un d'eux) : même pas que ses logos, la pastille s'élargit vers la droite s'il
    /// le faut et les pastilles suivantes s'écartent d'autant. `nil` si elle montre un « +n » ou des cibles
    /// (ses logos sont redisposés autrement), s'il n'y a rien à ajouter ou si la barre dépasserait `finZone`
    /// (l'encoche, depuis le bord de l'écran). Pur.
    func ajouterLogos(
        _ nombre: Int,
        a rang: Int,
        dans disposition: DispositionBarre,
        finZone: CGFloat = .infinity
    ) -> DispositionBarre? {
        guard nombre > 0, disposition.pastilles.indices.contains(rang) else { return nil }
        var pastille = disposition.pastilles[rang]
        guard pastille.logos.reste == 0, pastille.cibles == nil else { return nil }
        let pas = pastille.logos.positions.count > 1
            ? pastille.logos.positions[1] - pastille.logos.positions[0]
            : tailleLogo + ecartLogos
        let depart = pastille.logos.positions.last.map { $0 + pas } ?? pour(pastille).debutLogos
        let ajoutees = (0 ..< nombre).map { depart + CGFloat($0) * pas }
        pastille.logos.positions += ajoutees
        let voulue = ((ajoutees.last ?? depart) + tailleLogo + Self.finPastille).rounded(.up)
        let ecart = max(0, voulue - pastille.largeur)
        guard disposition.x + disposition.largeur + ecart <= finZone else { return nil }
        pastille.largeur += ecart
        var elargie = disposition
        elargie.pastilles[rang] = pastille
        for suivante in elargie.pastilles.indices where suivante > rang {
            elargie.pastilles[suivante].x += ecart
        }
        elargie.largeur += ecart
        if var bouton = elargie.boutonAjout, bouton.apres >= rang {
            bouton.x += ecart
            bouton.debutZone += ecart
            elargie.boutonAjout = bouton
        }
        return elargie
    }
}
