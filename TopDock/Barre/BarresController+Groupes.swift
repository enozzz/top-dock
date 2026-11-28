import AppKit

/// Ce que les barres gardent pour les groupes de fenêtres (le service tient l'état des groupes).
@MainActor
struct EtatGroupesBarres {
    /// Fenêtres groupées absentes de l'index (réduites, sur un bureau plein écran, index pas encore lu),
    /// déjà vérifiées dans CGWindowList : elles existaient encore.
    var absentesVerifiees: Set<CGWindowID> = []
    /// Index et groupes de la dernière vérification complète (`actualiserGroupes`) : inchangés, rien
    /// n'est relu.
    var verifies: (index: [UInt64: [Fenetre]], etat: EtatGroupes)?
    /// Écrans dont la barre porte des traits de groupe (les autres n'ont rien à retirer).
    var marquees: Set<String> = []
    /// Nom du groupe de chaque fenêtre, tel que VoiceOver le connaît (comparé au changement suivant).
    var signales: [CGWindowID: String] = [:]
    /// Nettoyage en cours pendant une coloration : la redisposition attend la fin de ce tour.
    var enNettoyage = false
    var redisposition: Task<Void, Never>?
    /// Groupe en cours de duplication (une à la fois ; la tâche est `geste.operation`).
    var duplication: UUID?
    /// ⌥ tenu au début du geste : un logo groupé part seul, pour sortir du groupe (figé pour tout le
    /// geste) ; sans ⌥, il emporte tout son groupe.
    var optionAuDebut = false
    /// Mise au premier plan en cours (une nouvelle demande l'annule).
    var premierPlan: Task<Void, Never>?
    /// Clic sur un logo groupé : lecture de l'ordre des fenêtres, puis le groupe ou cette fenêtre seule.
    var decisionClic: Task<Void, Never>?
    /// Ordre du dernier cycle entre les fenêtres d'une icône réunie (`CycleReunies`).
    var cycleReunies: CycleReunies.Memoire?
    /// Demande du nouveau nom dans une petite fenêtre non activante (remplacée dans les tests) :
    /// (groupe, nom actuel, écran, réponse).
    var demanderNom: @MainActor (UUID, String, Ecran?, @escaping @MainActor (String?) -> Void) -> DemandeNom? =
        RenommageGroupe.demander
    /// Fenêtre de renommage ouverte (une seule à la fois).
    var renommage: DemandeNom?
    /// Couleur du groupe à l'ouverture du renommage : la palette l'applique aussitôt, une annulation la
    /// remet.
    var couleurAvantRenommage: (groupe: UUID, couleur: CouleurGroupe)?
    /// Dernière demande de renommage, pour `--diagnostic` (`ligneRenommage`).
    var suiviRenommage = SuiviRenommage.jamaisDemande
    /// Demandée pendant un menu : elle prendra le clavier à la fermeture du menu.
    var clavierApresMenu = false
    /// Clavier donné au tour qui suit la fermeture du menu.
    var clavierDiffere: Task<Void, Never>?
    /// Fin d'une app (ses fenêtres quittent leurs groupes).
    var observateurFin: (any NSObjectProtocol)?
    /// Annonce discrète d'une fenêtre partie sur un autre bureau, sans bulle (remplacée dans les tests).
    var annoncerDiscret: @MainActor (String) -> Void = EtatGeste.annonceVoiceOverDiscrete
    /// Écran du dernier dépôt d'une fenêtre groupée sur une pastille (sa bulle y est montrée).
    var ecranDepot: String?
}

/// Où en est le renommage, pour `--diagnostic`.
enum SuiviRenommage: Equatable {
    case jamaisDemande
    /// `renommerGroupe` est sorti sans rien ouvrir.
    case refuse(String)
    /// Fenêtre demandée pour le groupe de ce nom.
    case ouvert(nom: String)
    /// Fenêtre fermée : réponse donnée ou raison.
    case ferme(String)
}

@MainActor
extension EtatGeste {
    /// Priorité moyenne : VoiceOver peut l'interrompre (une fenêtre partie sur un autre bureau, par le
    /// glisser natif, Mission Control, un raccourci ou une app).
    static func annonceVoiceOverDiscrete(_ texte: String) {
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [.announcement: texte, .priority: NSAccessibilityPriorityLevel.medium.rawValue]
        )
    }
}

// MARK: - Groupes de fenêtres

/// Un groupe est un ensemble nommé de fenêtres (`ServiceGroupes`) que la barre traite comme une seule
/// chose : ses logos sont côte à côte sur leur pastille (`OrdreGroupes.regrouper`) avec un trait commun
/// (`BarreVue+Groupes`) ; glisser l'un d'eux sous la barre ferme tout le groupe (`fenetresEmportees`,
/// les chemins de la sélection) ; son menu le met au premier plan, le ferme, le duplique, le renomme ou
/// le dissout ; ses aperçus montrent toutes ses fenêtres de l'écran. Un groupe peut couvrir deux écrans
/// (appartenance) : il se ferme, et son premier plan touche les fenêtres affichées de chaque écran.
extension BarresController {
    /// Les groupes tels que les barres les montrent : avec « Regrouper les fenêtres d'une même app » placé
    /// avant les groupes, sans les fenêtres réunies hors de leur groupe ni les groupes réduits à une
    /// fenêtre (l'état enregistré, lui, ne change pas : `dependances.groupes?.etat`).
    var etatGroupes: EtatGroupes {
        let etat = dependances.groupes?.etat ?? EtatGroupes()
        guard quelquePart(\.regrouperParApp), !etat.groupes.isEmpty else { return etat }
        let horsGroupes = barres.values.reduce(into: Set<CGWindowID>()) { tous, barre in
            for contenu in barre.contenus {
                tous.formUnion(contenu.horsGroupes)
            }
        }
        return etat.sans(horsGroupes)
    }

    /// Une opération (fermeture, duplication) empêche les actions des groupes qui ferment, dupliquent ou
    /// mettent devant.
    var refusOperationGroupe: String? {
        operationExclusive ? BarresController.autreOperation : nil
    }

    /// Branche le service (à la création du contrôleur), et la fin des apps.
    func brancherGroupes() {
        guard let groupes = dependances.groupes else { return }
        groupes.changement = { [weak self] evenement in self?.groupesChanges(evenement) }
        groupesBarres.observateurFin = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let pid = app?.processIdentifier
            MainActor.assumeIsolated {
                if let pid {
                    self?.appTerminee(pid)
                }
            }
        }
    }

    /// Une app a quitté : ses fenêtres quittent leurs groupes.
    func appTerminee(_ pid: pid_t) {
        let ids = Set(etatGroupes.membres.filter { $0.pid == pid }.map(\.id))
        guard !ids.isEmpty else { return }
        groupesBarres.absentesVerifiees.subtract(ids)
        dependances.groupes?.retirer(ids)
    }

    /// Branche une barre (à la création de sa fenêtre) : VoiceOver, nom du groupe dans la bulle de la
    /// loupe, et trait reposé au changement de thème.
    func brancherGroupes(_ vue: BarreVue, identifiant: String) {
        guard dependances.groupes != nil else { return }
        vue.accessibilite.groupe = { [weak self] id in self?.etatGroupes.groupe(de: id)?.nom }
        vue.accessibilite.agirSurGroupe = { [weak self] id, action in
            self?.agirSurGroupeAccessible(id, action, identifiant: identifiant) ?? false
        }
        let titre = vue.titre
        vue.titre = { [weak self] fenetre in
            let texte = titre?(fenetre) ?? fenetre.bundle
            guard let nom = self?.etatGroupes.groupe(de: fenetre.id)?.nom else { return texte }
            return "\(texte) · \(nom)"
        }
        let apparenceChangee = vue.fond.apparenceChangee
        vue.fond.apparenceChangee = { [weak self] in
            apparenceChangee?()
            self?.marquerGroupes(identifiant)
        }
    }

    /// Après chaque changement des groupes : VoiceOver (libellés, annonce d'un groupe dissous faute de
    /// deux fenêtres), aperçus d'un groupe refermés, renommage d'un groupe disparu fermé, logos regroupés
    /// (tout de suite, ou à la fin de ce tour pendant une coloration).
    func groupesChanges(_ evenement: EvenementGroupes) {
        if apercus?.ouverts?.groupe != nil {
            fermerApercus()
        }
        fermerRenommageSiGroupeDisparu()
        signalerGroupesAccessibles()
        for nom in evenement.dissousEnRoute {
            geste.annoncer(String(localized: "\(nom) dissous : une seule fenêtre restait", comment: "Group name"))
        }
        // Groupe créé ou agrandi : l'index est relu aussitôt, pour que l'ancre (et la place des nouvelles
        // fenêtres) soit posée avant qu'on les déplace (sinon un déplacement dans les 3 s ne serait jamais
        // jugé : il passerait pour leur première lecture).
        switch evenement {
        case .agrandi, .cree: dependances.index.rafraichir()
        case .colore, .dissous, .partiesAilleurs, .renomme, .retirees: break
        }
        if case let .partiesAilleurs(sorties, parLaBarre) = evenement {
            signalerPartiesAilleurs(sorties, parLaBarre: parLaBarre)
        }
        guard groupesBarres.enNettoyage else {
            rafraichir(force: true)
            return
        }
        guard groupesBarres.redisposition == nil else { return }
        groupesBarres.redisposition = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            groupesBarres.redisposition = nil
            rafraichir(force: true)
        }
    }

    /// Fenêtres parties sur un autre bureau. Déposées sur une pastille par la barre : une bulle brève
    /// (« Sortie de Travail », « Travail dissous »), qui l'annonce aussi. Venues d'ailleurs (Mission
    /// Control, raccourci, app) : une annonce VoiceOver discrète seulement, aucune bulle.
    private func signalerPartiesAilleurs(_ sorties: [SortieGroupe], parLaBarre: Bool) {
        if parLaBarre, let ecran = groupesBarres.ecranDepot {
            groupesBarres.ecranDepot = nil
            let texte = sorties.map {
                $0.dissous ? String(localized: "\($0.nom) dissous", comment: "Group name, then dissolved")
                    : String(localized: "Sortie de \($0.nom)", comment: "A window left this group")
            }
            .joined(separator: " ; ")
            let signalement = Signalement(ecran: ecran, texte: texte, reglages: false, breve: true)
            if let signaler = geste.signaler {
                signaler(signalement)
            } else {
                montrerBulle(signalement)
            }
            return
        }
        let noms: (MembreGroupe) -> String = { [dependances] membre in
            dependances.actions.nomApp(membre.pid) ?? membre.bundle
        }
        let numeros = Dictionary(barres.values.flatMap(\.contenus).map { ($0.bureau, $0.numero) }) { premier, _ in
            premier
        }
        Self.messagesPartiesAilleurs(sorties, nomApp: noms, numero: { numeros[$0] })
            .forEach(groupesBarres.annoncerDiscret)
    }

    /// « Une fenêtre de Safari a quitté Travail : elle est sur le bureau 2 », « 2 fenêtres ont quitté
    /// Travail » ; suivi de « , Travail dissous » s'il ne restait qu'une fenêtre.
    static func messagesPartiesAilleurs(
        _ sorties: [SortieGroupe],
        nomApp: (MembreGroupe) -> String,
        numero: (UInt64) -> Int?
    ) -> [String] {
        // Une phrase entière par cas, pour la traduction.
        sorties.map { sortie in
            let nom = sortie.nom
            guard sortie.parties.count == 1, let membre = sortie.parties.first else {
                let nombre = sortie.parties.count
                return sortie.dissous ? String(localized: "\(nombre) fenêtres ont quitté \(nom), \(nom) dissous")
                    : String(localized: "\(nombre) fenêtres ont quitté \(nom)")
            }
            let app = nomApp(membre)
            switch (sortie.bureaux[membre.id].flatMap(numero), sortie.dissous) {
            case let (numero?, false):
                return String(localized: "Une fenêtre de \(app) a quitté \(nom) : elle est sur le bureau \(numero)")
            case let (numero?, true):
                return String(localized: """
                Une fenêtre de \(app) a quitté \(nom) : elle est sur le bureau \(numero), \
                \(nom) dissous
                """)
            case (nil, false):
                return String(localized: "Une fenêtre de \(app) a quitté \(nom)")
            case (nil, true):
                return String(localized: "Une fenêtre de \(app) a quitté \(nom), \(nom) dissous")
            }
        }
    }

    /// Fenêtre glissée sur une pastille et déposée sur son bureau (vu par la barre) : si elle est
    /// groupée, ses groupes l'apprennent, et l'index est relu aussitôt (elle sort à cette lecture).
    func noterDepotGroupe(_ fenetre: CGWindowID, sur bureau: UInt64, ecran: String) {
        guard let groupes = dependances.groupes, groupes.etat.groupe(de: fenetre) != nil else { return }
        groupesBarres.ecranDepot = ecran
        groupes.noterDepot(fenetre, sur: bureau)
        dependances.index.rafraichir()
    }

    /// Libellés des logos dont le groupe a changé, relus par VoiceOver.
    private func signalerGroupesAccessibles() {
        var noms: [CGWindowID: String] = [:]
        for groupe in etatGroupes.groupes {
            for id in groupe.ids {
                noms[id] = groupe.nom
            }
        }
        let changes = Set(noms.keys).union(groupesBarres.signales.keys)
            .filter { noms[$0] != groupesBarres.signales[$0] }
        groupesBarres.signales = noms
        for identifiant in barres.keys.sorted() {
            barres[identifiant]?.panel.vue.signalerGroupesAccessibles(changes)
        }
    }

    // MARK: Nettoyage et repères

    /// À chaque coloration : une fenêtre groupée qui n'existe plus est retirée (un groupe réduit à une
    /// fenêtre est dissous). Celles de l'index sont vérifiées par leur processus et leur bundle ; les
    /// absentes de l'index sont cherchées une fois dans CGWindowList, puis de nouveau si leur processus
    /// n'existe plus (app quittée sans que la fin ait été vue).
    func actualiserGroupes() {
        guard let groupes = dependances.groupes, !groupes.etat.estVide else { return }
        let index = dependances.index.fenetresParBureau
        let actions = dependances.actions
        // Rien n'a changé depuis la dernière vérification : seules les absentes déjà vérifiées peuvent
        // avoir perdu leur processus. Ni dictionnaire refait ni CGWindowList relu à chaque coloration.
        if let verifies = groupesBarres.verifies, verifies.index == index, verifies.etat == groupes.etat {
            let absentes = groupesBarres.absentesVerifiees
            let sansProcessus = Set(groupes.etat.membres
                .filter { absentes.contains($0.id) && actions.nomApp($0.pid) == nil }
                .map(\.id))
            guard !sansProcessus.isEmpty else { return }
            groupesBarres.absentesVerifiees.subtract(sansProcessus)
            retirerDesGroupes(sansProcessus, index: index)
            return
        }
        var connues: [CGWindowID: Fenetre] = [:]
        for fenetres in dependances.index.fenetresParBureau.values {
            for fenetre in fenetres {
                connues[fenetre.id] = fenetre
            }
        }
        // Index pas encore lu (lancement) : rien n'est jugé.
        guard !connues.isEmpty else { return }
        let membres = groupes.etat.membres
        var disparues = Set(membres.filter { membre in
            connues[membre.id].map { $0.pid != membre.pid || $0.bundle != membre.bundle } ?? false
        }.map(\.id))
        // Une fenêtre devenue secondaire (rattachée au logo de son app, ou masquée) n'a plus de logo : elle
        // sort de son groupe, comme une fenêtre fermée.
        let secondaires = dependances.index.genresSecondaires
        disparues.formUnion(membres.filter { connues[$0.id] == nil && secondaires[$0.id] != nil }.map(\.id))
        let absentes = Set(membres.filter { connues[$0.id] == nil && !disparues.contains($0.id) }.map(\.id))
        let sansProcessus = Set(membres.filter { absentes.contains($0.id) && actions.nomApp($0.pid) == nil }.map(\.id))
        disparues.formUnion(sansProcessus)
        let nouvelles = absentes.subtracting(groupesBarres.absentesVerifiees).subtracting(disparues)
        if !nouvelles.isEmpty {
            let lues = dependances.fenetres.decrire(nouvelles.sorted())
            let decrites = Dictionary(lues.map { ($0.id, $0) }) { premiere, _ in premiere }
            for membre in membres where nouvelles.contains(membre.id) {
                let memeApp = dependances.fenetres.bundle(de: membre.pid).map { $0 == membre.bundle } ?? true
                if decrites[membre.id]?.pid != membre.pid || !memeApp {
                    disparues.insert(membre.id)
                }
            }
        }
        groupesBarres.absentesVerifiees = absentes.subtracting(disparues)
        retirerDesGroupes(disparues, index: index)
    }

    private func retirerDesGroupes(_ disparues: Set<CGWindowID>, index: [UInt64: [Fenetre]]) {
        guard let groupes = dependances.groupes else { return }
        if !disparues.isEmpty {
            groupesBarres.enNettoyage = true
            groupes.retirer(disparues)
            groupesBarres.enNettoyage = false
        }
        groupesBarres.verifies = (index, groupes.etat)
    }

    /// Traits des groupes sur la barre d'un écran (après chaque coloration).
    func marquerGroupes(_ identifiant: String) {
        guard let barre = barres[identifiant] else { return }
        var groupeDe = etatGroupes.groupeDe
        // Une icône placée dans un groupe est dans son fond commun.
        for contenu in barre.contenus {
            for (id, icone) in contenu.placees {
                if case let .groupe(groupe) = icone.lieu {
                    groupeDe[id] = groupe
                }
            }
        }
        guard !groupeDe.isEmpty || groupesBarres.marquees.contains(identifiant) else { return }
        let contraste = dependances.apparence.couleurs.accessibilite.contrasteAugmente
        barre.panel.vue.marquerGroupes(groupeDe, couleurs: etatGroupes.couleurs, contraste: contraste)
        if groupeDe.isEmpty {
            groupesBarres.marquees.remove(identifiant)
        } else {
            groupesBarres.marquees.insert(identifiant)
        }
    }

    // MARK: Fenêtres d'un groupe

    /// Groupe du logo pris (le glisser emporte tout le groupe, sauf avec ⌥).
    func groupePris(_ prise: PriseGeste) -> GroupeFenetres? {
        guard dependances.groupes != nil, case let .logo(_, _, _, fenetre) = prise else { return nil }
        return etatGroupes.groupe(de: fenetre.id)
    }

    /// Groupe emporté par le logo pris : un groupe est une seule unité, saisir l'un de ses logos le saisit
    /// tout entier ; avec ⌥ tenu au début du geste, `nil` : ce logo part seul (pour sortir du groupe).
    func groupeEmporte(_ prise: PriseGeste) -> GroupeFenetres? {
        groupesBarres.optionAuDebut ? nil : groupePris(prise)
    }

    /// Fenêtres qu'emporte un logo groupé : tout son groupe, sauf avec ⌥ tenu au début du geste (`nil` :
    /// ce logo seul).
    func emporteesDuGroupe(_ prise: PriseGeste) -> [SelectionBarre.FenetreChoisie]? {
        guard let groupe = groupeEmporte(prise), case let .logo(ecran, _, _, _) = prise else {
            return nil
        }
        return choisies(du: groupe, ecran: ecran)
    }

    /// Les fenêtres du groupe, à retrouver dans l'index (`localiser`) : l'écran donné n'est qu'une
    /// préférence quand les écrans partagent leurs bureaux.
    func choisies(du groupe: GroupeFenetres, ecran: String) -> [SelectionBarre.FenetreChoisie] {
        groupe.ids.map { SelectionBarre.FenetreChoisie(id: $0, bureau: 0, ecran: ecran) }
    }

    /// Bureaux ordinaires où l'index lit ces fenêtres, pour celles qui sont sur un seul bureau (une fenêtre
    /// absente, réduite, en plein écran ou sur tous les bureaux ne compte pas). Un groupe vit sur un seul bureau
    /// (`BureauxGroupes`) : on n'en fait pas un de fenêtres de plusieurs bureaux.
    func bureauxLus(_ ids: Set<CGWindowID>) -> Set<UInt64> {
        var bureauxDe: [CGWindowID: [UInt64]] = [:]
        let ordinaires = Set(dependances.espaces.lire().flatMap(\.numerotes).map(\.id))
        for (bureau, fenetres) in dependances.index.fenetresParBureau where ordinaires.contains(bureau) {
            for fenetre in fenetres where ids.contains(fenetre.id) {
                bureauxDe[fenetre.id, default: []].append(bureau)
            }
        }
        return Set(bureauxDe.values.compactMap { $0.count == 1 ? $0.first : nil })
    }

    /// Fenêtres du groupe retrouvées sur tous les écrans, barre cachée comprise.
    func localiser(_ groupe: GroupeFenetres, ecran: String, espaces: [BureauxEcran]? = nil) -> [FenetreLocalisee] {
        localiser(choisies(du: groupe, ecran: ecran), espaces: espaces, tousLesEcrans: true)
    }

    /// Fenêtres du groupe dans la barre de cet écran, pastille par pastille, pour les aperçus ; `nil`
    /// s'il y en a moins de deux (les aperçus habituels de l'app suffisent).
    func apercuGroupe(_ fenetre: CGWindowID, barre: Barre) -> ApercuGroupe? {
        guard let groupe = etatGroupes.groupe(de: fenetre) else { return nil }
        let fenetres = barre.contenus.flatMap { contenu in
            contenu.fenetres.filter { groupe.contient($0.id) }
                .map { FenetreDuGroupe(fenetre: $0, bureau: contenu.bureau) }
        }
        guard fenetres.count > 1 else { return nil }
        // Superposition : l'ordre d'usage récent de l'index (la plus en avant d'abord).
        let index = dependances.index.fenetresParBureau
        let plans = barre.contenus.flatMap { index[$0.bureau] ?? [] }.map(\.id).filter { groupe.contient($0) }
        return ApercuGroupe(
            id: groupe.id,
            nom: groupe.nom,
            fenetres: fenetres,
            plans: plans
        )
    }

    /// Les groupes de cette pastille, chacun avec ses fenêtres (aperçu de toutes les fenêtres).
    func groupesDuBureau(_ contenu: ContenuPastille, barre: Barre) -> [ApercuGroupe] {
        var vus = Set<UUID>()
        return contenu.fenetres.compactMap { fenetre in
            guard let groupe = apercuGroupe(fenetre.id, barre: barre),
                  vus.insert(groupe.id).inserted else { return nil }
            return groupe
        }
    }

    // MARK: VoiceOver et diagnostic

    func agirSurGroupeAccessible(_ fenetre: CGWindowID, _ action: ActionGroupeAccessible, identifiant: String) -> Bool {
        guard actif, let groupe = etatGroupes.groupe(de: fenetre) else { return false }
        switch action {
        case .premierPlan: premierPlanGroupe(groupe.id, identifiant: identifiant, fenetre: fenetre)
        case .renommer: renommerGroupe(groupe.id, identifiant: identifiant)
        case .dissoudre: dissoudreGroupe(groupe.id)
        }
        return true
    }

    /// « Groupe « Travail » : fenêtres 10, 20 ; couleur bleu », une ligne par groupe, ou « Groupes :
    /// aucun » (`--diagnostic` ; la liste des fenêtres s'arrête à « ; »).
    func lignesGroupes() -> [String] {
        guard dependances.groupes != nil else { return [] }
        let groupes = etatGroupes.groupes
        guard !groupes.isEmpty else { return ["Groupes : aucun", ligneRenommage()] }
        return groupes.map { groupe in
            "Groupe « \(groupe.nom) » : fenêtres " + groupe.ids.map(String.init).joined(separator: ", ")
                + " ; couleur \(groupe.couleur.rawValue)"
        } + [ligneRenommage()]
    }

    /// Barres masquées : le renommage et la mise au premier plan s'arrêtent.
    func arreterGroupes() {
        fermerRenommage("barres masquées")
        dependances.actions.annulerPremiersPlansEnAttente()
        groupesBarres.premierPlan?.cancel()
        groupesBarres.premierPlan = nil
        groupesBarres.decisionClic?.cancel()
        groupesBarres.decisionClic = nil
    }
}
