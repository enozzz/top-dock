import CoreGraphics
import Foundation

/// Où rendre le curseur, jamais deux fois de suite au même point. macOS ignore un mouvement posté au point du
/// précédent : le curseur reste à l'écran où il a été rendu, mais la souris garde sa position d'avant, plus loin.
/// Contre
/// le mur des aperçus, chaque mouvement s'ajoutait ainsi à ceux déjà retenus : elle paraissait de plus en plus vive,
/// passait à tort, puis réapparaissait tout ce chemin plus loin. Pur.
struct PointsRendus: Sendable {
    /// Trop court pour se voir, assez pour que macOS prenne le point.
    static let ecart: CGFloat = 0.25

    private var dernier: CGPoint?

    mutating func suivant(_ point: CGPoint) -> CGPoint {
        let rendu = point == dernier ? CGPoint(x: point.x + Self.ecart, y: point.y) : point
        dernier = rendu
        return rendu
    }
}

/// Ramène le curseur sans figer la souris. Après `CGWarpMouseCursorPosition`, macOS n'écoute plus la souris un quart
/// de seconde : le curseur reste où il a été posé, et les mouvements gardent cette position. Seule l'app au premier
/// plan peut l'en libérer (`CGAssociateMouseAndMouseCursorPosition`), ce que Top Dock n'est jamais : contre le mur,
/// la souris ne glissait plus le long du bord. Un mouvement posté par une source sans attente rend le curseur, et
/// la souris reste libre.
final class RetourCurseur: @unchecked Sendable {
    private let source: CGEventSource?
    private let verrou = NSLock()
    private var points = PointsRendus()

    init() {
        source = CGEventSource(stateID: .combinedSessionState)
        source?.localEventsSuppressionInterval = 0
    }

    func ramener(_ point: CGPoint) {
        let rendu = verrou.withLock { points.suivant(point) }
        guard let source,
              let mouvement = CGEvent(
                  mouseEventSource: source,
                  mouseType: .mouseMoved,
                  mouseCursorPosition: rendu,
                  mouseButton: .left
              )
        else {
            CGWarpMouseCursorPosition(rendu)
            return
        }
        mouvement.post(tap: .cghidEventTap)
    }
}
