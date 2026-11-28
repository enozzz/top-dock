import Foundation

/// Où les réglages sont gardés.
protocol MagasinReglages: AnyObject {
    func charger() -> Reglages
    func enregistrer(_ reglages: Reglages)
}

/// Réglages gardés dans les préférences de l'utilisateur (UserDefaults).
final class MagasinUserDefaults: MagasinReglages {
    private let defaults: UserDefaults
    private let cle = "reglages"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func charger() -> Reglages {
        guard let donnees = defaults.data(forKey: cle),
              let reglages = try? JSONDecoder().decode(Reglages.self, from: donnees)
        else {
            return .standard
        }
        return reglages
    }

    func enregistrer(_ reglages: Reglages) {
        guard let donnees = try? JSONEncoder().encode(reglages) else { return }
        defaults.set(donnees, forKey: cle)
    }
}
