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
    /// Pente au-delà de laquelle la souris ne glisse plus de côté (environ 27°) : plus franche que `pente`, pour
    /// qu'une main qui tremble un peu en glissant le long d'une pastille glisse encore de côté.
    static let penteDeCote: CGFloat = 0.5
    /// Vitesse (points par seconde) à partir de laquelle la souris est lancée : d'une pastille vers ses aperçus, d'un
    /// geste vif et presque à plat (la case d'un bureau côte à côte est bien plus large que sa pastille), elle
    /// traverse la voisine dans la bande de la barre avant de descendre ; en parcourant les pastilles pour regarder
    /// leurs aperçus, elle va bien moins vite.
    static let vitesseLancee: CGFloat = 1500
    /// Vitesse sous laquelle la souris lancée ne l'est plus : elle ralentit pour s'arrêter.
    static let vitesseRelachee: CGFloat = 500

    private struct Point: Equatable {
        let position: CGPoint
        let instant: TimeInterval
    }

    private var suite: [Point] = []
    /// Lancée (`vitesseLancee`), jusqu'à ce qu'elle ralentisse sous `vitesseRelachee`.
    private(set) var lancee = false

    var points: [CGPoint] {
        suite.map(\.position)
    }

    /// `instant` : celui de l'événement, en secondes, sur une horloge qui ne recule pas. Sans lui, celle du système
    /// au moment de l'appel, qui ne dit rien de la vitesse de la souris : jamais lancée.
    mutating func noter(_ point: CGPoint, instant: TimeInterval? = nil) {
        guard suite.last?.position != point else { return }
        let vraiInstant = instant != nil
        let instant = instant ?? ProcessInfo.processInfo.systemUptime
        suite.removeAll { instant - $0.instant > Self.fraicheur || $0.instant > instant }
        suite.append(Point(position: point, instant: instant))
        if suite.count > Self.longueur {
            suite.removeFirst(suite.count - Self.longueur)
        }
        if !vraiInstant {
            lancee = false
        } else if let vitesse, vitesse >= Self.vitesseLancee {
            lancee = true
        } else if vitesse.map({ $0 < Self.vitesseRelachee }) ?? true {
            lancee = false
        }
    }

    mutating func oublier() {
        suite.removeAll()
        lancee = false
    }

    /// Vitesse depuis le plus ancien point gardé, en points par seconde ; sans assez de points, ou sans temps écoulé
    /// entre eux, aucune.
    var vitesse: CGFloat? {
        guard let depart = suite.first, let point = suite.last, point.instant > depart.instant else { return nil }
        let distance = hypot(point.position.x - depart.position.x, point.position.y - depart.position.y)
        return distance / CGFloat(point.instant - depart.instant)
    }

    /// Angle de la descente depuis le plus ancien point gardé, en degrés (négatif en montant), pour le journal.
    var angle: Int? {
        guard points.count >= 2, let depart = points.first, let point = points.last else { return nil }
        return Int((atan2(depart.y - point.y, abs(point.x - depart.x)) * 180 / .pi).rounded())
    }

    /// La souris se déplace franchement (au moins `course`) sans aller vers le panneau `cadre` : le long de la
    /// barre, ou en remontant. Sans assez de points (arrêt, arrivée sur la barre), non : la visée décide.
    func suivreAussitot(_ cadre: CGRect) -> Bool {
        guard let depart = points.first, let point = points.last, points.count >= 2 else { return false }
        return hypot(point.x - depart.x, point.y - depart.y) >= Self.course && !versLePanneau(cadre)
    }

    /// La souris glisse de côté depuis le plus ancien point gardé : elle a bougé en largeur, en montant ou en
    /// descendant de moins de `penteDeCote` par point. Sans assez de points (arrêt, arrivée), non.
    var deCote: Bool {
        guard points.count >= 2, let depart = points.first, let point = points.last else { return false }
        let largeur = abs(point.x - depart.x)
        return largeur > 0 && abs(point.y - depart.y) < Self.penteDeCote * largeur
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
