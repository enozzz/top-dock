import CoreGraphics

/// Ce que fait Top Dock quand il croise les menus ou les icônes.
enum ChevauchementZones: String, Codable, Equatable, Sendable, CaseIterable {
    /// Il se décale et se resserre pour leur laisser la place.
    case decaler
    /// Il ne bouge pas : ce qui passe dessus s'efface par un dégradé (`ZoneFondu`).
    case fondu
}

/// Ce qu'un écran peut recouvrir, et jusqu'où.
struct RecouvrementZones: Equatable, Sendable {
    var recouvrirMenus = false
    var recouvrirIcones = false
    var limiteMenus: CGFloat = 160
    var limiteIcones: CGFloat = 160
    var chevauchement = ChevauchementZones.decaler

    /// L'ordre d'importance décide du recouvrement : en fondu, il ne dépend que de ces deux options (`ZoneFondu`).
    var recouvreMenus: Bool {
        recouvrirMenus && chevauchement == .decaler
    }

    var recouvreIcones: Bool {
        recouvrirIcones && chevauchement == .decaler
    }
}

/// Décodage tolérant : un écran réglé avant le mode « fondu », ou par une version plus récente, garde le reste.
extension RecouvrementZones: Codable {
    private enum CodingKeys: String, CodingKey {
        case recouvrirMenus, recouvrirIcones, limiteMenus, limiteIcones, chevauchement
    }

    init(from decoder: Decoder) throws {
        let conteneur = try decoder.container(keyedBy: CodingKeys.self)
        func lire<T: Decodable>(_ cle: CodingKeys, _ defaut: T) -> T {
            (try? conteneur.decodeIfPresent(T.self, forKey: cle)) ?? defaut
        }
        let defaut = RecouvrementZones()
        recouvrirMenus = lire(.recouvrirMenus, defaut.recouvrirMenus)
        recouvrirIcones = lire(.recouvrirIcones, defaut.recouvrirIcones)
        limiteMenus = lire(.limiteMenus, defaut.limiteMenus)
        limiteIcones = lire(.limiteIcones, defaut.limiteIcones)
        chevauchement = lire(.chevauchement, defaut.chevauchement)
    }
}

/// Les trois zones de la barre de menus : les menus à gauche, Top Dock au milieu, les icônes à droite. Par
/// défaut, la barre reste entre les deux (`PlaceBarre`). Chaque côté peut l'autoriser à passer par-dessus,
/// jusqu'à un point seulement : les premiers menus et les dernières icônes restent visibles. Quand elle le
/// fait dépend de l'ordre d'importance (`ElementImportance.menusVisibles`, `iconesVisibles`), et le survol de
/// la partie encore visible dégage toute la zone (`BarresController+Zones`).
///
/// Décodage tolérant, comme `Reglages` : une valeur illisible prend sa valeur par défaut.
struct ReglagesZones: Codable, Equatable, Sendable {
    var recouvrirMenus = false
    var recouvrirIcones = false
    /// Points gardés visibles depuis le bord gauche (logo Apple, nom de l'app, premiers menus) : au-delà,
    /// ils sont importants et la barre ne passe pas dessus.
    var limiteMenus: CGFloat = 160
    /// Points gardés visibles depuis le bord droit (horloge, Centre de contrôle…).
    var limiteIcones: CGFloat = 160
    /// Où se place la barre dans la place qu'elle a, quand elle est plus étroite.
    var position = PositionBarre()
    /// Top Dock laisse la place aux menus et aux icônes, ou reste où il est et s'efface sur eux.
    var chevauchement = ChevauchementZones.decaler
    /// Place de chaque partie de la barre, posée en tirant ses endroits de resize (`PlacesParties`).
    var parties = PlacesParties()

    static let bornesLimite: ClosedRange<CGFloat> = 0 ... 900

    init() {}

    private enum CodingKeys: String, CodingKey {
        case recouvrirMenus, recouvrirIcones, limiteMenus, limiteIcones, position, chevauchement, parties
    }

    init(from decoder: Decoder) throws {
        let conteneur = try decoder.container(keyedBy: CodingKeys.self)
        func lire<T: Decodable>(_ cle: CodingKeys, _ defaut: T) -> T {
            (try? conteneur.decodeIfPresent(T.self, forKey: cle)) ?? defaut
        }
        let defaut = ReglagesZones()
        recouvrirMenus = lire(.recouvrirMenus, defaut.recouvrirMenus)
        recouvrirIcones = lire(.recouvrirIcones, defaut.recouvrirIcones)
        limiteMenus = lire(.limiteMenus, defaut.limiteMenus)
        limiteIcones = lire(.limiteIcones, defaut.limiteIcones)
        position = lire(.position, defaut.position)
        chevauchement = lire(.chevauchement, defaut.chevauchement)
        parties = lire(.parties, defaut.parties)
    }

    /// Les réglages qu'un écran peut remplacer d'un bloc (`SurchargesEcran`).
    var recouvrement: RecouvrementZones {
        get {
            RecouvrementZones(
                recouvrirMenus: recouvrirMenus,
                recouvrirIcones: recouvrirIcones,
                limiteMenus: limiteMenus,
                limiteIcones: limiteIcones,
                chevauchement: chevauchement
            )
        }
        set {
            recouvrirMenus = newValue.recouvrirMenus
            recouvrirIcones = newValue.recouvrirIcones
            limiteMenus = newValue.limiteMenus
            limiteIcones = newValue.limiteIcones
            chevauchement = newValue.chevauchement
        }
    }

    /// Les mêmes réglages, chaque nombre ramené dans ses bornes.
    func bornees() -> ReglagesZones {
        var zones = self
        let defaut = ReglagesZones()
        zones.limiteMenus = Reglages.borner(limiteMenus, Self.bornesLimite, defaut.limiteMenus)
        zones.limiteIcones = Reglages.borner(limiteIcones, Self.bornesLimite, defaut.limiteIcones)
        zones.position = position.bornee()
        zones.parties = parties.bornees()
        return zones
    }
}
