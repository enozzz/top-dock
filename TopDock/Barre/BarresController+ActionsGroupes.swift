import AppKit

// MARK: - Actions des groupes

/// Créer, agrandir, renommer, dissoudre, retirer et fermer un groupe. Les groupes sont relus
/// au moment d'agir ; les actions d'un groupe ne vident pas la sélection.
extension BarresController {
    static let limiteGroupes = String(
        localized: "\(EtatGroupes.maximumGroupes) groupes au plus : dissolvez-en un d'abord."
    )

    /// « Grouper » ces fenêtres : un groupe qu'elles contiennent tout entier absorbe les autres (« 1
    /// fenêtre ajoutée à Travail »), sinon un nouveau groupe (« Groupe 1 créé, 3 fenêtres ») ; la limite
    /// est expliquée.
    @discardableResult
    func grouper(_ fenetres: [Fenetre], ecran: String?) -> Groupement? {
        guard actif, let groupes = dependances.groupes, fenetres.count >= EtatGroupes.minimumMembres else { return nil }
        guard let resultat = groupes.grouper(fenetres) else {
            annoncerEtMontrer(Self.limiteGroupes, ecran: ecran)
            return nil
        }
        geste.annoncer(Self.messageGroupement(resultat))
        return resultat
    }

    static func messageGroupement(_ resultat: Groupement) -> String {
        switch resultat {
        case let .cree(groupe): String(localized: "\(groupe.nom) créé, \(groupe.membres.count) fenêtres")
        case let .agrandi(groupe, 0): String(localized: "Ces fenêtres forment déjà \(groupe.nom)")
        case let .agrandi(groupe, ajoutees): String(localized: "\(ajoutees) fenêtres ajoutées à \(groupe.nom)")
        }
    }

    /// « Grouper N fenêtres » : les fenêtres choisies, retrouvées maintenant ; la sélection est vidée.
    func grouperSelection(_ choisies: [SelectionBarre.FenetreChoisie], ecran: String) {
        let fenetres = localiser(choisies, tousLesEcrans: true).map(\.fenetre)
        viderSelection(redisposer: false)
        grouper(fenetres, ecran: ecran)
    }

    /// « Ajouter au groupe ▸ Travail », ou un dépôt sur ce groupe : les fenêtres y entrent (quittent le
    /// leur), `maximumMembres` au plus.
    func ajouterAuGroupe(_ fenetres: [Fenetre], groupe id: UUID) {
        guard actif, let groupes = dependances.groupes, let groupe = groupes.etat.groupe(id: id) else { return }
        let ajoutees = groupes.ajouter(fenetres, a: id)
        geste.annoncer(Self.messageGroupement(.agrandi(groupe, ajoutees: ajoutees)))
    }

    /// « Grouper avec ▸ » une autre fenêtre de la pastille : si elle est groupée, la fenêtre rejoint son
    /// groupe ; sinon les deux forment un nouveau groupe.
    func grouperAvec(_ fenetre: Fenetre, autre: Fenetre, ecran: String) {
        grouperAvec([fenetre], autres: [autre], ecran: ecran)
    }

    /// Les mêmes, pour des icônes réunies (`fenetres` et `autres` : toutes leurs fenêtres).
    func grouperAvec(_ fenetres: [Fenetre], autres: [Fenetre], ecran: String) {
        guard let autre = autres.first else { return }
        if let groupe = etatGroupes.groupe(de: autre.id) {
            ajouterAuGroupe(fenetres, groupe: groupe.id)
        } else {
            grouper(fenetres + autres, ecran: ecran)
        }
    }

    // MARK: Renommer

    /// « Modifier le groupe… » et bouton « Modifier le groupe » de l'aperçu (`pres` : le cadre du
    /// panneau des aperçus, où la fenêtre se place) : un petit champ et la palette des couleurs dans une
    /// fenêtre non activante. Le nom : vide, inchangé ou annulé, rien. La couleur s'applique dès qu'elle
    /// est choisie ; « OK » (ou Retour) la garde, même sans nouveau nom ; toute autre fin (Annuler, Échap,
    /// case de fermeture, autre groupe demandé, barres masquées) remet celle d'avant ; un groupe disparu
    /// entre-temps n'a rien à remettre. Une seule fenêtre à la fois : la même demande la ramène devant,
    /// une autre ferme la précédente.
    func renommerGroupe(_ id: UUID, identifiant: String, pres cadre: CGRect? = nil) {
        guard actif else {
            groupesBarres.suiviRenommage = .refuse("barres masquées")
            return
        }
        guard let groupe = etatGroupes.groupe(id: id) else {
            groupesBarres.suiviRenommage = .refuse("groupe introuvable")
            return
        }
        if let ouverte = groupesBarres.renommage {
            guard ouverte.groupe != id else {
                donnerLeClavierAuRenommage()
                return
            }
            fermerRenommage("autre groupe demandé")
        }
        var repondu = false
        let demander = groupesBarres.demanderNom
        groupesBarres.suiviRenommage = .ouvert(nom: groupe.nom)
        let fenetre = demander(id, groupe.nom, barres[identifiant]?.ecran) { [weak self] nom in
            repondu = true
            self?.groupeRenomme(id, nom: nom)
        }
        guard let fenetre else {
            groupesBarres.suiviRenommage = .ferme("aucune fenêtre créée")
            return
        }
        // Gardée jusqu'à la réponse (déjà donnée : rien à garder).
        if !repondu {
            groupesBarres.renommage = fenetre
            groupesBarres.couleurAvantRenommage = (id, groupe.couleur)
            fenetre.proposerCouleurs(groupe.couleur) { [weak self] couleur in
                self?.dependances.groupes?.colorer(id, en: couleur)
            }
            if let cadre {
                fenetre.placer(pres: cadre)
            }
            donnerLeClavierAuRenommage()
        }
    }

    /// Le clavier à la fenêtre de renommage : tout de suite hors d'un menu ; sinon au tour qui suit la
    /// fin du suivi du menu (`menuFerme`), car la fin du menu rend le clavier à l'app au premier plan.
    private func donnerLeClavierAuRenommage() {
        guard !menuOuvert else {
            groupesBarres.clavierApresMenu = true
            return
        }
        groupesBarres.renommage?.ramener()
    }

    /// Un menu contextuel (ou celui de l'icône) vient de se fermer : la fenêtre de renommage ouverte
    /// depuis lui prend le clavier au tour suivant, une fois le suivi du menu tout à fait fini.
    func menuFerme() {
        guard groupesBarres.clavierApresMenu else { return }
        groupesBarres.clavierApresMenu = false
        groupesBarres.clavierDiffere?.cancel()
        groupesBarres.clavierDiffere = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled else { return }
            groupesBarres.clavierDiffere = nil
            groupesBarres.renommage?.ramener()
        }
    }

    private func groupeRenomme(_ id: UUID, nom: String?) {
        // Libérée au tour suivant, pas pendant son propre événement (bouton, Retour, case de fermeture).
        // Fermée par le contrôleur (`fermerRenommage`), elle n'est déjà plus gardée et sa raison est notée.
        if let fenetre = groupesBarres.renommage, fenetre.groupe == id {
            groupesBarres.renommage = nil
            groupesBarres.suiviRenommage = .ferme(nom.map { "nom « \($0) » donné" } ?? "annulé")
            Task { @MainActor in withExtendedLifetime(fenetre) {} }
        } else if case .ouvert = groupesBarres.suiviRenommage {
            // Réponse donnée pendant `demander`, avant d'être gardée.
            groupesBarres.suiviRenommage = .ferme(nom.map { "nom « \($0) » donné" } ?? "annulé")
        }
        let avant = groupesBarres.couleurAvantRenommage
        groupesBarres.couleurAvantRenommage = nil
        if nom == nil, let avant, avant.groupe == id {
            // Annulé : la couleur choisie dans la palette est remise.
            dependances.groupes?.colorer(id, en: avant.couleur)
        }
        guard let nom, let ancien = etatGroupes.groupe(id: id)?.nom, EtatGroupes.nomValide(nom) != ancien,
              dependances.groupes?.renommer(id, en: nom) == true, let renomme = etatGroupes.groupe(id: id)
        else {
            return
        }
        geste.annoncer(String(localized: "Groupe renommé : \(renomme.nom)"))
    }

    /// Groupe disparu (dissous, ses fenêtres fermées) : sa fenêtre de renommage se ferme.
    func fermerRenommageSiGroupeDisparu() {
        guard let ouverte = groupesBarres.renommage, etatGroupes.groupe(id: ouverte.groupe) == nil else { return }
        fermerRenommage("groupe disparu")
    }

    /// Barres masquées, groupe disparu, autre groupe demandé : la fenêtre de renommage se ferme sans
    /// rien changer, et `--diagnostic` dit pourquoi.
    func fermerRenommage(_ raison: String) {
        groupesBarres.clavierApresMenu = false
        groupesBarres.clavierDiffere?.cancel()
        groupesBarres.clavierDiffere = nil
        guard let ouverte = groupesBarres.renommage else { return }
        groupesBarres.renommage = nil
        groupesBarres.suiviRenommage = .ferme(raison)
        ouverte.finir(nil)
    }

    /// « Renommage : … » (`--diagnostic`) : jamais demandé, refusé, la fenêtre
    /// ouverte (cadre en coordonnées du haut, numéro, bureaux, clavier), ou fermée et pourquoi.
    func ligneRenommage() -> String {
        switch groupesBarres.suiviRenommage {
        case .jamaisDemande:
            return "Renommage : jamais demandé"
        case let .refuse(raison):
            return "Renommage : refusé : \(raison)"
        case let .ferme(raison):
            return "Renommage : fermé : \(raison)"
        case let .ouvert(nom):
            let debut = "Renommage : demandé pour « \(nom) » → "
            guard let ouverte = groupesBarres.renommage else { return debut + "aucune fenêtre gardée" }
            var texte = debut + ouverte.etat
            if let numero = ouverte.numeroFenetre {
                let affiches = dependances.espaces.lire().map(\.actif).sorted()
                texte += ", bureaux \(dependances.espaces.bureaux(deLaFenetre: numero).sorted()) (affichés \(affiches))"
            }
            if groupesBarres.clavierApresMenu {
                texte += ", clavier attendu après le menu"
            }
            return texte
        }
    }

    // MARK: Dissoudre, retirer

    /// « Dissoudre le groupe » : ses fenêtres ne sont plus groupées, rien d'autre ne change.
    func dissoudreGroupe(_ id: UUID) {
        guard actif, let groupe = dependances.groupes?.dissoudre(id) else { return }
        geste.annoncer(String(localized: "\(groupe.nom) dissous", comment: "Group name, then dissolved"))
    }

    /// « Retirer la fenêtre du groupe » (un groupe de deux fenêtres est alors dissous, et l'annonce le dit).
    func retirerDuGroupe(_ fenetre: CGWindowID) {
        guard actif, let groupe = etatGroupes.groupe(de: fenetre) else { return }
        dependances.groupes?.retirer([fenetre])
        if etatGroupes.groupe(id: groupe.id) != nil {
            geste.annoncer(String(localized: "Fenêtre retirée de \(groupe.nom)"))
        }
    }

    // MARK: Fermer

    /// « Fermer N fenêtres » : comme le groupe jeté sur la poubelle (un écran après l'autre) ; refusé
    /// pendant une autre opération. La sélection reste.
    func fermerGroupe(_ id: UUID, ecran: String) {
        guard actif, let groupe = etatGroupes.groupe(id: id) else { return }
        if let refus = refusOperationGroupe {
            annoncerEtMontrer(refus, ecran: ecran)
            return
        }
        fermerSelection(choisies(du: groupe, ecran: ecran), ecran: ecran, viderLaSelection: false)
    }
}
