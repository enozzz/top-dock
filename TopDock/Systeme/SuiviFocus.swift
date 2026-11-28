import AppKit
import ApplicationServices

/// Fenêtre qui a le focus (celle de l'app au premier plan), pour le repère « Fenêtre au premier plan ».
@MainActor
protocol SuiviFocus: AnyObject {
    /// Numéro de la fenêtre qui a le focus, `nil` s'il n'y en a pas (ou pas encore lue).
    var fenetre: CGWindowID? { get }
    /// Appelé sur le fil principal quand `fenetre` change.
    var changement: (@MainActor () -> Void)? { get set }
    func demarrer()
    func arreter()
}

/// Relu par l'accessibilité hors du fil principal, à chaque activation d'app et à chaque changement de
/// fenêtre focalisée ou principale de l'app au premier plan (AXObserver) : aucune minuterie, rien ne
/// tourne au repos. Une seule lecture à la fois ; une demande arrivée pendant ce temps en relance une
/// seule après elle.
@MainActor
final class SuiviFocusAX: SuiviFocus {
    private(set) var fenetre: CGWindowID?
    var changement: (@MainActor () -> Void)?

    private let observation = ObservationAX(notifications: [
        kAXFocusedWindowChangedNotification,
        kAXMainWindowChangedNotification,
    ])
    private let file = FileActionsAX(etiquette: "io.github.enozzz.topdock.focus")
    private var activation: NSObjectProtocol?
    private var enCours = false
    private var aRelire = false

    func demarrer() {
        guard activation == nil else { return }
        activation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.suivreAppDevant() }
        }
        suivreAppDevant()
    }

    func arreter() {
        activation.map { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        activation = nil
        observation.suivre(nil) {}
        fenetre = nil
    }

    private func suivreAppDevant() {
        observation.suivre(NSWorkspace.shared.frontmostApplication?.processIdentifier) { [weak self] in
            self?.relire()
        }
        relire()
    }

    private func relire() {
        guard !enCours else {
            aRelire = true
            return
        }
        enCours = true
        file.ajouter { [weak self] in
            let lue = OperationsAX.fenetreAvecFocus()?.id
            Task { @MainActor in self?.lue(lue) }
        }
    }

    private func lue(_ lue: CGWindowID?) {
        enCours = false
        if aRelire {
            aRelire = false
            relire()
        }
        guard activation != nil, lue != fenetre else { return }
        fenetre = lue
        changement?()
    }
}
