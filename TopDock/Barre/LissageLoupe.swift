import CoreGraphics
import Foundation

/// Mouvement de la loupe entre deux mouvements de la souris : le point suivi rejoint la souris en douceur
/// et l'agrandissement monte de zéro à l'entrée. Sans lui, chaque à-coup de la souris (un point entier,
/// plusieurs dizaines de points d'une image à l'autre) se voit tel quel sur des logos qui doublent de taille
/// en quelques dizaines de points, et un logo passe d'un coup du repos à sa taille agrandie. Pur.
struct LissageLoupe: Equatable {
    /// Constante de temps du point suivi : 90 % du chemin en moins de 80 ms.
    static let tempsPointeur: TimeInterval = 0.035
    /// Durée de la montée de l'agrandissement à l'entrée sur une pastille.
    static let dureeEntree: TimeInterval = 0.12
    /// Plus grand pas de temps : après une pause de la souris, le mouvement repart d'une image, pas d'un saut.
    static let pasMax: TimeInterval = 1.0 / 30
    /// En deçà, le point suivi est arrivé (moins d'un quart de point : invisible).
    static let ecartPose: CGFloat = 0.25

    /// Abscisse suivie (repère de la vue) ; `nil` avant le premier mouvement.
    private(set) var pointeur: CGFloat?
    /// Part de l'agrandissement atteinte, de 0 à 1.
    private(set) var force: CGFloat = 0
    private var cible: CGFloat?
    private var instant: TimeInterval?

    /// Avance jusqu'à `maintenant` en visant `nouvelleCible`. Le premier mouvement part de la souris même.
    mutating func avancer(vers nouvelleCible: CGFloat, a maintenant: TimeInterval) {
        cible = nouvelleCible
        guard let depart = pointeur, let precedent = instant else {
            pointeur = nouvelleCible
            instant = maintenant
            force = min(1, CGFloat(1.0 / 60 / Self.dureeEntree))
            return
        }
        let pas = min(max(0, maintenant - precedent), Self.pasMax)
        instant = maintenant
        let part = CGFloat(1 - exp(-pas / Self.tempsPointeur))
        pointeur = depart + (nouvelleCible - depart) * part
        force = min(1, force + CGFloat(pas / Self.dureeEntree))
    }

    /// Plus rien à animer : l'agrandissement est complet et le point suivi a rejoint la souris.
    var arrive: Bool {
        guard let pointeur, let cible else { return true }
        return force >= 1 && abs(cible - pointeur) < Self.ecartPose
    }

    /// Agrandissement à appliquer pour un maximum `maximum`.
    func agrandissement(_ maximum: CGFloat) -> CGFloat {
        1 + (maximum - 1) * force
    }

    /// La vue s'est décalée sous la souris immobile à l'écran.
    mutating func decaler(_ dx: CGFloat) {
        pointeur = pointeur.map { $0 + dx }
        cible = cible.map { $0 + dx }
    }

    /// Nouvelle pastille : l'agrandissement y remonte depuis le repos, le point suivi repart de la souris.
    mutating func recommencer() {
        self = LissageLoupe()
    }
}
