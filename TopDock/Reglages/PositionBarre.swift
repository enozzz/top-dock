import CoreGraphics

/// Où se place la barre quand sa place est plus large qu'elle : un point de l'écran (`cible`) et le point de la
/// barre qui s'y aligne (`reference`, `alignement`). Le point choisi ne bouge pas : la barre grandit autour de lui,
/// sans jamais sortir de sa place (`ParametresMiseEnPage.positionner`).
///
/// Décodage tolérant, comme `Reglages` : une valeur illisible prend sa valeur par défaut.
struct PositionBarre: Codable, Equatable, Sendable {
    /// Point de l'écran.
    enum Cible: String, Codable, CaseIterable, Sendable {
        /// Centrée sur l'écran, poussée par les limites (`PlaceBarre.centre`).
        case automatique
        /// Bords et milieu de la place de la barre.
        case placeGauche, placeCentre, placeDroite
        case centreEcran
        /// Une abscisse choisie (`valeur`, `unite`, `depuis`).
        case manuelle

        /// Un bord de la place.
        var bordDeLaPlace: Bool {
            self == .placeGauche || self == .placeDroite
        }
    }

    /// Partie de la barre qui s'aligne sur la cible.
    enum Reference: String, Codable, CaseIterable, Sendable {
        case tout
        /// Les bureaux de cet écran, sans l'étagère ni les bureaux des autres écrans.
        case bureaux
        case bureauCourant
        case iconesCourantes
        case etagere
    }

    /// Point de cette partie : son bord gauche, son milieu ou son bord droit.
    enum Alignement: String, Codable, CaseIterable, Sendable {
        case gauche, centre, droite

        var fraction: CGFloat {
            switch self {
            case .gauche: 0
            case .centre: 0.5
            case .droite: 1
            }
        }
    }

    /// `valeur` : absolue, en points, ou relative, en fraction de la largeur de l'écran.
    enum Unite: String, Codable, CaseIterable, Sendable {
        case points, pourcentage
    }

    /// Point de l'écran d'où se compte une position choisie. Depuis le centre, `valeur` peut être négative : à gauche
    /// du centre.
    enum Origine: String, Codable, CaseIterable, Sendable {
        case gauche, centre, droite
    }

    var cible = Cible.automatique
    var reference = Reference.tout
    var alignement = Alignement.centre
    /// Abscisse d'une cible manuelle, depuis `depuis`.
    var valeur: CGFloat = 800
    var unite = Unite.points
    var depuis = Origine.gauche

    /// Assez pour le plus large des écrans : une barre lâchée au bout d'un écran de 5120 points y reste.
    static let bornesPoints: ClosedRange<CGFloat> = 0 ... 10000
    static let bornesPourcentage: ClosedRange<CGFloat> = 0 ... 1

    init(
        cible: Cible = .automatique,
        reference: Reference = .tout,
        alignement: Alignement = .centre,
        valeur: CGFloat = 800,
        unite: Unite = .points,
        depuis: Origine = .gauche
    ) {
        self.cible = cible
        self.reference = reference
        self.alignement = alignement
        self.valeur = valeur
        self.unite = unite
        self.depuis = depuis
    }

    private enum CodingKeys: String, CodingKey {
        case cible, reference, alignement, valeur, unite, depuis
    }

    init(from decoder: Decoder) throws {
        let conteneur = try decoder.container(keyedBy: CodingKeys.self)
        func lire<T: Decodable>(_ cle: CodingKeys, _ defaut: T) -> T {
            (try? conteneur.decodeIfPresent(T.self, forKey: cle)) ?? defaut
        }
        let defaut = PositionBarre()
        cible = lire(.cible, defaut.cible)
        reference = lire(.reference, defaut.reference)
        alignement = lire(.alignement, defaut.alignement)
        valeur = lire(.valeur, defaut.valeur)
        unite = lire(.unite, defaut.unite)
        depuis = lire(.depuis, defaut.depuis)
    }

    var bornesValeur: ClosedRange<CGFloat> {
        // Depuis le centre, la moitié de l'écran de chaque côté.
        let plafond = (unite == .points ? Self.bornesPoints : Self.bornesPourcentage).upperBound
        return depuis == .centre ? -plafond / 2 ... plafond / 2 : 0 ... plafond
    }

    /// La même position vers une autre cible. Vers un repère de la place, le point aligné en prend le côté : un bord
    /// de la barre sur un bord de la place.
    func dirigee(vers cible: Cible) -> PositionBarre {
        var position = self
        position.cible = cible
        switch cible {
        case .placeGauche: position.alignement = .gauche
        case .placeCentre: position.alignement = .centre
        case .placeDroite: position.alignement = .droite
        case .automatique, .centreEcran, .manuelle: break
        }
        return position
    }

    /// Abscisse d'une position choisie sur un écran de cette largeur.
    private func abscisseManuelle(largeur: CGFloat) -> CGFloat {
        let distance = unite == .points ? valeur : largeur * valeur
        return switch depuis {
        case .gauche: distance
        case .centre: largeur / 2 + distance
        case .droite: largeur - distance
        }
    }

    /// La même position choisie, comptée autrement, au même endroit sur un écran de cette largeur.
    func recomptee(unite: Unite? = nil, depuis: Origine? = nil, largeur: CGFloat) -> PositionBarre {
        let x = abscisseManuelle(largeur: largeur)
        var position = self
        position.unite = unite ?? self.unite
        position.depuis = depuis ?? self.depuis
        let distance = switch position.depuis {
        case .gauche: x
        case .centre: x - largeur / 2
        case .droite: largeur - x
        }
        position.valeur = position.unite == .points
            ? distance.rounded()
            : (distance / max(largeur, 1) * 100).rounded() / 100
        return position.bornee()
    }

    /// La même position, sa valeur ramenée dans ses bornes.
    func bornee() -> PositionBarre {
        var position = self
        position.valeur = Reglages.borner(
            valeur,
            bornesValeur,
            min(max(0, bornesValeur.lowerBound), bornesValeur.upperBound)
        )
        return position
    }

    /// Point de la barre que retient une barre déplacée à la main : celui de cette position ; depuis la position
    /// automatique, le milieu de toute la barre (sa référence et son alignement n'y comptaient pas).
    var pourDeplacement: PositionBarre {
        guard cible == .automatique else { return self }
        var position = self
        position.reference = .tout
        position.alignement = .centre
        return position
    }

    /// La position choisie qui met le point aligné à l'abscisse `x` (depuis le bord gauche d'un écran de cette
    /// largeur), comptée dans la même unité et depuis la même origine. Sans arrondi : la barre revient au point
    /// près là où on l'a lâchée.
    func manuelle(a x: CGFloat, largeurEcran largeur: CGFloat) -> PositionBarre {
        var position = self
        position.cible = .manuelle
        let distance = switch depuis {
        case .gauche: x
        case .centre: x - largeur / 2
        case .droite: largeur - x
        }
        position.valeur = unite == .points ? distance : distance / max(largeur, 1)
        return position.bornee()
    }

    /// Abscisse de la cible depuis le bord gauche de l'écran ; `nil` : le calcul automatique.
    func abscisse(place: PlaceBarre, marge: CGFloat) -> CGFloat? {
        let (gauche, droite) = (place.bordGauche(marge: marge), place.bordDroit(marge: marge))
        switch cible {
        case .automatique: return nil
        case .placeGauche: return gauche
        case .placeCentre: return (gauche + droite) / 2
        case .placeDroite: return droite
        case .centreEcran: return place.largeurEcran / 2
        case .manuelle: return abscisseManuelle(largeur: place.largeurEcran)
        }
    }
}
