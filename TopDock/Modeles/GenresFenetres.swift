import CoreGraphics

/// Genre d'une fenêtre, lu par l'accessibilité (son sous-rôle) : une fenêtre normale a son logo ; une
/// fenêtre secondaire (dialogue, palette flottante, Coup d'œil) est rattachée au logo de son app
/// (`RattachementSecondaires`) ; une fenêtre exclue (menu déroulant, bulle, panneau surgissant) n'a jamais
/// de logo.
enum GenreFenetre: Equatable, Sendable {
    case normale
    case dialogue
    case flottante
    /// Coup d'œil (aperçu d'un fichier, processus à part) : rattaché à l'app au premier plan quand il est
    /// apparu (`hote`), sinon au Finder.
    case coupDOeil(hote: pid_t?)
    case exclue

    var estSecondaire: Bool {
        switch self {
        case .coupDOeil, .dialogue, .flottante: true
        case .exclue, .normale: false
        }
    }

    /// Mot de la ligne `Secondaires` de `--diagnostic`.
    var nomDiagnostic: String {
        switch self {
        case .normale: "normale"
        case .dialogue: "dialogue"
        case .flottante: "flottante"
        case .coupDOeil: "coup d'œil"
        case .exclue: "exclue"
        }
    }
}

/// Ce qu'est l'app d'une fenêtre : sa politique d'activation, et si c'est Coup d'œil.
enum NatureApp: Equatable, Sendable {
    /// App ordinaire, avec son icône dans le Dock.
    case reguliere
    /// App de la barre de menus (Stats, Proton VPN…) ou sans interface : seules ses fenêtres normales
    /// avec un titre ont un logo, jamais ses menus déroulants ni ses panneaux surgissants.
    case barreDeMenus
    /// Coup d'œil (`com.apple.quicklook…`).
    case coupDOeil
}

/// Ce que l'accessibilité dit d'une fenêtre trouvée dans la liste de son app.
struct LectureAX: Equatable, Sendable {
    let sousRole: String?
    let titre: String?
}

/// Règle de Top Dock : quelles fenêtres des bureaux ont un logo, et de quel genre. Pur.
enum ClasseurFenetres {
    /// Couches lues : les fenêtres ordinaires (0), flottantes (3, `NSFloatingWindowLevel`) et des
    /// panneaux modaux (8, `NSModalPanelWindowLevel`). Jamais celles du bureau (widgets, fond, icônes),
    /// des menus, de la barre de menus ni des panneaux surgissants (101 et plus).
    static let couches: Set<Int> = [0, 3, 8]
    /// Identifiants de bundle de Coup d'œil (`qlmanage`, `QuickLookUIService`…).
    static let prefixeCoupDOeil = "com.apple.quicklook"

    // Sous-rôles d'accessibilité (`kAXStandardWindowSubrole`…), en texte : règle pure, sans AppKit.
    static let fenetreStandard = "AXStandardWindow"
    static let dialogues: Set<String> = ["AXDialog", "AXSystemDialog"]
    static let flottantes: Set<String> = ["AXFloatingWindow", "AXSystemFloatingWindow"]

    /// Une fenêtre qui peut avoir un logo : d'une couche lue, au moins 80 × 60 pt, visible.
    static func estCandidate(_ description: DescriptionFenetre) -> Bool {
        couches.contains(description.couche) && description.cadre.width >= 80 && description.cadre.height >= 60
            && description.opacite > 0
    }

    /// Genre d'une fenêtre que l'accessibilité a trouvée (`ax`) ou pas (`nil` : bureau non affiché, app
    /// qui ne répond pas, ou pas d'autorisation). Sans réponse, la règle d'avant : couche 0, normale ;
    /// sinon exclue (rien n'est montré qu'on ne sait pas lire). Une app de la barre de menus n'a de logo
    /// que pour ses fenêtres titrées (ses réglages, même dans un panneau) : un menu déroulant n'a pas de
    /// titre.
    static func genre(couche: Int, nature: NatureApp, ax: LectureAX?, appDevant: pid_t?) -> GenreFenetre {
        if nature == .coupDOeil {
            return .coupDOeil(hote: appDevant)
        }
        guard let ax else {
            return couche == 0 ? .normale : .exclue
        }
        let montree = nature == .reguliere || !(ax.titre ?? "").isEmpty
        switch ax.sousRole {
        case fenetreStandard:
            return montree ? .normale : .exclue
        case let sousRole? where dialogues.contains(sousRole):
            return montree ? .dialogue : .exclue
        case let sousRole? where flottantes.contains(sousRole):
            return montree ? .flottante : .exclue
        default:
            // Sous-rôle inconnu (`AXUnknown`, fenêtre d'un jeu ou d'Electron) : comme avant pour une app
            // ordinaire, de couche 0 ; jamais pour une app de la barre de menus.
            return couche == 0 && nature == .reguliere ? .normale : .exclue
        }
    }

    /// La réponse peut changer bientôt : une fenêtre d'une app de la barre de menus encore sans titre (ses
    /// réglages qui s'ouvrent) est redemandée, comme une app qui n'a pas répondu.
    static func estProvisoire(_ genre: GenreFenetre, nature: NatureApp, ax: LectureAX) -> Bool {
        genre == .exclue && nature == .barreDeMenus && (ax.titre ?? "").isEmpty
            && ax.sousRole.map { $0 == fenetreStandard || dialogues.contains($0) || flottantes.contains($0) } == true
    }
}

/// Genres déjà lus, gardés d'une lecture à l'autre (lus une fois par fenêtre, comme `SuiviReduites`) :
/// seules les nouvelles fenêtres affichées sont demandées à l'accessibilité. Une app sans réponse sûre
/// n'est redemandée que si ses fenêtres à lire changent, ou après un délai qui double (5 s, puis jusqu'à
/// 5 min) : une app figée ou absente de l'accessibilité (jeu, Java) n'est pas réveillée à chaque lecture.
struct SuiviGenres: Equatable, Sendable {
    struct Echec: Equatable, Sendable {
        var fenetres: Set<CGWindowID>
        var prochaine: Double
        var delai: Double
    }

    static let premierDelai: Double = 5
    static let delaiMaximal: Double = 300

    /// Absences d'une fenêtre affichée dans la réponse de son app : l'accessibilité ne voit que le bureau
    /// affiché, qui a pu changer entre les deux lectures. Le genre n'est gardé qu'après `absencesGardees`.
    static let absencesGardees = 3

    var genres: [CGWindowID: GenreFenetre] = [:]
    var absences: [CGWindowID: Int] = [:]
    /// Nature de l'app de chaque processus encore présent (lue une fois).
    var natures: [pid_t: NatureApp] = [:]
    var echecs: [pid_t: Echec] = [:]

    /// L'app `pid` est à redemander pour `fenetres` à l'instant `instant`.
    func aRedemander(_ pid: pid_t, fenetres: Set<CGWindowID>, instant: Double) -> Bool {
        guard let echec = echecs[pid] else { return true }
        return !fenetres.isSubset(of: echec.fenetres) || instant >= echec.prochaine
    }

    /// Note une réponse incomplète de `pid` à `instant` : le délai double s'il n'est pas le premier.
    mutating func noterEchec(_ pid: pid_t, fenetres: Set<CGWindowID>, instant: Double, ancien: Echec?) {
        let delai = ancien.map { min($0.delai * 2, Self.delaiMaximal) } ?? Self.premierDelai
        echecs[pid] = Echec(fenetres: fenetres.union(ancien?.fenetres ?? []), prochaine: instant + delai, delai: delai)
    }
}
