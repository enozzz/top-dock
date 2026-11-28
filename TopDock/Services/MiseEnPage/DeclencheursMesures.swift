import AppKit

/// Relance les mesures quand quelque chose change, au lieu d'attendre le filet périodique :
/// - l'activation d'une app, une notification d'accessibilité de l'app au premier plan (autre fenêtre
///   active, fenêtre déplacée d'un écran à l'autre, ouverte ou réduite) ou une fenêtre changée font
///   remesurer les menus, une fois le calme revenu (une seule tâche pour tous ces chemins) ;
/// - un mouvement de l'icône de Top Dock (une icône à sa droite a changé de largeur : Stats,
///   l'horloge) fait prendre la borne des icônes, sans rien sonder ; la sonde complète n'est relancée
///   que si l'icône a bougé de plus de 4 pt, et au plus une fois toutes les 3 s ;
/// - le lancement ou la fin d'une app (son icône, à gauche de celle de Top Dock, ne la fait pas
///   bouger) fait sonder les icônes.
///
/// Une mesure écartée parce que Mission Control ou App Exposé est affiché est refaite 0,5 s plus tard,
/// six fois de suite au plus (3 s) : une mesure lancée pendant l'animation de fermeture (bureau changé,
/// app activée) n'attend pas le filet de 5 s.
///
/// Pendant un survol, rien n'est mesuré : la mesure est remise à sa fin (`remettre`, puis
/// `finDeSurvol`). Aucune minuterie au repos : chaque attente est une tâche unique.
@MainActor
final class DeclencheursMesures {
    /// Calme demandé après une notification d'accessibilité.
    static let calmeMenus: Duration = .milliseconds(250)
    /// Attente après un mouvement de l'icône de Top Dock (les icônes finissent de se ranger).
    static let calmeIcones: Duration = .milliseconds(150)
    /// Attente après le lancement ou la fin d'une app (son icône apparaît un peu après).
    static let calmeApps: Duration = .seconds(1)
    /// Écart minimal entre deux sondes complètes lancées par un mouvement de l'icône de Top Dock.
    static let ecartSondes: TimeInterval = 3
    /// Mouvement de l'icône de Top Dock qui justifie une sonde complète.
    static let mouvementSignificatif: CGFloat = 4
    /// Attente avant de refaire une mesure écartée, et nombre de reprises de suite au plus.
    nonisolated static let repriseEcartee: Duration = .milliseconds(500)
    static let reprisesEcarteesMax = 6

    private let miseEnPage: ServiceMiseEnPage
    private let observation: ObservationAccessibilite?
    private let accessibilite: AccessibiliteSysteme
    /// Centre de notifications de NSWorkspace (activations et lancements d'apps).
    private let espace: NotificationCenter
    private let enSurvol: @MainActor () -> Bool
    private let remettre: @MainActor () -> Void
    private let horloge: () -> Date
    private let attendre: @Sendable (Duration) async -> Void
    private var menus: Task<Void, Never>?
    private var icones: Task<Void, Never>?
    /// Reprise d'une mesure écartée : côtés à refaire, reprises de la série en cours.
    private var reprise: Task<Void, Never>?
    private var repriseMenus = false
    private var repriseIcones = false
    private var reprises = 0
    private var enReprise = false
    private var observateurs: [(NotificationCenter, NSObjectProtocol)] = []
    /// Fenêtre de l'icône de Top Dock (relue : macOS peut la remplacer).
    private var fenetreIcone: () -> NSWindow? = { nil }
    private var fenetreSuivie: NSWindow?
    private var mouvement: NSObjectProtocol?
    /// Position de l'icône de Top Dock à la dernière sonde complète, et date de celle-ci.
    private var bordSonde: CGFloat?
    private var derniereSonde: Date = .distantPast
    /// Début de la rafale de demandes de mesure des menus en cours.
    private var debutCalmeMenus: Date?
    /// Échéance maximale d'une rafale : les menus sont mesurés au plus tard au bout de ce délai.
    static let echeanceMenus: TimeInterval = 1
    /// Mesures remises à la fin du survol en cours.
    private(set) var menusAMesurer = false
    private(set) var iconesAMesurer = false

    /// - Parameters:
    ///   - enSurvol: vrai pendant un survol (la barre étendue peut cacher les menus et les icônes).
    ///   - remettre: remet les mesures à la fin du survol.
    ///   - horloge, attendre: remplacés dans les tests.
    init(
        miseEnPage: ServiceMiseEnPage,
        observation: ObservationAccessibilite?,
        accessibilite: AccessibiliteSysteme,
        espace: NotificationCenter,
        enSurvol: @escaping @MainActor () -> Bool,
        remettre: @escaping @MainActor () -> Void,
        horloge: @escaping () -> Date = Date.init,
        attendre: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    ) {
        self.miseEnPage = miseEnPage
        self.observation = observation
        self.accessibilite = accessibilite
        self.espace = espace
        self.enSurvol = enSurvol
        self.remettre = remettre
        self.horloge = horloge
        self.attendre = attendre
    }

    /// Suit l'app au premier plan (et la suivante à chaque activation), les lancements d'apps et les
    /// mouvements de l'icône de Top Dock.
    func demarrer(fenetreIcone: @escaping () -> NSWindow?) {
        arreter()
        self.fenetreIcone = fenetreIcone
        miseEnPage.mesureEcartee = { [weak self] in self?.mesureEcartee(menus: $0, icones: $1) }
        let activation = espace.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.suivreAppDevant()
                self?.verifierFenetreIcone()
            }
        }
        observateurs.append((espace, activation))
        for nom in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            let jeton = espace.addObserver(forName: nom, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.iconesChangees(apres: Self.calmeApps) }
            }
            observateurs.append((espace, jeton))
        }
        verifierFenetreIcone()
        suivreAppDevant()
    }

    /// Réinscrit le suivi des mouvements si la fenêtre de l'icône de Top Dock a changé.
    func verifierFenetreIcone() {
        let fenetre = fenetreIcone()
        guard fenetre !== fenetreSuivie else { return }
        mouvement.map { NotificationCenter.default.removeObserver($0) }
        mouvement = nil
        fenetreSuivie = fenetre
        guard let fenetre else { return }
        mouvement = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification, object: fenetre, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.iconeDeplacee() }
        }
    }

    /// L'accessibilité suit l'app au premier plan.
    private func suivreAppDevant() {
        observation?.suivre(accessibilite.appDevant?.pid) { [weak self] in self?.menusChanges() }
    }

    /// Les menus ont pu changer : mesurés une fois le calme revenu (une seule mesure pour une rafale,
    /// quel que soit le chemin).
    func menusChanges(apres delai: Duration = calmeMenus) {
        menus?.cancel()
        // Une rafale qui ne cesse pas (fenêtre qu'on fait glisser longtemps) mesure quand même au bout
        // d'environ une seconde.
        let maintenant = horloge()
        let debut = debutCalmeMenus ?? maintenant
        debutCalmeMenus = debut
        let reste = max(0, Self.echeanceMenus - maintenant.timeIntervalSince(debut))
        let attente = min(delai, .milliseconds(Int(reste * 1000)))
        let attendre = attendre
        menus = Task { [weak self] in
            await attendre(attente)
            guard let self, !Task.isCancelled else { return }
            menus = nil
            debutCalmeMenus = nil
            if enSurvol() {
                menusAMesurer = true
                remettre()
            } else {
                miseEnPage.mesurerMenus()
            }
        }
    }

    /// L'icône de Top Dock a bougé : la borne est prise tout de suite ; la sonde complète seulement
    /// pour un vrai mouvement, au plus toutes les 3 s.
    func iconeDeplacee() {
        guard !enSurvol() else {
            iconesAMesurer = true
            remettre()
            return
        }
        miseEnPage.prendreBorneIcones()
        let bord = fenetreSuivie?.frame.minX
        guard let bord, abs(bord - (bordSonde ?? -.infinity)) > Self.mouvementSignificatif else { return }
        let ecoule = horloge().timeIntervalSince(derniereSonde)
        let reste = max(0, Self.ecartSondes - ecoule)
        iconesChangees(apres: reste > 0 ? .milliseconds(Int(reste * 1000)) : Self.calmeIcones)
    }

    /// Les icônes ont pu changer : sondées après `delai` (une seule sonde pour plusieurs demandes).
    func iconesChangees(apres delai: Duration) {
        icones?.cancel()
        let attendre = attendre
        icones = Task { [weak self] in
            await attendre(delai)
            guard let self, !Task.isCancelled else { return }
            icones = nil
            if enSurvol() {
                iconesAMesurer = true
                remettre()
            } else {
                sonderIcones()
            }
        }
    }

    private func sonderIcones() {
        derniereSonde = horloge()
        bordSonde = fenetreSuivie?.frame.minX
        miseEnPage.mesurerIcones()
    }

    /// Une mesure a été écartée (Mission Control ou App Exposé affiché) : refaite après
    /// `repriseEcartee`. Une mesure écartée hors d'une reprise commence une nouvelle série ; une série
    /// s'arrête après `reprisesEcarteesMax` reprises (le filet prend le relais).
    func mesureEcartee(menus mesurerMenus: Bool, icones mesurerIcones: Bool) {
        guard enReprise || reprise == nil else {
            // Une reprise attend déjà (filet : icônes puis menus) : elle refera aussi ce côté.
            repriseMenus = repriseMenus || mesurerMenus
            repriseIcones = repriseIcones || mesurerIcones
            return
        }
        if !enReprise {
            reprises = 0
        }
        guard reprises < Self.reprisesEcarteesMax else { return }
        reprises += 1
        repriseMenus = repriseMenus || mesurerMenus
        repriseIcones = repriseIcones || mesurerIcones
        let attendre = attendre
        reprise = Task { [weak self] in
            await attendre(Self.repriseEcartee)
            guard let self, !Task.isCancelled else { return }
            reprise = nil
            refaireLaMesureEcartee()
        }
    }

    private func refaireLaMesureEcartee() {
        let (menus, icones) = (repriseMenus, repriseIcones)
        repriseMenus = false
        repriseIcones = false
        guard !enSurvol() else {
            menusAMesurer = menusAMesurer || menus
            iconesAMesurer = iconesAMesurer || icones
            remettre()
            return
        }
        enReprise = true
        defer { enReprise = false }
        switch (menus, icones) {
        case (true, true): miseEnPage.mesurerTout()
        case (true, false): miseEnPage.mesurerMenus()
        case (false, true): miseEnPage.mesurerIcones()
        case (false, false): break
        }
    }

    /// Filet périodique (`RythmeObservation.mesures`), en dernier recours : icônes et menus. Pendant un survol, la
    /// barre étendue
    /// peut passer devant les icônes : tout est remis à sa fin.
    func filet() {
        verifierFenetreIcone()
        guard !enSurvol() else {
            menusAMesurer = true
            iconesAMesurer = true
            remettre()
            return
        }
        sonderIcones()
        miseEnPage.mesurerMenus()
    }

    /// Fin du survol (et changements calmés) : les mesures remises à plus tard sont faites.
    func finDeSurvol(menus mesurerMenus: Bool = false, icones mesurerIcones: Bool = false) {
        if iconesAMesurer || mesurerIcones {
            iconesAMesurer = false
            sonderIcones()
        }
        if menusAMesurer || mesurerMenus {
            menusAMesurer = false
            miseEnPage.mesurerMenus()
        }
    }

    /// Une mesure attend la fin d'un calme.
    var enAttente: Bool {
        menus != nil || icones != nil || reprise != nil
    }

    var nombreObservateurs: Int {
        observateurs.count + (mouvement == nil ? 0 : 1)
    }

    /// Plus rien n'est suivi ni attendu (pause, veille, fin de l'app).
    func arreter() {
        observateurs.forEach { centre, jeton in centre.removeObserver(jeton) }
        observateurs.removeAll()
        mouvement.map { NotificationCenter.default.removeObserver($0) }
        mouvement = nil
        fenetreSuivie = nil
        observation?.suivre(nil) {}
        miseEnPage.mesureEcartee = nil
        menus?.cancel()
        icones?.cancel()
        reprise?.cancel()
        menus = nil
        icones = nil
        reprise = nil
        repriseMenus = false
        repriseIcones = false
        reprises = 0
        debutCalmeMenus = nil
        menusAMesurer = false
        iconesAMesurer = false
    }
}
