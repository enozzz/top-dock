import CoreGraphics
import Foundation

/// Masquage automatique de Top Dock (réglage `masquageAutomatique`), calqué sur celui
/// du Dock : la barre de chaque écran reste cachée et apparaît quand la souris touche le bord haut de l'écran dans la
/// largeur de sa place (pas au-dessus des menus ni des icônes), après `delaiApparition`, ou quand on glisse une
/// fenêtre vers ses pastilles. Elle se cache `delaiDisparition` après que la souris a quitté la barre et ses aperçus,
/// jamais tant que quelque chose la retient (`Retenues`). Chaque écran est indépendant.
///
/// Cachée, la barre garde sa place et sa disposition : seule sa fenêtre bouge (`decalage`, `alpha`), et elle revient
/// exactement où elle était. Ici, le calcul pur ; les fenêtres et la souris sont dans
/// `BarresController+MasquageAutomatique`.
struct MasquageAutomatique {
    /// Où en est la barre d'un écran.
    enum Phase: String, Equatable {
        case cachee = "caché"
        case apparition
        case affichee = "affiché"
        case disparition
    }

    /// Façon d'apparaître et de disparaître, choisie à chaque fois (`style`).
    enum Style: Equatable {
        /// La fenêtre glisse vers le haut, hors de l'écran, comme le Dock vers le bas.
        case glissement
        /// Fondu sur place : « Réduire les animations », ou un écran posé au-dessus (la fenêtre qui remonterait y
        /// apparaîtrait, le bord haut n'y étant pas un mur).
        case fondu
        /// Mode performance : d'un coup.
        case instantane
    }

    /// Pourquoi la barre apparaît (journal d'activité).
    enum Raison: String {
        case bordHaut = "souris au bord haut"
        case retourSouris = "souris revenue sur la barre"
        case glissementFenetre = "fenêtre glissée vers la barre"
        case suspendu = "masquage suspendu"
        case message = "message affiché"
        case reglageCoupe = "masquage coupé"
    }

    /// Ce qui garde la barre affichée, la souris partie ou non.
    struct Retenues: Equatable {
        var sourisDessus = false
        var menuOuvert = false
        var geste = false
        var glissementFenetre = false
        var selection = false
        var tirage = false
        var renommage = false
        var operation = false
        var survol = false
        var bulle = false

        /// La première raison de rester affichée (journal et diagnostic) ; `nil` : la barre peut se cacher.
        var raison: String? {
            let raisons: [(Bool, String)] = [
                (sourisDessus, "souris sur la barre ou ses aperçus"),
                (menuOuvert, "menu ouvert"),
                (geste, "geste en cours"),
                (glissementFenetre, "fenêtre glissée"),
                (selection, "sélection"),
                (tirage, "endroit tiré"),
                (renommage, "renommage"),
                (operation, "opération en cours"),
                (survol, "survol en cours"),
                (bulle, "message affiché"),
            ]
            return raisons.first { $0.0 }?.1
        }
    }

    // MARK: Durées (à ajuster ici, les essais les suivent)

    /// Pause de la souris au bord haut avant d'apparaître, presque immédiate comme le Dock sans délai : juste de quoi
    /// ne pas surgir quand la souris traverse le bord vers un autre écran ou le longe (`rayonPause`).
    static let delaiApparition: Duration = .milliseconds(50)
    /// Pause après le départ de la souris : la barre part presque aussitôt. Les aperçus et le passage qui y mène
    /// comptent comme la barre, un menu ou une bulle la retiennent : rien n'a besoin de plus.
    static let delaiDisparition: Duration = .milliseconds(100)
    /// Glissement vers le bas à l'apparition, vers le haut à la disparition.
    static let dureeGlissement: TimeInterval = 0.12
    /// Fondu sur place (« Réduire les animations », sous un autre écran).
    static let dureeFondu: TimeInterval = 0.1
    /// Bande du bord haut où la souris fait apparaître la barre : collée au bord, ou un peu plus large sous un autre
    /// écran (la souris y passe au lieu de s'y coller).
    static let bande: CGFloat = 2
    static let bandeSousUnEcran: CGFloat = 6
    /// Sous ce mouvement depuis l'apparition, la souris n'a pas bougé : rien n'est survolé (`BarreVue`).
    static let seuilMouvement: CGFloat = 3
    /// Première entrée sur une pastille après une apparition sous la souris : au moins ce délai avant de montrer son
    /// bureau (`delaiEntree`). Redescendre de la barre pour la quitter, ou la traverser, ne change pas de bureau.
    static let delaiPremierSurvol: TimeInterval = 0.25
    /// La pause au bord haut reprend de zéro quand la souris sort de ce rayon : glisser le long du bord, des menus
    /// vers les icônes, ne fait rien apparaître (comme `ArretCurseur`, en plus large : la souris s'arrête au bord).
    static let rayonPause: CGFloat = 8
    /// En deçà, la partie de la place entre les menus et les icônes ne suffit pas à viser : toute la barre compte.
    static let largeurMinZone: CGFloat = 24

    // MARK: État, par écran

    var phases: [String: Phase] = [:]
    /// De 0 (cachée) à 1 (affichée).
    var progressions: [String: CGFloat] = [:]
    var styles: [String: Style] = [:]
    var apparitions: [String: Task<Void, Never>] = [:]
    var disparitions: [String: Task<Void, Never>] = [:]
    var animations: [String: Task<Void, Never>] = [:]
    /// Écrans sous un autre écran (relus à chaque rafraîchissement, pas à chaque mouvement de la souris).
    var sousUnEcran: Set<String> = []
    /// Dernière raison notée de rester affichée, par écran (le journal ne la répète pas).
    var retenues: [String: String] = [:]
    /// Où la pause au bord haut a commencé, par écran (`rayonPause`).
    var departsPause: [String: CGPoint] = [:]
    /// Écrans dont la barre vient d'apparaître sous la souris : leur première entrée attend `delaiPremierSurvol`.
    var premierSurvol: Set<String> = []
    /// Écrans où Mission Control a empêché l'apparition : rien n'est retenté avant que la souris quitte le bord.
    var refusMissionControl: Set<String> = []
    /// Animation en cours par écran (son numéro : une horloge d'une animation remplacée ou oubliée s'arrête
    /// d'elle-même),
    /// et de quoi arrêter son horloge d'images (`ImagesMasquage`).
    var images: [String: Int] = [:]
    var compteurImages = 0
    var arretsImages: [String: () -> Void] = [:]

    /// Oublie un écran (barre retirée), ou tous.
    mutating func oublier(_ identifiant: String? = nil) {
        let garder = { (cle: String) in identifiant.map { $0 != cle } ?? false }
        for (cle, tache) in apparitions where !garder(cle) {
            tache.cancel()
        }
        for (cle, tache) in disparitions where !garder(cle) {
            tache.cancel()
        }
        for (cle, tache) in animations where !garder(cle) {
            tache.cancel()
        }
        apparitions = apparitions.filter { garder($0.key) }
        disparitions = disparitions.filter { garder($0.key) }
        animations = animations.filter { garder($0.key) }
        phases = phases.filter { garder($0.key) }
        progressions = progressions.filter { garder($0.key) }
        styles = styles.filter { garder($0.key) }
        retenues = retenues.filter { garder($0.key) }
        departsPause = departsPause.filter { garder($0.key) }
        premierSurvol = premierSurvol.filter(garder)
        refusMissionControl = refusMissionControl.filter(garder)
        images = images.filter { garder($0.key) }
        for (cle, arret) in arretsImages where !garder(cle) {
            arret()
        }
        arretsImages = arretsImages.filter { garder($0.key) }
    }

    // MARK: Calcul pur

    /// Abscisses du bord haut qui font apparaître la barre : sa place au repos `repos`, sans ce qui passe sur les menus
    /// ou les icônes (`libre`, la place entre eux) ; toute la barre si ce qui reste est trop étroit pour viser.
    static func zone(repos: ClosedRange<CGFloat>, libre: ClosedRange<CGFloat>) -> ClosedRange<CGFloat> {
        let debut = max(repos.lowerBound, libre.lowerBound)
        let fin = min(repos.upperBound, libre.upperBound)
        return fin - debut >= largeurMinZone ? debut ... fin : repos
    }

    /// La souris `souris` (coordonnées d'AppKit) touche le bord haut de l'écran `ecran` dans `zone` : dans la `bande`
    /// du haut, le bord compris (la souris collée en haut est exactement à `maxY`).
    static func auBord(_ souris: CGPoint, ecran: CGRect, zone: ClosedRange<CGFloat>, bande: CGFloat) -> Bool {
        souris.y <= ecran.maxY && souris.y >= ecran.maxY - bande && souris.x >= zone.lowerBound
            && souris.x < zone.upperBound
    }

    /// La souris `souris` est encore dans le rayon de la pause commencée en `depart` (`nil` : aucune).
    static func arretee(_ souris: CGPoint, depuis depart: CGPoint?) -> Bool {
        guard let depart else { return false }
        return hypot(souris.x - depart.x, souris.y - depart.y) <= rayonPause
    }

    static func style(performance: Bool, animationsReduites: Bool, sousUnEcran: Bool) -> Style {
        if performance {
            return .instantane
        }
        return animationsReduites || sousUnEcran ? .fondu : .glissement
    }

    static func duree(_ style: Style) -> TimeInterval {
        switch style {
        case .glissement: dureeGlissement
        case .fondu: dureeFondu
        case .instantane: 0
        }
    }

    /// Avancée adoucie (au départ et à l'arrivée) d'une animation au `temps` de 0 à 1.
    static func adoucie(_ temps: Double) -> CGFloat {
        let borne = min(1, max(0, temps))
        return CGFloat(borne * borne * (3 - 2 * borne))
    }

    /// Remontée de la fenêtre (vers les y croissants) à la `progression` donnée, sur une `course` (du bas de la fenêtre
    /// au bord haut de l'écran). Elle garde un point sur son écran : entièrement au-dessus, le serveur de fenêtres
    /// pourrait la rattacher à un autre écran ; ce point est transparent (`alpha`) et ne reçoit rien.
    static func decalage(progression: CGFloat, style: Style, course: CGFloat) -> CGFloat {
        guard style == .glissement else { return 0 }
        // Au point entier : AppKit arrondit l'origine d'une fenêtre, un cadre fractionnaire ne serait jamais atteint.
        return ((1 - min(1, max(0, progression))) * max(0, course - 1)).rounded()
    }

    /// Opacité de la fenêtre : transparente une fois cachée, quel que soit le style, et suivant la progression en
    /// fondu.
    static func alpha(progression: CGFloat, style: Style, phase: Phase) -> CGFloat {
        guard phase != .cachee else { return 0 }
        return style == .glissement ? 1 : min(1, max(0, progression))
    }
}
