import CoreGraphics

/// Mode sans clic : une pause sur une miniature retient sa fenêtre ; quitter ensuite les aperçus la met au
/// premier plan, sauf vers la barre. Avec la condition de mouvement, la sortie doit se faire vers la fenêtre
/// en taille réelle, dans le « rail » qui va de la miniature à la fenêtre (l'enveloppe convexe des deux).
/// Logique pure, en coordonnées d'AppKit.
enum SansClic {
    /// Marge autour de la miniature : la souris qui la quitte par un coin compte encore.
    static let marge: CGFloat = 12
    /// Délai avant qu'une sélection quittée par le haut ou par les côtés tombe : effleurer le coin d'une
    /// voisine ne la fait pas perdre.
    static let margeChute: Duration = .milliseconds(150)

    /// Par où la souris a quitté une miniature.
    enum Sortie: String {
        case dedans, bas, haut, cotes
    }

    /// Sens de sortie de `point` hors de `cadre` (coordonnées d'AppKit, y vers le haut) : le bord franchi ;
    /// par un coin, celui des deux le plus franchi (à égalité, le bord haut ou bas).
    static func sortie(_ point: CGPoint, de cadre: CGRect) -> Sortie {
        let dessous = cadre.minY - point.y
        let dessus = point.y - cadre.maxY
        let cote = max(cadre.minX - point.x, point.x - cadre.maxX)
        let vertical = max(dessous, dessus)
        guard max(vertical, cote) > 0 else { return .dedans }
        if cote > vertical {
            return .cotes
        }
        return dessous > dessus ? .bas : .haut
    }

    /// Vrai si `point` est dans le rail de la miniature (élargie de `marge`) à la fenêtre.
    static func versLaFenetre(_ point: CGPoint, miniature: CGRect, fenetre: CGRect) -> Bool {
        let large = miniature.insetBy(dx: -marge, dy: -marge)
        return dansEnveloppe(point, coins(large) + coins(fenetre))
    }

    private static func coins(_ cadre: CGRect) -> [CGPoint] {
        [
            CGPoint(x: cadre.minX, y: cadre.minY),
            CGPoint(x: cadre.maxX, y: cadre.minY),
            CGPoint(x: cadre.maxX, y: cadre.maxY),
            CGPoint(x: cadre.minX, y: cadre.maxY),
        ]
    }

    /// `point` dans l'enveloppe convexe de `points` (bord compris).
    static func dansEnveloppe(_ point: CGPoint, _ points: [CGPoint]) -> Bool {
        let enveloppe = enveloppe(points)
        guard enveloppe.count >= 3 else { return false }
        // Sens trigonométrique : le point est à gauche (ou sur) chaque côté.
        for (rang, debut) in enveloppe.enumerated() {
            let fin = enveloppe[(rang + 1) % enveloppe.count]
            if produit(debut, fin, point) < -0.0001 {
                return false
            }
        }
        return true
    }

    /// Enveloppe convexe (chaîne monotone d'Andrew), sens trigonométrique.
    static func enveloppe(_ points: [CGPoint]) -> [CGPoint] {
        let tries = points.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        guard tries.count >= 3 else { return tries }
        var bas: [CGPoint] = []
        for point in tries {
            while bas.count >= 2, produit(bas[bas.count - 2], bas[bas.count - 1], point) <= 0 {
                bas.removeLast()
            }
            bas.append(point)
        }
        var haut: [CGPoint] = []
        for point in tries.reversed() {
            while haut.count >= 2, produit(haut[haut.count - 2], haut[haut.count - 1], point) <= 0 {
                haut.removeLast()
            }
            haut.append(point)
        }
        return Array(bas.dropLast() + haut.dropLast())
    }

    private static func produit(_ origine: CGPoint, _ premier: CGPoint, _ second: CGPoint) -> CGFloat {
        (premier.x - origine.x) * (second.y - origine.y) - (premier.y - origine.y) * (second.x - origine.x)
    }
}

/// Réglages du mode sans clic.
struct OptionsSansClic: Equatable, Sendable {
    /// Pause sur une miniature avant de retenir sa fenêtre.
    var duree: Duration = .milliseconds(500)
    /// La sortie doit aller vers la fenêtre en taille réelle.
    var mouvement = false
    /// La pause sur le fond d'un aperçu de bureau retient ce bureau.
    var bureau = false
    /// Dans un aperçu de bureau, la pause retient le bureau où qu'elle soit, jamais une de ses fenêtres.
    var bureauSeul = false
}
