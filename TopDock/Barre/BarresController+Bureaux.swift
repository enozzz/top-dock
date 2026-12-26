import AppKit

/// Ce que les barres gardent pour les bureaux : les opérations, la bulle des messages et l'apparition
/// différée du bouton « + ».
@MainActor
final class OutilsBureaux {
    let operations: OperationsBureaux
    private let ressorts: Ressorts
    /// Bulle des échecs, créée au premier message.
    /// Bulle déjà créée (sinon `nil` : rien à mettre à jour).
    private(set) var bulleCreee: BulleMessage?
    private(set) lazy var bulle: BulleMessage = {
        let bulle = BulleMessage(ressorts: ressorts)
        bulle.ouvrirMissionControl = { [actions] in actions.ouvrirMissionControl() }
        bulleCreee = bulle
        return bulle
    }()

    private let actions: ActionsFenetres
    /// Montre un échec (branché par les barres) ; les tests remplacent `operations.signaler`.
    var afficherSignalement: ((Signalement) -> Void)?
    /// Apparition du « + » après une courte pause du survol.
    var apparitionAjout: Task<Void, Never>?
    /// Entrée différée de la pastille que la souris a quittée pour le « + » : elle reprend à son retour sur elle
    /// (`garderSurLePlus`).
    var entreeSuspendue: (identifiant: String, bureau: UInt64)?
    /// Écran dont le « + » suit les bureaux pendant le survol : celui de la dernière pastille d'un autre écran
    /// survolée, `nil` pour celui de la barre (ses bureaux et son étagère).
    var ecranAjout: String?
    /// Pastille où la souris est entrée depuis le « + » sans y être encore au repos : le « + » la suivra quand elle y
    /// sera (`suivreAjout`, repris à chaque mouvement sur elle).
    var ajoutDiffere: (identifiant: String, bureau: UInt64)?
    /// Focus du début de l'opération en cours, rendu à sa fin s'il a changé de fenêtre dans la même app
    /// (`BarresController+FocusOperation`), et les relectures qui le rendent.
    var focusAvant: FocusAvantOperation?
    var retourFocus: Task<Void, Never>?
    /// Instant (`systemUptime`) du dernier appui de souris ou de touche de la session : un appui depuis le début de
    /// l'opération laisse le focus où il est (remplacé dans les tests).
    var dernierAppui: () -> TimeInterval = OutilsBureaux.dernierAppuiSession

    nonisolated static func dernierAppuiSession() -> TimeInterval {
        let types: [CGEventType] = [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]
        let depuis = types.map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }
        return ProcessInfo.processInfo.systemUptime - (depuis.min() ?? .greatestFiniteMagnitude)
    }

    /// Pause sur une même pastille avant l'apparition du « + » quand rien d'autre ne s'étend (elle repart
    /// à chaque pastille : `entrer`) : 50 ms. Une souris qui longe la barre
    /// (une pastille d'environ 40 pt passée en 30 ms à 1500 pt/s) ne fait pas clignoter le « + ».
    var delaiAjout: Duration = OutilsBureaux.delaiAjoutParDefaut
    static let delaiAjoutParDefaut: Duration = .milliseconds(50)
    let attendre: @MainActor (Duration) async throws -> Void

    init(_ dependances: DependancesBarres, ressorts: Ressorts) {
        operations = OperationsBureaux(gestion: dependances.gestionBureaux, espaces: dependances.espaces)
        operations.attendre = dependances.attendre
        self.ressorts = ressorts
        actions = dependances.actions
        attendre = dependances.attendre
        operations.signaler = { [weak self] in self?.afficherSignalement?($0) }
        operations.retirerSignalement = { [weak self] in self?.bulle.retirer(ecran: $0) }
        if let activite = dependances.activite {
            operations.journal = { activite.noter(.operation, $0) }
        }
    }
}

// MARK: - Nouvelle fenêtre, nouveau bureau, fermer un bureau

/// Actions du clic droit (« Nouvelle fenêtre », « Nouveau bureau à la fin », « Fermer le bureau ») et du
/// bouton « + ». Créer ou fermer un bureau passe par `OperationsBureaux` (Mission Control piloté par
/// l'accessibilité) ; avant, le survol s'arrête et l'on revient au bureau de départ, comme à la sortie.
/// Les menus désignent les bureaux et les fenêtres par leur identifiant, retrouvés au moment du choix.
extension BarresController {
    var operationsBureaux: OperationsBureaux {
        outilsBureaux.operations
    }

    /// Branche les menus sur l'écran de la pastille cliquée (appelé avant d'ouvrir un menu).
    func brancherMenusBureaux(identifiant: String) {
        menus.menusApps = dependances.menusApps
        menus.nouvelleFenetre = { [weak self] fenetre, moyen in
            self?.ouvrirNouvelleFenetre(fenetre, moyen: moyen, identifiant: identifiant)
        }
        guard operationsBureaux.proposee else {
            menus.offreBureaux = nil
            return
        }
        menus.offreBureaux = { [weak self] bureau in
            self?.offreBureaux(bureau, ecran: identifiant)
                ?? OffreBureaux(autorise: false, limiteAtteinte: false, peutFermer: false)
        }
        menus.nouveauBureau = { [weak self] in self?.creerBureau(identifiant: identifiant) }
        menus.fermerBureau = { [weak self] bureau in self?.fermerBureau(identifiant: identifiant, bureau: bureau) }
        menus.rangerBureau = { [weak self] bureau, cote in
            self?.rangerBureau(identifiant: identifiant, bureau: bureau, vers: cote)
        }
    }

    func offreBureaux(_ bureau: UInt64, ecran: String) -> OffreBureaux {
        let operations = operationsBureaux
        return OffreBureaux(
            autorise: operations.autorise,
            limiteAtteinte: operations.limiteAtteinte(ecran: ecran),
            peutFermer: operations.peutFermer(bureau, ecran: ecran),
            destination: destinationFermeture(bureau, ecran: ecran),
            indisponible: operations.indisponible,
            occupe: operationExclusive,
            rangement: rangementOffert(bureau, ecran: ecran)
        )
    }

    /// Numéro, après la fermeture, du bureau où iront les fenêtres du bureau fermé. Par le pont : le bureau
    /// affiché de l'écran (celui du départ d'un survol), où `fermerBureau` revient avant de fermer (le plus
    /// proche s'il faut l'éviter) ; par Mission Control : son voisin de gauche (le suivant pour le premier). Une
    /// app en plein écran affichée : la fermeture passe par Mission Control.
    func destinationFermeture(_ bureau: UInt64, ecran: String) -> Int? {
        guard let bureaux = dependances.espaces.lire().pour(ecran) else { return nil }
        let numerotes = bureaux.numerotes.map(\.id)
        guard let ferme = numerotes.firstIndex(of: bureau) else { return nil }
        guard operationsBureaux.fenetresVersBureauAffiche else { return max(ferme, 1) }
        let affiche = survol?.ecran == ecran ? survol?.origine : bureauAffiche(ecran, actif: bureaux.actif)
        guard let refuge = SelectionBarre.refuge(depuis: affiche ?? bureaux.actif, parmi: numerotes, eviter: [bureau]),
              let rang = numerotes.firstIndex(of: refuge)
        else {
            return max(ferme, 1)
        }
        // Les bureaux après le bureau fermé perdent un numéro.
        return rang < ferme ? rang + 1 : rang
    }

    // MARK: - Créer, fermer

    /// « Nouveau bureau à la fin » et bouton « + » : un bureau à la fin, sur cet écran. `source` : la barre d'un
    /// autre écran d'où vient la demande, sous laquelle restent les messages.
    /// `depuisLePlus` : demandé par le « + », qui devient la pastille du bureau créé (`BoutonAjout.transformer`).
    /// `depart` : l'écran avant que l'appelant ne quitte lui-même un survol (`departOperation`).
    func creerBureau(
        identifiant: String,
        depuis source: SourceCreation? = nil,
        depuisLePlus: Bool = false,
        depart: DepartOperation? = nil
    ) {
        guard actif, !operationExclusive, barres[identifiant] != nil,
              !signalerIndisponible(source?.ecran ?? identifiant) else { return }
        let depart = depart ?? departOperation(identifiant)
        let arrivee = quitterSurvolPourBureaux(identifiant)
        lancerOperation(
            identifiant,
            source: source?.ecran,
            depuisLePlus: depuisLePlus,
            focus: depart.garde(vers: arrivee)
        ) { operations in
            await operations.creer(ecran: identifiant, apres: arrivee, depuis: source)
        }
    }

    /// « Fermer le bureau » : on quitte d'abord ce bureau s'il est affiché (Mission Control ne ferme
    /// pas le bureau affiché), pour le bureau de départ du survol ou, à défaut, son voisin.
    /// Renvoie la tâche de l'opération (sa fin), `nil` si elle n'est pas lancée. `montre` : seulement si sa pastille
    /// est
    /// toujours dans la barre.
    @discardableResult
    func fermerBureau(identifiant: String, bureau: UInt64, montre: Bool = true) -> Task<Void, Never>? {
        guard actif, !operationExclusive, let barre = barres[identifiant],
              !montre || barre.contenus.contains(where: { $0.bureau == bureau }),
              operationsBureaux.peutFermer(bureau, ecran: identifiant),
              !signalerIndisponible(identifiant) else { return nil }
        let depart = departOperation(identifiant)
        let destination = quitterSurvolPourBureaux(identifiant, eviter: [bureau])
        return lancerOperation(identifiant, focus: depart.garde(vers: destination)) { operations in
            await operations.fermer(bureau, ecran: identifiant)
            return nil
        }
    }

    /// Voie constatée indisponible depuis l'ouverture d'un menu : la
    /// bulle le redit, Mission Control n'est pas ouvert et le bureau affiché ne change pas. Vrai alors.
    func signalerIndisponible(_ identifiant: String) -> Bool {
        guard operationsBureaux.indisponible else { return false }
        let erreur = ErreurBureaux.indisponible
        montrerBulle(Signalement(ecran: identifiant, texte: erreur.message, reglages: false, missionControl: true))
        return true
    }

    /// Fin du survol de cet écran avant de piloter Mission Control : retour au bureau de départ (s'il
    /// faut l'éviter, le plus proche des bureaux à garder, à gauche d'abord), plus de prévisualisation
    /// tant que la souris n'a pas quitté la barre (la rangée change sous elle), rangée remise à sa
    /// taille normale. Renvoie le bureau où l'on va.
    @discardableResult
    func quitterSurvolPourBureaux(_ identifiant: String, eviter: Set<UInt64> = []) -> UInt64? {
        guard let barre = barres[identifiant], let bureaux = dependances.espaces.lire().pour(identifiant) else {
            return nil
        }
        outilsBureaux.apparitionAjout?.cancel()
        let enSurvol = survol?.ecran == identifiant
        let depart = enSurvol ? survol?.origine : bureauAffiche(identifiant, actif: bureaux.actif)
        var destination = depart ?? bureaux.actif
        if eviter.contains(destination) {
            let numerotes = bureaux.numerotes.map(\.id)
            guard let refuge = SelectionBarre.refuge(depuis: destination, parmi: numerotes, eviter: eviter) else {
                return nil
            }
            destination = refuge
        }
        guard enSurvol || destination != bureaux.actif else { return destination }
        verificationSortie?.cancel()
        verificationSortie = nil
        survol = nil
        ignorerJusquaSortie = true
        oublierEntreeDifferee()
        barre.panel.vue.oublierSurvol()
        // Plus rien de teint : la pastille quittée pour le « + » restait survolée jusqu'au clic.
        oublierPastilleSurvolee()
        fermerApercus()
        retenir(destination, ecran: identifiant)
        dependances.bascule.aller(vers: destination, ecran: identifiant)
        dependances.miseEnPage.prendreBorneIcones()
        rafraichir()
        if enSurvol {
            finSurvol?()
        }
        return destination
    }

    /// Opération sur les bureaux, gardée jusqu'à sa fin ; les barres sont redisposées ensuite, et la
    /// pastille d'un bureau créé apparaît en fondu (aussi dans la barre d'où vient la demande, `source`, qui
    /// montre peut-être les pastilles de cet écran), ou naît du « + » qui l'a demandé (`depuisLePlus`, à la fin de
    /// l'opération seulement : un bureau vu en retard par le guet est déjà dans la barre). `focus` : la fenêtre qui a
    /// le focus le garde (`BarresController+FocusOperation`).
    @discardableResult
    func lancerOperation(
        _ identifiant: String,
        source: String? = nil,
        depuisLePlus: Bool = false,
        focus: GardeFocus? = nil,
        _ operation: @escaping @MainActor (OperationsBureaux) async -> UInt64?
    ) -> Task<Void, Never> {
        let operations = operationsBureaux
        operations.reserver()
        outilsBureaux.afficherSignalement = { [weak self] in self?.montrerBulle($0) }
        var naissance = depuisLePlus
        operations.terminee = { [weak self] cree in
            guard let self else { return }
            defer { naissance = false }
            outilsBureaux.bulle.retirer(ecran: source ?? identifiant)
            dependances.index.rafraichir()
            let parti = cree.map { allerSiCache($0, ecran: identifiant) } ?? false
            rendreFocusApresOperation(abandonner: parti)
            rafraichir(force: true)
            if let cree {
                // Le « + » cliqué est dans la barre `source` quand il suivait les bureaux de cet écran.
                faireApparaitre(cree, ecran: identifiant, depuisLePlus: naissance && source == nil)
                if let source {
                    faireApparaitre(cree, ecran: source, depuisLePlus: naissance)
                }
            }
        }
        let cle = UUID()
        let tache = Task { [weak self] in
            if let focus, !Task.isCancelled {
                await self?.noterFocusAvantOperation(focus)
            }
            _ = await operation(operations)
            operations.liberer()
            self?.taches[cle] = nil
        }
        taches[cle] = tache
        return tache
    }

    /// Bureau créé, vide : là où il n'aurait pas de pastille (« Cacher les bureaux vides »), on y va, un bureau
    /// affiché en a toujours une. Pas sous la souris : un bureau arrivé en retard ne change pas d'écran en plein geste.
    /// Vrai si on y va.
    private func allerSiCache(_ bureau: UInt64, ecran: String) -> Bool {
        let propres = reglages(de: ecran)
        guard propres.bureauxMontres != .courant, survol == nil, !gesteEnCours, !selectionFigee,
              !glissementFenetreEnCours(), let bureaux = dependances.espaces.lire().pour(ecran),
              bureauxCaches(bureaux, affiche: bureaux.actif, propres: propres).contains(bureau)
        else {
            return false
        }
        retenir(bureau, ecran: ecran)
        dependances.bascule.aller(vers: bureau, ecran: ecran)
        return true
    }

    /// La pastille d'un bureau qui vient d'arriver apparaît en fondu ; demandée par le « + » de cette barre, elle naît
    /// de lui (sauf sans animation).
    func faireApparaitre(_ bureau: UInt64, ecran: String, depuisLePlus: Bool = false) {
        guard let vue = barres[ecran]?.panel.vue, let calques = vue.calques(du: bureau) else { return }
        let parametres = parametresMiseEnPage(de: ecran)
        // Départ au bord affiché de la pastille d'avant : elle peut glisser encore (place redivisée), la nouvelle la
        // suit sans passer dessus.
        let voisine = vue.ordre.firstIndex(of: bureau).flatMap { $0 > 0 ? vue.calques(du: vue.ordre[$0 - 1]) : nil }
        let departX = voisine.map { ($0.fond.presentation() ?? $0.fond).frame.maxX + parametres.ecartPastilles }
        if depuisLePlus,
           vue.boutonAjout.transformer(en: calques, largeur: parametres.largeurBoutonAjout, departX: departX)
        {
            noter(.operation, "bureau \(bureau) de \(ecran) : né du « + »")
            return
        }
        let fond = calques.fond
        changerCalques(anime: false) { fond.opacity = 0 }
        changerCalques(anime: true) { fond.opacity = 1 }
    }

    /// Apparence ou accessibilité de l'affichage changée : la bulle des messages, si elle existe, suit.
    func apparenceChangee() {
        outilsBureaux.bulleCreee?.accessibilite = dependances.apparence.couleurs.accessibilite
    }

    /// Bulle sous la barre de l'écran (sans barre visible, l'annonce VoiceOver seule).
    func montrerBulle(_ signalement: Signalement) {
        noter(.message, signalement.texte)
        guard let barre = barres[signalement.ecran], barre.visible else {
            outilsBureaux.bulle.annoncer(signalement.texte)
            return
        }
        outilsBureaux.bulle.accessibilite = dependances.apparence.couleurs.accessibilite
        // Masquage automatique : la barre cachée apparaît, la bulle se place sous sa place affichée, et la barre reste
        // tant que la bulle est là (`Retenues.bulle`).
        let sous = masqueeAuto(signalement.ecran) ? cadreFenetreAffichee(barre) : barre.panel.frame
        apparaitrePourBulle(signalement.ecran)
        outilsBureaux.bulle.montrer(signalement, sous: sous, dans: barre.ecran.cadre)
    }

    // MARK: - Nouvelle fenêtre

    /// « Nouvelle fenêtre » : la pastille de la fenêtre est retrouvée au moment du choix ; on va sur son
    /// bureau, on attend l'arrivée (sans arrivée, rien), la fenêtre du logo passe au premier plan, puis
    /// l'app reçoit l'ordre d'ouvrir une fenêtre (élément de menu vérifié, ou ⌘N à son pid).
    func ouvrirNouvelleFenetre(_ fenetre: Fenetre, moyen: MoyenNouvelleFenetre, identifiant: String) {
        guard let menusApps = dependances.menusApps, let barre = barres[identifiant] else { return }
        guard dependances.actions.nomApp(fenetre.pid) != nil else {
            // L'app a quitté : sa pastille se met à jour.
            dependances.index.rafraichir()
            rafraichir(force: true)
            return
        }
        guard let index = barre.contenus.firstIndex(where: { $0.fenetres.contains { $0.id == fenetre.id } }) else {
            return
        }
        let bureau = barre.contenus[index].bureau
        cliquer(identifiant: identifiant, index: index, focus: false)
        let actions = dependances.actions
        // Jeton de ce choix : un clic ailleurs avant l'arrivée l'abandonne.
        let jeton = actions.jetonPremierPlan
        // Un clic ailleurs (jeton changé) ou un autre bureau affiché depuis le choix : plus rien.
        let toujours = { [weak self] () -> Bool in
            guard let self else { return false }
            return actions.jetonPremierPlan == jeton && dependances.espaces.lire().pour(identifiant)?.actif == bureau
        }
        quandAffiche(bureau, ecran: identifiant) { [weak self] in
            guard toujours() else { return }
            actions.mettreAuPremierPlan(fenetre, jeton: jeton)
            self?.apres(.milliseconds(200)) { [weak self] in
                guard toujours() else { return }
                guard actions.nomApp(fenetre.pid) != nil else {
                    self?.dependances.index.rafraichir()
                    self?.rafraichir(force: true)
                    return
                }
                let cle = UUID()
                self?.taches[cle] = Task { [weak self] in
                    // La fenêtre est passée devant (hors du fil principal) avant l'ordre.
                    await actions.terminerActions()
                    guard !Task.isCancelled, toujours() else {
                        self?.taches[cle] = nil
                        return
                    }
                    await self?.ouvrirEtVerifier(moyen, fenetre: fenetre, menusApps: menusApps, ecran: identifiant)
                    self?.taches[cle] = nil
                }
            }
        }
    }

    /// Temps laissé à l'app pour montrer la nouvelle fenêtre, et pas des relectures.
    static let echeanceNouvelleFenetre: Duration = .milliseconds(2500)
    static let pasNouvelleFenetre: Duration = .milliseconds(100)

    /// Donne l'ordre, puis vérifie qu'une nouvelle fenêtre de l'app apparaît : sinon, la bulle dit
    /// pourquoi (ordre refusé, ou ⌘N qui ouvre autre chose qu'une fenêtre, comme « Nouvelle note »).
    /// Avant, l'échec était silencieux et la duplication semblait marcher au hasard.
    private func ouvrirEtVerifier(
        _ moyen: MoyenNouvelleFenetre,
        fenetre: Fenetre,
        menusApps: MenusApps,
        ecran: String
    ) async {
        let pid = fenetre.pid
        let fenetres = dependances.fenetres
        let avant = await Task.detached { Set(fenetres.toutes(de: pid).map(\.id)) }.value
        attendreOuverture(de: fenetre.bundle)
        let utilise = await Task.detached { menusApps.ouvrir(moyen, pid: pid) }.value
        let nom = dependances.actions.nomApp(pid) ?? fenetre.bundle
        guard let utilise else {
            annoncerSiActif(String(localized: "\(nom) n'a pas accepté « Nouvelle fenêtre »"), ecran: ecran)
            return
        }
        var ecoule = Duration.zero
        while ecoule < Self.echeanceNouvelleFenetre {
            do {
                try await dependances.attendre(Self.pasNouvelleFenetre)
            } catch {
                return
            }
            guard !Task.isCancelled, actif else { return }
            ecoule += Self.pasNouvelleFenetre
            let nouvelles = await Task.detached {
                DuplicationGroupe.nouvelles(avant: avant, apres: fenetres.affichees(), pid: pid)
            }.value
            if !nouvelles.isEmpty {
                // Vue ici avant l'index : son icône entre dans la pastille sans attendre sa prochaine lecture.
                dependances.index.rafraichir()
                return
            }
        }
        let texte = utilise.genre == .commandeN
            ? String(
                localized: "« \(utilise.libelle) » de \(nom) n'ouvre pas de nouvelle fenêtre",
                comment: "Duplicate: the app's ⌘N command (its real menu title, e.g. New Note) opened no window"
            )
            : String(localized: "\(nom) n'a montré aucune nouvelle fenêtre", comment: "Duplicate: no new window seen")
        annoncerSiActif(texte, ecran: ecran)
    }

    private func annoncerSiActif(_ texte: String, ecran: String) {
        guard actif else { return }
        annoncerEtMontrer(texte, ecran: ecran)
    }

    /// Exécute `action` dès que le bureau est affiché sur l'écran (vérifié toutes les 50 ms, 1 s au
    /// plus : sans arrivée, rien n'est fait, pour ne pas ouvrir une fenêtre sur le mauvais bureau).
    func quandAffiche(_ bureau: UInt64, ecran: String, essais: Int = 20, _ action: @escaping @MainActor () -> Void) {
        if dependances.espaces.lire().pour(ecran)?.actif == bureau {
            action()
            return
        }
        guard essais > 0 else { return }
        apres(.milliseconds(50)) { [weak self] in
            self?.quandAffiche(bureau, ecran: ecran, essais: essais - 1, action)
        }
    }
}
