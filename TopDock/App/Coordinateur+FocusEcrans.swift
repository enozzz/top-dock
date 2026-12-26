import AppKit

// MARK: - Focus entre écrans

extension Coordinateur {
    /// Module « Focus entre écrans » branché sur macOS : souris lue par AppKit, écrans par CoreGraphics,
    /// fenêtres par CGWindowList, focus par la file des actions d'accessibilité.
    func dependancesFocusEcrans() -> FocusEntreEcrans.Dependances {
        let fenetres = adaptateurs.fenetres
        let actions = adaptateurs.actions
        return FocusEntreEcrans.Dependances(
            souris: SourisSysteme(source: sourceSouris),
            ecrans: { PortCGEventTap.bornesEcrans() },
            fenetres: { fenetres.affichees() },
            bundle: { fenetres.bundle(de: $0) },
            focaliser: {
                // Un repli d'activation parti pour un écran quitté depuis ne rend pas le clavier aux
                // Préférences. Les clics et les groupes en attente, eux, continuent.
                actions.annulerReplisTopDock()
                actions.mettreAuPremierPlan($0)
            },
            clavierAilleurs: { [adaptateurs] in adaptateurs.accessibilite.clavierSurAutreMac },
            monPid: ProcessInfo.processInfo.processIdentifier,
            mesFenetres: { IndexFenetres.fenetresDeTopDock(NSApp.windows) },
            stabilisations: [
                (NotificationCenter.default, NSApplication.didChangeScreenParametersNotification),
                (adaptateurs.notificationsEspace, NSWorkspace.screensDidWakeNotification),
            ],
            noter: { [activite] in activite.noter(.operation, $0) }
        )
    }

    /// Fenêtres de Top Dock rendues à leur place au retour sur leur bureau.
    func dependancesGardePremierPlan() -> GardePremierPlan.Dependances {
        let fenetres = adaptateurs.fenetres
        let actions = adaptateurs.actions
        let noter = noterPremierPlan
        return GardePremierPlan.Dependances(
            mesFenetres: { IndexFenetres.fenetresDeTopDock(NSApp.windows) },
            fenetres: { fenetres.affichees() },
            ecrans: { PortCGEventTap.bornesEcrans() },
            monPid: ProcessInfo.processInfo.processIdentifier,
            estCle: { id in
                NSApp.isActive && ActionsSysteme.fenetreDeTopDock(id, parmi: NSApp.windows)?.isKeyWindow == true
            },
            enVisite: { [weak barres] in barres?.enVisite ?? false },
            demandes: { actions.demandesPremierPlan },
            lever: { ActionsSysteme.fenetreDeTopDock($0, parmi: NSApp.windows)?.orderFrontRegardless() },
            ramener: { id in
                let demandes = actions.demandesPremierPlan
                ActionsSysteme.ramenerFenetreDeTopDock(id, noter: noter) {
                    // Sur un autre bureau, l'activation emporterait la fenêtre (`moveToActiveSpace`).
                    actions.demandesPremierPlan == demandes
                        && ActionsSysteme.fenetreDeTopDock(id, parmi: NSApp.windows)?.isOnActiveSpace == true
                }
            },
            noter: noter
        )
    }

    /// Badges des apps et place des fenêtres de Top Dock relus à chaque lecture des fenêtres (aucune
    /// minuterie de plus).
    private func brancherBadges() {
        indexFenetres.aChaqueLecture = { [weak barres, weak gardePremierPlan] in
            barres?.actualiserBadges()
            gardePremierPlan?.relever()
        }
    }

    var lignesFocus: [String] {
        [focusEcrans.ligne(), iconesMissionControl.ligne()]
    }

    /// Raccourcis globaux, focus entre écrans et icônes de Mission Control, à chaque changement de réglages, à la
    /// pause et à la reprise.
    func appliquerModulesSysteme() {
        let reglages = enPause ? reglages.effectifs.enPause : reglages.effectifs
        appliquerRaccourcis(reglages)
        brancherBadges()
        focusEcrans.delai = TimeInterval(reglages.delaiFocusEcrans)
        focusEcrans.activer(reglages.focusEntreEcrans)
        appliquerIconesMissionControl(reglages)
        // Changé, il relit les fenêtres : rien n'est lu en pause.
        if !enPause {
            indexFenetres.modeSecondaires = reglages.fenetresSecondaires
        }
    }
}
