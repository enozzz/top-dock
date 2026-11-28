import CoreGraphics
import Foundation

extension GenreCible {
    /// Cible qui ne s'arme qu'après un maintien (fermer, dupliquer, dissoudre) : un logo qu'on emmène vers
    /// un autre bureau ne doit pas fermer ni dupliquer sa fenêtre en passant dessus.
    var demandeMaintien: Bool {
        self != .sortir
    }
}

/// État du chargement de la cible sous le fantôme.
enum EtatChargement: Equatable {
    /// Aucune cible à charger (aucune, souris hors de la pastille, ou cible sans maintien).
    case aucun
    /// En chargement : armée à l'instant `fin` si rien ne change ; `debut` : début du chargement affiché.
    case chargement(GenreCible, debut: Date, fin: Date)
    /// Armée : relâchée ici, l'action se fait.
    case armee(GenreCible)

    var genreArme: GenreCible? {
        if case let .armee(genre) = self {
            genre
        } else {
            nil
        }
    }

    /// Progression de 0 à 1 (1 une fois armée).
    func progression(a instant: Date) -> Double {
        switch self {
        case .aucun: 0
        case let .chargement(_, debut, fin):
            min(1, max(0, instant.timeIntervalSince(debut) / max(0.001, fin.timeIntervalSince(debut))))
        case .armee: 1
        }
    }
}

/// Confirmation par maintien d'une cible destructive ou créatrice (poubelle, dupliquer, cisaille).
///
/// - Le chargement part quand le centre du fantôme entre dans la zone de la cible, et repart de zéro à
///   chaque entrée ; il dure `duree` (0,8 s).
/// - Voie rapide (`dureeRapide`, 0,15 s depuis l'arrêt) : seulement si le curseur lui-même est dans la
///   zone de la cible et quasi immobile (moins de `pas` points de déplacement depuis son arrêt).
/// - Contre un passage : tant que le curseur va plus vite que `vitesseMax`, le chargement repart de zéro ;
///   souris loin hors de la pastille (le fantôme collé à son bord : le geste « vers un autre bureau »),
///   aucun chargement ; juste au-delà du bord de la cible (`dansLaTolerance` : la main qui continue de
///   quelques points), chargement normal seulement ; une sortie de la cible le vide.
/// - 120 pt/s plutôt que 40 : une main qui tient un logo bouge de quelques dizaines de points par seconde
///   sans vouloir partir, et une remise à zéro pour si peu rendrait le maintien impossible ; un vrai
///   passage (vers un autre bureau, le long de la barre) va bien au-delà. Pas de pause de l'anneau : un
///   passage lent qui reprendrait là où il s'est arrêté finirait par armer la cible en route.
/// - L'action se fait au relâchement sur une cible armée, jamais à la fin du chargement.
///
/// Fonction pure des mouvements et des instants : aucune minuterie (l'appelant planifie une seule tâche à
/// `fin`, pour armer une souris immobile).
struct ChargementCible: Equatable {
    static let duree: TimeInterval = 0.8
    static let dureeRapide: TimeInterval = 0.15
    /// Vitesse au-delà de laquelle le curseur passe (pt/s).
    static let vitesseMax: CGFloat = 120
    /// Déplacement net au-delà duquel le curseur n'est plus « arrêté » (pt).
    static let pas: CGFloat = 4
    /// Intervalle minimal sur lequel la vitesse est mesurée (s).
    static let intervalleMin: TimeInterval = 0.01

    private(set) var genre: GenreCible?
    /// Début du chargement (entrée dans la cible, ou dernier passage trop rapide).
    private(set) var debut: Date?
    /// Curseur arrêté : sa place et depuis quand.
    private var arret: (point: CGPoint, depuis: Date)?
    /// Dernier mouvement reçu (la vitesse se mesure depuis lui, pas depuis l'arrêt).
    private var precedent: (point: CGPoint, instant: Date)?
    /// Curseur dans la zone de la cible au dernier mouvement.
    private var curseurDedans = false

    static func == (gauche: ChargementCible, droite: ChargementCible) -> Bool {
        gauche.genre == droite.genre && gauche.debut == droite.debut && gauche.curseurDedans == droite.curseurDedans
            && gauche.arret?.point == droite.arret?.point && gauche.arret?.depuis == droite.arret?.depuis
    }

    /// Un mouvement : `genre`, la cible à maintien sous le centre du fantôme (ou aucune) ; `curseurDedans` :
    /// le curseur lui-même dans sa zone ; `dansLaPastille` : la souris dans la pastille d'origine ;
    /// `dansLaTolerance` : juste au-delà du bord de la pastille, du côté de la cible (chargement normal).
    @discardableResult
    mutating func suivre(
        _ genre: GenreCible?,
        curseurDedans: Bool,
        dansLaPastille: Bool,
        dansLaTolerance: Bool = false,
        point: CGPoint,
        a instant: Date
    ) -> EtatChargement {
        // Le curseur : arrêté tant qu'il reste à moins de `pas` points de sa place d'arrêt.
        var rapide = false
        if let arret, hypot(point.x - arret.point.x, point.y - arret.point.y) <= Self.pas {
            // Toujours arrêté.
        } else {
            // Vitesse depuis le mouvement précédent (un coup vif après un arrêt reste un coup vif), sur
            // 10 ms au moins : un point de plus entre deux mouvements rapprochés d'une main tenue n'en est pas un.
            if let precedent {
                let duree = max(Self.intervalleMin, instant.timeIntervalSince(precedent.instant))
                rapide = hypot(point.x - precedent.point.x, point.y - precedent.point.y) / duree > Self.vitesseMax
            } else {
                rapide = true
            }
            arret = (point, instant)
        }
        precedent = (point, instant)
        guard let genre, dansLaPastille || dansLaTolerance else {
            annuler()
            return .aucun
        }
        if genre != self.genre {
            // Nouvelle entrée : le chargement repart de zéro.
            self.genre = genre
            debut = instant
        } else if rapide {
            debut = instant
        }
        // Hors de la pastille (tolérance), jamais la voie rapide.
        self.curseurDedans = curseurDedans && dansLaPastille
        return etat(a: instant)
    }

    /// État à `instant`, le curseur n'ayant pas bougé depuis le dernier mouvement.
    func etat(a instant: Date) -> EtatChargement {
        guard let genre, let debut else { return .aucun }
        var fin = debut.addingTimeInterval(Self.duree)
        if curseurDedans, let arret {
            fin = min(fin, max(debut, arret.depuis).addingTimeInterval(Self.dureeRapide))
        }
        return instant >= fin ? .armee(genre) : .chargement(genre, debut: debut, fin: fin)
    }

    /// Sortie de la cible, Échap, fin du geste : plus rien ne charge.
    mutating func annuler() {
        genre = nil
        debut = nil
        curseurDedans = false
    }
}

/// Arrêt du curseur au-dessus d'un receveur (logo seul, groupe) : les 0,4 s d'`arretSurLogo` ne courent que
/// curseur presque immobile. Tant qu'il reste à moins de `ChargementCible.pas` (4 pt) de sa place d'arrêt,
/// il est arrêté, quelle que soit sa vitesse : une main qui tremble arme quand même (comme le bloc
/// « Toujours arrêté » de `ChargementCible`, validé en réel). Dès qu'il en sort, même lentement, l'arrêt
/// repart de là : traverser un groupe large en allant vers la poubelle ne l'arme pas. Logique pure, pilotée
/// par des instants.
struct ArretCurseur {
    /// Place et instant de l'arrêt en cours.
    private(set) var arret: (point: CGPoint, depuis: Date)?

    /// Un mouvement du curseur : vrai si l'arrêt repart de ce point et de cet instant.
    mutating func suivre(_ point: CGPoint, a instant: Date) -> Bool {
        if let arret, hypot(point.x - arret.point.x, point.y - arret.point.y) <= ChargementCible.pas {
            return false
        }
        arret = (point, instant)
        return true
    }
}
