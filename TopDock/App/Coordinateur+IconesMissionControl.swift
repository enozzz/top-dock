import AppKit

// MARK: - Icônes dans Mission Control

extension Coordinateur {
    /// Module « Mission Control » branché sur macOS : fenêtre témoin, transitions du serveur de fenêtres, arbre
    /// d'accessibilité de WindowManager, bureaux affichés par SkyLight, icônes des apps par l'espace de travail.
    func dependancesIconesMissionControl() -> IconesMissionControl.Dependances {
        let espaces = adaptateurs.espaces
        let lecteur = VignettesMissionControlAX { Set(espaces.lire().map(\.actif)) }
        let actions = adaptateurs.actions
        let panneaux = PanneauxIconesMC(PanneauxIconesMC.Dependances(
            icone: { actions.icone($0) },
            animationsReduites: { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
        ))
        return IconesMissionControl.Dependances(
            signaux: TemoinMissionControl(),
            transitions: TransitionsSkyLight(),
            lire: { lecteur.lire(complet: $0) },
            afficher: { panneaux.afficher($0, anime: $1) },
            effacer: { panneaux.effacer(anime: $0) },
            noter: { [activite] in activite.noter(.operation, $0) }
        )
    }

    /// Réglages du module ; coupé sur un macOS dont Mission Control ne se lit pas.
    func appliquerIconesMissionControl(_ reglages: Reglages) {
        iconesMissionControl.tailleMax = reglages.tailleIconesMissionControl
        iconesMissionControl.activer(reglages.iconesMissionControl && IconesMissionControl.disponible)
    }
}
