/// Fenêtre que la loupe des aperçus grossit : celle sous la souris, aussitôt qu'elle la survole, sans attendre qu'elle
/// s'y pose ni qu'elle ralentisse. Hors de toute fenêtre, plus rien n'est grossi. Aperçus refaits sous la souris, la
/// fenêtre grossie le reste (`reprendre`).
struct IntentionLoupe {
    /// Fenêtre grossie (son rang), `nil` : aucune.
    private(set) var retenue: Int?

    /// La souris sur la fenêtre `rang` (`nil` : aucune). Vrai si la fenêtre grossie change.
    mutating func suivre(_ rang: Int?) -> Bool {
        guard rang != retenue else { return false }
        retenue = rang
        return true
    }

    /// Aperçus refaits sous la souris : la fenêtre qu'elle avait grossie (son nouveau rang) le reste.
    mutating func reprendre(_ rang: Int) {
        retenue = rang
    }

    /// Souris sortie des aperçus, ou aperçus refaits : plus rien de grossi.
    mutating func oublier() {
        retenue = nil
    }
}
