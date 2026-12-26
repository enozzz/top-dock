import AppKit
@testable import TopDock

/// Ce qu'ont fait les doublures, dans l'ordre : actions sur les fenêtres, attentes de leur file, ordres
/// donnés aux menus des apps. Partagé par `ActionsFactices` et `MenusAppsFactices`.
final class JournalActions: @unchecked Sendable {
    enum Evenement: Equatable {
        case premierPlan(CGWindowID)
        /// Mise au premier plan abandonnée : son jeton n'était plus le bon à son tour.
        case abandon(CGWindowID)
        case fermeture(CGWindowID)
        /// App remise au premier plan, ou abandonnée (jeton changé).
        case activation(pid_t)
        case activationAbandonnee(pid_t)
        case masquage(pid_t)
        case fin(pid_t)
        /// `terminerActions` : la file est vide.
        case attente
        /// Élément de menu activé ou ⌘N envoyé à ce processus.
        case menu(pid_t)
        /// Noté par un test (annonce, vérification…).
        case autre(String)
    }

    private let verrou = NSLock()
    private var _evenements: [Evenement] = []

    var evenements: [Evenement] {
        verrou.withLock { _evenements }
    }

    func noter(_ evenement: Evenement) {
        verrou.withLock { _evenements.append(evenement) }
    }
}

/// Doublure des actions sur les fenêtres : chaque appel est noté, rien n'est fait. Avec `differee`, les
/// actions attendent comme dans la vraie file : faites dans l'ordre à `terminerActions` ou `executer`.
@MainActor
final class ActionsFactices: ActionsFenetres {
    var premierPlan: [Fenetre] = []
    var fermees: [Fenetre] = []
    var masquees: [pid_t] = []
    var quittees: [pid_t] = []
    var missionControl = 0
    /// Fenêtre qui a le focus, lue par `focaliser`.
    var fenetreAvecFocus: FenetreAvecFocus?
    /// Nombre d'attentes de la file des actions (`terminerActions`).
    var attentesActions = 0
    /// Nombre de noms d'app demandés (chemins fréquents : le nom est gardé par processus).
    var lecturesNom = 0
    var journal = JournalActions()
    /// Actions gardées jusqu'à `terminerActions` ou `executer`, comme dans la file réelle.
    var differee = false
    private var enAttente: [() -> Void] = []
    private(set) var jetonPremierPlan: UInt64 = 0
    private(set) var annulations = 0

    /// Actions demandées et pas encore faites (mode différé).
    var nombreEnAttente: Int {
        enAttente.count
    }

    private func planifier(_ action: @escaping () -> Void) {
        if differee {
            enAttente.append(action)
        } else {
            action()
        }
    }

    /// Fenêtres réduites rouvertes sur leur bureau, sans y aller.
    private(set) var rouvertes: [CGWindowID] = []

    func rouvrirSurPlace(_ fenetre: Fenetre) {
        rouvertes.append(fenetre.id)
    }

    /// Fait les actions en attente, dans l'ordre.
    func executer() {
        let actions = enAttente
        enAttente.removeAll()
        actions.forEach { $0() }
    }

    private func lever(_ fenetre: Fenetre, jeton: UInt64) {
        guard jeton == jetonPremierPlan else {
            journal.noter(.abandon(fenetre.id))
            return
        }
        premierPlan.append(fenetre)
        journal.noter(.premierPlan(fenetre.id))
    }

    /// Mises au premier plan demandées, comptées à l'appel comme dans `ActionsSysteme`.
    private(set) var demandesPremierPlan: UInt64 = 0

    func mettreAuPremierPlan(_ fenetre: Fenetre, jeton: UInt64) {
        demandesPremierPlan += 1
        planifier { [unowned self] in lever(fenetre, jeton: jeton) }
    }

    /// Groupes mis devant d'un coup, chacun de gauche à droite.
    private(set) var groupesDevant: [[CGWindowID]] = []

    /// Comme la vraie file : une seule demande ; les fenêtres sont notées dans l'ordre où elles sont
    /// levées (de droite à gauche : la plus à gauche, devant avec le focus, en dernier).
    func mettreGroupeAuPremierPlan(_ fenetres: [Fenetre], jeton: UInt64) {
        demandesPremierPlan += 1
        planifier { [unowned self] in
            guard jeton == jetonPremierPlan else {
                fenetres.forEach { journal.noter(.abandon($0.id)) }
                return
            }
            // Comme la vraie file : une app qui a quitté n'a plus de fenêtres, elles sont sautées.
            let existantes = fenetres.filter { !appsQuittees.contains($0.pid) }
            groupesDevant.append(existantes.map(\.id))
            for fenetre in existantes.reversed() {
                lever(fenetre, jeton: jeton)
            }
        }
    }

    func annulerPremiersPlansEnAttente() {
        jetonPremierPlan += 1
        annulations += 1
    }

    /// Nombre de focus demandés (`focaliser`).
    private(set) var focalisations = 0

    func focaliser(jeton: UInt64, _ choisir: @escaping @Sendable (FenetreAvecFocus?) -> Fenetre?) {
        focalisations += 1
        planifier { [unowned self] in
            guard let fenetre = choisir(fenetreAvecFocus) else { return }
            lever(fenetre, jeton: jeton)
        }
    }

    /// Nombre de lectures du focus (`lireFocus`).
    private(set) var lecturesFocus = 0

    /// Tout de suite, même en mode différé : une lecture n'agit sur rien.
    func lireFocus() async -> FenetreAvecFocus? {
        lecturesFocus += 1
        return fenetreAvecFocus
    }

    /// Apps remises au premier plan (fin d'un rangement).
    private(set) var activees: [pid_t] = []

    func activerApp(_ pid: pid_t, jeton: UInt64) {
        planifier { [unowned self] in
            guard jeton == jetonPremierPlan else {
                journal.noter(.activationAbandonnee(pid))
                return
            }
            activees.append(pid)
            journal.noter(.activation(pid))
        }
    }

    func fermer(_ fenetre: Fenetre) {
        planifier { [unowned self] in
            fermees.append(fenetre)
            journal.noter(.fermeture(fenetre.id))
        }
    }

    func masquerApp(_ pid: pid_t) {
        planifier { [unowned self] in
            masquees.append(pid)
            journal.noter(.masquage(pid))
        }
    }

    func quitterApp(_ pid: pid_t) {
        planifier { [unowned self] in
            quittees.append(pid)
            journal.noter(.fin(pid))
        }
    }

    /// Avec `retenir`, `terminerActions` attend `liberer` avant de faire les actions (une app lente) :
    /// de quoi changer d'avis pendant que la file est occupée.
    var retenir = false
    private var retenues: [CheckedContinuation<Void, Never>] = []

    var attentesRetenues: Int {
        retenues.count
    }

    func liberer() {
        let suites = retenues
        retenues.removeAll()
        suites.forEach { $0.resume() }
    }

    func terminerActions() async {
        if retenir {
            await withCheckedContinuation { retenues.append($0) }
        }
        executer()
        attentesActions += 1
        journal.noter(.attente)
    }

    func ouvrirMissionControl() {
        missionControl += 1
    }

    func icone(_: String) -> NSImage? {
        nil
    }

    /// Apps qui ont quitté : plus de nom.
    var appsQuittees: Set<pid_t> = []

    func nomApp(_ pid: pid_t) -> String? {
        lecturesNom += 1
        return appsQuittees.contains(pid) ? nil : "App \(pid)"
    }

    /// Noms lus dans le paquet d'une app éteinte, par identifiant de bundle.
    var nomsPaquets: [String: String] = [:]
    var lecturesPaquet = 0

    func nomPaquet(_ bundle: String) -> String? {
        lecturesPaquet += 1
        return nomsPaquets[bundle]
    }

    /// Une fenêtre ramenée dans un écran, et la zone donnée.
    struct Ramenee: Equatable {
        let id: CGWindowID
        let zone: CGRect
    }

    /// Fenêtres ramenées dans un écran (`ramener`), dans l'ordre.
    private(set) var ramenees: [Ramenee] = []
    /// Vraie place de chaque fenêtre que l'accessibilité donne (coordonnées du haut) : `ramener` l'ajuste comme
    /// la vraie file ; une fenêtre absente est inaccessible (bureau caché).
    var cadresAX: [CGWindowID: CGRect] = [:]
    /// Où son app croit une fenêtre que macOS a déplacée sans le lui dire ; absente, à sa vraie place.
    var croyances: [CGWindowID: CGRect] = [:]
    /// Cadre que l'app impose à la fenêtre aussitôt ramenée (elle la replace après coup).
    var replacees: [CGWindowID: CGRect] = [:]
    /// Fenêtres dont l'app refuse tout changement de position et de taille.
    var figees: Set<CGWindowID> = []
    /// `ramener` attend `relacherRamener` : l'essai reste en cours (app lente, file occupée).
    var retenirRamener = false
    private var ramenerRetenus: [CheckedContinuation<Void, Never>] = []

    /// Laisse finir les essais retenus, dans l'ordre.
    func relacherRamener() {
        let retenus = ramenerRetenus
        ramenerRetenus.removeAll()
        retenus.forEach { $0.resume() }
    }

    func ramener(_ fenetre: Fenetre, vers cible: EcranCible) async -> AjustementFenetre {
        ramenees.append(Ramenee(id: fenetre.id, zone: cible.zone))
        if retenirRamener {
            await withCheckedContinuation { ramenerRetenus.append($0) }
        }
        let id = fenetre.id
        guard cadresAX[id] != nil else { return .inaccessible }
        let resultat = FenetrePosable(
            place: { self.cadresAX[id] },
            crue: { self.croyances[id] ?? self.cadresAX[id] },
            poserPosition: { position in self.poser(id) { $0.origin = position } },
            poserTaille: { taille in self.poser(id) { $0.size = taille } }
        ).ramener(vers: cible)
        if case .ajustee = resultat, let replacee = replacees[id] {
            cadresAX[id] = replacee
            croyances[id] = nil
        }
        return resultat
    }

    /// Comme une app : elle change le cadre qu'elle croit celui de sa fenêtre, et ne fait rien s'il ne change
    /// pas.
    private func poser(_ id: CGWindowID, _ changer: (inout CGRect) -> Void) {
        guard !figees.contains(id), let cru = croyances[id] ?? cadresAX[id] else { return }
        var voulu = cru
        changer(&voulu)
        guard voulu != cru else { return }
        cadresAX[id] = voulu
        croyances[id] = nil
    }
}
