import CoreGraphics
import Foundation

/// Cible ouverte dans la pastille d'origine pendant un glisser-déposer.
enum GenreCible: String, Equatable, CaseIterable, Sendable {
    /// Tout à gauche : une nouvelle fenêtre de l'app (logo seul), ou « Dupliquer le groupe ».
    case dupliquer
    /// Juste à gauche de la poubelle, pour un groupe : le dissoudre sans fermer ses fenêtres.
    case cisaille
    /// Juste à gauche de la poubelle, pour un logo groupé pris seul (⌥) : le sortir de son groupe.
    case sortir
    /// Tout à droite : fermer la fenêtre, le groupe ou la sélection.
    case poubelle

    /// Symbole SF Symbols de la cible.
    var symbole: String {
        switch self {
        case .dupliquer: "plus.square.on.square"
        case .cisaille: "scissors"
        case .sortir: "rectangle.stack.badge.minus"
        case .poubelle: "trash"
        }
    }
}

/// Où un objet glissé serait déposé. Le logo ne sort jamais de sa pastille (une fenêtre ne change pas de
/// bureau par la barre : aucune API sans désactiver SIP) ; ses cibles sont dans la pastille même.
enum CibleDepot: Equatable {
    /// Nulle part : relâché ici, le logo revient à sa place.
    case aucune
    /// Une cible de la pastille (dupliquer, cisaille, poubelle).
    case cible(GenreCible)
    /// Un logo seul (hors groupe) de la pastille : les deux fenêtres forment un groupe.
    case logo(CGWindowID)
    /// Un groupe de la pastille, visé n'importe où sur son fond commun (logos et espaces entre eux) :
    /// l'objet y entre (`nom` : celui du groupe au début du geste, pour l'étiquette et le diagnostic).
    case groupe(UUID, nom: String)

    /// Un logo ou un groupe : il ne devient cible qu'après un arrêt au-dessus de lui (`arretSurLogo`).
    var receveur: Bool {
        switch self {
        case .groupe, .logo: true
        case .aucune, .cible: false
        }
    }
}

/// Ce que le choix de la cible sait de la pastille d'origine, figé au début du geste, cibles ouvertes
/// (coordonnées du haut).
struct GeometrieGeste: Equatable {
    struct ZoneCible: Equatable {
        let genre: GenreCible
        /// Cadre de la cible affichée.
        let cadre: CGRect
        /// Abscisses où elle est visée : jusqu'à la moitié des écarts, et jusqu'au bord de la pastille
        /// pour la première et la dernière.
        let zone: ClosedRange<CGFloat>
    }

    struct ZoneLogo: Equatable {
        let id: CGWindowID
        let cadre: CGRect
    }

    /// Fond commun d'un groupe receveur (une suite de ses logos contigus) : tout ce cadre le vise.
    struct ZoneGroupe: Equatable {
        let id: UUID
        let nom: String
        let cadre: CGRect
    }

    /// Cadre de la pastille d'origine, cibles ouvertes : le centre du fantôme y reste.
    let pastille: CGRect
    let cibles: [ZoneCible]
    /// Logos seuls (hors groupe) qui peuvent recevoir l'objet : ni lui-même, ni un logo groupé (son
    /// groupe est visé par sa zone).
    let logos: [ZoneLogo]
    /// Groupes de la pastille où l'objet peut entrer (ni le sien, ni un groupe plein).
    var groupes: [ZoneGroupe] = []
}

/// Choix de la cible d'un dépôt. Logique pure.
enum ChoixCible {
    /// Le point borné au cadre : le centre du fantôme suit la souris sans sortir de la pastille, collé
    /// aux bords quand elle en sort.
    static func borner(_ point: CGPoint, dans cadre: CGRect) -> CGPoint {
        CGPoint(x: min(max(point.x, cadre.minX), cadre.maxX), y: min(max(point.y, cadre.minY), cadre.maxY))
    }

    /// Cible sous le centre du fantôme (`point`, déjà borné) : une cible de la pastille, sinon le groupe
    /// dont le fond commun contient son abscisse (logos et espaces entre eux compris), sinon le logo dont
    /// le cadre la contient (le plus proche si deux se chevauchent), sinon rien.
    static func cible(en point: CGPoint, geometrie: GeometrieGeste) -> CibleDepot {
        if let cible = geometrie.cibles.first(where: { $0.zone.contains(point.x) }) {
            return .cible(cible.genre)
        }
        if let groupe = geometrie.groupes.first(where: { $0.cadre.minX <= point.x && point.x <= $0.cadre.maxX }) {
            return .groupe(groupe.id, nom: groupe.nom)
        }
        let visees = geometrie.logos.filter { $0.cadre.minX <= point.x && point.x <= $0.cadre.maxX }
        guard let logo = visees.min(by: { abs($0.cadre.midX - point.x) < abs($1.cadre.midX - point.x) }) else {
            return .aucune
        }
        return .logo(logo.id)
    }

    /// Zones des cibles d'après leurs cadres (coordonnées du haut) et celui de la pastille.
    static func zones(_ cibles: [(GenreCible, CGRect)], pastille: CGRect) -> [GeometrieGeste.ZoneCible] {
        let demiEcart = ParametresMiseEnPage.ecartCibles / 2
        let premiere = cibles.map(\.1.minX).min()
        let derniere = cibles.map(\.1.maxX).max()
        return cibles.map { genre, cadre in
            // La plus à gauche (à gauche du milieu) va jusqu'au bord gauche, la plus à droite jusqu'au bord
            // droit : la souris poussée au bout de la pastille la vise.
            let auBordGauche = cadre.minX == premiere && cadre.midX < pastille.midX
            let auBordDroit = cadre.maxX == derniere && cadre.midX >= pastille.midX
            let debut = auBordGauche ? pastille.minX : cadre.minX - demiEcart
            let fin = auBordDroit ? pastille.maxX : cadre.maxX + demiEcart
            return GeometrieGeste.ZoneCible(genre: genre, cadre: cadre, zone: debut ... max(debut, fin))
        }
    }
}
