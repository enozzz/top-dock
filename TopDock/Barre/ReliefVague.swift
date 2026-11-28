import CoreGraphics

/// De combien la vague étire la rangée, pour une souris : chaque petit morceau de la rangée au repos s'étire de
/// `gain × proximité` de la souris (une cloche, nulle au-delà du rayon), et rien au-delà des bouts de la rangée.
/// Certains tronçons s'étirent autrement : une pastille où la loupe n'agit pas reste rigide (jusqu'au milieu
/// des écarts qui la bordent), un groupe soudé s'étire d'un bloc, et des logos qui se chevauchent au repos
/// s'écartent juste assez pour que, grossis, ils se touchent sans se recouvrir.
struct ReliefVague {
    private(set) var pointeur: CGFloat
    let rayon: CGFloat
    /// Nul : rien ne s'étire (aucune pastille sous la souris, ou aucune où la loupe agit).
    let gain: CGFloat
    let taille: CGFloat
    let bornes: ClosedRange<CGFloat>?
    /// Disjoints, de gauche à droite.
    let troncons: [Troncon]
    /// Logos qui se chevauchent au repos, d'une pastille chacun (`Genre.chaine`).
    private var chaines: [Chaine]
    /// Chaînes à moins d'un rayon de la souris visée.
    private var chainesProches: Range<Int> = 0 ..< 0

    struct Troncon {
        var debut: CGFloat
        var fin: CGFloat
        var genre: Genre
    }

    enum Genre {
        case rigide
        /// Groupe soudé, de `noeuds` : les bords et les centres des places de ses logos. Il s'étire en tout de ce
        /// que la cloche étirerait sa place (hors de lui, la rangée est donc la même que sans groupe : les bouts
        /// ne bougent pas), au plus de ce que ses logos grossissent (`etirementGroupe`), réparti également entre
        /// ses demi-places : ses logos grossissent tous d'autant et gardent entre eux l'écart du repos, comme un
        /// seul bloc.
        case soude(noeuds: [CGFloat])
        /// Logos d'une pastille qui se chevauchent au repos, avec leurs demi-places extérieures.
        case chaine(Int)
    }

    init(_ vague: VagueLoupe, _ pastilles: [PastilleVague], gain: CGFloat, pointeur: CGFloat) {
        let pleines = pastilles.filter { $0.largeur > 0 }.sorted { $0.debut < $1.debut }
        self.pointeur = pointeur
        rayon = vague.rayon
        taille = vague.taille
        bornes = VagueLoupe.repos(pleines)
        self.gain = pleines.contains(where: \.active) ? gain : 0
        var troncons: [Troncon] = []
        var chaines: [Chaine] = []
        if self.gain > 0 {
            for (rang, pastille) in pleines.enumerated() {
                guard pastille.active else {
                    let avant = rang > 0 ? max(0, pastille.debut - pleines[rang - 1].fin) / 2 : 0
                    let apres = rang + 1 < pleines.count ? max(0, pleines[rang + 1].debut - pastille.fin) / 2 : 0
                    troncons.append(Troncon(debut: pastille.debut - avant, fin: pastille.fin + apres, genre: .rigide))
                    continue
                }
                let centres = pastille.logos.map { pastille.debut + $0 + vague.taille / 2 }
                let blocs = pastille.blocs.count == centres.count ? pastille.blocs : []
                if let premier = centres.first, let dernier = centres.last, centres.count > 1,
                   centres[1] - centres[0] < vague.taille
                {
                    let debut = max(min(premier, pastille.debut), premier - vague.taille / 2)
                    let fin = min(max(dernier, pastille.fin), dernier + vague.taille / 2)
                    troncons.append(Troncon(debut: debut, fin: fin, genre: .chaine(chaines.count)))
                    chaines.append(Chaine(
                        noeuds: [debut] + centres + [fin],
                        blocs: blocs,
                        gain: self.gain,
                        taille: vague.taille
                    ))
                } else {
                    troncons += Self.groupes(centres, blocs: blocs, pastille: pastille, vague: vague)
                }
            }
        }
        self.troncons = troncons.filter { $0.fin > $0.debut }
        self.chaines = chaines
        viser(pointeur)
    }

    /// Groupes soudés d'une pastille : la place de chaque logo va du milieu de l'écart avec son voisin à celui
    /// de l'écart avec l'autre.
    private static func groupes(
        _ centres: [CGFloat],
        blocs: [Int?],
        pastille: PastilleVague,
        vague: VagueLoupe
    ) -> [Troncon] {
        guard !blocs.isEmpty, let premier = centres.first, let dernier = centres.last else { return [] }
        let pas = centres.count > 1 ? centres[1] - centres[0] : vague.taille + vague.ecart
        let pasFin = centres.count > 1 ? dernier - centres[centres.count - 2] : pas
        let limites = ([premier - pas / 2] + zip(centres, centres.dropFirst()).map { ($0 + $1) / 2 }
            + [dernier + pasFin / 2]).map { min(max($0, pastille.debut), pastille.fin) }
        var troncons: [Troncon] = []
        var rang = 0
        while rang < centres.count {
            var fin = rang
            if let bloc = blocs[rang] {
                while fin + 1 < centres.count, blocs[fin + 1] == bloc {
                    fin += 1
                }
            }
            if fin > rang {
                var noeuds = [limites[rang]]
                for indice in rang ... fin {
                    noeuds += indice < fin ? [centres[indice], limites[indice + 1]] : [centres[indice]]
                }
                noeuds.append(limites[fin + 1])
                troncons.append(Troncon(debut: limites[rang], fin: limites[fin + 1], genre: .soude(noeuds: noeuds)))
            }
            rang = fin + 1
        }
        return troncons
    }

    /// La souris passe à `pointeur`.
    mutating func viser(_ pointeur: CGFloat) {
        self.pointeur = pointeur
        // Seules les chaînes à moins d'un rayon de l'ancienne ou de la nouvelle souris changent : de gauche à
        // droite, leurs centres le sont aussi.
        for rang in chainesProches {
            chaines[rang].viser(pointeur, rayon: rayon)
        }
        var (bas, haut) = (0, chaines.count)
        while bas < haut {
            let milieu = (bas + haut) / 2
            if chaines[milieu].dernierCentre + rayon > pointeur {
                haut = milieu
            } else {
                bas = milieu + 1
            }
        }
        let premiere = bas
        var fin = premiere
        while fin < chaines.count, chaines[fin].premierCentre - rayon < pointeur {
            if !chainesProches.contains(fin) {
                chaines[fin].viser(pointeur, rayon: rayon)
            }
            fin += 1
        }
        chainesProches = premiere ..< fin
    }

    /// Ce que grossit chaque logo de `pastille`, de 0 (au repos) à 1 (de tout le gain) : la place que la vague
    /// lui fait. Libre, selon la distance de son centre à la souris ; dans un groupe soudé, ce que le groupe
    /// gagne, partagé entre ses logos ; dans une chaîne, sa proximité (moyenne dans un groupe).
    func proximites(_ pastille: PastilleVague) -> [CGFloat] {
        let centres = pastille.logos.map { pastille.debut + $0 + taille / 2 }
        guard gain > 0 else { return centres.map { _ in 0 } }
        if let premier = centres.first, case let .chaine(rang)? = troncon(contenant: premier)?.genre,
           chaines[rang].centres.elementsEqual(centres)
        {
            return chaines[rang].proximites
        }
        return centres.map { centre in
            switch troncon(contenant: centre)?.genre {
            case .rigide:
                return 0
            case let .soude(noeuds):
                let logos = CGFloat(noeuds.count - 1) / 2
                return logos > 0 ? etirementGroupe(noeuds) / (logos * gain * taille) : 0
            case .chaine, nil:
                return VagueLoupe.proximite(abs(pointeur - centre), rayon: rayon)
            }
        }
    }

    /// Déplacement du point `abscisse` de la rangée au repos : ce que la rangée a gagné entre lui et la souris,
    /// vers la gauche avant elle, vers la droite après (nul sous la souris).
    func decalage(_ abscisse: CGFloat) -> CGFloat {
        guard gain > 0, let bornes else { return 0 }
        let bas = max(min(abscisse, pointeur), bornes.lowerBound)
        let haut = min(max(abscisse, pointeur), bornes.upperBound)
        guard haut > bas else { return 0 }
        // À plus d'un rayon de la souris, rien ne gagne, sauf dans un tronçon qui s'étire d'un bloc et commence
        // ou finit plus près : le calcul part du premier tronçon qui finit après `pointeur − rayon` et s'arrête
        // au premier qui commence après `pointeur + rayon` (une barre chargée en a des dizaines).
        let debutUtile = max(bas, pointeur - rayon)
        let finUtile = min(haut, pointeur + rayon)
        var rang = premierTroncon { $0.fin > debutUtile }
        var curseur = rang < troncons.count ? max(bas, min(debutUtile, troncons[rang].debut)) : debutUtile
        // Morceau par morceau, de gauche à droite (rien ne s'annule : un morceau loin de la souris ne gagne
        // exactement rien).
        var gagne: CGFloat = 0
        while rang < troncons.count, troncons[rang].debut < finUtile {
            let troncon = troncons[rang]
            let debut = max(curseur, troncon.debut)
            let fin = min(haut, troncon.fin)
            if debut > curseur {
                gagne += libre(curseur, debut)
            }
            if fin > debut {
                gagne += etirement(troncon.genre, debut, fin)
            }
            curseur = max(curseur, fin)
            rang += 1
        }
        if haut > curseur {
            gagne += libre(curseur, haut)
        }
        return abscisse < pointeur ? -gagne : gagne
    }

    /// La rangée étirée tient dans `limite` : elle s'étire moins s'il le faut (`part`, de 0 à 1), puis elle y est
    /// décalée de `dx`, sans saut quand la souris bouge.
    func tenir(dans limite: ClosedRange<CGFloat>?) -> (part: CGFloat, dx: CGFloat) {
        guard let limite, let bornes, gain > 0 else { return (1, 0) }
        let gauche = decalage(bornes.lowerBound)
        let droite = decalage(bornes.upperBound)
        let gagne = droite - gauche
        let place = limite.upperBound - limite.lowerBound
        let largeur = bornes.upperBound - bornes.lowerBound
        let part = gagne > 0 && largeur + gagne > place ? min(1, max(0, (place - largeur) / gagne)) : 1
        let etiree = (bornes.lowerBound + part * gauche) ... (bornes.upperBound + part * droite)
        return (part, Loupe.garder(etiree, dans: limite) - Loupe.garder(bornes, dans: limite))
    }

    // MARK: Ce que gagne un morceau de la rangée

    /// Premier tronçon pour lequel `apres` est vrai (vrai de tous ceux qui le suivent), ou leur nombre.
    private func premierTroncon(_ apres: (Troncon) -> Bool) -> Int {
        var (bas, haut) = (0, troncons.count)
        while bas < haut {
            let milieu = (bas + haut) / 2
            if apres(troncons[milieu]) {
                haut = milieu
            } else {
                bas = milieu + 1
            }
        }
        return bas
    }

    private func troncon(contenant abscisse: CGFloat) -> Troncon? {
        let rang = premierTroncon { $0.fin >= abscisse }
        guard rang < troncons.count, troncons[rang].debut <= abscisse else { return nil }
        return troncons[rang]
    }

    /// Entre `debut` et `fin`, hors tronçon.
    private func libre(_ debut: CGFloat, _ fin: CGFloat) -> CGFloat {
        gain * (cloche(fin - pointeur) - cloche(debut - pointeur))
    }

    private func etirement(_ genre: Genre, _ debut: CGFloat, _ fin: CGFloat) -> CGFloat {
        switch genre {
        case .rigide:
            return 0
        case let .soude(noeuds):
            guard noeuds.count > 2 else { return 0 }
            return Self.repartir(etirementGroupe(noeuds) / CGFloat(noeuds.count - 1), noeuds: noeuds, debut, fin)
        case let .chaine(rang):
            return chaines[rang].etirement(debut, fin)
        }
    }

    /// Part de `debut ... fin` dans ce que gagnent les segments entre `noeuds`, `parSegment` chacun.
    /// Ce que gagne en tout un groupe soudé de `noeuds` : ce que la cloche étirerait sa place, sans dépasser ce
    /// que ses logos grossissent au plus (la souris tout près, sa place est plus large que ses logos) ; ses
    /// logos grossissent d'autant à eux tous, l'écart entre eux reste celui du repos.
    func etirementGroupe(_ noeuds: [CGFloat]) -> CGFloat {
        guard let debut = noeuds.first, let fin = noeuds.last else { return 0 }
        return min(libre(debut, fin), CGFloat(noeuds.count - 1) / 2 * gain * taille)
    }

    private static func repartir(
        _ parSegment: CGFloat,
        noeuds: [CGFloat],
        _ debut: CGFloat,
        _ fin: CGFloat
    ) -> CGFloat {
        var gagne: CGFloat = 0
        for (gauche, droite) in zip(noeuds, noeuds.dropFirst()) where droite > gauche {
            guard gauche < fin else { break }
            let morceau = min(fin, droite) - max(debut, gauche)
            if morceau > 0 {
                gagne += parSegment * morceau / (droite - gauche)
            }
        }
        return gagne
    }

    /// Primitive de la proximité depuis la souris (impaire) : ce qu'un morceau de rangée qui va de la souris à
    /// `x` gagne, pour un gain de 1.
    private func cloche(_ x: CGFloat) -> CGFloat {
        let distance = min(abs(x), rayon)
        let primitive = distance / 2 + rayon / (2 * .pi) * sin(.pi * distance / rayon)
        return x < 0 ? -primitive : primitive
    }
}

// MARK: - Débordements

extension ReliefVague {
    /// Place que la rangée étirée prend au plus de chaque côté de sa place au repos, la souris n'importe où
    /// (`VagueLoupe.debordements`). Sans tronçon, un bout s'écarte d'autant plus que la souris s'en éloigne,
    /// jusqu'au rayon, puis plus du tout : la souris à un rayon de chaque bout. Un groupe soudé ne change que le
    /// partage entre les deux côtés, la souris sur lui : chaque point y est essayé, d'une formule directe (hors
    /// de lui, la rangée est la même que sans groupe). Une chaîne change ce que la rangée gagne, la souris à
    /// moins d'un rayon d'elle : chaque point y est essayé en entier.
    mutating func debordements() -> (gauche: CGFloat, droite: CGFloat) {
        guard gain > 0, let bornes else { return (0, 0) }
        var (gauche, droite) = (Sommet(), Sommet())
        let essayer = { (relief: inout ReliefVague, pointeur: CGFloat) in
            relief.viser(pointeur)
            gauche.essayer(-relief.decalage(bornes.lowerBound))
            droite.essayer(relief.decalage(bornes.upperBound))
        }
        let pres = [
            min(bornes.upperBound, bornes.lowerBound + rayon),
            max(bornes.lowerBound, bornes.upperBound - rayon),
        ]
        for pointeur in pres {
            essayer(&self, pointeur)
            (gauche, droite) = (gauche.coupe, droite.coupe)
        }
        var deja = -CGFloat.infinity
        let enChaine = troncons.filter {
            if case .chaine = $0.genre {
                true
            } else {
                false
            }
        }
        for troncon in troncons {
            let marge: CGFloat
            switch troncon.genre {
            case .rigide:
                continue
            case let .soude(noeuds):
                let voisinage = (troncon.debut - rayon) ... (troncon.fin + rayon)
                guard enChaine.contains(where: { $0.fin > voisinage.lowerBound && $0.debut < voisinage.upperBound })
                else {
                    Self.essayerSurUnGroupe(self, noeuds: noeuds, bornes: bornes, &gauche, &droite)
                    continue
                }
                marge = 0
            case .chaine:
                marge = rayon
            }
            let debut = max(bornes.lowerBound, troncon.debut - marge, deja)
            let fin = min(bornes.upperBound, troncon.fin + marge)
            guard fin > debut else { continue }
            for pointeur in Self.essais(debut, fin) {
                essayer(&self, pointeur)
            }
            (gauche, droite) = (gauche.coupe, droite.coupe)
            deja = fin
        }
        return (gauche.majorant, droite.majorant)
    }

    /// Souris essayées sur un tronçon : tous les `pasEssais` points, et son bout.
    private static func essais(_ debut: CGFloat, _ fin: CGFloat) -> [CGFloat] {
        let points = Array(stride(from: debut, through: fin, by: pasEssais))
        return points.last == fin ? points : points + [fin]
    }

    /// Pas entre deux souris essayées sur un tronçon : ce qui monte entre deux essais est couvert par la pente
    /// vue entre eux (`Sommet`).
    static let pasEssais: CGFloat = 2

    /// Ce que la rangée gagne de chaque côté de la souris, celle-ci essayée sur un groupe soudé sans chaîne à
    /// moins d'un rayon : la cloche jusqu'au groupe (les autres groupes y gagnent autant qu'elle), puis la part
    /// du groupe entre son bord et la souris.
    private static func essayerSurUnGroupe(
        _ relief: ReliefVague,
        noeuds: [CGFloat],
        bornes: ClosedRange<CGFloat>,
        _ gauche: inout Sommet,
        _ droite: inout Sommet
    ) {
        guard noeuds.count > 2, let debut = noeuds.first, let fin = noeuds.last else { return }
        var copie = relief
        for pointeur in essais(max(bornes.lowerBound, debut), min(bornes.upperBound, fin)) {
            copie.pointeur = pointeur
            let demi = copie.etirementGroupe(noeuds) / CGFloat(noeuds.count - 1)
            gauche.essayer(copie.libre(bornes.lowerBound, debut) + repartir(demi, noeuds: noeuds, debut, pointeur))
            droite.essayer(copie.libre(fin, bornes.upperBound) + repartir(demi, noeuds: noeuds, pointeur, fin))
        }
        (gauche, droite) = (gauche.coupe, droite.coupe)
    }

    /// Le plus grand de valeurs essayées de proche en proche, et de quoi couvrir ce qui monte entre deux essais
    /// voisins : la moitié du plus grand écart vu entre eux (une valeur qui monte à cette pente depuis les deux
    /// essais se rejoint au milieu). Juste quand rien n'est essayé de proche en proche.
    struct Sommet {
        private(set) var valeur: CGFloat = 0
        private var ecart: CGFloat = 0
        private var precedente: CGFloat?

        mutating func essayer(_ nouvelle: CGFloat) {
            valeur = max(valeur, nouvelle)
            if let precedente {
                ecart = max(ecart, abs(nouvelle - precedente))
            }
            precedente = nouvelle
        }

        /// La suite des essais s'arrête : le prochain n'est pas le voisin du dernier.
        var coupe: Sommet {
            var coupe = self
            coupe.precedente = nil
            return coupe
        }

        var majorant: CGFloat {
            valeur + ecart / 2
        }
    }
}
