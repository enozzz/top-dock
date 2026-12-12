import CoreGraphics
import Foundation

/// Derniers points de la souris sur une barre (coordonnées d'AppKit), pour savoir où elle va, comme pour un
/// sous-menu : vers le panneau des aperçus, en biais, elle peut traverser une autre pastille sans que les aperçus
/// changent ; le long de la barre, ou en remontant, ils suivent aussitôt la pastille où elle arrive.
struct TrajetSouris: Equatable {
    /// Points gardés : le plus ancien sert de départ (quelques mouvements, quelques dizaines de millisecondes).
    static let longueur = 4
    /// Après un arrêt plus long, les points d'avant ne disent plus où elle va : oubliés.
    static let fraicheur: TimeInterval = 0.1
    /// Marge de chaque côté du panneau : une souris qui vise son bord y va encore.
    static let tolerance: CGFloat = 8
    /// Descente minimale par point parcouru en largeur (environ 11°) : sous un panneau large et proche, le
    /// triangle est presque plat, et une main qui dérive un peu le long de la barre ne va pas pour autant au
    /// panneau.
    static let pente: CGFloat = 0.2
    /// Course minimale pour suivre aussitôt : en deçà, la souris tremble sur la frontière de deux pastilles, et
    /// la visée évite que les aperçus passent de l'une à l'autre à chaque tremblement.
    static let course: CGFloat = 3

    private struct Point: Equatable {
        let position: CGPoint
        let instant: TimeInterval
    }

    private var suite: [Point] = []

    var points: [CGPoint] {
        suite.map(\.position)
    }

    /// `instant` : en secondes, sur une horloge qui ne recule pas (celle du système par défaut).
    mutating func noter(_ point: CGPoint, instant: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard suite.last?.position != point else { return }
        suite.removeAll { instant - $0.instant > Self.fraicheur || $0.instant > instant }
        suite.append(Point(position: point, instant: instant))
        if suite.count > Self.longueur {
            suite.removeFirst(suite.count - Self.longueur)
        }
    }

    mutating func oublier() {
        suite.removeAll()
    }

    /// La souris se déplace franchement (au moins `course`) sans aller vers le panneau `cadre` : le long de la
    /// barre, ou en remontant. Sans assez de points (arrêt, arrivée sur la barre), non : la visée décide.
    func suivreAussitot(_ cadre: CGRect) -> Bool {
        guard let depart = points.first, let point = points.last, points.count >= 2 else { return false }
        return hypot(point.x - depart.x, point.y - depart.y) >= Self.course && !versLePanneau(cadre)
    }

    /// La souris descend vers le haut du panneau `cadre` (coordonnées d'AppKit, panneau sous la barre) : depuis le
    /// plus ancien point gardé, elle est entrée dans le triangle qu'il forme avec les deux coins hauts du panneau,
    /// élargis de la tolérance, en descendant d'au moins `pente`. Immobile, sans assez de points, le long de la
    /// barre ou en remontant : non.
    func versLePanneau(_ cadre: CGRect) -> Bool {
        guard points.count >= 2, let depart = points.first, let point = points.last, !cadre.isEmpty else {
            return false
        }
        let haut = cadre.maxY
        let descente = depart.y - point.y
        guard descente > 0, descente >= Self.pente * abs(point.x - depart.x), depart.y > haut else { return false }
        let gauche = CGPoint(x: cadre.minX - Self.tolerance, y: haut)
        let droite = CGPoint(x: cadre.maxX + Self.tolerance, y: haut)
        return Self.dans(point, triangle: depart, gauche, droite)
    }

    /// `point` dans le triangle `sommet`, `gauche`, `droite` (bords compris) : du même côté de ses trois bords.
    private static func dans(
        _ point: CGPoint,
        triangle sommet: CGPoint,
        _ gauche: CGPoint,
        _ droite: CGPoint
    ) -> Bool {
        let cotes = [(sommet, gauche), (gauche, droite), (droite, sommet)].map { debut, fin in
            (point.x - fin.x) * (debut.y - fin.y) - (debut.x - fin.x) * (point.y - fin.y)
        }
        return !(cotes.contains { $0 < 0 } && cotes.contains { $0 > 0 })
    }
}
