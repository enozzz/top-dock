import CoreGraphics
import Foundation

/// Souris tenue dans le passage entre une barre et ses aperçus ouverts (`Apercus.passage`) : Top Dock se referme
/// et laisse la place à ce qui est dessous (un bouton en haut d'une fenêtre, son bord haut à saisir). Deux règles :
///
/// - tant que la souris n'est pas allée sur les aperçus depuis leur ouverture, Top Dock s'est sans doute ouvert sur
///   son chemin : il se referme dès qu'elle s'arrête dans le passage (`arret`). En route vers une miniature, elle le
///   traverse sans s'y arrêter ;
/// - toujours, il se referme quand elle y reste `sejour`, même en bougeant : la navette entre la barre et les
///   aperçus le traverse bien plus vite, et s'y arrête un instant sans qu'il se ferme.
///
/// Pur : la place de la souris et l'heure sont données (`BarresController+SortiePassage` écoute la souris et
/// referme).
struct AttentePassage {
    /// Où est la souris.
    enum Lieu: Equatable {
        /// Dans le passage, hors de la pastille tenue qui y descend.
        case passage
        /// Sur le panneau des aperçus.
        case panneau
        /// Sur la barre, la pastille tenue comprise, ou ailleurs.
        case ailleurs
    }

    /// Souris arrêtée dans le passage, les aperçus pas encore visités (s).
    static let arret: TimeInterval = 0.15
    /// Souris restée dans le passage, quoi qu'elle ait fait avant (s).
    static let sejour: TimeInterval = 0.4

    /// La souris est allée sur le panneau depuis l'ouverture des aperçus : seul le séjour compte.
    private(set) var panneauVisite = false
    /// Arrivée de la souris dans le passage, si elle y est.
    private(set) var entree: Date?
    /// Arrêt en cours dans le passage (même rayon qu'un arrêt sur une cible, `ChargementCible.pas`).
    private var immobile = ArretCurseur()

    /// Souris à `point` (n'importe quel repère, le même à chaque appel), dans `lieu`, à `instant`.
    mutating func suivre(_ lieu: Lieu, point: CGPoint, a instant: Date) {
        switch lieu {
        case .passage:
            if entree == nil {
                entree = instant
                immobile = ArretCurseur()
            }
            _ = immobile.suivre(point, a: instant)
        case .panneau:
            panneauVisite = true
            sortir()
        case .ailleurs:
            sortir()
        }
    }

    /// Instant où Top Dock se refermera si la souris reste où elle est ; `nil` hors du passage.
    var echeance: Date? {
        guard let entree else { return nil }
        let sejour = entree.addingTimeInterval(Self.sejour)
        guard !panneauVisite, let arretee = immobile.arret?.depuis else { return sejour }
        return min(sejour, arretee.addingTimeInterval(Self.arret))
    }

    /// Vrai si Top Dock doit se refermer à `instant`.
    func echue(a instant: Date) -> Bool {
        echeance.map { instant >= $0 } ?? false
    }

    /// La souris n'est plus dans le passage, ou la fermeture est refusée pour l'instant (menu, geste) : tout
    /// repart de sa prochaine arrivée.
    mutating func sortir() {
        entree = nil
        immobile = ArretCurseur()
    }

    /// Aperçus refermés : la prochaine ouverture repart de zéro.
    mutating func oublier() {
        self = AttentePassage()
    }
}
