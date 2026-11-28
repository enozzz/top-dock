import CoreGraphics
import Foundation

/// Ce qu'une lecture de l'index dit des bureaux, pour les groupes (`IndexFenetres` → `Groupes`, à chaque
/// lecture, même sans changement : c'est ce qui permet d'exiger deux lectures de suite).
struct LectureBureauxGroupes: Equatable, Sendable {
    /// Fenêtres de chaque bureau ordinaire lu (numéroté dans Mission Control). Ni les bureaux plein écran
    /// ni les autres : une fenêtre en plein écran n'y est pas, une fenêtre réduite non plus (elle n'est sur
    /// aucun bureau), ni une fenêtre d'un bureau pas encore connu ou mal lu.
    var parBureau: [UInt64: [CGWindowID]]
    /// Usage récent de chaque fenêtre lue : plus grand = plus récent (0 : inconnu).
    var recence: [CGWindowID: Int] = [:]
    /// Bureaux ordinaires de tous les écrans à cette lecture : si l'un disparaît (bureau fermé, écran
    /// retiré), tout est relu comme une première lecture ; un bureau ajouté ne change rien.
    var ordinaires: Set<UInt64> = []
    /// Identifiants des écrans à cette lecture (« Main » quand ils partagent leurs bureaux) : s'ils
    /// changent (écran branché ou retiré), tout est relu comme une première lecture.
    var ecrans: Set<String> = []
    /// Instant de la lecture, en secondes (horloge monotone, `systemUptime`).
    var instant: Double = 0
}

/// Fenêtres qui sortent de leur groupe après une lecture (`BureauxGroupes.lire`).
struct SortiesBureaux: Equatable, Sendable {
    /// Chaque fenêtre qui sort, avec le bureau où elle est lue.
    var bureaux: [CGWindowID: UInt64] = [:]
    /// Celles qu'un dépôt par la barre (glisser natif sur une pastille) a fait sortir.
    var parLaBarre: Set<CGWindowID> = []

    var estVide: Bool {
        bureaux.isEmpty
    }
}

/// Un groupe vit sur un seul bureau, son **ancre** : une fenêtre qui en part, de façon sûre, sort du
/// groupe. Logique pure, testée directement.
///
/// - L'ancre est fixée à la première lecture où le groupe a des fenêtres lues : le bureau de la plupart
///   d'entre elles, sinon celui de la plus récente, sinon le plus petit numéro. Elle ne change que si
///   tout le groupe lu part ensemble sur un même autre bureau (au moins deux fenêtres lues, toutes là ;
///   une réduite ou en plein écran ne compte pas) : le groupe suit. Sinon elle reste : deux fenêtres sur
///   trois emmenées vite ailleurs sortent, la troisième, lue sur l'ancre, reste (et le groupe, réduit à
///   elle, est dissous).
/// - On ne juge qu'un vrai déplacement : chaque fenêtre a sa place (le bureau où elle a été vue la
///   première fois, puis celui où un déplacement l'a confirmée). Une fenêtre déjà ailleurs que l'ancre à
///   la première lecture (groupes d'un ancien format, répartis sur plusieurs bureaux) reste ; elle
///   sort si elle change encore de bureau, sauf pour revenir sur l'ancre.
/// - Un déplacement est sûr après `lecturesRequises` lectures de suite sur le même autre bureau **et**
///   `dureeMinimale` depuis la première (des lectures rapprochées, au changement d'app, ne suffisent pas).
///   Une lecture où la fenêtre est absente, revenue ou sur un troisième bureau recommence le compte. Des
///   écrans changés (branché ou débranché) ou un bureau ordinaire disparu (fermé) effacent tout, ancres
///   et places comprises : la lecture suivante redevient une première lecture, rien n'y est jugé (les
///   fenêtres d'un écran débranché ou d'un bureau fermé arrivent ailleurs sans qu'on les ait déplacées).
///   Un bureau ajouté (« + », Mission Control, fenêtre glissée vers la barre des bureaux pour en créer un)
///   n'efface rien : une fenêtre partie dessus est jugée comme ailleurs. Rien n'est
///   compté pendant une suspension (réveil, écrans en cours de reconstruction).
/// - Seules comptent les fenêtres lues sur exactement un bureau ordinaire, et, pour un déplacement, que
///   macOS dit sur un seul bureau (`bureauxDe`) : réduite, plein écran, bureau en cours de création ou mal
///   lu, « Tous les bureaux » : elle ne bouge pas pour le groupe.
/// - Une fenêtre déposée par la barre (glisser natif sur une pastille, `noterDepot`) sort dès la
///   première lecture qui la voit sur ce bureau, s'il n'est pas l'ancre.
struct BureauxGroupes: Equatable, Sendable {
    static let lecturesRequises = 2
    static let dureeMinimale: Double = 2.5
    /// Un dépôt par la barre que l'index n'a pas vu au-delà est oublié.
    static let dureeDepot: Double = 10

    /// Fenêtre (ou groupe entier) vue sur un autre bureau : lequel, combien de lectures de suite, depuis
    /// quand.
    struct Ailleurs: Equatable, Sendable {
        let bureau: UInt64
        let lectures: Int
        let depuis: Double
    }

    private(set) var ancre: [UUID: UInt64] = [:]
    private(set) var places: [CGWindowID: UInt64] = [:]
    private(set) var ailleurs: [CGWindowID: Ailleurs] = [:]
    /// Groupes vus tout entiers sur un autre bureau que leur ancre.
    private(set) var suites: [UUID: Ailleurs] = [:]
    private(set) var depots: [CGWindowID: (bureau: UInt64, instant: Double)] = [:]
    private var ordinairesVus: Set<UInt64>?
    private var ecransVus: Set<String>?
    private(set) var suspenduJusqua: Double = -.infinity

    static func == (gauche: BureauxGroupes, droite: BureauxGroupes) -> Bool {
        gauche.ancre == droite.ancre && gauche.places == droite.places && gauche.ailleurs == droite.ailleurs
            && gauche.suites == droite.suites && gauche.ordinairesVus == droite.ordinairesVus
            && gauche.ecransVus == droite.ecransVus
            && gauche.suspenduJusqua == droite.suspenduJusqua
            && gauche.depots.mapValues(\.bureau) == droite.depots.mapValues(\.bureau)
    }

    /// Rien n'est compté jusqu'à `instant` (réveil, écrans en cours de reconstruction), et tout est effacé :
    /// la première lecture après la suspension ne juge rien.
    mutating func suspendre(jusqua instant: Double) {
        suspenduJusqua = max(suspenduJusqua, instant)
        // Réveil ou écrans changés : macOS a pu remettre des fenêtres ailleurs sans qu'on les déplace, même
        // si aucune lecture n'a vu l'écran partir et revenir. La lecture d'après redevient une première
        // lecture.
        toutEffacer()
    }

    /// Ancres, places et comptes effacés : la lecture suivante redevient une première lecture.
    private mutating func toutEffacer() {
        ancre = [:]
        places = [:]
        ailleurs = [:]
        suites = [:]
    }

    /// La barre a vu cette fenêtre déposée sur ce bureau (glisser natif sur une pastille).
    mutating func noterDepot(_ fenetre: CGWindowID, sur bureau: UInt64, instant: Double) {
        depots[fenetre] = (bureau, instant)
    }

    /// Lit une lecture de l'index ; rend les fenêtres qui sortent de leur groupe. `bureauxDe` : les
    /// bureaux d'une fenêtre selon macOS (`nil` ou vide : inconnus), demandés pour un déplacement
    /// seulement.
    mutating func lire(
        _ lecture: LectureBureauxGroupes,
        groupes: [GroupeFenetres],
        bureauxDe: (CGWindowID) -> [UInt64]? = { _ in nil }
    ) -> SortiesBureaux {
        let membres = Set(groupes.flatMap(\.ids))
        oublier(horsDe: membres, groupes: Set(groupes.map(\.id)), instant: lecture.instant)
        // Écrans et bureaux comparés même pendant une suspension : un écran retiré puis rendu pendant le
        // réveil efface tout aussi.
        let ecransChanges = ecransVus.map { $0 != lecture.ecrans } ?? false
        let bureauDisparu = ordinairesVus.map { !lecture.ordinaires.isSuperset(of: $0) } ?? false
        if ecransChanges || bureauDisparu {
            toutEffacer()
        }
        ordinairesVus = lecture.ordinaires
        ecransVus = lecture.ecrans
        guard lecture.instant >= suspenduJusqua else { return SortiesBureaux() }
        var lusSur: [CGWindowID: [UInt64]] = [:]
        for (bureau, fenetres) in lecture.parBureau {
            for fenetre in fenetres where membres.contains(fenetre) {
                lusSur[fenetre, default: []].append(bureau)
            }
        }
        var sorties = SortiesBureaux()
        for groupe in groupes {
            var lus: [CGWindowID: UInt64] = [:]
            for id in groupe.ids {
                guard let bureaux = lusSur[id], bureaux.count == 1, let bureau = bureaux.first else { continue }
                // Hors de sa place : un déplacement, à confirmer par macOS (sur un seul bureau).
                if let place = places[id], place != bureau, let selonMacOS = bureauxDe(id), selonMacOS.count > 1 {
                    continue
                }
                lus[id] = bureau
            }
            lire(groupe, lus: lus, instant: lecture.instant, recence: lecture.recence, sorties: &sorties)
        }
        return sorties
    }

    private mutating func lire(
        _ groupe: GroupeFenetres,
        lus: [CGWindowID: UInt64],
        instant: Double,
        recence: [CGWindowID: Int],
        sorties: inout SortiesBureaux
    ) {
        for id in groupe.ids where lus[id] == nil {
            ailleurs[id] = nil
        }
        guard let ancreActuelle = ancre[groupe.id] else {
            // Première lecture : l'ancre et les places sont notées, rien n'est jugé. Une fenêtre que la
            // barre vient de déposer ailleurs (juste avant une suspension) ne vote pas : elle sortira à la
            // lecture suivante au lieu d'emporter l'ancre.
            let restees = lus.filter { depots[$0.key]?.bureau != $0.value }
            guard let initiale = Self.bureauInitial(restees.isEmpty ? lus : restees, recence: recence)
            else { return }
            ancre[groupe.id] = initiale
            for (id, bureau) in lus where places[id] == nil {
                places[id] = bureau
            }
            return
        }
        var jugees = lus
        for (id, bureau) in lus where places[id] == nil {
            // Fenêtre nouvelle dans le groupe : sa place est notée, rien n'est jugé.
            places[id] = bureau
            jugees[id] = nil
        }
        deposer(&jugees, ancre: ancreActuelle, sorties: &sorties)
        let deposees = sorties.bureaux.keys.contains(where: groupe.contient)
        guard deposees || !suivre(groupe, lus: lus, ancre: ancreActuelle, instant: instant) else { return }
        suites[groupe.id] = nil
        for (id, bureau) in jugees {
            juger(id, sur: bureau, ancre: ancreActuelle, instant: instant, sorties: &sorties)
        }
    }

    /// Fenêtres déposées par la barre et lues sur ce bureau : elles sortent tout de suite (hors de l'ancre).
    private mutating func deposer(_ jugees: inout [CGWindowID: UInt64], ancre: UInt64, sorties: inout SortiesBureaux) {
        for (id, bureau) in jugees {
            guard let depot = depots[id], depot.bureau == bureau else { continue }
            depots[id] = nil
            places[id] = bureau
            ailleurs[id] = nil
            jugees[id] = nil
            if bureau != ancre {
                sorties.bureaux[id] = bureau
                sorties.parLaBarre.insert(id)
            }
        }
    }

    /// Tout le groupe lu (au moins deux fenêtres) ensemble sur un même autre bureau : il suit (son ancre
    /// change, une fois sûr). Une fenêtre réduite ou en plein écran, non lue, n'empêche pas de suivre.
    /// Faux si ce n'est pas le cas (ses fenêtres sont jugées une à une).
    private mutating func suivre(
        _ groupe: GroupeFenetres,
        lus: [CGWindowID: UInt64],
        ancre actuelle: UInt64,
        instant: Double
    ) -> Bool {
        let ensemble = Set(lus.values)
        guard lus.count >= EtatGroupes.minimumMembres, ensemble.count == 1, let commun = ensemble.first,
              commun != actuelle
        else {
            return false
        }
        let suite = Self.compter(suites[groupe.id], bureau: commun, instant: instant)
        for id in groupe.ids {
            ailleurs[id] = nil
        }
        if Self.confirme(suite, instant: instant) {
            ancre[groupe.id] = commun
            suites[groupe.id] = nil
            for id in groupe.ids {
                places[id] = commun
            }
        } else {
            suites[groupe.id] = suite
        }
        return true
    }

    /// Une fenêtre lue hors de sa place : compte des lectures, et sortie une fois sûre (hors de l'ancre).
    private mutating func juger(
        _ id: CGWindowID,
        sur bureau: UInt64,
        ancre: UInt64,
        instant: Double,
        sorties: inout SortiesBureaux
    ) {
        guard let place = places[id], bureau != place else {
            ailleurs[id] = nil
            return
        }
        let vue = Self.compter(ailleurs[id], bureau: bureau, instant: instant)
        guard Self.confirme(vue, instant: instant) else {
            ailleurs[id] = vue
            return
        }
        ailleurs[id] = nil
        places[id] = bureau
        if bureau != ancre {
            sorties.bureaux[id] = bureau
        }
    }

    private static func compter(_ precedente: Ailleurs?, bureau: UInt64, instant: Double) -> Ailleurs {
        guard let precedente, precedente.bureau == bureau else {
            return Ailleurs(bureau: bureau, lectures: 1, depuis: instant)
        }
        return Ailleurs(bureau: bureau, lectures: precedente.lectures + 1, depuis: precedente.depuis)
    }

    private static func confirme(_ vue: Ailleurs, instant: Double) -> Bool {
        vue.lectures >= lecturesRequises && instant - vue.depuis >= dureeMinimale
    }

    /// Oublie les fenêtres sorties ou disparues, les groupes dissous et les dépôts trop vieux.
    private mutating func oublier(horsDe membres: Set<CGWindowID>, groupes: Set<UUID>, instant: Double) {
        places = places.filter { membres.contains($0.key) }
        ailleurs = ailleurs.filter { membres.contains($0.key) }
        depots = depots.filter { membres.contains($0.key) && instant - $0.value.instant <= Self.dureeDepot }
        ancre = ancre.filter { groupes.contains($0.key) }
        suites = suites.filter { groupes.contains($0.key) }
    }

    /// Bureau d'un groupe à sa première lecture : celui de la plupart de ses fenêtres lues, sinon celui
    /// de la plus récente, sinon le plus petit numéro ; `nil` si aucune n'est lue.
    static func bureauInitial(_ lus: [CGWindowID: UInt64], recence: [CGWindowID: Int]) -> UInt64? {
        var comptes: [UInt64: Int] = [:]
        for bureau in lus.values {
            comptes[bureau, default: 0] += 1
        }
        guard let plus = comptes.values.max() else { return nil }
        let exAequo = Set(comptes.filter { $0.value == plus }.keys)
        if exAequo.count == 1 {
            return exAequo.first
        }
        let plusRecente = lus.filter { exAequo.contains($0.value) }.max { gauche, droite in
            let rangGauche = recence[gauche.key] ?? 0
            let rangDroite = recence[droite.key] ?? 0
            return rangGauche == rangDroite ? gauche.value > droite.value : rangGauche < rangDroite
        }
        return plusRecente?.value ?? exAequo.min()
    }
}
