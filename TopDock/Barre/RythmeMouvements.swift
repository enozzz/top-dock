import CoreGraphics
import Foundation

/// Dit quels mouvements de souris s'appliquent aussitôt et lesquels attendent l'image suivante. Tant que
/// l'horloge d'images tourne, seul le dernier point d'une image est gardé : une souris rapide envoie plusieurs
/// mouvements par image, et chacun serait une transaction de plus pour WindowServer.
struct RythmeMouvements: Equatable {
    /// Au-delà, un point en attente s'applique quand même : une horloge bloquée ne fige jamais la loupe.
    static let attenteMax: TimeInterval = 0.05

    private(set) var enAttente: CGPoint?
    private var depuis: TimeInterval = 0

    /// Vrai si le mouvement à `point` doit attendre l'image suivante.
    mutating func differer(_ point: CGPoint, a instant: TimeInterval, horlogeActive: Bool) -> Bool {
        guard horlogeActive else { return false }
        if enAttente == nil {
            depuis = instant
        }
        guard instant - depuis <= Self.attenteMax else { return false }
        enAttente = point
        return true
    }

    /// Le point en attente pour cette image, retiré.
    mutating func prendre() -> CGPoint? {
        defer { enAttente = nil }
        return enAttente
    }

    /// La vue s'est décalée sous la souris immobile à l'écran.
    mutating func decaler(_ dx: CGFloat) {
        enAttente?.x += dx
    }

    mutating func oublier() {
        enAttente = nil
    }
}
