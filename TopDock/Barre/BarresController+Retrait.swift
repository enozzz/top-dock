import AppKit

// MARK: - Retour des pastilles au repos

/// La loupe se referme, ou la pastille tenue sous les aperçus remonte : les pastilles reviennent au repos
/// avec le ressort vif. La fenêtre de la barre garde sa place pendant ce retour, puis reprend celle de la
/// barre ; rétrécie aussitôt, elle coupait net ce qui revenait de sous la barre ou des côtés.
extension BarresController {
    /// Moins de place pour la loupe : la fenêtre garde son cadre le temps du retour des pastilles au repos
    /// (le ressort vif dure 0,3 s), puis le rend. Aussitôt avec « Réduire les animations » ou le mode
    /// performance : rien ne glisse. Une loupe rouverte entre-temps reprend la fenêtre telle quelle.
    func retenirCadre(_ barre: inout Barre) {
        guard !ressorts.animationsReduites, !ressorts.modePerformance else { return }
        barre.cadreRetenu = barre.panel.frame.union(barre.cadreRetenu ?? barre.panel.frame)
        barre.finRetrait?.cancel()
        let identifiant = barre.ecran.identifiant
        barre.finRetrait = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(Self.dureeRetrait * 1000)))
            guard let self, !Task.isCancelled else { return }
            finirRetrait(identifiant)
        }
    }

    static let dureeRetrait: TimeInterval = 0.3

    /// Barre montrée, cachée ou recréée : plus de cadre retenu.
    func oublierRetrait(_ barre: inout Barre) {
        barre.finRetrait?.cancel()
        barre.finRetrait = nil
        barre.cadreRetenu = nil
    }

    /// Fin du retour au repos : la fenêtre reprend le cadre de la barre (`retenirCadre`).
    func finirRetrait(_ identifiant: String) {
        guard var barre = barres[identifiant], barre.cadreRetenu != nil else { return }
        barre.cadreRetenu = nil
        barre.finRetrait = nil
        barres[identifiant] = barre
        guard barre.visible else { return }
        placerFenetre(barre)
        reverifierPoignee(barre)
    }
}
