import CoreGraphics

/// Ranger des bureaux en glissant leurs pastilles avec ⌘, ou par « Déplacer à gauche » et « Déplacer à droite » :
/// calculs purs. Les pastilles visibles de l'écran sont rangées comme on les voit. Le bloc (la pastille prise seule,
/// ou les pastilles sélectionnées de l'écran, dans leur ordre) est placé, dans l'ordre complet des bureaux de l'écran
/// (plein écran et bureaux cachés compris), juste après la pastille qui sera à sa gauche, ou juste avant celle qui
/// sera à sa droite.
enum RangementPastilles {
    /// Une pastille au repos : son bureau, son bord gauche et sa largeur.
    struct Place: Equatable {
        let bureau: UInt64
        let x: CGFloat
        let largeur: CGFloat

        var centre: CGFloat {
            x + largeur / 2
        }
    }

    /// Une autre place ne remplace la place visée que si elle est plus proche de plus de tant de points : un
    /// tremblement entre deux places ne fait pas aller et venir les voisines.
    static let toleranceRang: CGFloat = 4

    /// Rang visé par la pastille `pris` seule (voir `rangVise(x:repos:bloc:actuel:)`).
    static func rangVise(x: CGFloat, repos: [Place], pris: UInt64, actuel: Int? = nil) -> Int {
        rangVise(x: x, repos: repos, bloc: [pris], actuel: actuel)
    }

    /// Rang visé par le bloc parmi les autres pastilles : celui où la place du bloc serait la plus proche de son
    /// bord gauche `x` (un bloc large atteint ainsi les bouts, où sa course s'arrête). `actuel` : le rang visé
    /// jusque-là, gardé à `toleranceRang` près.
    static func rangVise(x: CGFloat, repos: [Place], bloc: [UInt64], actuel: Int? = nil) -> Int {
        let dernier = repos.count - bloc.count
        guard dernier > 0, let premier = bloc.first else { return 0 }
        let ecarts = (0 ... dernier).map { rang in
            abs((places(repos: repos, bloc: bloc, rang: rang)[premier] ?? x) - x)
        }
        let meilleur = ecarts.indices.min { ecarts[$0] < ecarts[$1] } ?? 0
        if let actuel, ecarts.indices.contains(actuel), ecarts[actuel] <= ecarts[meilleur] + toleranceRang {
            return actuel
        }
        return meilleur
    }

    /// Lâchée en `point` (coordonnées du haut), la pastille se pose : sur l'écran de sa barre (`ecran`), pas plus
    /// bas que `bas` (le bas des pastilles et une petite tolérance). À droite ou à gauche de la barre, elle se pose
    /// au bout, comme on la voit ; plus bas ou sur un autre écran, le rangement est annulé.
    static func dansLaZone(_ point: CGPoint, ecran: CGRect, bas: CGFloat) -> Bool {
        point.x >= ecran.minX && point.x < ecran.maxX && point.y >= ecran.minY && point.y <= bas
    }

    /// Bord gauche de chaque pastille quand la pastille `pris` est au rang `rang`.
    static func places(repos: [Place], pris: UInt64, rang: Int) -> [UInt64: CGFloat] {
        places(repos: repos, bloc: [pris], rang: rang)
    }

    /// Bord gauche de chaque pastille quand le bloc est au rang `rang` parmi les autres : mêmes largeurs, même écart
    /// entre elles, à partir du bord gauche de la première.
    static func places(repos: [Place], bloc: [UInt64], rang: Int) -> [UInt64: CGFloat] {
        let pris = bloc.compactMap { bureau in repos.first { $0.bureau == bureau } }
        guard let premiere = repos.first, !pris.isEmpty, pris.count == bloc.count else { return [:] }
        let ecart = ecart(repos)
        var ordre = repos.filter { !bloc.contains($0.bureau) }
        ordre.insert(contentsOf: pris, at: min(max(rang, 0), ordre.count))
        var x = premiere.x
        var resultat: [UInt64: CGFloat] = [:]
        for place in ordre {
            resultat[place.bureau] = x
            x += place.largeur + ecart
        }
        return resultat
    }

    /// Bord gauche de chaque pastille du bloc quand la pastille `pris` est emmenée de `decalage` depuis sa place :
    /// les pastilles du bloc se serrent contre elle, dans leur ordre, au même écart ; le bloc ne sort pas des
    /// pastilles de l'écran. `bord` : le bord gauche du bloc.
    static func bloc(
        repos: [Place],
        bloc: [UInt64],
        pris: UInt64,
        decalage: CGFloat
    ) -> (bord: CGFloat, places: [UInt64: CGFloat])? {
        let membres = bloc.compactMap { bureau in repos.first { $0.bureau == bureau } }
        guard membres.count == bloc.count, let rang = bloc.firstIndex(of: pris), let premiere = repos.first,
              let derniere = repos.last
        else {
            return nil
        }
        let ecart = ecart(repos)
        let largeur = membres.reduce(0) { $0 + $1.largeur } + ecart * CGFloat(membres.count - 1)
        let avant = membres[..<rang].reduce(0) { $0 + $1.largeur + ecart }
        let bord = min(
            max(membres[rang].x - avant + decalage, premiere.x),
            derniere.x + derniere.largeur - largeur
        )
        var x = bord
        var places: [UInt64: CGFloat] = [:]
        for membre in membres {
            places[membre.bureau] = x
            x += membre.largeur + ecart
        }
        return (bord, places)
    }

    /// Rang du bloc parmi les autres pastilles où rien ne change : `nil` si ses pastilles ne se suivent pas (tout
    /// rang les réunit).
    static func depart(repos: [UInt64], bloc: [UInt64]) -> Int? {
        guard let premier = bloc.first, let debut = repos.firstIndex(of: premier),
              repos.count >= debut + bloc.count, Array(repos[debut ..< debut + bloc.count]) == bloc
        else {
            return nil
        }
        return debut
    }

    /// Écart commun entre deux pastilles au repos.
    private static func ecart(_ repos: [Place]) -> CGFloat {
        guard repos.count > 1, let premiere = repos.first, let derniere = repos.last else { return 0 }
        let largeurs = repos.reduce(0) { $0 + $1.largeur }
        return (derniere.x + derniere.largeur - premiere.x - largeurs) / CGFloat(repos.count - 1)
    }

    /// Rang du bureau dans l'ordre complet de l'écran (`tous`, plein écran et bureaux cachés compris) quand sa
    /// pastille passe au rang `rangVisible` parmi les pastilles visibles (`visibles`, dans l'ordre, lui compris).
    /// `nil` : sa pastille reste à sa place, ou le bureau n'est pas là.
    static func rangComplet(bureau: UInt64, visibles: [UInt64], rangVisible: Int, tous: [UInt64]) -> Int? {
        ordreFinal(bloc: [bureau], visibles: visibles, rangVisible: rangVisible, tous: tous)?.firstIndex(of: bureau)
    }

    /// Ordre complet des bureaux de l'écran (`tous`) quand le bloc passe au rang `rangVisible` parmi les autres
    /// pastilles visibles (`visibles`, dans l'ordre, bloc compris) : le bloc, dans son ordre, juste après la
    /// pastille qui sera à sa gauche, sinon juste avant celle qui sera à sa droite ; les autres bureaux gardent leur
    /// ordre. `nil` : les pastilles restent comme elles sont, ou un bureau manque.
    static func ordreFinal(bloc: [UInt64], visibles: [UInt64], rangVisible: Int, tous: [UInt64]) -> [UInt64]? {
        guard !bloc.isEmpty, Set(bloc).count == bloc.count,
              bloc.allSatisfy({ visibles.contains($0) && tous.contains($0) })
        else {
            return nil
        }
        var nouvelles = visibles.filter { !bloc.contains($0) }
        let rang = min(max(rangVisible, 0), nouvelles.count)
        nouvelles.insert(contentsOf: bloc, at: rang)
        // À sa place parmi les pastilles : rien ne bouge, pas même par rapport aux bureaux sans pastille.
        guard nouvelles != visibles else { return nil }
        var reste = tous.filter { !bloc.contains($0) }
        let index: Int
        if rang > 0, let gauche = reste.firstIndex(of: nouvelles[rang - 1]) {
            index = gauche + 1
        } else if rang + bloc.count < nouvelles.count, let droite = reste.firstIndex(of: nouvelles[rang + bloc.count]) {
            index = droite
        } else {
            return nil
        }
        reste.insert(contentsOf: bloc, at: index)
        return reste
    }

    /// Rangs possibles du bloc d'une place vers la gauche et vers la droite, parmi les autres pastilles visibles :
    /// seulement si ses pastilles se suivent (`nil` sinon). Un côté au bout de la rangée est `nil`.
    static func voisins(bloc: [UInt64], visibles: [UInt64]) -> (gauche: Int?, droite: Int?)? {
        guard let depart = depart(repos: visibles, bloc: bloc) else { return nil }
        return (
            depart > 0 ? depart - 1 : nil,
            depart + bloc.count < visibles.count ? depart + 1 : nil
        )
    }
}
