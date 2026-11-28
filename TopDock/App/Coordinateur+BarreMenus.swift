import Foundation

// MARK: - Barre de menus masquée automatiquement

extension Coordinateur {
    func creerSuiviBarreMenus() -> SuiviBarreMenus {
        SuiviBarreMenus(
            systeme: adaptateurs.barreMenus,
            ecrans: adaptateurs.ecrans,
            suivi: { [weak self] identifiant in self?.barres.reglages(de: identifiant).suivreBarreMenus ?? false },
            changement: { [weak self] cachees, revenues in self?.barresMenusChangees(cachees, revenues: revenues) },
            deplacement: { [weak self] decalages in self?.barres.suivreBarreMenus(decalages) }
        )
    }

    /// Barre de menus cachée ou revenue. Revenue, elle est mesurée une fois descendue (0,2 s de glissement).
    private func barresMenusChangees(_ cachees: Set<String>, revenues: Bool) {
        activite.noter(.ecrans, "barres de menus cachées : \(cachees.count)")
        barres.barresMenusCachees = cachees
        // Vient de macOS, pas d'un geste : rien ne se ferme sous la souris posée sur les aperçus.
        barres.rafraichir(deFond: true)
        guard revenues else { return }
        mesureBarreMenus?.cancel()
        mesureBarreMenus = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard let self, !Task.isCancelled else { return }
            miseEnPage.mesurerTout()
        }
    }
}
