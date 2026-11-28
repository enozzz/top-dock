import CoreGraphics

/// Un côté de la barre de menus.
enum CoteBarre: String, Codable, Equatable, Sendable {
    case gauche, droite
}

/// Ce qu'un côté autorisé à être recouvert peut céder à la barre.
struct DemandeRecouvrement: Equatable, Sendable {
    /// Largeur de la barre (bords intérieurs compris) pour ce qui passe avant ce côté dans l'ordre
    /// d'importance : le côté n'est recouvert que pour cela.
    var voulue: CGFloat
    /// Points gardés visibles depuis le bord de l'écran.
    var limite: CGFloat
}

extension PlaceBarre {
    /// Points d'un côté retenus de plus que `stricte` : ce que cette place recouvre.
    func recouvert(_ cote: CoteBarre, par stricte: PlaceBarre) -> CGFloat {
        switch cote {
        case .gauche:
            return max(0, stricte.finMenus - max(finMenus, zone?.lowerBound ?? finMenus))
        case .droite:
            let bord = largeurEcran - debutIcones
            return max(0, min(bord, zone?.upperBound ?? bord) - (largeurEcran - stricte.debutIcones))
        }
    }

    /// Cette place avec le côté `cote` rendu à la place `stricte` (sans recouvrement).
    func degagee(_ cote: CoteBarre?, stricte: PlaceBarre) -> PlaceBarre {
        var place = self
        switch cote {
        case .gauche:
            place.finMenus = stricte.finMenus
        case .droite:
            place.debutIcones = stricte.debutIcones
        case nil:
            break
        }
        return place
    }

    /// Place que cette place (la place stricte) donne à la barre en recouvrant juste ce qu'il faut : le côté
    /// `cedeEnPremier` (le moins important) d'abord, l'autre pour ce qui manque encore. Un côté `nil` n'est
    /// pas recouvert ; un côté dont la mesure n'est pas sûre non plus (`menusMesures`, `iconesMesurees`).
    /// La marge de dernier recours passe avant : ce qui tient avec elle ne recouvre rien. Sinon la place
    /// est calculée pour la marge normale, celle que `disposer` essaie d'abord.
    func recouvrant(
        gauche: DemandeRecouvrement?,
        droite: DemandeRecouvrement?,
        cedeEnPremier: CoteBarre,
        marges: (normale: CGFloat, reduite: CGFloat)
    ) -> PlaceBarre {
        var place = self
        for cote in cedeEnPremier == .gauche ? [CoteBarre.gauche, .droite] : [.droite, .gauche] {
            guard let demande = cote == .gauche ? gauche : droite,
                  place.manque(pour: demande, marge: marges.reduite) > 0
            else {
                continue
            }
            place.ceder(cote, demande: demande, marge: marges.normale)
        }
        return place
    }

    private func manque(pour demande: DemandeRecouvrement, marge: CGFloat) -> CGFloat {
        guard demande.voulue.isFinite else { return 0 }
        return (demande.voulue - (bordDroit(marge: marge) - bordGauche(marge: marge))).rounded(.up)
    }

    private mutating func ceder(_ cote: CoteBarre, demande: DemandeRecouvrement, marge: CGFloat) {
        let manque = manque(pour: demande, marge: marge)
        switch cote {
        case .gauche where menusMesures:
            // Sur un écran à encoche, ce qui est au-delà de la zone de la rangée ne lui sert à rien.
            let utile = zone.map { finMenus + marge - $0.lowerBound } ?? .infinity
            finMenus -= max(0, min(manque, finMenus - demande.limite, utile))
        case .droite where iconesMesurees:
            let utile = zone.map { $0.upperBound - (largeurEcran - debutIcones - marge) } ?? .infinity
            debutIcones -= max(0, min(manque, debutIcones - demande.limite, utile))
        default:
            break
        }
    }
}

/// Ce qu'une largeur de barre doit montrer (`largeurVoulue`).
struct BesoinsBarre: Equatable, Sendable {
    /// Toutes les icônes du bureau affiché, pas seulement sa pastille : compte la pastille la plus longue,
    /// chaque bureau pouvant être affiché, pour que la place ne change pas d'un bureau à l'autre.
    var iconesActif = false
    /// Les autres pastilles, avec leurs icônes.
    var autres = false
    /// Les pastilles ont au moins la largeur de base, comme dans `disposer`.
    var confort = true
    /// Largeur de ce qui s'ajoute après les pastilles (étagère, pastilles des autres écrans).
    var supplement: CGFloat = 0
}

extension ParametresMiseEnPage {
    /// Largeur de barre qui montre `besoins`, bords intérieurs compris.
    func largeurVoulue(logos: [Int], besoins: BesoinsBarre) -> CGFloat {
        // La place posée des bureaux est leur largeur, quels que soient leurs logos.
        if let place = placesParties.bureaux, besoins.iconesActif, besoins.autres, !logos.isEmpty {
            let remplies = largeursRemplies(.bureaux, logos: logos, place: place)
            let ecarts = CGFloat(logos.count - 1) * ecartPastilles
            return 2 * Self.bordInterieur + ecarts + remplies.reduce(0, +) + besoins.supplement
        }
        let largeurs = logos.map(besoins.confort ? largeurConfort : largeurContenu).sorted(by: >)
        let premiere = largeurs.first.map { besoins.iconesActif ? $0 : largeurMinPastille } ?? 0
        let suivantes = besoins.autres ? largeurs.dropFirst() : []
        let pastilles = (largeurs.isEmpty ? 0 : 1) + suivantes.count
        let ecarts = CGFloat(max(0, pastilles - 1)) * ecartPastilles
        return 2 * Self.bordInterieur + ecarts + premiere + suivantes.reduce(0, +) + besoins.supplement
    }
}
