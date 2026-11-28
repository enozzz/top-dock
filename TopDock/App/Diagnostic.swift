import AppKit

/// `TopDock --diagnostic` : affiche ce que Top Dock lit de macOS (autorisations, bureaux, fenêtres),
/// et les pastilles de Top Dock s'il est en marche, puis quitte. Sert à vérifier les accès au système
/// sans interface.
@MainActor
enum Diagnostic {
    static var demande: Bool {
        CommandLine.arguments.contains("--diagnostic")
    }

    static func executer() {
        let espaces = EspacesSkyLight()
        let fenetres = FenetresCGWindowList()
        print("Accessibilité : \(AccessibiliteAX().autorise)")
        print("Enregistrement de l'écran : \(AutorisationsSysteme().accordee(.enregistrementEcran))")
        print("API SkyLight : \(EspacesSkyLight.apiDisponibles ? "disponibles" : "ABSENTES (aucun bureau lu)")")
        for ecran in EcransAppKit().ecrans {
            print("Écran \(ecran.identifiant) : \(ecran.cadre), barre de menus \(ecran.hauteurBarreMenus) pt")
        }
        let bureaux = espaces.lire()
        for ecran in bureaux {
            print("Bureaux de \(ecran.identifiant) — actif \(ecran.actif), plein écran : \(ecran.actifEstPleinEcran)")
        }
        let lu = IndexFenetres.lire(bureaux: bureaux.flatMap(\.tous).map(\.id), espaces: espaces, systeme: fenetres)
        for bureau in bureaux.flatMap(\.tous) {
            let apps = (lu.parBureau[bureau.id] ?? []).filter(\.estFenetreDApp)
                .compactMap { fenetres.bundle(de: $0.pid) }
            print("  bureau [\(bureau.id)] \(bureau.genre) : \(apps.joined(separator: ", "))")
        }
        afficherPastilles()
        NSApp.terminate(nil)
    }

    // MARK: - Pastilles de l'app en marche

    /// Demande des pastilles affichées, envoyée à Top Dock en marche (l'objet est un jeton).
    nonisolated static let demandePastilles = Notification.Name("io.github.enozzz.topdock.demandePastilles")
    /// Réponse de Top Dock en marche, avec le jeton de la demande pour objet.
    nonisolated static let reponsePastilles = Notification.Name("io.github.enozzz.topdock.reponsePastilles")
    /// Clé de la réponse : les lignes à afficher (voir `BarresController.lignesDiagnostic`).
    nonisolated static let clePastilles = "pastilles"

    /// Préférence qui ouvre l'écoute des demandes de `--diagnostic` et des outils externes (coupée
    /// par défaut). N'importe quel processus de la session peut envoyer ces demandes : une copie
    /// publiée n'y répond donc pas, sauf build Debug ou préférence posée à la main.
    nonisolated static let cleEcoute = "diagnosticDistribue"

    nonisolated static func ecouteAutorisee(_ defaults: UserDefaults = .standard) -> Bool {
        #if DEBUG
            true
        #else
            defaults.bool(forKey: cleEcoute)
        #endif
    }

    /// Argument de lancement qui active la mesure de l'apparition du « + » (`MesureApparitionPlus`).
    nonisolated static let optionMesurePlus = "--mesurer-plus"
    /// Mode performance dès ce lancement, pour une mesure.
    nonisolated static let optionModePerformance = "--mode-performance"
    /// Active (objet « oui ») ou coupe (tout autre objet) la mesure de l'apparition du « + » de Top Dock
    /// en marche. Elle ne fait que relever des cadres : aucun effet sur la barre.
    nonisolated static let mesurerPlus = Notification.Name("io.github.enozzz.topdock.mesurerPlus")

    /// Dans Top Dock en marche : `activer(vrai | faux)` à chaque notification `mesurerPlus` (le centre
    /// distribué ; un centre local dans les tests).
    static func ecouterMesurePlus(
        _ centre: NotificationCenter?,
        _ activer: @escaping @MainActor @Sendable (Bool) -> Void
    ) -> NSObjectProtocol? {
        centre?.addObserver(forName: mesurerPlus, object: nil, queue: .main) { notification in
            let oui = activeMesurePlus(notification.object)
            MainActor.assumeIsolated { activer(oui) }
        }
    }

    /// Seul l'objet « oui » active la mesure ; tout autre objet (ou aucun) la coupe.
    nonisolated static func activeMesurePlus(_ objet: Any?) -> Bool {
        objet as? String == "oui"
    }

    /// Écart minimal entre deux réponses : n'importe quel processus peut envoyer la demande.
    nonisolated static let ecartReponses: TimeInterval = 0.5

    /// Dans Top Dock en marche : répond aux demandes avec les lignes de `pastilles`, au plus une fois
    /// par `ecartReponses` (les demandes rapprochées sont regroupées, voir `RegroupementDemandes`).
    static func repondre(
        _ centre: DistributedNotificationCenter?,
        _ pastilles: @escaping @MainActor @Sendable () -> [String]
    ) -> NSObjectProtocol? {
        guard let centre else { return nil }
        let regroupement = RegroupementDemandes(ecart: ecartReponses) { jetons in
            let lignes = pastilles()
            for jeton in jetons {
                centre.postNotificationName(
                    reponsePastilles,
                    object: jeton,
                    userInfo: [clePastilles: lignes],
                    deliverImmediately: true
                )
            }
        }
        return centre.addObserver(forName: demandePastilles, object: nil, queue: .main) { notification in
            let jeton = notification.object as? String
            MainActor.assumeIsolated { regroupement.demander(jeton) }
        }
    }

    /// Une ligne par pastille des barres de Top Dock en marche (cadre de sa zone sensible, en
    /// coordonnées du haut), puis l'état de l'interception des clics et
    /// la fenêtre vue sous la souris au dernier appui sur une pastille.
    private static func afficherPastilles() {
        guard let lignes = lirePastilles(attente: 3) else {
            print("Pastilles : pas de réponse de Top Dock (pas lancé, ou Release sans diagnosticDistribue ?)")
            return
        }
        if !lignes.contains(where: { $0.hasPrefix("Pastille ") }) {
            print("Pastilles : aucune barre affichée")
        }
        for ligne in lignes {
            print(ligne)
        }
    }

    /// Lignes de Top Dock en marche, `nil` sans réponse avant `attente` secondes.
    private static func lirePastilles(attente: TimeInterval) -> [String]? {
        let centre = DistributedNotificationCenter.default()
        let jeton = UUID().uuidString
        let reponse = Reponse()
        let observateur = centre.addObserver(forName: reponsePastilles, object: nil, queue: .main) { notification in
            guard notification.object as? String == jeton else { return }
            let lignes = notification.userInfo?[clePastilles] as? [String] ?? []
            MainActor.assumeIsolated { reponse.lignes = lignes }
        }
        defer { centre.removeObserver(observateur) }
        centre.postNotificationName(demandePastilles, object: jeton, userInfo: nil, deliverImmediately: true)
        let limite = Date().addingTimeInterval(attente)
        while reponse.lignes == nil, Date() < limite {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
        return reponse.lignes
    }

    @MainActor
    private final class Reponse {
        var lignes: [String]?
    }
}

/// Demandes du diagnostic : au plus une réponse par `ecart`. Une demande rapprochée n'est pas ignorée
/// (un outil externe peut enchaîner les diagnostics) : elle attend la fin de la fenêtre, et
/// toutes les demandes en attente reçoivent alors une seule réponse.
@MainActor
final class RegroupementDemandes {
    /// Jetons gardés au plus pendant une fenêtre (une rafale de demandes ne fait pas grossir la file).
    static let maxEnAttente = 8

    private let ecart: TimeInterval
    private let horloge: () -> Date
    private let repondre: ([String?]) -> Void
    private var derniere: Date?
    private var enAttente: [String?] = []
    private var tache: Task<Void, Never>?

    init(ecart: TimeInterval, horloge: @escaping () -> Date = Date.init, repondre: @escaping ([String?]) -> Void) {
        self.ecart = ecart
        self.horloge = horloge
        self.repondre = repondre
    }

    /// Une réponse est attendue à la fin de la fenêtre (pour les tests).
    var reponsePrevue: Bool {
        tache != nil
    }

    func demander(_ jeton: String?) {
        let maintenant = horloge()
        guard let derniere, maintenant.timeIntervalSince(derniere) < ecart else {
            derniere = maintenant
            repondre([jeton])
            return
        }
        if enAttente.count < Self.maxEnAttente {
            enAttente.append(jeton)
        }
        guard tache == nil else { return }
        let reste = ecart - maintenant.timeIntervalSince(derniere)
        tache = Task { [weak self] in
            try? await Task.sleep(for: .seconds(reste))
            guard !Task.isCancelled else { return }
            self?.finDeFenetre()
        }
    }

    /// Fin de la fenêtre : une seule réponse pour toutes les demandes en attente.
    func finDeFenetre() {
        tache?.cancel()
        tache = nil
        guard !enAttente.isEmpty else { return }
        let jetons = enAttente
        enAttente = []
        derniere = horloge()
        repondre(jetons)
    }
}
