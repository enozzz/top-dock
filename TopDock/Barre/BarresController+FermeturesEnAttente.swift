import AppKit

// MARK: - Fermer à la fin du survol

/// Un clic réglé pour fermer (clic du milieu par défaut) ne ferme rien sous la souris
/// (`Reglages.MomentFermeture.finDuSurvol`) : la fenêtre ou le bureau s'estompe, dans la barre et dans les aperçus, et
/// un autre clic dessus l'annule. Tout se ferme une fois la souris hors de la barre et des aperçus. Les menus, la
/// poubelle et VoiceOver ferment aussitôt : leur choix est déjà explicite.
extension BarresController {
    /// Hors d'un survol, il n'y aurait rien à attendre.
    private var fermetureDifferee: Bool {
        reglages.momentFermeture == .finDuSurvol && (survol != nil || sourisSurBarreOuApercus())
    }

    // MARK: Demander

    func fermerParClic(_ fenetre: Fenetre, identifiant: String, bureau: UInt64) {
        guard fermetureDifferee else {
            noter(.clic, "fermer la fenêtre \(fenetre.id) (geste)")
            fermerFenetres([fenetre], bureau: bureau)
            return
        }
        guard !fermetures.estompees.contains(fenetre.id) else { return }
        noter(.clic, "fenêtre \(fenetre.id) à fermer à la fin du survol (geste)")
        fermetures.demander(localisee(fenetre, bureau: bureau, identifiant: identifiant))
    }

    /// Où se trouve la fenêtre cliquée : le bureau de sa pastille, sauf « Icônes seules », où une pastille montre aussi
    /// celles des autres bureaux ; et l'écran de ce bureau, qui n'est pas toujours celui de la barre.
    private func localisee(_ fenetre: Fenetre, bureau: UInt64, identifiant: String) -> FenetreLocalisee {
        let espaces = dependances.espaces.lire()
        let sien = fenetresAvecReduites(bureau).contains { $0.id == fenetre.id } ? bureau
            : espaces.lazy.compactMap { self.bureauDe(fenetre.id, ecran: $0.identifiant, espaces: espaces) }.first
        let place = sien ?? bureau
        let ecran = espaces.first { $0.tous.contains { $0.id == place } }?.identifiant ?? identifiant
        return FenetreLocalisee(fenetre: fenetre, bureau: place, ecran: ecran)
    }

    /// Le bureau `bureau` de l'écran `identifiant`, dont `seVide` est vrai.
    func fermerBureauParClic(_ bureau: UInt64, identifiant: String) {
        guard fermetureDifferee else {
            noter(.clic, "fermer le bureau vide \(bureau) de \(identifiant) (geste)")
            fermerBureau(identifiant: identifiant, bureau: bureau)
            return
        }
        noter(.clic, "bureau \(bureau) de \(identifiant) à fermer à la fin du survol (geste)")
        fermetures.demander(CaseBureau(bureau: bureau, ecran: identifiant))
    }

    /// Clic réglé pour fermer sur une icône de l'étagère : elle ne montre pas une fenêtre mais son app, qui se quitte,
    /// comme par « Quitter » de son menu (avec ses fenêtres réduites, ou toutes si elle garde sa place dans l'étagère).
    /// Le processus est relu : la barre n'est pas redisposée tant que la souris y est.
    /// App éteinte : rien. App qui ne se quitte pas (`MenusContextuels.seQuitte`) : le son d'alerte.
    func quitterParClic(_ app: Fenetre) {
        guard let pid = dependances.appsOuvertes?.pid(de: app.bundle), pid > 0 else { return }
        guard MenusContextuels.seQuitte(app.bundle) else {
            geste.bip()
            return
        }
        noter(.clic, "app \(app.bundle) à quitter\(fermetureDifferee ? " à la fin du survol" : "") (geste)")
        // Une secondaire peut reprendre son propre logo : elle était déjà là.
        let secondaires = dependances.index.secondaires.values.flatMap(\.self).filter { $0.bundle == app.bundle }
        fermetures.demander(
            app: app.bundle,
            fenetres: fenetresMontrees(de: app.bundle).union(secondaires.map(\.id))
        )
        if !fermetureDifferee {
            quitterAppsDemandees()
        }
    }

    /// Fenêtres d'une app, sans les réduites : rouverte, une réduite compte comme une nouvelle fenêtre ; lue en retard,
    /// elle ne dit rien.
    private func fenetresMontrees(de bundle: String) -> Set<CGWindowID> {
        Set(dependances.index.fenetresParBureau.values.flatMap(\.self).filter { $0.bundle == bundle }.map(\.id))
    }

    /// Demande aux apps en attente de quitter ; celle qui a un document à enregistrer le demande elle-même.
    private func quitterAppsDemandees() {
        guard !fermetures.apps.isEmpty else { return }
        for bundle in fermetures.lancerApps(maintenant: horloge()) {
            guard let pid = dependances.appsOuvertes?.pid(de: bundle) else { continue }
            noter(.operation, "app \(bundle) quittée depuis l'étagère")
            dependances.actions.quitterApp(pid)
        }
    }

    /// Aucune fenêtre sur ce bureau (réduites comprises, même non montrées), ou seulement des fenêtres qui se ferment.
    func seVide(_ bureau: UInt64) -> Bool {
        let fenetres = fenetresAvecReduites(bureau) + (dependances.index.fenetresReduites[bureau] ?? [])
        return fenetres.allSatisfy { fermetures.estompees.contains($0.id) }
    }

    /// macOS garde au moins un bureau par écran : ceux qui vont se fermer ne comptent plus.
    func resteUnBureau(sans bureau: UInt64, ecran: String) -> Bool {
        let fermes = fermetures.bureauxEstompes.union([bureau])
        return dependances.espaces.lire().pour(ecran)?.numerotes.contains { !fermes.contains($0.id) } == true
    }

    // MARK: Annuler

    /// Clic gauche traité avant tout autre (`BarreVue.clicPrioritaire`) : vrai, il ne fait rien d'autre.
    func cliquerEnPriorite(identifiant: String, index: Int, fenetre: CGWindowID?, enHaut: Bool) -> Bool {
        annulerFermeture(identifiant: identifiant, index: index, logo: fenetre)
            || enHaut && cliquerBordHaut(identifiant: identifiant, index: index)
    }

    /// Clic gauche ou du milieu sur la pastille `index` (son logo `id`, ou son fond) : vrai s'il annule sa fermeture,
    /// et ne fait alors rien d'autre. Une icône réunie : celle de toutes ses fenêtres, si la fenêtre qu'elle montre va
    /// se fermer. L'icône d'une fenêtre déjà fermée ne répond plus.
    func annulerFermeture(identifiant: String, index: Int, logo id: CGWindowID?) -> Bool {
        guard let contenu = barres[identifiant]?.contenus[safe: index] else { return false }
        guard let id, let fenetre = contenu.fenetres.first(where: { $0.id == id }) else {
            return annulerFermeture(bureau: contenu.bureau)
        }
        guard !contenu.etagere else { return annulerFermeture(app: fenetre.bundle) }
        guard !fermetures.parties.contains(id) else {
            annulerFermeture(bureau: contenu.bureau)
            return true
        }
        guard fermetures.annulables.contains(id) else { return false }
        annulerFermetures(Set(contenu.representees(par: fenetre).map(\.id)))
        return true
    }

    /// Ces fenêtres restent ouvertes : un clic l'a demandé, ou elles vont servir (glissées, envoyées ailleurs).
    /// Vrai si l'une allait se fermer.
    @discardableResult
    func annulerFermetures(_ ids: Set<CGWindowID>) -> Bool {
        guard fermetures.annuler(ids) else { return false }
        noter(.clic, "fermeture annulée : fenêtre(s) \(ids.sorted().map(String.init).joined(separator: ", "))")
        return true
    }

    @discardableResult
    func annulerFermeture(bureau: UInt64) -> Bool {
        guard fermetures.annuler(bureau: bureau) else { return false }
        noter(.clic, "fermeture annulée : bureau \(bureau)")
        return true
    }

    @discardableResult
    func annulerFermeture(app bundle: String) -> Bool {
        guard fermetures.annuler(app: bundle) else { return false }
        noter(.clic, "app \(bundle) gardée ouverte")
        return true
    }

    // MARK: Montrer

    /// Demandes, annulations et départs : la barre et les aperçus suivent aussitôt.
    func fermeturesChangees() {
        for barre in barres.values where barre.visible {
            estomperPastilles(barre)
        }
        apercus?.fermetures = fermetures
        surveillerSouris()
    }

    /// Les logos de cette barre qui vont se fermer, estompés un par un ; ceux d'un bureau qui va se fermer le sont avec
    /// sa pastille (`estomperPastilles`).
    func estomperLogos(_ contenu: ContenuPastille, _ calques: CalquesPastille) {
        guard !contenu.etagere else {
            let siennes = contenu.fenetres.filter { fermetures.appsEstompees.contains($0.bundle) }
            calques.fermetures = Dictionary(siennes.map { ($0.id, FermeturesEnAttente.opacite) }) { premier, _ in
                premier
            }
            return
        }
        guard !fermetures.estompees.isEmpty, !fermetures.bureauxEstompes.contains(contenu.bureau) else {
            calques.fermetures = [:]
            return
        }
        let opacites = contenu.fenetres.compactMap { fenetre in
            fermetures.opacite(de: contenu.representees(par: fenetre).map(\.id)).map { (fenetre.id, $0) }
        }
        calques.fermetures = Dictionary(opacites) { premier, _ in premier }
    }

    func brancherFermetures(_ apercus: Apercus) {
        apercus.fenetreGardee = { [weak self] id in self?.annulerFermetures([id]) }
        apercus.bureauGarde = { [weak self] bureau in self?.annulerFermeture(bureau: bureau) }
    }

    /// Ce logo n'ouvre pas d'aperçus : icône placée sans fenêtre, ou fenêtre fermée pendant ce survol, sauf parmi des
    /// bureaux montrés en entier.
    func sansApercu(_ id: CGWindowID, _ contenu: ContenuPastille, courant: Bool) -> Bool {
        let profil = reglages.reglagesApercus(courant: courant)
        let enEntier = profil.mode == .bureau || profil.bureauxCoteACote
        return contenu.placees[id] != nil || fermetures.parties.contains(id) && !enEntier
    }

    /// Ligne de `--diagnostic`, seulement s'il y en a : « Fermetures en attente : fenêtres 10, 12 ; bureaux 3 ;
    /// apps com.apple.mail ; lancées 14 ; parties 11 », chaque partie si elle n'est pas vide.
    var ligneFermetures: String? {
        let parties: [(String, [String])] = [
            ("fenêtres", fermetures.fenetres.map { String($0.fenetre.id) }),
            ("bureaux", fermetures.bureauxEstompes.sorted().map(String.init)),
            ("apps", fermetures.appsEstompees.sorted()),
            ("lancées", fermetures.lancees.keys.sorted().map(String.init)),
            ("parties", fermetures.parties.sorted().map(String.init)),
        ]
        let textes = parties.filter { !$1.isEmpty }.map { "\($0) \($1.joined(separator: ", "))" }
        return textes.isEmpty ? nil : "Fermetures en attente : " + textes.joined(separator: " ; ")
    }

    // MARK: Suivre

    /// L'index a pu changer : une fenêtre fermée autrement n'est plus à fermer, un bureau qui ne se videra plus reste.
    func relireFermetures() {
        guard fermetures.aSuivre || !fermetures.parties.isEmpty || apercus?.ouvert == true else { return }
        let ouvertes = fenetresOuvertes
        let montrees = reglages.momentFermeture == .finDuSurvol ? apercus?.fenetresGardees(ouvertes: ouvertes) : nil
        var relues = fermetures
        relues.relire(ouvertes: ouvertes, montrees: montrees ?? [])
        relues.relireApps(tourne: { dependances.appsOuvertes?.pid(de: $0) != nil }, fenetres: fenetresMontrees(de:))
        for app in fermetures.apps where !relues.apps.contains(app) {
            noter(.operation, "app \(app) à quitter : partie, ou une fenêtre s'est ouverte")
        }
        fermetures = relues
        for place in fermetures.bureaux where !seVide(place.bureau) {
            annulerFermeture(bureau: place.bureau)
        }
    }

    /// Un clic vient de demander une fenêtre au premier plan : une fermeture sur un autre bureau, lancée aussitôt, le
    /// lui ferait perdre. Un appui laissé à la fenêtre du dessous compte aussi : il l'a peut-être saisie.
    func noterClicAvantFermetures() {
        guard fermetures.aSuivre else { return }
        fermetures.dernierClic = horloge()
    }

    /// À la sortie, puis à chaque tour du filet : ferme ce qui attend dès que la souris est partie.
    func suivreFermetures() {
        guard fermetures.aSuivre else { return }
        let maintenant = horloge()
        if operationExclusive {
            fermetures.patienter(maintenant: maintenant)
        } else {
            fermetures.oublierRefus(maintenant: maintenant)
        }
        relireFermetures()
        guard fermeturesPossibles, !clicRecent else { return }
        quitterAppsDemandees()
        // Un écran encore en route vers son bureau de départ : l'accessibilité ne voit que le bureau affiché.
        let espaces = dependances.espaces.lire()
        guard espaces.allSatisfy({ bureauAffiche($0.identifiant, actif: $0.actif) == $0.actif }) else { return }
        guard fermetures.fenetres.isEmpty else {
            fermer(fermetures.lancer(maintenant: maintenant), espaces: espaces)
            return
        }
        if fermetures.lancees.isEmpty, fermetures.bureauLance == nil {
            fermerProchainBureau()
        }
    }

    private var fermeturesPossibles: Bool {
        actif && !ecransInstables && survol == nil && visiteAutreEcran == nil && !menuOuvert && !gesteEnCours
            && !tirageEnCours && !glissementFenetreEnCours() && !operationExclusive && !sourisSurBarreOuApercus()
            && dependances.sourisPassage?.boutonsEnfonces != true
    }

    private var clicRecent: Bool {
        fermetures.dernierClic.map { horloge().timeIntervalSince($0) < FermeturesEnAttente.attenteApresClic } == true
    }

    /// Fin du survol `survol`, son écran encore sur un bureau prévisualisé : les fenêtres de ce bureau s'y ferment
    /// avant le retour au bureau de départ, plutôt que de le faire réapparaître ensuite. Vrai : l'opération ramène
    /// l'écran.
    func fermerAvantLeRetour(_ survol: Survol) -> Bool {
        relireFermetures()
        let espaces = dependances.espaces.lire()
        guard actif, !ecransInstables, !operationExclusive, !glissementFenetreEnCours(), !clicRecent,
              dependances.depot != nil, let quitte = espaces.strictementPour(survol.ecran)?.actif,
              quitte != survol.origine
        else { return false }
        let siennes = Set(fenetresAvecReduites(quitte).map(\.id))
        guard !siennes.isDisjoint(with: fermetures.annulables) else { return false }
        return fermer(fermetures.lancer(maintenant: horloge()), espaces: espaces, quitte: quitte, ecran: survol.ecran)
    }

    /// Celles d'un bureau affiché, sur place ; les autres, bureau par bureau, en une seule opération, avec celles du
    /// bureau affiché des écrans qu'elle fait changer de bureau : sinon une app lente à répondre n'y serait plus vue.
    /// `quitte` : bureau affiché que son écran `ecran` va quitter, une fois ses fenêtres fermées. Vrai si l'opération
    /// est lancée : elle ramène ses écrans à leur bureau.
    @discardableResult
    private func fermer(
        _ demandees: [FenetreLocalisee],
        espaces: [BureauxEcran],
        quitte: UInt64? = nil,
        ecran: String? = nil
    ) -> Bool {
        let choisies = demandees.map {
            SelectionBarre.FenetreChoisie(id: $0.fenetre.id, bureau: $0.bureau, ecran: $0.ecran)
        }
        let localisees = localiser(choisies, espaces: espaces, tousLesEcrans: true)
        let trouvees = Dictionary(localisees.map { ($0.fenetre.id, $0) }) { premier, _ in premier }
        // Réduite ou secondaire, l'index ne dit pas son bureau : celui du clic.
        let places = demandees.map { trouvees[$0.fenetre.id] ?? $0 }
        let affiches = Set(espaces.map(\.actif)).subtracting([quitte].compactMap(\.self))
        let affichees = Set(affiches.flatMap { fenetresAvecReduites($0).map(\.id) })
        let surPlace = { (place: FenetreLocalisee) in
            affichees.contains(place.fenetre.id) || affiches.contains(place.bureau)
        }
        let changeants = dependances.depot == nil ? [] : Set(places.filter { !surPlace($0) }.map(\.ecran))
        let operees = places.filter { !surPlace($0) || changeants.contains($0.ecran) && affiches.contains($0.bureau) }
        let ici = places.filter { surPlace($0) && !operees.contains($0) }.map(\.fenetre)
        let liste = demandees.map { String($0.fenetre.id) }.joined(separator: ", ")
        noter(.operation, "fin du survol : fermeture des fenêtres \(liste), \(operees.count) par le rangement")
        ici.forEach(dependances.actions.fermer)
        relireIndexApresFermeture()
        guard let ecran = ecran ?? operees.first?.ecran, !operees.isEmpty,
              dependances.depot != nil else { return false }
        lancer(ecran: ecran, fenetres: operees.count, fermeture(operees, ecranPrincipal: ecran))
        return true
    }

    /// Un bureau à la fois, ses fenêtres parties ; il en reste une (elle demande d'enregistrer) : il reste aussi. Sa
    /// pastille a pu quitter la barre avec le survol, ou avec sa dernière fenêtre.
    private func fermerProchainBureau() {
        guard let place = fermetures.prochainBureau() else { return }
        guard seVide(place.bureau),
              let operation = fermerBureau(identifiant: place.ecran, bureau: place.bureau, montre: false)
        else {
            noter(.operation, "fin du survol : bureau \(place.bureau) de \(place.ecran) pas fermé")
            fermetures.bureauFini()
            return
        }
        noter(.operation, "fin du survol : fermeture du bureau \(place.bureau) de \(place.ecran)")
        Task { [weak self] in
            await operation.value
            self?.fermetures.bureauFini()
        }
    }
}
