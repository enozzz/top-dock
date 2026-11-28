import AppKit

/// Badges des apps, tels que le Dock les montre (le nombre de messages non lus de Mail, un point…).
protocol BadgesApps: Sendable {
    /// Badge de chaque app qui en a un, par identifiant de bundle.
    func lire() -> [String: String]
}

/// Badges lus dans l'arbre d'accessibilité du Dock : chaque tuile d'app porte son badge dans
/// `AXStatusLabel` et son adresse dans `AXURL`. macOS ne signale pas un changement de badge : la lecture
/// suit celle des fenêtres (toutes les 3 s, `IndexFenetres`), seulement quand l'option est active, hors
/// du fil principal (une requête au Dock par tuile, quelques millisecondes).
struct BadgesDockAX: BadgesApps {
    func lire() -> [String: String] {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
        else {
            return [:]
        }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.25)
        let listes: [AXUIElement] = ElementsAX.attribut(app, kAXChildrenAttribute as String) ?? []
        var badges: [String: String] = [:]
        for liste in listes {
            let tuiles: [AXUIElement] = ElementsAX.attribut(liste, kAXChildrenAttribute as String) ?? []
            for tuile in tuiles {
                guard let badge: String = ElementsAX.attribut(tuile, "AXStatusLabel"), !badge.isEmpty,
                      let adresse: URL = ElementsAX.attribut(tuile, kAXURLAttribute as String),
                      let bundle = Bundle(url: adresse)?.bundleIdentifier
                else {
                    continue
                }
                badges[bundle] = badge
            }
        }
        return badges
    }
}
