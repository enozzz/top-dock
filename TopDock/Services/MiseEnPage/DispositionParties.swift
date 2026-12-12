import CoreGraphics

// MARK: - Place posée des parties

/// Les bords de la barre et les traits entre ses parties se tirent (`BarresController+Endroits`) : la place de chaque
/// partie est posée, et ses pastilles se la partagent.
extension ParametresMiseEnPage {
    /// Ce qu'une pastille peut prendre dans une place posée : de `bas` à `haut`, `repos` quand la place ne dit rien.
    struct LimitesPastille: Equatable {
        let bas: CGFloat
        let repos: CGFloat
        let haut: CGFloat
    }

    /// Limites d'une pastille de `logos` logos de la partie `partie`. Elle se serre jusqu'à la largeur de base (ses
    /// logos se chevauchent, puis « +n ») ou, d'un autre écran, jusqu'à son contenu, et s'élargit jusqu'à la largeur
    /// maximale. « Pastilles vides » coupé (bureaux de l'écran seulement, comme `sansConfort`) : elle part de son
    /// contenu, et une pastille vide garde son numéro.
    func limitesPastille(_ logos: Int, partie: PartieBarre) -> LimitesPastille {
        let confort = partie != .bureaux || pastillesConfort
        let repos = largeurRepos(logos, confort: confort)
        let haut = !confort && logos == 0 ? repos : max(repos, largeurMaxPastille)
        // Celles des autres écrans qu'un survol fait apparaître n'ont que la place de leur contenu
        // (`largeursRevelees`) : elles se serrent jusque-là, une pastille vide jusqu'à son numéro.
        let revelee = partie == .ecrans ? max(minimumVoulu, largeurContenu(logos)) : largeurBase
        return LimitesPastille(bas: min(repos, largeurBase, revelee), repos: repos, haut: haut)
    }

    /// Largeurs des pastilles d'une partie (bureaux de l'écran ou des autres écrans) qui a la place `place`
    /// (pastilles et écarts entre elles, voir `PlacesParties`), ramenée à ce qu'elles peuvent prendre
    /// (`bornesPartie`). Plus large qu'au repos : les plus étroites montent d'abord, à un même niveau, chacune jusqu'à
    /// sa limite. Plus étroite : les plus longues se serrent d'abord, à une même limite. Les points qu'un niveau entier
    /// laisse vont aux premières pastilles de ce niveau : la somme est exacte.
    func largeursRemplies(_ partie: PartieBarre, logos: [Int], place: CGFloat) -> [CGFloat] {
        guard !logos.isEmpty else { return [] }
        let ecarts = CGFloat(logos.count - 1) * ecartPastilles
        let bornes = bornesPartie(partie, logos: logos)
        let somme = (min(max(place, bornes.lowerBound), bornes.upperBound) - ecarts).rounded(.down)
        let limites = logos.map { limitesPastille($0, partie: partie) }
        let haut = limites.map(\.haut).max() ?? largeurMaxPastille
        let largeur: (CGFloat) -> [CGFloat] = limites.reduce(0) { $0 + $1.repos } <= somme
            ? { niveau in limites.map { min($0.haut, max($0.repos, niveau)) } }
            : { niveau in limites.map { min($0.repos, max(niveau, $0.bas)) } }
        let niveau = Self.niveau(de: largeurMinPastille, a: haut) { largeur($0).reduce(0, +) <= somme }
            ?? largeurMinPastille
        var largeurs = largeur(niveau)
        var reste = Int((somme - largeurs.reduce(0, +)).rounded(.down))
        let suivant = largeur(niveau + 1)
        for rang in largeurs.indices where reste > 0 && suivant[rang] > largeurs[rang] {
            largeurs[rang] += 1
            reste -= 1
        }
        return largeurs
    }

    /// Largeurs des pastilles d'une partie qui a la place `place` (écarts compris) : celles d'une place posée
    /// (`largeursRemplies`) jusqu'à ce que la partie peut prendre (`bornesPartie`). Au-delà, ce que l'étagère laisse à
    /// la partie à sa gauche (`ajusterEtagere`) : chaque pastille à sa largeur maximale, puis le reste en parts égales,
    /// sans aucun vide ; une pastille vide garde son numéro quand « Pastilles vides » est coupé (si toutes le sont,
    /// elles se partagent quand même le reste). Les points qu'une part entière laisse vont aux premières : la somme
    /// est exacte.
    func largeursComblees(_ partie: PartieBarre, logos: [Int], place: CGFloat) -> [CGFloat] {
        guard !logos.isEmpty, partie != .etagere, place > bornesPartie(partie, logos: logos).upperBound else {
            return largeursRemplies(partie, logos: logos, place: place)
        }
        var largeurs = logos.map { limitesPastille($0, partie: partie).haut }
        let confort = partie != .bureaux || pastillesConfort
        let ouvertes = logos.indices.filter { confort || logos[$0] > 0 }
        let rangs = ouvertes.isEmpty ? Array(logos.indices) : ouvertes
        let ecarts = CGFloat(logos.count - 1) * ecartPastilles
        let reste = max(0, Int((place - ecarts - largeurs.reduce(0, +)).rounded(.down)))
        for (ordre, rang) in rangs.enumerated() {
            largeurs[rang] += CGFloat(reste / rangs.count + (ordre < reste % rangs.count ? 1 : 0))
        }
        return largeurs
    }

    /// Place qu'une partie peut prendre, écarts entre ses pastilles compris (`limitesPastille`) ; l'étagère (`logos` :
    /// son seul nombre d'apps), de son « +n » seul (ses apps entières si elle ne peut pas passer en « +n ») à ce que
    /// l'on veut.
    func bornesPartie(_ partie: PartieBarre, logos: [Int]) -> ClosedRange<CGFloat> {
        guard partie != .etagere else {
            let entiere = largeurEtagere(logos.first ?? 0)
            let bas = etagerePlusN ? min(entiere, Self.largeurEtagereMin) : entiere
            return bas ... max(bas, PlacesParties.bornes.upperBound)
        }
        let limites = (logos.isEmpty ? [0] : logos).map { limitesPastille($0, partie: partie) }
        let ecarts = CGFloat(limites.count - 1) * ecartPastilles
        return limites.reduce(0) { $0 + $1.bas } + ecarts ... limites.reduce(0) { $0 + $1.haut } + ecarts
    }
}
