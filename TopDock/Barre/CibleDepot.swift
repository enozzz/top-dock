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

/// Où un objet glissé serait déposé. Le logo reste dans sa pastille, où sont ses cibles, sauf au-dessus de
/// la pastille d'un autre bureau, où il va (sa fenêtre y sera envoyée).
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
    /// La pastille d'un autre bureau, dans la barre `barre` (une pastille d'un autre écran comprise) : les
    /// fenêtres prises y sont envoyées, sans changer le bureau affiché.
    case bureau(barre: String, bureau: UInt64)

    /// Le bureau visé par la pastille d'un autre bureau, `nil` pour toute autre cible.
    var bureauVise: UInt64? {
        if case let .bureau(_, bureau) = self {
            bureau
        } else {
            nil
        }
    }

    /// Un logo ou un groupe : il ne devient cible qu'après un arrêt au-dessus de lui (`arretSurLogo`).
    var receveur: Bool {
        switch self {
        case .groupe, .logo: true
        case .aucune, .bureau, .cible: false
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
    /// Pastilles des autres bureaux où envoyer ce qui est pris, dans toutes les barres (vide si l'envoi
    /// n'est pas possible).
    var bureaux: [ZoneBureau] = []

    /// La pastille d'un autre bureau : sa zone va du haut de l'écran à un peu sous la pastille, sur sa
    /// largeur et la moitié de l'écart avec ses voisines où l'on peut aussi envoyer (`ChoixCible.jointives`).
    struct ZoneBureau: Equatable {
        let barre: String
        let bureau: UInt64
        var zone: CGRect
    }

    /// La pastille d'un autre bureau sous la souris (point non borné), hors de la pastille d'origine.
    func bureau(sous point: CGPoint) -> ZoneBureau? {
        guard !pastille.contains(point) else { return nil }
        return bureaux.first { $0.zone.minX <= point.x && point.x < $0.zone.maxX && $0.zone.minY <= point.y
            && point.y <= $0.zone.maxY
        }
    }
}

/// Choix de la cible d'un dépôt. Logique pure.
enum ChoixCible {
    /// Sous la pastille d'un autre bureau, jusqu'où sa zone descend (comme les receveurs).
    static let toleranceSousBureau: CGFloat = 10
    /// Une pastille voisine de celle d'origine n'est visée qu'à cette distance de son bord : un logo poussé
    /// au bout de sa pastille, ou une souris qui la dépasse un peu, ne l'envoie pas ailleurs. Du côté d'une
    /// cible à maintien (poubelle, dupliquer), toute la tolérance de la cible au-delà du bord lui reste.
    static let ecartBureauVoisin: CGFloat = 8

    /// Retrait des pastilles voisines de chaque côté de la pastille d'origine : la tolérance d'une cible à
    /// maintien (`tolerance`) du côté où elle touche le bord, `ecartBureauVoisin` sinon.
    static func ecartsVoisines(
        _ cibles: [GeometrieGeste.ZoneCible],
        pastille: CGRect,
        tolerance: CGFloat
    ) -> (gauche: CGFloat, droite: CGFloat) {
        let maintien = cibles.filter(\.genre.demandeMaintien)
        let gauche = maintien.contains { $0.zone.lowerBound <= pastille.minX + 0.5 }
        let droite = maintien.contains { $0.zone.upperBound >= pastille.maxX - 0.5 }
        return (
            max(ecartBureauVoisin, gauche ? tolerance : 0),
            max(ecartBureauVoisin, droite ? tolerance : 0)
        )
    }

    /// Zone d'une pastille d'un autre bureau de la même barre que la pastille d'origine (`origine`) : son
    /// côté tourné vers elle commence à l'écart voulu (`ecarts`) de son bord.
    static func zoneVoisine(
        _ zone: CGRect,
        origine: CGRect,
        ecarts: (gauche: CGFloat, droite: CGFloat)
    ) -> CGRect {
        var zone = zone
        if zone.minX >= origine.maxX {
            let debut = max(zone.minX, origine.maxX + ecarts.droite)
            zone = CGRect(x: debut, y: zone.minY, width: max(0, zone.maxX - debut), height: zone.height)
        } else if zone.maxX <= origine.minX {
            let fin = min(zone.maxX, origine.minX - ecarts.gauche)
            zone = CGRect(x: zone.minX, y: zone.minY, width: max(0, fin - zone.minX), height: zone.height)
        }
        return zone
    }

    /// Zone d'une pastille d'un autre bureau (coordonnées du haut) : sa largeur, du haut de l'écran
    /// (`hautEcran`) à `toleranceSousBureau` sous elle.
    static func zoneBureau(_ pastille: CGRect, hautEcran: CGFloat) -> CGRect {
        let haut = min(hautEcran, pastille.minY)
        return CGRect(
            x: pastille.minX,
            y: haut,
            width: pastille.width,
            height: pastille.maxY + toleranceSousBureau - haut
        )
    }

    /// Les zones des pastilles d'une barre, de gauche à droite (`nil` : une pastille où rien n'est envoyé, celle
    /// d'origine ou l'étagère), chacune étendue jusqu'au milieu de l'écart avec sa voisine : d'une pastille à la
    /// suivante, l'objet glissé vise toujours l'une des deux. Dans un écart sans cible, il reviendrait un instant
    /// au bord de sa pastille d'origine.
    static func jointives(_ zones: [GeometrieGeste.ZoneBureau?]) -> [GeometrieGeste.ZoneBureau] {
        var zones = zones
        for rang in zones.indices.dropLast() {
            guard let gauche = zones[rang], let droite = zones[rang + 1], gauche.zone.maxX < droite.zone.minX else {
                continue
            }
            let milieu = (gauche.zone.maxX + droite.zone.minX) / 2
            zones[rang]?.zone.size.width = milieu - gauche.zone.minX
            zones[rang + 1]?.zone.origin.x = milieu
            zones[rang + 1]?.zone.size.width = droite.zone.maxX - milieu
        }
        return zones.compactMap(\.self)
    }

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
