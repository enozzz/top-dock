import AppKit

// MARK: - Cycle entre les fenêtres d'une icône réunie

/// « Regrouper les fenêtres d'une même app » : des clics répétés sur l'icône d'une app passent d'une de
/// ses fenêtres à la suivante, en boucle (`CycleReunies`). Le premier clic, l'app n'étant pas au premier
/// plan, amène sa fenêtre la plus récente, comme avant.
extension BarresController {
    /// Clic sur une icône réunie hors des groupes : le bureau est validé tout de suite, puis l'ordre des
    /// fenêtres et l'app au premier plan sont lus hors du fil principal, et la fenêtre choisie y passe.
    func cyclerReunie(_ fenetre: Fenetre, membres: [Fenetre], identifiant: String, index: Int) {
        guard !refuserPendantOperation(), let bureau = barres[identifiant]?.contenus[safe: index]?.bureau else {
            return
        }
        cliquer(identifiant: identifiant, index: index, focus: false)
        let fenetres = dependances.fenetres
        // Jeton de ce clic, lu après la validation : un clic, un geste ou une nouvelle demande l'abandonnent.
        let jeton = dependances.actions.jetonPremierPlan
        groupesBarres.decisionClic = Task { [weak self] in
            let (affichees, devant) = await Task.detached(priority: .userInitiated) {
                (fenetres.affichees().filter(\.estFenetreDApp), fenetres.pidAppDevant)
            }.value
            guard let self else { return }
            if !Task.isCancelled {
                groupesBarres.decisionClic = nil
            }
            guard !Task.isCancelled, actif, dependances.actions.jetonPremierPlan == jeton else { return }
            let cible = fenetreDuCycle(
                fenetre,
                membres: membres,
                cle: cleCycle(fenetre, identifiant: identifiant, bureau: bureau),
                lecture: ClicLogoGroupe.Lecture(
                    ordre: affichees.map(\.id),
                    devant: devant,
                    premiere: affichees.first { $0.pid == fenetre.pid }?.id
                )
            ) ?? fenetre
            let rejoint = rejoindreBureau(de: cible, identifiant: identifiant, index: index)
            let actions = dependances.actions
            apres(.milliseconds(rejoint ? 350 : 120)) { actions.mettreAuPremierPlan(cible, jeton: jeton) }
        }
    }

    /// Icône d'un cycle. « Icônes seules » : la pastille suit le bureau affiché, qui ne distingue donc pas l'icône.
    func cleCycle(_ fenetre: Fenetre, identifiant: String, bureau: UInt64) -> CycleReunies.Cle {
        let sansBureau = reglages(de: identifiant).contenu == .iconesSeules
        return CycleReunies.Cle(ecran: identifiant, bureau: sansBureau ? 0 : bureau, pid: fenetre.pid)
    }

    /// Fenêtre de l'icône réunie à amener devant (`CycleReunies.suivante`), l'ordre du cycle retenu ;
    /// `nil` si l'icône ne réunit pas plusieurs fenêtres.
    func fenetreDuCycle(
        _ fenetre: Fenetre,
        membres: [Fenetre]?,
        cle: CycleReunies.Cle,
        lecture: ClicLogoGroupe.Lecture
    ) -> Fenetre? {
        guard let membres, membres.count > 1, let choix = CycleReunies.suivante(
            membres.map(\.id),
            cle: cle,
            appDevant: CycleReunies.iconeDevant(
                membres.map(\.id),
                pid: fenetre.pid,
                pidDevant: lecture.devant,
                premiereDeLApp: lecture.premiere
            ),
            ordreAffichees: lecture.ordre,
            memoire: groupesBarres.cycleReunies
        ) else {
            return nil
        }
        groupesBarres.cycleReunies = choix.memoire
        let rang = (choix.memoire.ordre.firstIndex(of: choix.fenetre) ?? 0) + 1
        noter(.clic, "icône réunie de \(fenetre.bundle) : fenêtre \(choix.fenetre), \(rang) sur \(membres.count)")
        return membres.first { $0.id == choix.fenetre }
    }

    /// Fin d'un clic sur un logo groupé, l'ordre des fenêtres lu : déjà en tête mais son app pas au premier
    /// plan, elle y passe (focus compris) ; hors « tout le groupe », la fenêtre suivante de son icône
    /// réunie passe devant à sa place ; sinon tout le groupe, cette fenêtre seule ou rien.
    func decider(
        _ clic: ClicLogoGroupe.Contexte,
        decision: ClicLogoGroupe,
        lecture: ClicLogoGroupe.Lecture
    ) {
        let fenetre = clic.fenetre
        var decision = decision
        if decision == .rien, lecture.devant != fenetre.pid {
            decision = .fenetre
        }
        // Miniature d'un aperçu : tout le groupe vient toujours, la fenêtre cliquée en tête.
        if clic.enTete, decision == .fenetre {
            decision = .groupe
        }
        if decision != .groupe,
           let suivante = fenetreDuCycle(
               fenetre,
               membres: clic.reunies,
               cle: clic.cle,
               lecture: lecture
           ),
           suivante.id != fenetre.id
        {
            dependances.actions.mettreAuPremierPlan(suivante, jeton: clic.jeton)
            return
        }
        switch decision {
        case .groupe:
            groupesBarres.cycleReunies?.demandee = nil
            premierPlanGroupe(
                clic.groupe,
                identifiant: clic.identifiant,
                fenetre: fenetre.id,
                enTete: clic.enTete ? fenetre.id : nil,
                garderSelection: false,
                validerBureau: false,
                logos: clic.logos
            )
        case .fenetre:
            dependances.actions.mettreAuPremierPlan(fenetre, jeton: clic.jeton)
        case .rien:
            // Bureau déjà validé ; aucune fenêtre ne bouge.
            break
        }
    }
}

extension ClicLogoGroupe {
    /// Ce qui est lu de macOS, hors du fil principal, pour décider d'un clic.
    struct Lecture {
        /// Fenêtres affichées, de la plus en avant à la plus en arrière.
        let ordre: [CGWindowID]
        /// Processus de l'app au premier plan.
        let devant: pid_t?
        /// Fenêtre affichée la plus en avant de l'app de l'icône.
        let premiere: CGWindowID?
    }

    /// Ce qu'un clic sur un logo groupé retient avant de lire l'ordre des fenêtres hors du fil principal.
    struct Contexte {
        let fenetre: Fenetre
        let groupe: UUID
        let identifiant: String
        /// Miniature de l'aperçu groupé : cette fenêtre devant, avec le focus.
        let enTete: Bool
        /// Ordre des logos tel qu'on le voyait au clic.
        let logos: [CGWindowID]
        /// Fenêtres de son icône réunie (`nil` pour une miniature de l'aperçu groupé).
        let reunies: [Fenetre]?
        let cle: CycleReunies.Cle
        let jeton: UInt64
    }
}
