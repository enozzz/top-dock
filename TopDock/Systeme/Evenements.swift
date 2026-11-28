/// Ce qui a changé dans macOS, tel que les services le signalent.
enum Evenement: Equatable, Sendable {
    /// Bureau affiché, bureaux ajoutés ou supprimés.
    case bureaux
    /// Fenêtres d'un bureau ou leur ordre.
    case fenetres
    /// Place disponible sur la barre de menus (menus, icônes, écran actif).
    case mesures
    /// Thème clair ou sombre.
    case apparence
    /// Écran branché, débranché ou réveil.
    case ecrans
}

/// Bus d'événements entre les services et les barres : les services publient, le coordinateur
/// s'abonne et prévient les barres. Pas d'état global : une instance par app, passée aux services.
@MainActor
final class Evenements {
    private var abonnes: [(Evenement) -> Void] = []

    func abonner(_ abonne: @escaping (Evenement) -> Void) {
        abonnes.append(abonne)
    }

    func publier(_ evenement: Evenement) {
        abonnes.forEach { $0(evenement) }
    }
}
