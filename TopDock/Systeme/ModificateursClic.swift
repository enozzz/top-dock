import AppKit

/// Touches tenues pendant un clic gauche sur la barre : ⌘ ajoute ou retire un élément de la
/// sélection, ⇧ l'étend (`SelectionBarre`). Lues sur l'événement de l'appui (par l'interception ou
/// par la fenêtre de la barre), jamais sur le clavier au moment du traitement.
struct ModificateursClic: OptionSet, Sendable, Hashable {
    let rawValue: Int

    static let commande = ModificateursClic(rawValue: 1 << 0)
    static let majuscule = ModificateursClic(rawValue: 1 << 1)

    init(rawValue: Int) {
        self.rawValue = rawValue
    }

    /// Drapeaux d'un événement de macOS (CGEventTap).
    init(_ drapeaux: CGEventFlags) {
        var modificateurs: ModificateursClic = []
        if drapeaux.contains(.maskCommand) {
            modificateurs.insert(.commande)
        }
        if drapeaux.contains(.maskShift) {
            modificateurs.insert(.majuscule)
        }
        self = modificateurs
    }

    /// Drapeaux d'un événement d'AppKit (clic reçu par la fenêtre de la barre).
    init(_ drapeaux: NSEvent.ModifierFlags) {
        var modificateurs: ModificateursClic = []
        if drapeaux.contains(.command) {
            modificateurs.insert(.commande)
        }
        if drapeaux.contains(.shift) {
            modificateurs.insert(.majuscule)
        }
        self = modificateurs
    }
}
