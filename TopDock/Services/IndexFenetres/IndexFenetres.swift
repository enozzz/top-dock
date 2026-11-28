import AppKit

/// Ce qu'une lecture rapporte : les fenêtres de chaque bureau et celles qui sont affichées
/// (de la plus en avant à la plus en arrière).
struct LectureFenetres: Sendable {
    var parBureau: [UInt64: [DescriptionFenetre]]
    var affichees: [DescriptionFenetre]
    var pidAppDevant: pid_t?
    /// Bureaux ordinaires (numérotés dans Mission Control) parmi ceux lus : ni plein écran ni autres.
    var ordinaires: Set<UInt64> = []
    /// Identifiants des écrans lus avec les bureaux (« Main » quand ils partagent leurs bureaux).
    var ecrans: Set<String> = []
    /// Fenêtres réduites dans le Dock, par bureau d'où elles ont été réduites (`SuiviReduites`).
    var reduites: [UInt64: [DescriptionFenetre]] = [:]
    var suiviReduites = SuiviReduites()
    /// Genre de chaque fenêtre candidate des bureaux lus (`ClasseurFenetres`) ; une fenêtre absente est
    /// exclue.
    var genres: [CGWindowID: GenreFenetre] = [:]
    /// Genres lus par l'accessibilité, gardés pour la lecture suivante.
    var suiviGenres = SuiviGenres()
}

/// Fenêtres réduites : macOS les retire de la liste de leur bureau, mais les y rattache encore
/// (`bureaux(deLaFenetre:)`). Une fenêtre d'app hors de l'écran, absente de toutes les listes et
/// rattachée à un seul bureau lu, est une candidate ; l'accessibilité dit si elle est réduite (une app
/// masquée ne l'est pas). Les réponses sont gardées d'une lecture à l'autre : seules les nouvelles
/// candidates sont demandées.
struct SuiviReduites: Sendable, Equatable {
    var reduites: Set<CGWindowID> = []
    var ecartees: Set<CGWindowID> = []

    nonisolated func lire(
        presentes: Set<CGWindowID>,
        bureaux: Set<UInt64>,
        espaces: SourceEspaces,
        systeme: FenetresSysteme
    ) -> (parBureau: [UInt64: [DescriptionFenetre]], suivi: SuiviReduites) {
        var suivi = SuiviReduites()
        var parBureau: [UInt64: [DescriptionFenetre]] = [:]
        for candidate in systeme.horsEcran() where candidate.estFenetreDApp && !presentes.contains(candidate.id) {
            let siens = espaces.bureaux(deLaFenetre: candidate.id).filter(bureaux.contains)
            guard siens.count == 1, let bureau = siens.first, !ecartees.contains(candidate.id) else {
                if ecartees.contains(candidate.id) {
                    suivi.ecartees.insert(candidate.id)
                }
                continue
            }
            guard reduites.contains(candidate.id) || systeme.estReduite(candidate.id, pid: candidate.pid) else {
                suivi.ecartees.insert(candidate.id)
                continue
            }
            suivi.reduites.insert(candidate.id)
            parBureau[bureau, default: []].append(candidate)
        }
        return (parBureau, suivi)
    }
}

/// Liste les fenêtres de chaque bureau (API privée des bureaux et CGWindowList)
/// et suit le focus pour l'ordre d'usage récent.
///
/// Toute la lecture se fait hors du fil
/// principal, une seule à la fois : à intervalle régulier (`periode`), et peu après un changement d'app.
@MainActor
final class IndexFenetres: ServiceIndexFenetres {
    /// Temps entre deux lectures périodiques (`RythmeObservation`) ; relance l'horloge en marche.
    var periode: Duration = RythmeObservation.normal.fenetres {
        didSet {
            guard periode != oldValue, horloge != nil else { return }
            lancerHorloge()
        }
    }

    /// Délai après un changement d'app, pour ne lire qu'une fois les changements calmés.
    static let delaiApresChangement: Duration = .milliseconds(300)

    private(set) var fenetresParBureau: [UInt64: [Fenetre]] = [:]
    /// Fenêtres réduites dans le Dock, par bureau d'où elles ont été réduites.
    private(set) var fenetresReduites: [UInt64: [Fenetre]] = [:]
    /// Fenêtres secondaires (dialogues, palettes, Coup d'œil) rattachées au logo d'une fenêtre de leur app,
    /// par fenêtre de ce logo (`RattachementSecondaires`).
    private(set) var secondaires: [CGWindowID: [Fenetre]] = [:]
    /// Genre de chaque fenêtre secondaire, rattachée ou avec son logo (ligne `Secondaires` du diagnostic).
    private(set) var genresSecondaires: [CGWindowID: GenreFenetre] = [:]
    /// Réglage « Fenêtres secondaires » : changé, les logos sont relus.
    var modeSecondaires: Reglages.FenetresSecondaires = Reglages.standard.fenetresSecondaires {
        didSet {
            if modeSecondaires != oldValue {
                rafraichir()
            }
        }
    }

    private var suiviReduites = SuiviReduites()
    private var suiviGenres = SuiviGenres()
    /// Hôte de chaque fenêtre secondaire rattachée, gardé pour la lecture suivante.
    private var hotes: [CGWindowID: CGWindowID] = [:]

    private let espaces: SourceEspaces
    private let systeme: FenetresSysteme
    private let evenements: Evenements
    private let monBundle: String?
    private var recence = Recence()
    private var lecture: Task<Void, Never>?
    /// Numéro de la lecture en cours : une lecture périmée (arrêt, reprise) ne touche à rien.
    private var generation = 0
    /// Un rafraîchissement a été demandé pendant une lecture : on relit à la fin.
    private var relireApres = false
    private var horloge: Task<Void, Never>?
    private var differe: Task<Void, Never>?
    private var observateurs: [NSObjectProtocol] = []
    private var bundles: [pid_t: String] = [:]
    /// Appelé à chaque lecture appliquée, même sans changement, après la mise à jour de
    /// `fenetresParBureau` et avant la publication de `.fenetres` : les
    /// groupes y voient les fenêtres parties sur un autre bureau (`Groupes.suivreBureaux`).
    var apresLecture: (@MainActor (LectureBureauxGroupes) -> Void)?
    /// Appelé à chaque lecture appliquée, après `apresLecture` (badges des apps : `BarresController`).
    var aChaqueLecture: (@MainActor () -> Void)?
    /// Fenêtres de Top Dock montrées comme celles des autres apps (`fenetresDeTopDock`) ; ses autres
    /// fenêtres (barres, aperçus, bulles, panneaux) n'ont jamais de logo.
    var mesFenetres: @MainActor () -> Set<CGWindowID> = { IndexFenetres.fenetresDeTopDock(NSApp.windows) }
    /// Horloge monotone (s) des lectures, la même que celle des groupes (remplacée dans les tests).
    var instantLecture: () -> Double = { ProcessInfo.processInfo.systemUptime }

    init(
        espaces: SourceEspaces,
        systeme: FenetresSysteme,
        evenements: Evenements,
        monBundle: String? = Bundle.main.bundleIdentifier
    ) {
        self.espaces = espaces
        self.systeme = systeme
        self.evenements = evenements
        self.monBundle = monBundle
    }

    func demarrer() {
        arreter()
        recence.noterOrdreAffiche(systeme.affichees().filter(\.estFenetreDApp))
        let centre = NSWorkspace.shared.notificationCenter
        observateurs.append(centre.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.rafraichirBientot() }
        })
        observateurs.append(centre.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let pid = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?
                .processIdentifier
            MainActor.assumeIsolated { self?.appTerminee(pid) }
        })
        lancerHorloge()
    }

    private func lancerHorloge() {
        horloge?.cancel()
        let periode = periode
        horloge = Task { [weak self] in
            while !Task.isCancelled {
                self?.rafraichir()
                try? await Task.sleep(for: periode, tolerance: periode / 4)
            }
        }
    }

    func arreter() {
        [horloge, lecture, differe].forEach { $0?.cancel() }
        horloge = nil
        lecture = nil
        differe = nil
        relireApres = false
        generation += 1
        observateurs.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observateurs.removeAll()
    }

    /// Relit les fenêtres de tous les bureaux. Pendant une lecture, la demande est retenue
    /// et une nouvelle lecture part à la fin.
    func rafraichir() {
        guard lecture == nil else {
            relireApres = true
            return
        }
        generation += 1
        let numero = generation
        let ecrans = espaces.lire()
        let bureaux = ecrans.flatMap(\.tous).map(\.id)
        let ordinaires = Set(ecrans.flatMap(\.numerotes).map(\.id))
        let identifiants = Set(ecrans.map(\.identifiant))
        let espaces = espaces
        let systeme = systeme
        let suivi = suiviReduites
        let genres = suiviGenres
        lecture = Task { [weak self] in
            var lu = await Task.detached(priority: .utility) {
                Self.lire(
                    bureaux: bureaux,
                    ordinaires: ordinaires,
                    espaces: espaces,
                    systeme: systeme,
                    suivi: suivi,
                    genres: genres
                )
            }.value
            lu.ecrans = identifiants
            guard let self, !Task.isCancelled, numero == generation else { return }
            lecture = nil
            appliquer(lu)
            if relireApres {
                relireApres = false
                rafraichir()
            }
        }
    }

    /// Attend la fin des lectures en cours (pour les tests).
    func attendreLecture() async {
        while let lecture {
            await lecture.value
            if self.lecture == lecture {
                break
            }
        }
    }

    private func rafraichirBientot() {
        differe?.cancel()
        differe = Task { [weak self] in
            try? await Task.sleep(for: Self.delaiApresChangement)
            guard !Task.isCancelled else { return }
            self?.rafraichir()
        }
    }

    /// Une app a quitté : son logo disparaît sans attendre, et son pid pourra resservir.
    private func appTerminee(_ pid: pid_t?) {
        if let pid {
            bundles[pid] = nil
        }
        rafraichir()
    }

    func appliquer(_ lu: LectureFenetres) {
        if let devant = lu.affichees.first(where: { $0.estFenetreDApp && $0.pid == lu.pidAppDevant }) {
            recence.noter(devant.id)
        }
        let miennes = mesFenetres()
        let nouvelles = lu.parBureau.mapValues { descriptions in
            descriptions.filter { (lu.genres[$0.id] ?? .exclue) != .exclue }
                .compactMap { fenetre(de: $0, miennes: miennes) }
        }
        // Mémoire stable sur plusieurs jours : on oublie les fenêtres et les apps disparues.
        let vues = Set(nouvelles.values.joined().map(\.id)).union(lu.reduites.values.joined().map(\.id))
        recence.garder(vues)
        let pids = Set(lu.parBureau.values.joined().map(\.pid)).union(lu.reduites.values.joined().map(\.pid))
        bundles = bundles.filter { pids.contains($0.key) }

        let (ordonnees, rattachees) = rattacher(nouvelles, genres: lu.genres)
        suiviGenres = lu.suiviGenres
        genresSecondaires = lu.genres.filter { id, genre in genre.estSecondaire && vues.contains(id) }
        suiviReduites = lu.suiviReduites
        let reduites = lu.reduites.mapValues { descriptions in
            recence.ordonner(descriptions.compactMap { fenetre(de: $0, miennes: miennes) })
        }
        let change = ordonnees != fenetresParBureau || reduites != fenetresReduites || rattachees != secondaires
        if change {
            fenetresParBureau = ordonnees
            fenetresReduites = reduites
            secondaires = rattachees
        }
        if let apresLecture {
            let parBureau = ordonnees.filter { lu.ordinaires.contains($0.key) }.mapValues { $0.map(\.id) }
            let recence = recence
            let valeurs = parBureau.values.joined().map { ($0, recence.valeur($0)) }
            apresLecture(LectureBureauxGroupes(
                parBureau: parBureau,
                recence: Dictionary(valeurs) { premier, _ in premier },
                ordinaires: lu.ordinaires,
                ecrans: lu.ecrans,
                instant: instantLecture()
            ))
        }
        aChaqueLecture?()
        if change {
            evenements.publier(.fenetres)
        }
    }

    /// Logos de chaque bureau, dans l'ordre d'usage récent, et fenêtres secondaires rattachées à l'un
    /// d'eux (`RattachementSecondaires`) ; retient l'hôte de chacune pour la lecture suivante.
    private func rattacher(
        _ parBureau: [UInt64: [Fenetre]],
        genres: [CGWindowID: GenreFenetre]
    ) -> (logos: [UInt64: [Fenetre]], secondaires: [CGWindowID: [Fenetre]]) {
        var rattachees: [CGWindowID: [Fenetre]] = [:]
        let logos = parBureau.mapValues { fenetres in
            let rattachement = RattachementSecondaires.rattacher(
                recence.ordonner(fenetres).map { ($0, genres[$0.id] ?? .normale) },
                mode: modeSecondaires,
                hotes: hotes
            )
            // « Tous les bureaux » : la même fenêtre est dans la liste de chaque bureau, comptée une fois.
            rattachees.merge(rattachement.secondaires) { deja, autres in deja + autres.filter { !deja.contains($0) } }
            return rattachement.logos
        }
        hotes = Dictionary(rattachees.flatMap { hote, siennes in siennes.map { ($0.id, hote) } }) { premier, _ in
            premier
        }
        return (logos, rattachees)
    }

    /// Logo d'une fenêtre ; une fenêtre de Top Dock n'en a un que si elle est dans `miennes`.
    private func fenetre(de description: DescriptionFenetre, miennes: Set<CGWindowID>) -> Fenetre? {
        guard let bundle = bundle(de: description.pid),
              bundle != monBundle || miennes.contains(description.id)
        else {
            return nil
        }
        return Fenetre(id: description.id, pid: description.pid, bundle: bundle)
    }

    /// Bundle de l'app d'un processus.
    private func bundle(de pid: pid_t) -> String? {
        if let connu = bundles[pid] {
            return connu
        }
        guard let bundle = systeme.bundle(de: pid) else { return nil }
        bundles[pid] = bundle
        return bundle
    }

    /// Vraies fenêtres de Top Dock (Réglages, Autorisations) : titrées, affichées ou réduites, jamais un
    /// panneau (barres, aperçus, bulles, fantôme, renommage d'un groupe).
    static func fenetresDeTopDock(_ fenetres: [NSWindow]) -> Set<CGWindowID> {
        Set(fenetres.filter { fenetre in
            !(fenetre is NSPanel) && fenetre.styleMask.contains(.titled)
                && (fenetre.isVisible || fenetre.isMiniaturized)
        }.compactMap(\.numeroServeur))
    }

    nonisolated static func lire(
        bureaux: [UInt64],
        ordinaires: Set<UInt64> = [],
        espaces: SourceEspaces,
        systeme: FenetresSysteme,
        suivi: SuiviReduites = SuiviReduites(),
        genres suiviGenres: SuiviGenres = SuiviGenres(),
        monPid: pid_t = ProcessInfo.processInfo.processIdentifier,
        instant: Double = ProcessInfo.processInfo.systemUptime
    ) -> LectureFenetres {
        var parBureau: [UInt64: [CGWindowID]] = [:]
        for bureau in bureaux {
            parBureau[bureau] = espaces.fenetres(du: bureau)
        }
        let reduites = suivi.lire(
            presentes: Set(parBureau.values.joined()),
            bureaux: Set(ordinaires.isEmpty ? bureaux : Array(ordinaires)),
            espaces: espaces,
            systeme: systeme
        )
        let tous = Array(Set(parBureau.values.joined()))
        let descriptions = Dictionary(
            systeme.decrire(tous).map { ($0.id, $0) },
            uniquingKeysWith: { premiere, _ in premiere }
        )
        let affichees = systeme.affichees()
        let pidAppDevant = systeme.pidAppDevant
        let genres = LecteurGenres.lire(
            Array(descriptions.values),
            affichees: Set(affichees.map(\.id)),
            suivi: suiviGenres,
            systeme: systeme,
            contexte: ContexteGenres(appDevant: pidAppDevant, monPid: monPid, instant: instant)
        )
        return LectureFenetres(
            parBureau: parBureau.mapValues { ids in ids.compactMap { descriptions[$0] } },
            affichees: affichees,
            pidAppDevant: pidAppDevant,
            ordinaires: ordinaires,
            reduites: reduites.parBureau,
            suiviReduites: reduites.suivi,
            genres: genres.genres,
            suiviGenres: genres.suivi
        )
    }
}

/// Ordre d'usage récent des fenêtres : la plus récemment au premier plan d'abord.
struct Recence {
    private var ordre: [CGWindowID: Int] = [:]
    private var compteur = 0

    mutating func noter(_ fenetre: CGWindowID) {
        compteur += 1
        ordre[fenetre] = compteur
    }

    /// Au démarrage : l'ordre d'empilement actuel (devant = plus récent).
    mutating func noterOrdreAffiche(_ fenetres: [DescriptionFenetre]) {
        fenetres.reversed().forEach { noter($0.id) }
    }

    /// Oublie les fenêtres qui n'existent plus.
    mutating func garder(_ fenetres: Set<CGWindowID>) {
        ordre = ordre.filter { fenetres.contains($0.key) }
    }

    /// Usage récent d'une fenêtre : plus grand = plus récent (0 : jamais vue au premier plan).
    func valeur(_ fenetre: CGWindowID) -> Int {
        ordre[fenetre] ?? 0
    }

    var nombre: Int {
        ordre.count
    }

    func ordonner(_ fenetres: [Fenetre]) -> [Fenetre] {
        fenetres.sorted { gauche, droite in
            let rangGauche = ordre[gauche.id] ?? 0
            let rangDroite = ordre[droite.id] ?? 0
            return rangGauche == rangDroite ? gauche.id < droite.id : rangGauche > rangDroite
        }
    }
}
