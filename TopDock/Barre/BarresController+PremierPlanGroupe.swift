import AppKit

// MARK: - Mettre un groupe au premier plan

extension BarresController {
    /// « Mettre le groupe au premier plan », et clic sur un logo groupé : on va sur le bureau du logo
    /// (sinon celui où le groupe a le plus de fenêtres sur cet écran), puis, à l'arrivée (1 s au plus,
    /// sinon rien ne bouge et l'annonce le dit), toutes les fenêtres du groupe affichées (sur chaque
    /// écran) passent devant ensemble, superposées dans l'ordre de leurs logos : celle de gauche tout
    /// devant, avec le focus. Celles d'un bureau non affiché ne bougent pas (l'annonce le dit). Une
    /// nouvelle demande annule la précédente ; refusé pendant une autre opération.
    /// `enTete` : une miniature de l'aperçu groupé cliquée, qui passe en tête (devant, avec le focus).
    /// `garderSelection` : les actions d'un groupe (menu, VoiceOver) gardent la sélection ; un clic simple
    /// sur un logo la vide, comme pour un logo seul.
    /// `logos` : l'ordre des logos tel que la barre le montrait à la demande (`logosGaucheADroite`), lu
    /// avant toute attente ; sans lui, celui de maintenant. La barre peut se redisposer entre le clic et la
    /// mise devant (survol fini au clic, fenêtres dans l'ordre d'usage récent) : celui de gauche est celui
    /// que l'on voyait en cliquant.
    func premierPlanGroupe(
        _ id: UUID,
        identifiant: String,
        fenetre: CGWindowID?,
        enTete: CGWindowID? = nil,
        garderSelection: Bool = true,
        validerBureau: Bool = true,
        logos: [CGWindowID]? = nil
    ) {
        guard actif, let groupe = etatGroupes.groupe(id: id), let barre = barres[identifiant] else { return }
        let logos = logos ?? logosGaucheADroite(identifiant)
        if let refus = refusOperationGroupe {
            annoncerEtMontrer(refus, ecran: identifiant)
            return
        }
        groupesBarres.premierPlan?.cancel()
        // Une nouvelle demande abandonne aussi les mises au premier plan de la précédente encore en attente.
        dependances.actions.annulerPremiersPlansEnAttente()
        let localisees = localiser(groupe, ecran: identifiant)
        guard !localisees.isEmpty else { return }
        let cible = Self.bureauPremierPlan(localisees, ecran: identifiant, fenetre: fenetre)
        // `validerBureau` faux : le clic sur le logo l'a déjà validé (aucun second changement de bureau).
        if validerBureau, let cible, let index = barre.contenus.firstIndex(where: { $0.bureau == cible }) {
            cliquer(identifiant: identifiant, index: index, focus: false, garderSelection: garderSelection)
        }
        groupesBarres.premierPlan = Task { [weak self] in
            if let cible, await self?.attendreArrivee(cible, ecran: identifiant) == false {
                guard let self, !Task.isCancelled else { return }
                groupesBarres.premierPlan = nil
                annoncerEtMontrer(Self.sansArrivee, ecran: identifiant)
                return
            }
            await self?.mettreGroupeDevant(id, identifiant: identifiant, enTete: enTete, logos: logos)
        }
    }

    static let sansArrivee = String(localized: "Le bureau du groupe n'est pas arrivé : rien n'a bougé")

    /// Bureau où mettre le groupe devant : celui de `fenetre` sur cet écran, sinon celui qui a le plus
    /// de fenêtres du groupe sur cet écran (le premier à égalité) ; `nil` si aucune n'y est.
    static func bureauPremierPlan(_ localisees: [FenetreLocalisee], ecran: String, fenetre: CGWindowID?) -> UInt64? {
        let surEcran = localisees.filter { $0.ecran == ecran }
        if let fenetre, let bureau = surEcran.first(where: { $0.fenetre.id == fenetre })?.bureau {
            return bureau
        }
        var comptes: [UInt64: Int] = [:]
        var ordre: [UInt64] = []
        for localisee in surEcran {
            if comptes[localisee.bureau] == nil {
                ordre.append(localisee.bureau)
            }
            comptes[localisee.bureau, default: 0] += 1
        }
        var meilleur: (bureau: UInt64, nombre: Int)?
        for bureau in ordre {
            let nombre = comptes[bureau] ?? 0
            if nombre > meilleur?.nombre ?? 0 {
                meilleur = (bureau, nombre)
            }
        }
        return meilleur?.bureau
    }

    /// Attend que le bureau soit affiché sur l'écran (1 s au plus, lu toutes les 50 ms) ; faux sinon.
    func attendreArrivee(_ bureau: UInt64, ecran: String) async -> Bool {
        for essai in 0 ... 20 {
            if dependances.espaces.lire().pour(ecran)?.actif == bureau {
                return true
            }
            guard essai < 20 else { break }
            do {
                try await dependances.attendre(.milliseconds(50))
            } catch {
                return false
            }
        }
        return false
    }

    /// Met devant d'un coup les fenêtres du groupe affichées, dans l'ordre de leurs logos de gauche à
    /// droite (barre de cet écran d'abord) : une seule demande à la file des actions, hors du fil
    /// principal (`ActionsFenetres.mettreGroupeAuPremierPlan` : une activation par app, les fenêtres
    /// levées de droite à gauche, le focus à la plus à gauche, qui finit tout devant). Elle porte un seul
    /// jeton : un clic ailleurs, des barres masquées ou une nouvelle demande l'abandonnent, sans annonce.
    /// L'annonce vient une fois la demande faite. `logos` : l'ordre lu à la demande (`premierPlanGroupe`).
    private func mettreGroupeDevant(
        _ id: UUID,
        identifiant: String,
        enTete: CGWindowID?,
        logos: [CGWindowID]
    ) async {
        guard actif, let groupe = etatGroupes.groupe(id: id) else { return }
        let espaces = dependances.espaces.lire()
        let localisees = localiser(groupe, ecran: identifiant, espaces: espaces)
        let affichees = localisees.filter { espaces.pour($0.ecran)?.actif == $0.bureau }
        var ordre = OrdreGroupes.gaucheADroite(affichees.map(\.fenetre), logos: logos)
        if let enTete, let rang = ordre.firstIndex(where: { $0.id == enTete }) {
            ordre.insert(ordre.remove(at: rang), at: 0)
        }
        let actions = dependances.actions
        let jeton = actions.jetonPremierPlan
        if !ordre.isEmpty {
            actions.mettreGroupeAuPremierPlan(ordre, jeton: jeton)
        }
        await actions.terminerActions()
        // Abandonnée (jeton changé) ou arrêtée pendant l'attente : pas d'annonce.
        guard !Task.isCancelled, actif, actions.jetonPremierPlan == jeton else { return }
        groupesBarres.premierPlan = nil
        // Relues après la demande : une fenêtre fermée ou une app quittée en route ne compte pas.
        let restantes = Set(localiser(groupe, ecran: identifiant).map(\.fenetre.id))
        let levees = ordre.filter { restantes.contains($0.id) && actions.nomApp($0.pid) != nil }.count
        geste.annoncer(Self.messagePremierPlan(
            groupe.nom,
            levees: levees,
            ailleurs: localisees.count - affichees.count
        ))
    }

    /// Logos des barres de gauche à droite, pastille par pastille : la barre de cet écran d'abord, puis
    /// les autres (leurs fenêtres ne se superposent pas à celles de cet écran).
    func logosGaucheADroite(_ identifiant: String) -> [CGWindowID] {
        let ecrans = [identifiant] + barres.keys.sorted().filter { $0 != identifiant }
        return ecrans.flatMap { ecran in
            (barres[ecran]?.contenus ?? []).flatMap { $0.fenetres.map(\.id) }
        }
    }

    /// « Travail au premier plan, 3 fenêtres », « … ; 2 fenêtres sont sur d'autres bureaux ».
    static func messagePremierPlan(_ nom: String, levees: Int, ailleurs: Int) -> String {
        // Une phrase entière par cas (accords selon `levees` et `ailleurs` dans le catalogue).
        switch (levees == 0, ailleurs > 0) {
        case (true, false):
            String(localized: "Aucune fenêtre de \(nom) n'est passée devant")
        case (true, true):
            String(localized: """
            Aucune fenêtre de \(nom) n'est passée devant ; \(ailleurs) fenêtres sont sur d'autres bureaux
            """)
        case (false, false):
            String(localized: "\(nom) au premier plan, \(levees) fenêtres")
        case (false, true):
            String(localized: """
            \(nom) au premier plan, \(levees) fenêtres ; \(ailleurs) fenêtres sont sur d'autres bureaux
            """)
        }
    }
}

// MARK: - Une seule fenêtre

extension BarresController {
    /// Va sur le bureau de la fenêtre (s'il n'y est pas déjà) et la met au premier plan.
    func afficher(_ fenetre: Fenetre, identifiant: String, index: Int) {
        guard !refuserPendantOperation() else { return }
        annulerFermeture(app: fenetre.bundle)
        cliquer(identifiant: identifiant, index: index, focus: false)
        let rejoint = rejoindreBureau(de: fenetre, identifiant: identifiant, index: index)
        let actions = dependances.actions
        // Jeton de ce clic : un autre clic dans les 150 ms l'abandonne.
        let jeton = actions.jetonPremierPlan
        // Une fenêtre de Top Dock (Réglages) sur le bureau affiché : AppKit la montre aussitôt, rien à
        // attendre. Sinon le bureau change d'abord : montrée tout de suite, elle resterait sur l'ancien.
        let affiche = dependances.espaces.lire().pour(identifiant)?.actif
        if !rejoint, fenetre.pid == ProcessInfo.processInfo.processIdentifier,
           barres[identifiant]?.contenus[safe: index]?.bureau == affiche
        {
            noter(.clic, "fenêtre de Top Dock \(fenetre.id) : premier plan tout de suite")
            actions.mettreAuPremierPlan(fenetre, jeton: jeton)
            return
        }
        noter(.clic, "fenêtre \(fenetre.id) : premier plan dans \(rejoint ? 350 : 150) ms")
        apres(.milliseconds(rejoint ? 350 : 150)) { actions.mettreAuPremierPlan(fenetre, jeton: jeton) }
    }
}
