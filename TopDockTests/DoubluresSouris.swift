import CoreGraphics
@testable import TopDock

/// Mur des aperçus sans tap : les murs posés, dans l'ordre.
@MainActor
final class DoublureMurSouris: PoseurMurSouris {
    private let tientMur: Bool
    private(set) var poses: [MurSouris?] = []
    /// Tap perdu après la pose (port invalidé par macOS) : `tient` devient faux jusqu'à la pose suivante.
    var perdu = false
    var pousse = false
    /// Où était la souris à la dernière pose (coordonnées du haut).
    private(set) var depart: CGPoint?

    init(tient: Bool) {
        tientMur = tient
    }

    func poser(_ mur: MurSouris?, souris: CGPoint) -> Bool {
        poses.append(mur)
        depart = souris
        perdu = false
        return tientMur && mur != nil
    }

    var tient: Bool {
        tientMur && !perdu && poses.last.flatMap(\.self) != nil
    }

    var bilan: BilanMur {
        BilanMur()
    }

    var ligneDiagnostic: String {
        "Mur des aperçus : doublure"
    }
}
