import AppKit

/// Mouvements de la souris, pour le focus entre écrans : position en coordonnées globales (origine en
/// haut à gauche de l'écran principal) et boutons enfoncés. Rien n'est appelé tant que la souris ne bouge
/// pas (aucune minuterie, aucun relevé au repos).
@MainActor
protocol SourisMouvements: AnyObject {
    func demarrer(_ deplacee: @escaping @MainActor (CGPoint) -> Void)
    func arreter()
    var boutonsEnfonces: Bool { get }
}

/// Module « Focus entre écrans » : quand la souris passe sur un autre écran, la fenêtre la plus en avant
/// de cet écran reçoit le focus. Rien ne change tant que la souris reste sur le même écran (survoler une
/// fenêtre en arrière-plan ne prend pas le focus), ni pendant qu'un bouton est enfoncé (fenêtre traînée,
/// sélection) ; une fenêtre réduite n'est jamais rouverte. Après un changement d'écrans ou un réveil, une
/// pause de 2 s laisse les écrans se stabiliser.
///
/// Les fenêtres de Top Dock listées par `mesFenetres` (Préférences, Autorisations) comptent comme les
/// autres : écartées, la fenêtre d'une autre app derrière elles recevait le focus et passait devant.
/// `ActionsFenetres` les ramène par AppKit ; ses panneaux restent écartés (`recoitLeFocus`).
///
/// Plutôt que de relever la souris 120 fois par seconde, seuls les mouvements réveillent le module, et la comparaison
/// aux cadres
/// des écrans gardés en mémoire est faite sur place. Logique testable : tout ce qui touche macOS est
/// passé à l'initialisation.
@MainActor
final class FocusEntreEcrans {
    struct Dependances {
        var souris: SourisMouvements
        /// Cadres des écrans (coordonnées globales, origine en haut à gauche).
        var ecrans: () -> [CGRect]
        /// Fenêtres affichées, de la plus en avant à la plus en arrière.
        var fenetres: () -> [DescriptionFenetre]
        var bundle: (pid_t) -> String?
        var focaliser: (Fenetre) -> Void
        /// Clavier parti sur un autre Mac (Contrôle universel) : aucun focus n'est donné, l'app choisie
        /// passerait devant alors que les touches iraient toujours là-bas (seul un vrai clic ramène le
        /// clavier).
        var clavierAilleurs: () -> Bool = { false }
        var monPid: pid_t
        /// Fenêtres de Top Dock qui peuvent recevoir le focus.
        var mesFenetres: () -> Set<CGWindowID>
        /// Notifications d'un changement d'écrans ou d'un réveil (pause de stabilisation), écoutées
        /// seulement pendant que le module est actif.
        var stabilisations: [(NotificationCenter, Notification.Name)] = []
        /// Journal d'activité : le focus donné et l'ordre des fenêtres autour de lui.
        var noter: (String) -> Void = { _ in }
        var horloge: () -> Date = Date.init
        /// Exécute après un délai (le focus attendu, la fin d'une pause).
        var apres: (TimeInterval, @escaping @MainActor () -> Void) -> Void = { delai, action in
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(Int(delai * 1000)))
                action()
            }
        }
    }

    static let pauseStabilisation: TimeInterval = 2
    /// Après le focus, l'ordre des fenêtres est relu pour le rapport : une autre fenêtre remontée se voit.
    static let delaiRelectureOrdre: TimeInterval = 0.4
    /// Fenêtres notées au journal, de la plus en avant à la plus en arrière.
    nonisolated static let fenetresNotees = 8
    /// Part d'une fenêtre sous la souris qui doit être sur l'écran d'arrivée pour compter : un simple
    /// débord d'une fenêtre de l'écran quitté, sous la souris juste après le bord, ne compte pas.
    nonisolated static let partMinimaleSurEcran: CGFloat = 0.25

    private let dependances: Dependances
    private var cadres: [CGRect] = []
    private var dernierEcran: Int?
    private var dernierPoint: CGPoint = .zero
    private var pauseJusqua: Date = .distantPast
    private var attente = 0
    private var observateurs: [(NotificationCenter, NSObjectProtocol)] = []
    private(set) var actif = false
    /// Délai entre l'arrivée sur l'écran et le focus (réglage).
    var delai: TimeInterval = 0
    /// Dernier focus donné (pour `--diagnostic`).
    private(set) var dernierFocus: CGWindowID?

    init(_ dependances: Dependances) {
        self.dependances = dependances
    }

    func activer(_ actif: Bool) {
        guard actif != self.actif else { return }
        self.actif = actif
        if actif {
            cadres = dependances.ecrans()
            dernierEcran = nil
            dependances.souris.demarrer { [weak self] point in self?.deplacee(point) }
            observateurs = dependances.stabilisations.map { centre, nom in
                (centre, centre.addObserver(forName: nom, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.stabiliser() }
                })
            }
        } else {
            dependances.souris.arreter()
            observateurs.forEach { $0.0.removeObserver($0.1) }
            observateurs.removeAll()
            attente += 1
        }
    }

    /// Écrans changés ou réveil : cadres relus, et pause le temps que tout se stabilise.
    func stabiliser() {
        guard actif else { return }
        pauseJusqua = dependances.horloge().addingTimeInterval(Self.pauseStabilisation)
        dernierEcran = nil
        attente += 1
        dependances.apres(Self.pauseStabilisation) { [weak self] in
            self?.cadres = self?.dependances.ecrans() ?? []
        }
    }

    func deplacee(_ point: CGPoint) {
        dernierPoint = point
        guard actif, dependances.horloge() >= pauseJusqua,
              let ecran = cadres.firstIndex(where: { $0.contains(point) }) else { return }
        // Bouton enfoncé : on suit l'écran sans toucher au focus (la fenêtre traînée reste devant).
        guard !dependances.souris.boutonsEnfonces, let precedent = dernierEcran else {
            dernierEcran = ecran
            return
        }
        guard ecran != precedent else { return }
        dernierEcran = ecran
        attente += 1
        let jeton = attente
        let cadre = cadres[ecran]
        let donner: @MainActor () -> Void = { [weak self] in
            guard let self, actif, jeton == attente, !dependances.souris.boutonsEnfonces,
                  !dependances.clavierAilleurs() else { return }
            focaliserDevant(sur: cadre, souris: dernierPoint)
        }
        if delai > 0 {
            dependances.apres(delai, donner)
        } else {
            donner()
        }
    }

    private func focaliserDevant(sur cadre: CGRect, souris: CGPoint) {
        let miennes = dependances.mesFenetres()
        let candidates = dependances.fenetres().filter {
            $0.recoitLeFocus(monPid: dependances.monPid, miennes: miennes)
        }
        guard let devant = Self.fenetreDevant(candidates, sur: cadre, souris: souris) else { return }
        dernierFocus = devant.id
        let bundle = dependances.bundle(devant.pid) ?? ""
        let cible = "fenêtre \(devant.id) de \(bundle)"
        dependances.noter("focus entre écrans : \(cible), avant \(Self.ordre(candidates))")
        dependances.focaliser(Fenetre(id: devant.id, pid: devant.pid, bundle: bundle))
        let tour = attente
        dependances.apres(Self.delaiRelectureOrdre) { [weak self] in
            // Passage suivant ou module coupé : seule la dernière relecture coûte une liste des fenêtres.
            guard let self, actif, tour == attente else { return }
            let relues = dependances.fenetres()
                .filter { $0.recoitLeFocus(monPid: dependances.monPid, miennes: miennes) }
            dependances.noter("focus entre écrans : \(cible), après \(Self.ordre(relues))")
        }
    }

    /// Les fenêtres les plus en avant, pour le journal : numéro et processus.
    nonisolated static func ordre(_ fenetres: [DescriptionFenetre]) -> String {
        fenetres.prefix(fenetresNotees).map { "\($0.id)/\($0.pid)" }.joined(separator: " ")
    }

    /// La fenêtre d'app la plus en avant dont le centre est sur l'écran `cadre`, ou qui est sous la souris
    /// et bien présente sur cet écran : une fenêtre traînée à cheval sur deux écrans, son centre encore sur
    /// l'autre, reste devant au relâchement (les mouvements ne sont pas lus pendant un glissement, le
    /// changement d'écran n'est vu qu'après). Pur.
    nonisolated static func fenetreDevant(
        _ fenetres: [DescriptionFenetre],
        sur cadre: CGRect,
        souris: CGPoint
    ) -> DescriptionFenetre? {
        fenetres.first { fenetre in
            fenetre.estFenetreDApp
                && (cadre.contains(CGPoint(x: fenetre.cadre.midX, y: fenetre.cadre.midY))
                    || (fenetre.cadre.contains(souris) && presente(fenetre.cadre, sur: cadre)))
        }
    }

    private nonisolated static func presente(_ fenetre: CGRect, sur ecran: CGRect) -> Bool {
        let commun = fenetre.intersection(ecran)
        return commun.width * commun.height >= partMinimaleSurEcran * fenetre.width * fenetre.height
    }

    /// Ligne de `--diagnostic`.
    func ligne() -> String {
        guard actif else { return "Focus entre écrans : coupé" }
        let focus = dernierFocus.map { "dernier focus fenêtre \($0)" } ?? "aucun focus donné"
        return "Focus entre écrans : actif, \(cadres.count) écrans, \(focus)"
    }
}

/// Mouvements de la souris lus par deux moniteurs d'AppKit (hors de l'app et dans l'app). `local` faux : hors de
/// l'app seulement (ailleurs, ses fenêtres reçoivent déjà la souris).
@MainActor
final class SourisAppKit: SourisMouvements {
    private var moniteurs: [Any] = []
    private let aussiDansLApp: Bool

    init(local: Bool = true) {
        aussiDansLApp = local
    }

    func demarrer(_ deplacee: @escaping @MainActor (CGPoint) -> Void) {
        arreter()
        let types: NSEvent.EventTypeMask = [.mouseMoved]
        let lire = { (evenement: NSEvent) in
            // Coordonnées globales en haut à gauche, comme CGWindowList et CGDisplayBounds.
            guard let point = evenement.cgEvent?.location else { return }
            MainActor.assumeIsolated { deplacee(point) }
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: types, handler: lire) {
            moniteurs.append(global)
        }
        if aussiDansLApp, let local = NSEvent.addLocalMonitorForEvents(matching: types, handler: { evenement in
            lire(evenement)
            return evenement
        }) {
            moniteurs.append(local)
        }
    }

    /// Pose la souris à `point` (coordonnées du haut), sans la figer le quart de seconde que macOS impose.
    static func remettre(_ point: CGPoint) {
        CGWarpMouseCursorPosition(point)
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    func arreter() {
        moniteurs.forEach(NSEvent.removeMonitor)
        moniteurs.removeAll()
    }

    var boutonsEnfonces: Bool {
        NSEvent.pressedMouseButtons != 0
    }
}
