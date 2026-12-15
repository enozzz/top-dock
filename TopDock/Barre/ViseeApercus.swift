import CoreGraphics

// MARK: - Visée dans les bureaux en miniature

/// Ce que la souris vise dans les aperçus : un bureau et une de ses fenêtres (rang de sa miniature), sur les
/// aperçus mêmes (`directe`) ou par la barre (la pastille survolée, l'icône survolée) ; et, sur les aperçus, la fenêtre
/// où elle s'est posée, que la loupe grossit (`grossie`, `IntentionLoupe`).
struct ViseeApercus: Equatable {
    var bureau: UInt64?
    var fenetre: Int?
    var directe: Bool
    var grossie: Int?
}

/// Ce que la visée fait aux bureaux en miniature (seul ou côte à côte) : la fenêtre où la souris s'est posée sur les
/// aperçus grossit à sa place, les autres reculent d'un même cran (`LoupeFenetres`), et, si le réglage le veut, les
/// autres bureaux s'assombrissent, et tout le bureau de la fenêtre visée sauf elle. Les fenêtres qui ne sont dans aucun
/// bureau en miniature (aperçus d'une app) ne changent pas. Logique pure.
struct EffetsVisee: Equatable {
    /// Fenêtre grossie, son bureau et son grossissement.
    struct Loupe: Equatable {
        var bureau: UInt64
        var rang: Int
        var facteur: CGFloat
    }

    /// Opacité du voile sombre de chaque miniature et du fond de chaque bureau assombris ; les autres n'en ont pas.
    var voiles: [Int: CGFloat] = [:]
    var voilesBureaux: [UInt64: CGFloat] = [:]
    var loupe: Loupe?

    static let aucun = EffetsVisee()

    /// `bureaux` : les rangs des fenêtres de chaque bureau montré en miniature.
    static func calculer(
        _ visee: ViseeApercus,
        options: OptionsVisee,
        bureaux: [UInt64: [Int]]
    ) -> EffetsVisee {
        var effets = EffetsVisee()
        let bureauDeLaFenetre = visee.fenetre.flatMap { rang in bureaux.first { $0.value.contains(rang) }?.key }
        // La loupe ne suit que la souris sur les aperçus : venue de l'icône survolée dans la barre, elle changeait
        // les tailles au passage de la barre aux aperçus.
        if visee.directe, let rang = visee.grossie,
           let bureau = bureaux.first(where: { $0.value.contains(rang) })?.key,
           let facteur = options.loupeFenetres, facteur > 1
        {
            effets.loupe = Loupe(bureau: bureau, rang: rang, facteur: facteur)
        }
        let assombrit = visee.directe ? options.assombrir.surLesApercus : options.assombrir.surLaBarre
        guard assombrit, options.assombrissement > 0 else { return effets }
        let voile = options.assombrissement
        // Les autres bureaux (un bureau seul ne s'assombrit pas) : leur fond et toutes leurs fenêtres. Le bureau visé
        // peut n'avoir que des fenêtres libres (celles de l'icône, à côté des autres bureaux en miniature).
        // La fenêtre grossie, sous la souris, peut ne pas être la visée (celle du logo, maintenue un instant) : elle
        // ne s'assombrit pas, ni son bureau parmi les autres bureaux.
        let grossie = effets.loupe
        let bureauVise = visee.bureau ?? bureauDeLaFenetre
        if let bureauVise, !bureaux.isEmpty, bureaux.count > 1 || bureaux[bureauVise] == nil {
            for (bureau, rangs) in bureaux where bureau != bureauVise && bureau != grossie?.bureau {
                effets.voilesBureaux[bureau] = voile
                rangs.forEach { effets.voiles[$0] = voile }
            }
        }
        // Tout le bureau de la fenêtre visée, sauf elle : son fond et ses autres fenêtres (réglage).
        if options.portee == .horsFenetre, let rang = visee.fenetre, let bureau = bureauDeLaFenetre,
           let rangs = bureaux[bureau]
        {
            effets.voilesBureaux[bureau] = voile
            for autre in rangs where autre != rang && autre != grossie?.rang {
                effets.voiles[autre] = voile
            }
        }
        return effets
    }
}
