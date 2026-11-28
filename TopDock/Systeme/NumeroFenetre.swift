import AppKit

extension NSWindow {
    /// Numéro de la fenêtre pour le serveur de fenêtres ; `nil` tant qu'elle n'y existe pas (`windowNumber` vaut
    /// alors -1 ou 0, que `CGWindowID(_:)` ne peut pas représenter sans faire quitter l'app).
    var numeroServeur: CGWindowID? {
        Self.numeroServeur(windowNumber)
    }

    static func numeroServeur(_ numero: Int) -> CGWindowID? {
        numero > 0 ? CGWindowID(exactly: numero) : nil
    }
}
