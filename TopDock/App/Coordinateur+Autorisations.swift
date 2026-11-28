import AppKit

// MARK: - Fenêtre des autorisations

extension Coordinateur {
    func ouvrirAutorisations() {
        if let fenetre = fenetreAutorisations {
            PremierPlanTopDock.amener(fenetre, noter: noterPremierPlan)
            return
        }
        let autorisations = autorisations
        let vue = AutorisationsVue(
            accordee: { autorisations.accordee($0) },
            demander: { autorisations.demander($0) },
            fermer: { [weak self] in self?.fenetreAutorisations?.close() },
            ecranAccordeAuLancement: ecranAccordeAuLancement,
            relancer: { [weak self] in self?.relancer() },
            afficherAuDemarrage: reglages.autorisationsAuDemarrage,
            changerAffichageAuDemarrage: { [weak self] afficher in
                guard let self else { return }
                var nouveaux = reglages
                nouveaux.autorisationsAuDemarrage = afficher
                appliquer(nouveaux)
                // Les Préférences ouvertes reprennent ce réglage (sinon leur prochain changement l'écrase).
                preferences?.modele.reprendre(reglages)
            },
            bureauxIllisibles: !EspacesSkyLight.apiDisponibles,
            lireAffichageAuDemarrage: { [weak self] in self?.reglages.autorisationsAuDemarrage ?? true }
        )
        let fenetre = FenetreSwiftUI.creer(
            vue,
            titre: String(localized: "Autorisations de Top Dock", comment: "Permissions window title"),
            taille: .ajustee(largeur: 520)
        )
        // Fermée : la vue est retirée, et sa relecture de l'état chaque seconde s'arrête avec elle.
        let delegue = DelegueFermeture { [weak self, weak fenetre] in
            // Après la fermeture : la fenêtre ne perd pas sa vue pendant qu'elle se ferme.
            Task { @MainActor [weak self, weak fenetre] in
                fenetre?.contentViewController = nil
                self?.oublierAutorisations(fenetre)
            }
        }
        fenetre.delegate = delegue
        delegueAutorisations = delegue
        fenetreAutorisations = fenetre
        PremierPlanTopDock.amener(fenetre, noter: noterPremierPlan)
    }

    private func oublierAutorisations(_ fenetre: NSWindow?) {
        guard fenetreAutorisations === fenetre else { return }
        fenetreAutorisations = nil
        delegueAutorisations = nil
    }
}

extension Coordinateur {
    /// Étapes du premier plan des fenêtres de Top Dock, au journal d'activité.
    var noterPremierPlan: PremierPlanTopDock.Noter {
        let activite = activite
        return { texte in activite.noter(.operation, texte) }
    }
}
