import Foundation

/// Où les groupes de fenêtres sont gardés d'un lancement à l'autre.
@MainActor
protocol MemoireGroupes {
    func lire() -> Data?
    /// `nil` efface ce qui était gardé.
    func ecrire(_ donnees: Data?)
}

/// Les réglages de l'app (UserDefaults), sous une seule clé ; ce qui dépasse la taille bornée des
/// groupes n'est ni lu ni écrit (l'ancienne valeur reste).
struct MemoireGroupesReglages: MemoireGroupes {
    static let cle = "groupesDeFenetres"
    var reglages: UserDefaults = .standard

    func lire() -> Data? {
        guard let donnees = reglages.data(forKey: Self.cle), donnees.count <= EtatGroupes.tailleMaximale else {
            return nil
        }
        return donnees
    }

    func ecrire(_ donnees: Data?) {
        guard let donnees else {
            reglages.removeObject(forKey: Self.cle)
            return
        }
        // Au-delà de la borne, rien n'est écrit : l'ancienne valeur reste.
        guard donnees.count <= EtatGroupes.tailleMaximale else { return }
        reglages.set(donnees, forKey: Self.cle)
    }
}
