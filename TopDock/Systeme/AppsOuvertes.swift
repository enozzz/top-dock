import AppKit

/// Une app lancée (régulière : celles du Dock).
struct AppOuverte: Equatable, Sendable {
    let bundle: String
    let pid: pid_t
}

/// Apps lancées, pour l'étagère des apps sans fenêtre, suivies par les notifications de NSWorkspace
/// (lancement, fin) : aucune minuterie, rien ne tourne au repos.
@MainActor
protocol AppsOuvertes: AnyObject {
    /// Dans l'ordre de leur lancement ; ni Top Dock, ni une app sans identifiant de bundle.
    var apps: [AppOuverte] { get }
    /// Appelé sur le fil principal quand une app est lancée ou quittée.
    var changement: (@MainActor () -> Void)? { get set }
    func demarrer()
    func arreter()
    /// Ouvre l'app (lancée ou non) et la met au premier plan ; rien de plus (pas de ⌘N à l'aveugle).
    func ouvrir(_ bundle: String)
    /// Comme un clic dans le Dock : lance l'app, ou la rouvre, ce qui lui fait montrer une fenêtre si elle
    /// n'en a aucune (`activate()` ne le ferait pas).
    func rouvrir(_ bundle: String)
    /// Processus de l'app, si elle tourne.
    func pid(de bundle: String) -> pid_t?
}

@MainActor
final class AppsOuvertesNSWorkspace: AppsOuvertes {
    private(set) var apps: [AppOuverte] = []
    var changement: (@MainActor () -> Void)?
    private var observateurs: [NSObjectProtocol] = []

    func demarrer() {
        guard observateurs.isEmpty else { return }
        let centre = NSWorkspace.shared.notificationCenter
        for nom in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observateurs.append(centre.addObserver(forName: nom, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.relire(annoncer: true) }
            })
        }
        relire(annoncer: false)
    }

    func arreter() {
        observateurs.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observateurs = []
        apps = []
    }

    func ouvrir(_ bundle: String) {
        if let lancee = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first {
            lancee.activate()
            return
        }
        guard let adresse = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return }
        NSWorkspace.shared.openApplication(at: adresse, configuration: NSWorkspace.OpenConfiguration())
    }

    func rouvrir(_ bundle: String) {
        guard let adresse = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else {
            // Paquet déplacé pendant qu'elle tourne : au moins mise au premier plan.
            NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first?.activate()
            return
        }
        NSWorkspace.shared.openApplication(at: adresse, configuration: NSWorkspace.OpenConfiguration())
    }

    func pid(de bundle: String) -> pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first?.processIdentifier
    }

    private func relire(annoncer: Bool) {
        let moi = ProcessInfo.processInfo.processIdentifier
        let lues = NSWorkspace.shared.runningApplications.compactMap { app -> AppOuverte? in
            guard app.activationPolicy == .regular, app.processIdentifier != moi, let bundle = app.bundleIdentifier
            else {
                return nil
            }
            return AppOuverte(bundle: bundle, pid: app.processIdentifier)
        }
        guard lues != apps else { return }
        apps = lues
        if annoncer {
            changement?()
        }
    }
}

/// Apps du Dock (« Importer les apps du Dock ») : identifiants de bundle des apps gardées, lus dans les
/// réglages du Dock (`persistent-apps`), sans rien y changer.
enum AppsDuDock {
    static func lire() -> [String] {
        let dock = UserDefaults(suiteName: "com.apple.dock")
        let tuiles = dock?.array(forKey: "persistent-apps") as? [[String: Any]] ?? []
        return extraire(tuiles)
    }

    /// Pur : le `bundle-identifier` de chaque tuile, dans l'ordre.
    static func extraire(_ tuiles: [[String: Any]]) -> [String] {
        tuiles.compactMap { ($0["tile-data"] as? [String: Any])?["bundle-identifier"] as? String }
    }
}
