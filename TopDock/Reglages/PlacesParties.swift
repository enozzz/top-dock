import CoreGraphics

/// Une partie de la barre, entre deux traits : les bureaux de l'écran, ceux des autres écrans (bureaux unifiés), ou
/// l'étagère des apps sans fenêtre.
enum PartieBarre: String, Codable, CaseIterable, Sendable {
    case bureaux
    case ecrans
    case etagere

    /// Partie d'une pastille.
    init(_ contenu: ContenuPastille) {
        self = contenu.etagere ? .etagere : contenu.ecranAutre != nil ? .ecrans : .bureaux
    }
}

/// Place d'une partie dans la barre au repos, et ce qu'elle peut prendre (`ParametresMiseEnPage.bornesPartie`) : ce
/// que le tirage d'un trait et les Préférences en savent.
struct EtatPartie: Equatable, Sendable {
    let place: CGFloat
    let bornes: ClosedRange<CGFloat>
}

/// Trait entre deux parties voisines, de gauche à droite.
struct TraitParties: Hashable, Sendable {
    let gauche: PartieBarre
    let droite: PartieBarre
}

/// Place de chaque partie de la barre, en points : la largeur de ses pastilles et des écarts entre elles, sans le
/// trait qui la sépare de sa voisine. Posée en tirant ce trait, comme une colonne de tableur, ou le bord de la barre
/// de son côté (`BarresController+Parties`), ou dans les Préférences ; `nil` : la place de ses icônes, comme avant tout
/// tirage.
///
/// Décodage tolérant, comme `Reglages` : une valeur illisible redevient automatique.
struct PlacesParties: Codable, Equatable, Sendable {
    var bureaux: CGFloat?
    var ecrans: CGFloat?
    var etagere: CGFloat?

    /// Bornes proposées dans les Préférences, quand la barre ne dit pas mieux.
    static let bornes: ClosedRange<CGFloat> = 20 ... 2000

    init(bureaux: CGFloat? = nil, ecrans: CGFloat? = nil, etagere: CGFloat? = nil) {
        self.bureaux = bureaux
        self.ecrans = ecrans
        self.etagere = etagere
    }

    private enum CodingKeys: String, CodingKey {
        case bureaux, ecrans, etagere
    }

    init(from decoder: Decoder) throws {
        let conteneur = try decoder.container(keyedBy: CodingKeys.self)
        func lire(_ cle: CodingKeys) -> CGFloat? {
            try? conteneur.decodeIfPresent(CGFloat.self, forKey: cle)
        }
        self.init(bureaux: lire(.bureaux), ecrans: lire(.ecrans), etagere: lire(.etagere))
    }

    subscript(partie: PartieBarre) -> CGFloat? {
        get {
            switch partie {
            case .bureaux: bureaux
            case .ecrans: ecrans
            case .etagere: etagere
            }
        }
        set {
            switch partie {
            case .bureaux: bureaux = newValue
            case .ecrans: ecrans = newValue
            case .etagere: etagere = newValue
            }
        }
    }

    /// Rien de posé : chaque partie a la place de ses icônes.
    var vides: Bool {
        self == PlacesParties()
    }

    /// Les mêmes places, en points entiers dans leurs bornes ; une valeur illisible redevient automatique.
    func bornees() -> PlacesParties {
        var bornees = PlacesParties()
        for partie in PartieBarre.allCases {
            bornees[partie] = self[partie].flatMap { valeur in
                valeur.isFinite ? min(max(valeur, Self.bornes.lowerBound), Self.bornes.upperBound).rounded() : nil
            }
        }
        return bornees
    }
}
