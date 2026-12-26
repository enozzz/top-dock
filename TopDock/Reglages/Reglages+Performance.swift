import Foundation

// MARK: - Mode performance

/// Rythme des lectures de macOS que rien ne signale.
struct RythmeObservation: Equatable, Sendable {
    /// Filet des barres : bureaux ajoutés ou supprimés dans Mission Control, masquage de la barre de menus.
    var barres: Duration
    /// Filet des mesures : icônes de droite et menus.
    var mesures: Duration
    /// Lecture des fenêtres de tous les bureaux.
    var fenetres: Duration
    /// Barre de menus masquée automatiquement, souris loin d'elle.
    var barreMenus: Duration

    static let normal = RythmeObservation(
        barres: .seconds(2),
        mesures: .seconds(5),
        fenetres: .seconds(3),
        barreMenus: .milliseconds(100)
    )
    /// Trois fois moins de réveils au repos. Une fenêtre ouverte sans changement d'app apparaît en 9 s au plus.
    static let econome = RythmeObservation(
        barres: .seconds(6),
        mesures: .seconds(15),
        fenetres: .seconds(9),
        barreMenus: .milliseconds(300)
    )
}

extension Reglages {
    var rythme: RythmeObservation {
        modePerformance ? .econome : .normal
    }

    /// Réglages que l'app suit : les réglages enregistrés, avec ce que coupe le mode performance. Les
    /// réglages eux-mêmes ne changent pas : couper le mode rend tout tel quel, et les Préférences
    /// continuent de les montrer.
    ///
    /// Restent les pastilles, les icônes, les clics, le rangement et le glisser-déposer : ce pour quoi la
    /// barre existe. Les titres partent avec la loupe, seule à les afficher.
    var effectifs: Reglages {
        guard modePerformance else { return self }
        var reglages = self
        // Changer de bureau au survol : le plus lourd pour WindowServer à chaque pastille traversée.
        reglages.survol = .clicSeulement
        reglages.loupe = false
        reglages.apercus = false
        reglages.fondFlou = fondFlou.econome
        // Une requête d'accessibilité par tuile du Dock à chaque lecture des fenêtres.
        reglages.badgesApps = .non
        // Observation de l'accessibilité de chaque app.
        reglages.repereFocus = .aucun
        // Tous les mouvements de la souris, partout sur l'écran.
        reglages.focusEntreEcrans = false
        // Arbre d'accessibilité de Mission Control relu 20 fois par seconde tant qu'il est affiché.
        reglages.iconesMissionControl = false
        reglages.surchargesEcrans = surchargesEcrans.mapValues(\.econome)
        return reglages
    }
}

extension Reglages {
    /// Réglages des modules qui agissent hors de la barre, pendant une pause : la souris, le clavier et Mission
    /// Control sont rendus à macOS. Restent les raccourcis qui ne touchent pas aux bureaux, dont celui qui
    /// reprend.
    var enPause: Reglages {
        var reglages = self
        reglages.focusEntreEcrans = false
        reglages.iconesMissionControl = false
        reglages.raccourcis = raccourcis.filter { ActionRaccourci(rawValue: $0.key)?.numeroBureau == nil }
        return reglages
    }
}

extension Reglages.FondFlou {
    /// Le flou ne sert plus que là où il garde la barre lisible.
    var econome: Self {
        self == .toujours ? .chevauchement : self
    }
}

extension SurchargesEcran {
    /// Le mode performance l'emporte sur ce qu'un écran remplace.
    var econome: SurchargesEcran {
        var surcharges = self
        surcharges.survol = nil
        surcharges.loupe = nil
        surcharges.apercus = nil
        surcharges.fondFlou = fondFlou?.econome
        return surcharges
    }
}
