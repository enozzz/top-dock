import AppKit

/// Point d'entrée de Top Dock : une app de barre de menus sans icône dans le Dock (`LSUIElement`).
@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var coordinateur: Coordinateur?

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) {
            app.run()
        }
    }

    func applicationDidFinishLaunching(_: Notification) {
        // Hôte des tests unitaires : l'app ne démarre pas ses barres ni ses services.
        guard !InstanceUnique.estHoteDeTest else { return }
        AccessibiliteAX.limiterLesDelais()
        if EssaiBascule.demande {
            EssaiBascule.executer()
            return
        }
        if EssaiBureaux.demande {
            EssaiBureaux.executer()
            return
        }
        if Diagnostic.demande {
            Diagnostic.executer()
            return
        }
        // Lancement normal : une seule instance (deux interceptions des clics avaleraient tout deux fois).
        if InstanceUnique.autreInstanceEnMarche() {
            NSApp.terminate(nil)
            return
        }
        // `--demander-accessibilite` : affiche tout de suite la demande de macOS (installation, support).
        if CommandLine.arguments.contains("--demander-accessibilite") {
            AutorisationsSysteme().demander(.accessibilite)
        }
        let coordinateur = Coordinateur()
        coordinateur.demarrer()
        self.coordinateur = coordinateur
    }

    func applicationWillTerminate(_: Notification) {
        coordinateur?.arreter()
    }
}
