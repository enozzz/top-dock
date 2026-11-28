import AppKit

// MARK: - Icônes en face des aperçus

/// Logo d'une pastille vu par l'alignement : son cadre au repos à l'écran (coordonnées d'AppKit), son
/// calque (badges et marques compris) et l'app, dont les copies prennent l'icône sans badge.
struct LogoAligne {
    let fenetre: CGWindowID
    let cadre: CGRect
    let image: CALayer
    var bundle = ""
    /// Cadre tel qu'il est affiché à l'instant (loupe ou ressort en cours compris) : une copie en part.
    var affiche: CGRect?
    /// Cadre où le logo va, loupe comprise : une copie qui revient s'y pose. `nil` : au repos.
    var vise: CGRect?
    /// Opacité affichée du logo : une copie en part et y revient.
    var opacite: Float = 1
}

/// Ce qu'une copie retrouve en revenant sur son logo, pour ne plus s'en distinguer : son cadre à l'écran, son
/// opacité et son plan (les logos qui se chevauchent).
struct ArriveeLogo: Equatable {
    var cadre: CGRect
    var opacite: Float = 1
    var plan: CGFloat = 0
}

/// Ce que la barre donne à l'alignement pour la pastille des aperçus ouverts : son cadre à l'écran
/// (coordonnées d'AppKit) et ses logos au repos.
struct LogosBarre {
    var pastille: CGRect
    var logos: [LogoAligne]
}

/// Une copie de logo et sa miniature : la fenêtre de la miniature, le logo de la pastille d'où la copie
/// sort (une icône réunie en donne une par fenêtre), et son centre d'arrivée.
struct CibleIcone: Equatable {
    let fenetre: CGWindowID
    let logo: CGWindowID
    let centre: CGPoint
}

/// Où se posent les logos quand la souris est sur les miniatures : une copie par miniature (une icône
/// réunie se dépile : chacune de ses fenêtres a la sienne), qui sort de la pastille et se pose sur sa
/// miniature, centrée, à cheval sur son bord haut, un peu plus grande qu'au repos. Côte à côte, sur
/// plusieurs rangées ou superposées (bureau en miniature, groupe) : chaque miniature à sa place. Logique
/// pure, coordonnées d'AppKit.
struct AlignementIcones: Equatable {
    /// Une cible par miniature qui a un logo, de gauche à droite.
    var cibles: [CibleIcone]
    /// Côté des logos posés, souris loin d'eux.
    var cote: CGFloat
    /// Côté d'un logo au repos dans la barre (la loupe s'y réfère).
    var repos: CGFloat = 0

    /// Écart gardé au moins entre deux logos posés.
    static let ecartMin: CGFloat = 2
    /// Taille des logos posés, par rapport au repos : ils se détachent de la capture.
    static let agrandissement: CGFloat = 1.2

    /// Centre d'arrivée de la copie de chaque miniature, par fenêtre.
    var centres: [CGWindowID: CGPoint] {
        Dictionary(cibles.map { ($0.fenetre, $0.centre) }) { premier, _ in premier }
    }

    /// Logos de la pastille dont une copie est sortie (cachés le temps de l'alignement).
    var logos: Set<CGWindowID> {
        Set(cibles.map(\.logo))
    }

    /// - Parameters:
    ///   - images: cadre de l'image de chaque miniature à l'écran, dans l'ordre du panneau.
    ///   - fenetres: fenêtre de chaque miniature.
    ///   - logos: logo qui représente la fenêtre de chaque miniature dans la pastille, `nil` si aucun
    ///     (fenêtre d'un autre bureau).
    ///   - tailleLogo: côté d'un logo au repos.
    /// - Returns: `nil` si aucune miniature n'a de logo.
    static func calculer(
        images: [CGRect],
        fenetres: [CGWindowID],
        logos: [CGWindowID?],
        tailleLogo: CGFloat
    ) -> AlignementIcones? {
        guard images.count == logos.count, images.count == fenetres.count, tailleLogo > 0 else { return nil }
        let cote = (tailleLogo * agrandissement).rounded()
        let voulues = zip(images, zip(fenetres, logos)).compactMap { image, ids -> CibleIcone? in
            ids.1.map { CibleIcone(fenetre: ids.0, logo: $0, centre: CGPoint(x: image.midX, y: image.maxY)) }
        }.sorted { ($0.centre.x, -$0.centre.y) < ($1.centre.x, -$1.centre.y) }
        guard !voulues.isEmpty else { return nil }
        // Jamais l'un sur l'autre : une copie trop près d'une autre déjà posée (même hauteur, à un logo
        // près) passe à sa droite.
        let pas = cote + ecartMin
        var posees: [CibleIcone] = []
        for voulue in voulues {
            var x = voulue.centre.x
            while let gene = posees
                .first(where: { abs($0.centre.x - x) < pas && abs($0.centre.y - voulue.centre.y) < pas })
            {
                x = gene.centre.x + pas
            }
            posees.append(CibleIcone(
                fenetre: voulue.fenetre,
                logo: voulue.logo,
                centre: CGPoint(x: x.rounded(), y: voulue.centre.y.rounded())
            ))
        }
        return AlignementIcones(cibles: posees, cote: cote, repos: tailleLogo)
    }

    /// Le même alignement, la bande des miniatures décalée de `dx`.
    func decale(_ dx: CGFloat) -> AlignementIcones {
        var decale = self
        decale.cibles = cibles.map { cible in
            CibleIcone(
                fenetre: cible.fenetre,
                logo: cible.logo,
                centre: CGPoint(x: cible.centre.x + dx, y: cible.centre.y)
            )
        }
        return decale
    }
}

// MARK: - Loupe des icônes posées

/// Un seul zoom sur les logos posés : celui de la fenêtre survolée. Le logo de cette fenêtre prend la taille
/// de la loupe, les autres gardent la leur. Survoler un logo compte comme survoler la fenêtre qu'il représente
/// (`Apercus.rangSousIcone`, utile quand les fenêtres s'enchevêtrent) : il n'a pas de zoom à lui. Il grossit
/// vers le bas, comme dans la barre : son haut reste en place. Logique pure.
struct LoupeIcones: Equatable, Sendable {
    /// Taille maximale (× la taille d'un logo au repos).
    var agrandissement: CGFloat

    /// Côté d'un logo posé (`pose` : son côté au repos sur la miniature).
    func cote(pose: CGFloat, repos: CGFloat, survolee: Bool) -> CGFloat {
        survolee ? max(pose, (repos * agrandissement).rounded()) : pose
    }

    /// Cadre à l'écran d'un logo de côté `cote` : son haut reste celui du logo posé, centré sur `centre`.
    static func cadre(centre: CGPoint, pose: CGFloat, cote: CGFloat) -> CGRect {
        CGRect(x: centre.x - cote / 2, y: centre.y + pose / 2 - cote, width: cote, height: cote)
    }
}
