import Foundation

// MARK: - Badges des apps

extension Reglages {
    /// Où le badge d'une app (celui du Dock) se pose : nulle part, sur l'icône de sa fenêtre la plus
    /// récente, ou sur celles de toutes ses fenêtres.
    enum PlaceBadges: String, Codable, CaseIterable, Sendable {
        case non, plusRecente, toutes
    }

    /// Sur quelles icônes : toutes, celles des apps gardées seulement, ou celles des apps gardées d'abord
    /// (sans icône gardée montrée, sur ses fenêtres).
    enum CibleBadges: String, Codable, CaseIterable, Sendable {
        case toutes, gardeesSeules, gardeesEnPriorite
    }

    /// Une app gardée garde-t-elle sa place quand elle a des fenêtres ? Jamais (elle laisse la place à ses
    /// fenêtres), ou tant qu'elles sont toutes dans ce bureau, dans un bureau de cet écran, dans un bureau
    /// affiché d'un écran, ou n'importe où.
    enum PorteeOuvertes: String, Codable, CaseIterable, Sendable {
        case jamais, ceBureau, cetEcran, bureauxAffiches, partout
    }

    enum VisibiliteGardees: String, Codable, CaseIterable, Sendable {
        case toujours, auSurvol
        /// Au survol de leur pastille (apps gardées sur un bureau seulement).
        case auSurvolPastille
    }

    /// Repère sur l'icône de la fenêtre qui a le focus.
    enum RepereFocus: String, Codable, CaseIterable, Sendable {
        case aucun, anneau, point, soulignement
        /// Plaque arrondie derrière l'icône.
        case plaque
    }

    /// Fenêtres secondaires (dialogues, palettes, Coup d'œil) : rattachées au logo de leur app (avec un
    /// petit nombre, dans son aperçu et son menu), avec leur propre logo, ou sans logo.
    enum FenetresSecondaires: String, Codable, CaseIterable, Sendable {
        case dansLeLogo, logoAPart, masquees
    }

    /// Réouverture d'une fenêtre réduite (macOS la rouvre toujours sur son bureau).
    enum RouvrirReduite: String, Codable, CaseIterable, Sendable {
        case suivre, resterIci
    }
}
