import CoreGraphics

/// Une pastille telle que la vague de la loupe la lit : sa place au repos dans la rangée et ses logos.
struct PastilleVague: Equatable, Sendable {
    /// Bord gauche au repos, dans le repère de la rangée.
    var debut: CGFloat
    var largeur: CGFloat
    /// Abscisse de chaque logo au repos, depuis le bord gauche de la pastille.
    var logos: [CGFloat] = []
    /// Groupe de chaque logo (vide : aucun) : des logos voisins du même groupe grossissent ensemble.
    var blocs: [Int?] = []
    /// La loupe agit sur ses logos. Sinon la vague ne l'étire pas (ses voisines qui s'étirent la poussent), et
    /// sous la souris elle descend seulement, logos au repos.
    var active = true

    var fin: CGFloat {
        debut + largeur
    }

    /// Une pastille de la barre. Sans logo, elle a une place de logo fictive, là où viendrait le premier
    /// (après le numéro), ou au milieu si elle n'a que son numéro : elle s'étend comme une pastille d'un
    /// logo, la même loupe qu'elle ait des logos ou non.
    static func pastille(
        debut: CGFloat,
        largeur: CGFloat,
        logos: [CGFloat],
        blocs: [Int?] = [],
        debutLogos: CGFloat,
        taille: CGFloat,
        active: Bool = true
    ) -> PastilleVague {
        guard logos.isEmpty else {
            return PastilleVague(debut: debut, largeur: largeur, logos: logos, blocs: blocs, active: active)
        }
        let place = debutLogos + taille <= largeur ? debutLogos : max(0, (largeur - taille) / 2)
        return PastilleVague(debut: debut, largeur: largeur, logos: [place], active: active)
    }
}

/// Ce que la loupe fait d'une pastille.
struct PastilleEtendue: Equatable, Sendable {
    /// Déplacement de son bord gauche affiché depuis le repos (négatif : vers la gauche).
    var decalage: CGFloat = 0
    /// Largeur ajoutée : la place que la vague fait à ses logos.
    var elargissement: CGFloat = 0
    /// Hauteur ajoutée vers le bas.
    var descente: CGFloat = 0
    /// 1 pour la pastille sous la souris, 0 sinon.
    var proximite: CGFloat = 0
    /// Cadres des logos, depuis le bord gauche de la pastille au repos.
    var logos: [CGRect] = []

    /// Rien ne change : pastille au repos.
    var auRepos: Bool {
        decalage == 0 && elargissement == 0 && descente == 0
    }
}

/// Loupe façon Dock, en deux sens qui ne jouent pas le même rôle.
///
/// **En largeur, d'un seul tenant sur toute la rangée**, sans tenir compte des frontières des pastilles :
/// la rangée s'étire autour de la souris, d'autant plus près d'elle (`ReliefVague`), et chaque point s'écarte
/// de la souris de ce qui s'est étiré entre eux. Les pastilles s'étirent et se poussent, aucune n'en
/// recouvre une autre, et le point sous la souris ne bouge pas. Au milieu de la rangée, elle s'étire
/// d'autant de chaque côté, quelle que soit la souris : ses bouts ne bougent pas quand la souris passe
/// d'une pastille à l'autre (seule l'ouverture de la loupe les écarte), groupes compris. Près d'un bout, il
/// suit la souris. Deux exceptions, la souris près d'elles : des logos qui se chevauchent au repos s'écartent
/// en plus, pour se toucher sans se recouvrir, et une pastille où la loupe n'agit pas ne s'étire pas ; les
/// bouts y bougent un peu.
///
/// **En hauteur, la seule pastille sous la souris** : elle descend de tout l'agrandissement, et ses logos
/// grossissent jusqu'à remplir la place que la vague leur fait ; ailleurs, les logos gardent leur taille au
/// repos au milieu de la leur. La frontière franchie, rien ne glisse : la précédente remonte et ses logos
/// reprennent leur taille, la nouvelle descend et les siens grossissent, aussitôt.
///
/// **Sans assez de place** dans la fenêtre (bord de l'écran, encoche), la rangée s'étire moins, juste assez
/// pour y tenir, et la pastille sous la souris descend et grossit d'autant moins ; sans aucune place, rien
/// ne bouge (seule sa teinte dit qu'elle est survolée).
///
/// Logique pure, abscisses dans le repère de la rangée.
struct VagueLoupe: Equatable, Sendable {
    var loupe: Loupe
    var taille: CGFloat
    var ecart: CGFloat
    /// Haut des logos dans leur pastille : ils grossissent vers le bas.
    var haut: CGFloat

    /// Hauteur ajoutée à la pastille sous la souris : la place de ses logos les plus agrandis.
    var descenteMax: CGFloat {
        max(0, taille * gain)
    }

    /// Ce que la rangée s'étire au plus, sous la souris (1 : deux fois plus large).
    var gain: CGFloat {
        max(0, loupe.agrandissementMax - 1)
    }

    /// Distance à la souris au-delà de laquelle la rangée ne s'étire plus.
    var rayon: CGFloat {
        max(1, loupe.rayonLogos * (taille + ecart))
    }

    /// La loupe pour une souris à `pointeur`, sur la pastille `sous` (`nil` : aucune, toutes au repos, sauf avec
    /// `etiree`).
    /// - Parameters:
    ///   - etiree: la souris est sur la rangée sans être sur une pastille (le « + ») : sans `sous`, la rangée
    ///     s'étire quand même autour d'elle, sans descente ni logo agrandi.
    ///   - limite: bords de la fenêtre : la rangée étirée n'en sort pas. Plus large qu'elle, elle s'étire
    ///     moins, juste assez pour y tenir (la pastille sous la souris descend et grossit d'autant moins), puis
    ///     elle y est décalée.
    ///   - tenue: pastille gardée étendue vers le bas quelle que soit la souris (celle des aperçus ouverts),
    ///     de `descenteTenue`, ses logos au repos. Tant qu'elle l'est, une autre pastille sous la souris s'étire
    ///     en largeur sans descendre ni grossir ses logos : deux pastilles descendues à la fois se toucheraient.
    func etendre(
        _ pastilles: [PastilleVague],
        pointeur: CGFloat,
        sous: Int?,
        etiree: Bool = false,
        limite: ClosedRange<CGFloat>? = nil,
        tenue: Int? = nil,
        descenteTenue: CGFloat = 0
    ) -> [PastilleEtendue] {
        let relief = ReliefVague(self, pastilles, gain: sous == nil && !etiree ? 0 : gain, pointeur: pointeur)
        let (part, dx) = relief.tenir(dans: limite)
        let deplacer = { (abscisse: CGFloat) in part * relief.decalage(abscisse) + dx }
        return pastilles.indices.map { rang in
            let pastille = pastilles[rang]
            let survolee = rang == sous && (tenue == nil || tenue == sous)
            var descente = survolee && pastille.largeur > 0 ? descenteMax * part : 0
            if rang == tenue {
                descente = max(descente, descenteTenue)
            }
            guard pastille.largeur > 0 else {
                return PastilleEtendue(descente: descente, logos: logosAuRepos(pastille))
            }
            // Seuls les logos de la pastille sous la souris grossissent, jusqu'à remplir leur place.
            let proximites = survolee && pastille.active && relief.gain > 0 ? relief.proximites(pastille) : nil
            let gauche = deplacer(pastille.debut)
            let droite = deplacer(pastille.fin)
            let logos = pastille.logos.indices.map { indice in
                let centre = pastille.debut + pastille.logos[indice] + taille / 2
                let cote = taille * (1 + relief.gain * part * (proximites?[indice] ?? 0))
                let affiche = centre + deplacer(centre) - pastille.debut
                return CGRect(x: affiche - cote / 2, y: haut, width: cote, height: cote)
            }
            return PastilleEtendue(
                decalage: gauche,
                elargissement: max(0, droite - gauche),
                descente: descente,
                proximite: survolee ? 1 : 0,
                logos: logos
            )
        }
    }

    /// Place que la rangée étirée prend au plus de chaque côté de sa place au repos, la souris n'importe où sur
    /// elle : celle à prévoir de chaque côté de la fenêtre pendant la loupe, pour que rien n'y soit retenu (le
    /// point sous la souris ne bouge pas). Lue sur les vraies pastilles, toutes actives : groupes soudés qui
    /// s'étirent d'un bloc, logos qui se chevauchent au repos et se séparent près de la souris.
    func debordements(_ pastilles: [PastilleVague]) -> (gauche: CGFloat, droite: CGFloat) {
        let actives = pastilles.map { pastille in
            var active = pastille
            active.active = true
            return active
        }
        guard gain > 0, let bornes = Self.repos(actives) else { return (0, 0) }
        var relief = ReliefVague(self, actives, gain: gain, pointeur: bornes.lowerBound)
        return relief.debordements()
    }

    /// Bords au repos de la rangée (pastilles sans largeur exclues).
    static func repos(_ pastilles: [PastilleVague]) -> ClosedRange<CGFloat>? {
        let pleines = pastilles.filter { $0.largeur > 0 }
        guard let debut = pleines.map(\.debut).min(), let fin = pleines.map(\.fin).max() else { return nil }
        return debut ... fin
    }

    // MARK: - Logos

    private func logosAuRepos(_ pastille: PastilleVague) -> [CGRect] {
        pastille.logos.map { CGRect(x: $0, y: haut, width: taille, height: taille) }
    }

    /// Proximité de la souris à `distance` : 1 dessus, 0 au-delà du rayon, en cosinus entre les deux.
    static func proximite(_ distance: CGFloat, rayon: CGFloat) -> CGFloat {
        guard distance < rayon else { return 0 }
        return (cos(distance / rayon * .pi) + 1) / 2
    }
}
