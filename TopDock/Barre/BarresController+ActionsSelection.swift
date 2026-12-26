import AppKit

/// Rangement lancé par un dépôt ou un menu ; son message est annoncé à la fin (`lancer`).
typealias OperationRangement = @MainActor (ServiceRangementFenetres, UInt64?) async -> Message?

/// Fenêtres d'un même bureau à fermer ensemble.
private struct GroupeFermeture {
    let ecran: String
    let bureau: UInt64
    let fenetres: [Fenetre]
}

/// Fenêtre trouvée dans l'index : son bureau et les écrans qui le montrent.
private struct FenetreTrouvee {
    let fenetre: Fenetre
    let bureau: UInt64
    var ecrans: Set<String>
}

/// Une fenêtre choisie, retrouvée dans l'index au moment d'agir.
struct FenetreLocalisee: Equatable {
    let fenetre: Fenetre
    let bureau: UInt64
    let ecran: String
}

// MARK: - Actions groupées

/// Ce qui s'applique à toute la sélection :
/// - glisser l'un des logos sélectionnés sur la poubelle de sa pastille ferme toutes les fenêtres
///   sélectionnées (« Fermer N fenêtres ») ; sur la pastille d'un autre bureau, il les y envoie
///   (`BarresController+Envoi`) ; lâché ailleurs, il revient ;
///   le vrai dépôt d'un autre objet vide la sélection et ne concerne que lui (un clic tremblé, un objet
///   revenu la gardent) ;
/// - le menu d'un élément sélectionné : « Fermer N fenêtres », « Grouper N fenêtres », « Tout
///   désélectionner », puis les éléments habituels de l'élément cliqué ; pour des bureaux, « Fermer N
///   bureaux » (de droite à gauche, par `OperationsBureaux`, jamais tous ceux d'un écran).
/// « Déplacer N fenêtres vers ▸ » les envoie sur un autre bureau, là où macOS le permet. Les éléments sont
/// relus au moment d'agir (fenêtre déplacée par l'utilisateur, fermée), et la sélection est vidée dès
/// que l'action part. Un arrêt (Échap, appui, barres masquées, écran retiré) vaut pour toute l'opération.
extension BarresController {
    // MARK: Glisser-déposer

    /// Logo pris qui fait partie de la sélection.
    func priseDansSelection(_ prise: PriseGeste) -> Bool {
        guard case let .logo(_, _, _, fenetre) = prise else { return false }
        return selection.contenu.contient(fenetre: fenetre.id)
    }

    /// Fenêtres qu'emporte le logo pris : toute la sélection s'il en fait partie, sinon tout son
    /// groupe ; `nil` pour un logo seul (ou ses fenêtres de la même app avec ⌥).
    func fenetresEmportees(_ prise: PriseGeste) -> [SelectionBarre.FenetreChoisie]? {
        if priseDansSelection(prise) {
            return fenetresSelectionnees
        }
        return emporteesDuGroupe(prise)
    }

    /// La sélection, chaque icône réunie dépliée en toutes ses fenêtres (retrouvées dans l'index au
    /// moment d'agir : elles peuvent être sur plusieurs bureaux en « Icônes seules »).
    var fenetresSelectionnees: [SelectionBarre.FenetreChoisie] {
        let choisies = selection.contenu.fenetres
        guard quelquePart(\.regrouperParApp) else { return choisies }
        var vues = Set<CGWindowID>()
        return choisies.flatMap { choisie -> [SelectionBarre.FenetreChoisie] in
            guard let membres = barres[choisie.ecran]?.contenus.lazy.compactMap({ $0.reunies[choisie.id] }).first
            else {
                return [choisie]
            }
            return membres.map { SelectionBarre.FenetreChoisie(id: $0.id, bureau: 0, ecran: choisie.ecran) }
        }.filter { vues.insert($0.id).inserted }
    }

    /// Fenêtres emportées retrouvées dans l'index ; celles d'un groupe sur tous les écrans, barre cachée
    /// comprise (une fenêtre réduite n'est pas retrouvée : elle ne compte pas).
    func localiserEmportees(_ prise: PriseGeste) -> [FenetreLocalisee]? {
        guard let emportees = fenetresEmportees(prise) else { return nil }
        return localiser(emportees, tousLesEcrans: !priseDansSelection(prise))
    }

    /// Début d'un glissement : un logo de la sélection l'emporte toute, un logo groupé tout son groupe
    /// (« ×N » sur le fantôme). Un autre objet ne vide la sélection qu'au vrai dépôt
    /// (`viderSelectionAuDepot`) : un ⌘ + clic tremblé reste un ⌘ + clic.
    func selectionAuDebutDuGeste(_ prise: PriseGeste) {
        // ⌥ figé au début du geste pour un logo groupé (lui seul, ou tout son groupe).
        groupesBarres.optionAuDebut = optionTenue
        guard let emportees = localiserEmportees(prise) else {
            // Icône réunie : toutes ses fenêtres (⌥ au début : sa plus récente seule).
            if case let .logo(ecran, _, bureau, fenetre) = prise {
                let nombre = fenetresPrises(fenetre, ecran: ecran, bureau: bureau).count
                geste.fantome?.montrerNombre(nombre > 1 ? nombre : nil)
            }
            return
        }
        let nombre = emportees.count
        geste.fantome?.montrerNombre(nombre > 1 ? nombre : nil)
    }

    /// Dépôt d'un objet hors de la sélection sur une cible (poubelle, cisaille, dupliquer, un autre logo) :
    /// la sélection est vidée (l'action ne concerne que lui). Un objet revenu la garde.
    func viderSelectionAuDepot(_ prise: PriseGeste, cible: CibleDepot) {
        guard selectionActive, !priseDansSelection(prise), cible != .aucune else { return }
        viderSelection(redisposer: false)
    }

    /// Fenêtres de la sélection emportées par un logo (« fermer N fenêtres » sous le fantôme), plus d'une.
    func nombreSelection(_ prise: PriseGeste) -> Int? {
        guard let emportees = localiserEmportees(prise), emportees.count > 1 else { return nil }
        return emportees.count
    }

    /// Fermeture de la sélection pour un logo de la sélection jeté (la sélection est vidée), ou de son
    /// groupe pour un logo groupé ; `nil` pour un autre logo.
    func fermetureSelection(_ prise: PriseGeste) -> OperationRangement? {
        guard let choisies = localiserEmportees(prise) else { return nil }
        if priseDansSelection(prise) {
            viderSelection(redisposer: false)
        }
        return fermeture(choisies, ecranPrincipal: prise.ecran)
    }

    /// Ferme les fenêtres, bureau par bureau (l'accessibilité ne voit que celles du bureau affiché) :
    /// l'écran de `ecranPrincipal` d'abord, puis les autres ; sur chaque écran, le bureau affiché
    /// d'abord, et le retour au bureau de départ après son dernier bureau. Une app qui demande une
    /// confirmation arrête tout (on reste sur son bureau, où est sa demande). Un arrêt (Échap, appui,
    /// barres masquées, écran retiré, tâche annulée) vaut pour la suite ; sauf souris reprise ou arrêt
    /// dur, on revient alors au bureau de départ de chaque écran visité.
    func fermeture(_ choisies: [FenetreLocalisee], ecranPrincipal: String) -> OperationRangement {
        let espaces = dependances.espaces.lire()
        let (groupes, retoursDepart) = Self.groupes(choisies, ecranPrincipal: ecranPrincipal, espaces: espaces)
        let actions = dependances.actions
        let nom: (Fenetre) -> String = { actions.nomApp($0.pid) ?? $0.bundle }
        let noms = Set(choisies.map { nom($0.fenetre) })
        return { [weak self] rangement, retour in
            var retours = retoursDepart
            if retour != nil {
                retours[ecranPrincipal] = retour
            }
            let (bilan, attente) = await self?.fermer(groupes, retours: retours, rangement: rangement, nom: nom)
                ?? (BilanRangement(total: choisies.count, annule: true), nil)
            return Self.messageFermetureGroupee(bilan, attente: attente, nom: noms.count == 1 ? noms.first : nil)
        }
    }

    /// Groupes à fermer, dans l'ordre (voir `fermeture`), et le bureau de départ de chaque écran.
    private static func groupes(
        _ choisies: [FenetreLocalisee],
        ecranPrincipal: String,
        espaces: [BureauxEcran]
    ) -> ([GroupeFermeture], [String: UInt64]) {
        let ecrans = [ecranPrincipal] + Set(choisies.map(\.ecran)).subtracting([ecranPrincipal]).sorted()
        var groupes: [GroupeFermeture] = []
        var retours: [String: UInt64] = [:]
        for ecran in ecrans {
            let affiche = espaces.strictementPour(ecran)?.actif
            retours[ecran] = affiche
            let surEcran = choisies.filter { $0.ecran == ecran }
            var bureaux: [UInt64] = []
            for choisie in surEcran where !bureaux.contains(choisie.bureau) {
                bureaux.append(choisie.bureau)
            }
            if let affiche, let rang = bureaux.firstIndex(of: affiche) {
                bureaux.insert(bureaux.remove(at: rang), at: 0)
            }
            for bureau in bureaux {
                let fenetres = surEcran.filter { $0.bureau == bureau }.map(\.fenetre)
                groupes.append(GroupeFermeture(ecran: ecran, bureau: bureau, fenetres: fenetres))
            }
        }
        return (groupes, retours)
    }

    /// Ferme les groupes un par un ; l'arrêt est relu avant chacun. Le bilan, et l'app qui demande une
    /// confirmation s'il y en a une.
    private func fermer(
        _ groupes: [GroupeFermeture],
        retours: [String: UInt64],
        rangement: ServiceRangementFenetres,
        nom: (Fenetre) -> String
    ) async -> (BilanRangement, String?) {
        var bilan = BilanRangement(total: groupes.map(\.fenetres.count).reduce(0, +))
        var sansRetour: [String] = []
        for (rang, groupe) in groupes.enumerated() {
            if Task.isCancelled || geste.arretDemande || !actif {
                bilan.annule = true
                break
            }
            let dernier = !groupes[(rang + 1)...].contains { $0.ecran == groupe.ecran }
            let resultat = await rangement.fermer(
                groupe.fenetres,
                bureau: groupe.bureau,
                ecran: groupe.ecran,
                retour: dernier ? retours[groupe.ecran] : nil
            )
            sansRetour.removeAll { $0 == groupe.ecran }
            if !dernier {
                sansRetour.append(groupe.ecran)
            }
            bilan.reussis += resultat.reussis
            bilan.enAttente += resultat.enAttente
            if resultat.enAttente > 0 {
                // On reste sur le bureau de l'app, où est sa demande.
                return (bilan, groupe.fenetres.first.map(nom))
            }
            if resultat.annule {
                bilan.annule = true
                break
            }
        }
        if bilan.annule {
            revenirApresArret(sansRetour, retours: retours)
        }
        return (bilan, nil)
    }

    /// Après l'arrêt d'une fermeture groupée : retour au bureau de départ des écrans laissés sur un autre
    /// bureau, sauf arrêt dur (souris reprise, barres masquées), tâche annulée.
    func revenirApresArret(_ ecrans: [String], retours: [String: UInt64]) {
        guard actif, !geste.arretDur, !Task.isCancelled else { return }
        let espaces = dependances.espaces.lire()
        for ecran in ecrans {
            guard let retour = retours[ecran], let bureaux = espaces.strictementPour(ecran), bureaux.actif != retour
            else {
                continue
            }
            dependances.bascule.aller(vers: retour, ecran: ecran)
        }
    }

    static func messageFermetureGroupee(_ bilan: BilanRangement, attente: String?, nom: String?) -> Message {
        if let attente {
            return Message(
                texte: String(localized: "\(attente) demande une confirmation", comment: "App name; closing awaits it"),
                bulle: true
            )
        }
        if let nom, bilan.reussis == bilan.total || bilan.total == 1 {
            return messageFermeture(bilan, nom: nom)
        }
        if bilan.reussis == bilan.total, !bilan.annule {
            return Message(texte: String(localized: "\(bilan.reussis) fenêtres fermées"))
        }
        guard bilan.reussis > 0 else {
            return Message(
                texte: bilan.annule ? String(localized: "Fermeture annulée")
                    : String(localized: "Les fenêtres n'ont pas pu être fermées"),
                bulle: true
            )
        }
        let texte = String(
            localized: "\(bilan.reussis) fenêtres sur \(bilan.total) fermées ; les autres sont restées ouvertes."
        )
        return Message(texte: texte, bulle: true)
    }

    /// Fenêtres choisies retrouvées dans l'index (bureau actuel, écran de sa barre) ; celles qui ont
    /// disparu sont oubliées. `espaces` : une lecture déjà faite ; `tousLesEcrans` : aussi les écrans dont
    /// la barre est cachée (groupes : app en plein écran, écran masqué dans les Préférences).
    func localiser(
        _ choisies: [SelectionBarre.FenetreChoisie],
        espaces: [BureauxEcran]? = nil,
        tousLesEcrans: Bool = false
    ) -> [FenetreLocalisee] {
        let espaces = espaces ?? dependances.espaces.lire()
        var trouvees: [CGWindowID: FenetreTrouvee] = [:]
        let ecrans = tousLesEcrans ? dependances.ecrans.ecrans.map(\.identifiant)
            : barres.filter(\.value.visible).map(\.key)
        for identifiant in ecrans {
            for bureau in espaces.pour(identifiant)?.numerotes ?? [] {
                for fenetre in dependances.index.fenetresParBureau[bureau.id] ?? [] {
                    var trouvee = trouvees[fenetre.id]
                        ?? FenetreTrouvee(fenetre: fenetre, bureau: bureau.id, ecrans: [])
                    trouvee.ecrans.insert(identifiant)
                    trouvees[fenetre.id] = trouvee
                }
            }
        }
        return choisies.compactMap { choisie in
            guard let trouvee = trouvees[choisie.id] else { return nil }
            let ecran = trouvee.ecrans.contains(choisie.ecran) ? choisie.ecran : trouvee.ecrans.min() ?? choisie.ecran
            return FenetreLocalisee(fenetre: trouvee.fenetre, bureau: trouvee.bureau, ecran: ecran)
        }
    }

    // MARK: Actions du menu

    /// « Fermer N fenêtres » : comme la sélection jetée sur la poubelle.
    func fermerSelection(_ choisies: [SelectionBarre.FenetreChoisie], ecran: String, viderLaSelection: Bool = true) {
        guard actif, !operationExclusive, dependances.depot != nil else { return }
        let localisees = localiser(choisies, tousLesEcrans: !viderLaSelection)
        guard !localisees.isEmpty else { return }
        if viderLaSelection {
            viderSelection(redisposer: false)
        }
        lancer(ecran: ecran, fenetres: localisees.count, fermeture(localisees, ecranPrincipal: ecran))
    }

    // MARK: Fermer des bureaux

    /// Pourquoi « Fermer N bureaux » est impossible, ou `nil` (mêmes raisons et mêmes textes que
    /// « Fermer le bureau », `OffreBureaux`).
    func refusFermetureBureaux(_ choisis: [SelectionBarre.BureauChoisi]) -> String? {
        let operations = operationsBureaux
        guard !operations.indisponible else { return OffreBureaux.infobulleIndisponible }
        guard operations.disponible else { return MenusContextuels.sansAccessibilite }
        guard !operationExclusive else { return Self.autreOperation }
        let espaces = dependances.espaces.lire()
        for ecran in Set(choisis.map(\.ecran)).sorted() {
            guard let bureaux = espaces.strictementPour(ecran) else { return Self.ecranDebranche }
            let fermes = Set(choisis.filter { $0.ecran == ecran }.map(\.id))
            if Set(bureaux.numerotes.map(\.id)).isSubset(of: fermes) {
                return String(localized: "Il faut garder au moins un bureau sur cet écran")
            }
        }
        guard choisis.allSatisfy({ operations.peutFermer($0.id, ecran: $0.ecran) }) else {
            return String(localized: "Ces bureaux ne peuvent pas tous être fermés d'ici")
        }
        return nil
    }

    static let ecranDebranche = String(localized: "Écran débranché")

    /// « Fermer N bureaux » : de droite à gauche (l'ordre lu dans les bureaux de l'écran), par le chemin
    /// de « Fermer le bureau » (on quitte d'abord les bureaux à fermer, pour le bureau de départ ou le
    /// plus proche des bureaux gardés), sans annonce par bureau : une seule phrase à la fin. Un échec
    /// (bulle), Échap ou un appui arrêtent la suite. Refusé s'il ne resterait aucun bureau sur un écran.
    func fermerBureauxSelection(_ choisis: [SelectionBarre.BureauChoisi]) {
        guard actif, let premier = choisis.first?.ecran else { return }
        if signalerIndisponible(premier) {
            return
        }
        if let refus = refusFermetureBureaux(choisis) {
            annoncerEtMontrer(refus, ecran: premier)
            return
        }
        let espaces = dependances.espaces.lire()
        let groupes = Set(choisis.map(\.ecran)).sorted().map { ecran -> (ecran: String, bureaux: [UInt64]) in
            let fermes = Set(choisis.filter { $0.ecran == ecran }.map(\.id))
            let ordre = espaces.strictementPour(ecran)?.numerotes.map(\.id) ?? []
            return (ecran, ordre.filter(fermes.contains).reversed())
        }
        viderSelection(redisposer: false)
        // Comme « Fermer le bureau » : le focus d'avant est rendu à la fin (`BarresController+FocusOperation`), sauf si
        // l'on quitte le bureau affiché ou un bureau visité (le focus suit le changement de bureau).
        let afficheFerme = choisis.contains { espaces.pour($0.ecran)?.actif == $0.id }
        let focus = enVisite || afficheFerme ? nil : GardeFocus(ecran: premier)
        let operations = operationsBureaux
        operations.reserver()
        outilsBureaux.afficherSignalement = { [weak self] in self?.montrerBulle($0) }
        operations.terminee = { [weak self] _ in
            self?.dependances.index.rafraichir()
            self?.rafraichir(force: true)
        }
        geste.arretDemande = false
        geste.arretDur = false
        geste.messageArret = EtatGeste.arretBureaux
        geste.ecranOperation = premier
        geste.operation = Task { [weak self] in
            if let focus, !Task.isCancelled {
                await self?.noterFocusAvantOperation(focus)
            }
            let message = await self?.fermerGroupes(groupes, operations: operations)
            operations.liberer()
            self?.rendreFocusApresOperation()
            self?.finOperation(message)
        }
        surveiller()
    }

    private func fermerGroupes(
        _ groupes: [(ecran: String, bureaux: [UInt64])],
        operations: OperationsBureaux
    ) async -> Message? {
        var fermes = 0
        var fenetres = Set<CGWindowID>()
        let total = groupes.map(\.bureaux.count).reduce(0, +)
        groupes: for groupe in groupes {
            for (rang, bureau) in groupe.bureaux.enumerated() {
                guard actif, !Task.isCancelled, !geste.arretDemande else { break groupes }
                guard dependances.espaces.lire().strictementPour(groupe.ecran) != nil else {
                    return Message(texte: Self.ecranDebranche, bulle: true)
                }
                if rang == 0 {
                    quitterSurvolPourBureaux(groupe.ecran, eviter: Set(groupe.bureaux))
                }
                fenetres.formUnion(dependances.espaces.fenetres(du: bureau))
                // Réservée de nouveau entre deux bureaux : une autre demande ne passe pas entre eux.
                operations.reserver()
                guard await operations.fermer(bureau, ecran: groupe.ecran, annoncer: false) else { break groupes }
                fermes += 1
            }
        }
        guard fermes > 0 else { return nil }
        // Une seule phrase, avec le bureau où sont leurs fenêtres (un seul écran, un seul bureau).
        var destination: Int?
        if groupes.count == 1, let ecran = groupes.first?.ecran {
            let numerotes = dependances.espaces.lire().strictementPour(ecran)?.numerotes.map(\.id) ?? []
            let espaces = dependances.espaces
            destination = Self.bureauDArrivee(fenetres, parmi: numerotes) { espaces.fenetres(du: $0) }
        }
        return Message(texte: Self.messageBureauxFermes(fermes, sur: total, destination: destination))
    }

    /// Numéro du bureau où sont toutes les fenêtres retrouvées des bureaux fermés ; `nil` si aucune
    /// n'est retrouvée ou si elles sont sur plusieurs bureaux (l'annonce ne nomme alors aucun bureau).
    static func bureauDArrivee(
        _ fenetres: Set<CGWindowID>,
        parmi numerotes: [UInt64],
        fenetresDu: (UInt64) -> [CGWindowID]
    ) -> Int? {
        guard !fenetres.isEmpty else { return nil }
        let rangs = numerotes.indices.filter { !fenetres.isDisjoint(with: fenetresDu(numerotes[$0])) }
        guard rangs.count == 1, let rang = rangs.first else { return nil }
        return rang + 1
    }

    /// « 2 bureaux fermés, leurs fenêtres sont sur le bureau 1 », « 1 bureau fermé sur 3 ».
    static func messageBureauxFermes(_ fermes: Int, sur total: Int, destination: Int?) -> String {
        // Une phrase entière par cas (accords selon `fermes` dans le catalogue).
        switch (fermes < total, destination) {
        case let (true, destination?):
            String(localized: "\(fermes) bureaux fermés sur \(total), leurs fenêtres sont sur le bureau \(destination)")
        case let (false, destination?):
            String(localized: "\(fermes) bureaux fermés, leurs fenêtres sont sur le bureau \(destination)")
        case (true, nil):
            String(localized: "\(fermes) bureaux fermés sur \(total)")
        case (false, nil):
            String(localized: "\(fermes) bureaux fermés")
        }
    }
}
