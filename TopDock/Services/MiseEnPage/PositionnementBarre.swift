import CoreGraphics

/// Étendues d'une barre pour chaque `PositionBarre.Reference`, depuis son bord gauche.
struct EtenduesBarre: Equatable, Sendable {
    var tout: ClosedRange<CGFloat>
    var bureaux: ClosedRange<CGFloat>?
    var bureauCourant: ClosedRange<CGFloat>?
    var iconesCourantes: ClosedRange<CGFloat>?
    var etagere: ClosedRange<CGFloat>?

    /// L'étendue d'une référence. Absente (pas d'icône sur ce bureau, pas d'étagère, bureau courant hors de la
    /// rangée) : la plus proche qui existe, pour que la barre ne saute pas.
    func etendue(_ reference: PositionBarre.Reference) -> ClosedRange<CGFloat> {
        switch reference {
        case .tout: tout
        case .bureaux: bureaux ?? tout
        case .bureauCourant: bureauCourant ?? bureaux ?? tout
        case .iconesCourantes: iconesCourantes ?? bureauCourant ?? bureaux ?? tout
        case .etagere: etagere ?? tout
        }
    }
}

extension ParametresMiseEnPage {
    /// Étendues de `disposition`. `horsBureaux` : les rangs de l'étagère et des bureaux des autres écrans.
    func etendues(
        _ disposition: DispositionBarre,
        actif: Int?,
        horsBureaux: Set<Int>,
        etagere: Int?
    ) -> EtenduesBarre {
        func etendue(_ pastille: DispositionPastille) -> ClosedRange<CGFloat> {
            pastille.x ... pastille.x + pastille.largeur
        }
        let bureaux = disposition.pastilles.indices.filter { !horsBureaux.contains($0) }
            .map { disposition.pastilles[$0] }
        let courante = actif.flatMap { disposition.pastilles.indices.contains($0) ? disposition.pastilles[$0] : nil }
        var etendues = EtenduesBarre(tout: 0 ... disposition.largeur)
        if let premiere = bureaux.first, let derniere = bureaux.last {
            etendues.bureaux = premiere.x ... derniere.x + derniere.largeur
        }
        etendues.bureauCourant = courante.map(etendue)
        if let courante, let debut = courante.logos.positions.first, let fin = courante.logos.positions.last {
            etendues.iconesCourantes = courante.x + debut ... courante.x + fin + tailleLogo
        }
        if let etagere, disposition.pastilles.indices.contains(etagere) {
            etendues.etagere = etendue(disposition.pastilles[etagere])
        }
        return etendues
    }

    /// La barre `disposition` placée selon `position`, sans sortir de sa place : le point choisi va sur sa cible,
    /// ou aussi près que la place le permet. La cible automatique laisse la barre où le calcul l'a mise. Une
    /// abscisse manuelle (celle qu'un bord tiré retient) peut aller jusqu'à la marge réduite : une barre lâchée
    /// serrée contre les menus y reste quand elle tient de nouveau à la marge normale.
    func positionner(
        _ disposition: DispositionBarre,
        position: PositionBarre,
        etendues: EtenduesBarre,
        place: PlaceBarre
    ) -> DispositionBarre {
        guard let cible = position.abscisse(place: place, marge: disposition.marge), cible.isFinite else {
            return disposition
        }
        let etendue = etendues.etendue(position.reference)
        let point = etendue.lowerBound + (etendue.upperBound - etendue.lowerBound) * position.alignement.fraction
        let marge = position.cible == .manuelle ? min(disposition.marge, margeReduite) : disposition.marge
        let gauche = place.bordGauche(marge: marge)
        let droite = place.bordDroit(marge: marge)
        var placee = disposition
        // Une barre plus large que sa place (bords trop serrés) garde sa place : rien ne peut mieux faire.
        placee.x = max(gauche, min(droite - disposition.largeur, (cible - point).rounded()))
        return placee
    }
}
