import CoreGraphics

// MARK: - Loupe des bureaux côte à côte

/// Bureaux côte à côte grossis, comme la loupe de la barre sur les aperçus mêmes : la case d'un bureau grossit
/// autour de son haut, ses fenêtres avec elle, et les autres s'écartent sans rétrécir. La rangée s'élargit
/// d'autant, la moitié de chaque côté (`decalage`) : la case grossie seule reste centrée là où elle était, sous sa
/// pastille, et ce qui est au-delà des cases qui changent ne bouge pas quand le grossissement passe de l'une à
/// l'autre. La case descend sous le bas du panneau (l'encoche). Logique pure.
struct LoupeCases: Equatable {
    /// Grossissement de chaque bureau grossi (au-dessus de 1).
    var facteurs: [UInt64: CGFloat] = [:]

    static let aucune = LoupeCases()

    /// Rangée grossie, et le décalage de son bord gauche pour que la case grossie reste où elle était.
    struct Rangee: Equatable {
        var rangee: DispositionApercus
        var decalage: CGFloat
    }

    /// La rangée entière `rangee` (cellules depuis son bord gauche) avec les cases grossies. Sans case grossie,
    /// elle-même.
    func appliquer(_ rangee: DispositionApercus) -> Rangee {
        let cases = rangee.groupesInclus.compactMap { inclus -> Echelle? in
            guard let bureau = inclus.bureau, let facteur = facteurs[bureau], facteur > 1, inclus.cadre.width > 0
            else {
                return nil
            }
            return Echelle(cadre: inclus.cadre, rangs: Set(inclus.rangs), facteur: facteur)
        }
        guard !cases.isEmpty else { return Rangee(rangee: rangee, decalage: 0) }
        let total = cases.reduce(0) { $0 + $1.surplus }
        // Ce qui est à droite d'une case grossie glisse de son surplus.
        func glissement(_ x: CGFloat) -> CGFloat {
            cases.reduce(0) { somme, echelle in echelle.cadre.maxX <= x ? somme + echelle.surplus : somme }
        }
        // Ce qui est dans une case grossie (son centre, ou son rang : une fenêtre de la case) grossit avec elle.
        func transformation(_ cadre: CGRect, rang: Int? = nil) -> (CGRect) -> CGRect {
            let centre = CGPoint(x: cadre.midX, y: cadre.midY)
            let dans = cases.first { echelle in rang.map { echelle.rangs.contains($0) } ?? false }
                ?? cases.first { $0.cadre.contains(centre) }
            guard let dans else {
                let dx = glissement(centre.x)
                return { $0.offsetBy(dx: dx, dy: 0) }
            }
            let dx = glissement(dans.cadre.minX)
            return { dans.appliquer($0).offsetBy(dx: dx, dy: 0) }
        }
        var resultat = rangee
        resultat.panneau.size.width += total
        resultat.cellules = rangee.cellules.enumerated().map { transformation($1, rang: $0)($1) }
        resultat.images = rangee.images.enumerated().map { transformation($1, rang: $0)($1) }
        resultat.plus = rangee.plus.map { transformation($0)($0) }
        resultat.separateursEcrans = rangee.separateursEcrans.map { transformation($0)($0) }
        resultat.groupesInclus = rangee.groupesInclus.map { inclus in
            var inclus = inclus
            let ancien = inclus.cadre
            let transformer = transformation(ancien)
            inclus.cadre = transformer(ancien)
            var nom = transformer(inclus.place)
            // Le nom sous la case la suit sans grossir : même écart, même hauteur de texte.
            if inclus.place.minY >= ancien.maxY {
                nom.origin.y = inclus.cadre.maxY + inclus.place.minY - ancien.maxY
                nom.size.height = inclus.place.height
            }
            inclus.place = nom
            return inclus
        }
        return Rangee(rangee: resultat, decalage: -total / 2)
    }

    /// Profondeur de l'encoche sous le panneau pour un grossissement `facteur` des cases de `rangee` : la plus
    /// haute case grossie y descend toute.
    static func profondeur(_ rangee: DispositionApercus, facteur: CGFloat) -> CGFloat {
        let hauteur = rangee.groupesInclus.filter { $0.bureau != nil }.map(\.cadre.height).max() ?? 0
        return max(0, (facteur - 1) * hauteur).rounded(.up)
    }

    /// `facteur` borné pour que la plus grande case de `rangee` grossie tienne dans `visible` (coordonnées
    /// d'AppKit), à `bord` de ses bords : en largeur, et en hauteur sous le haut du panneau `haut`, l'encoche
    /// comprise. `nil` s'il ne reste rien à grossir.
    static func borne(
        _ facteur: CGFloat,
        rangee: DispositionApercus,
        haut: CGFloat,
        visible: CGRect,
        bord: CGFloat
    ) -> CGFloat? {
        let cases = rangee.groupesInclus.filter { $0.bureau != nil }.map(\.cadre)
        let hauteur = cases.map(\.height).max() ?? 0
        let largeur = cases.map(\.width).max() ?? 0
        var borne = facteur
        if hauteur > 0 {
            let dessous = haut - rangee.panneau.height - visible.minY - bord
            borne = min(borne, 1 + max(0, dessous) / hauteur)
        }
        if largeur > 0 {
            borne = min(borne, max(1, (visible.width - 2 * bord) / largeur))
        }
        return borne > 1.0001 ? borne : nil
    }

    /// Un pas du grossissement vers `vise` (le bureau dont la case doit grossir de `facteur`, `nil` : aucun), en
    /// `fraction` de la course entière (1 : tout de suite, même vers aucune case grossie). La course va du plus
    /// grand grossissement, voulu ou en cours, à la taille d'origine ; les autres cases reviennent à leur taille au
    /// même rythme.
    func avancee(vers vise: UInt64?, facteur: CGFloat, fraction: CGFloat) -> LoupeCases {
        guard fraction < 1 else {
            return LoupeCases(facteurs: vise.map { facteur > 1 ? [$0: facteur] : [:] } ?? [:])
        }
        let course = max(facteur, facteurs.values.max() ?? 1) - 1
        let pas = max(0, fraction) * max(0, course)
        var suivante = LoupeCases()
        var bureaux = Set(facteurs.keys)
        if let vise, facteur > 1 {
            bureaux.insert(vise)
        }
        for bureau in bureaux {
            let actuel = facteurs[bureau] ?? 1
            let cible = bureau == vise ? facteur : 1
            let nouveau = actuel < cible ? min(cible, actuel + pas) : max(cible, actuel - pas)
            if nouveau > 1.0001 {
                suivante.facteurs[bureau] = nouveau
            }
        }
        return suivante
    }

    /// Une image du grossissement vers `vise`, amortie comme le suivi de la rangée (`SuiviRangee.amorti`, même
    /// constante) : une case grossie qui fait glisser la rangée pour entrer entière arrive avec elle. Les autres cases
    /// reviennent à leur taille au même rythme ; à moins de `ecartArrivee` du but, chacune y est.
    func amortie(vers vise: UInt64?, facteur: CGFloat, duree: CFTimeInterval) -> LoupeCases {
        let part = CGFloat(1 - exp(-max(0, duree) / SuiviRangee.constante))
        var suivante = LoupeCases()
        var bureaux = Set(facteurs.keys)
        if let vise, facteur > 1 {
            bureaux.insert(vise)
        }
        for bureau in bureaux {
            let actuel = facteurs[bureau] ?? 1
            let cible = bureau == vise ? max(1, facteur) : 1
            let prochain = actuel + (cible - actuel) * part
            let nouveau = abs(cible - prochain) < Self.ecartArrivee ? cible : prochain
            if nouveau > 1.0001 {
                suivante.facteurs[bureau] = nouveau
            }
        }
        return suivante
    }

    /// Écart de grossissement sous lequel une case est arrivée : moins d'un point sur une case de 400 points.
    static let ecartArrivee: CGFloat = 0.002

    /// La case de `vise` a son grossissement `facteur` et les autres le leur, d'origine : plus rien ne bouge.
    func arrivee(vise: UInt64?, facteur: CGFloat) -> Bool {
        let attendus: [UInt64: CGFloat] = if let vise, facteur > 1 {
            [vise: facteur]
        } else {
            [:]
        }
        return facteurs.count == attendus.count && attendus
            .allSatisfy { abs((facteurs[$0.key] ?? 1) - $0.value) < 0.0001 }
    }
}

/// Une case grossie de `facteur` autour de son coin haut gauche (repère retourné : le haut est `minY`) ; la rangée
/// la recentre ensuite.
private struct Echelle {
    let cadre: CGRect
    /// Rangs des fenêtres de la case.
    let rangs: Set<Int>
    let facteur: CGFloat

    /// Largeur gagnée.
    var surplus: CGFloat {
        cadre.width * (facteur - 1)
    }

    func appliquer(_ rect: CGRect) -> CGRect {
        CGRect(
            x: cadre.minX + (rect.minX - cadre.minX) * facteur,
            y: cadre.minY + (rect.minY - cadre.minY) * facteur,
            width: rect.width * facteur,
            height: rect.height * facteur
        )
    }
}
