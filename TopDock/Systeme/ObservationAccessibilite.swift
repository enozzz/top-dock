import AppKit
import ApplicationServices

/// Suit l'app au premier plan par l'accessibilité : ses menus peuvent changer, ou passer sur l'autre
/// écran, sans qu'elle change (autre fenêtre active, fenêtre déplacée d'un écran à l'autre, fenêtre
/// ouverte ou réduite). Chaque notification relance la mesure des menus, au lieu d'attendre le filet.
///
/// Les icônes de droite ne sont pas suivies ainsi : leurs apps (horloge, Stats…) envoient des
/// notifications de titre ou de valeur chaque seconde, sans rien dire de leur position (essai sur
/// macOS 27). Leur changement de largeur est vu par l'icône de Top Dock, qui bouge avec elles.
@MainActor
protocol ObservationAccessibilite: AnyObject {
    /// Suit l'app `pid` (en remplacement de la précédente ; `nil` : plus rien) et appelle
    /// `changement` à chaque notification.
    func suivre(_ pid: pid_t?, changement: @escaping @MainActor () -> Void)
}

/// Observateur d'accessibilité (AXObserver) sur l'élément de l'app, dans la boucle du fil principal.
@MainActor
final class ObservationAX: ObservationAccessibilite {
    /// Notifications suivies : celles qui accompagnent un changement de menus ou de l'écran des menus.
    /// Pas de notification de titre, de valeur ou d'élément détruit : certaines apps en envoient sans cesse.
    static let notificationsMenus = [
        kAXFocusedWindowChangedNotification,
        kAXMainWindowChangedNotification,
        kAXWindowMovedNotification,
        kAXWindowCreatedNotification,
        kAXWindowMiniaturizedNotification,
        kAXWindowDeminiaturizedNotification,
    ]

    /// Notifications suivies par cet observateur (`notificationsMenus` par défaut).
    private let notifications: [String]

    init(notifications: [String] = ObservationAX.notificationsMenus) {
        self.notifications = notifications
    }

    private var observateur: AXObserver?
    private var element: AXUIElement?
    private var pid: pid_t?
    /// Relais gardé en vie tant que l'observateur l'est (son adresse est passée à l'observateur).
    private var relais: Relais?
    /// Nouvelle tentative, une seconde plus tard, pour une app qui démarre (rien n'a pu être ajouté).
    private var nouvelleTentative: Task<Void, Never>?
    private var pidVoulu: pid_t?

    /// Délai court sur l'élément de l'app : une app figée ne bloque pas le fil principal.
    static let delai: Float = 0.05

    func suivre(_ pid: pid_t?, changement: @escaping @MainActor () -> Void) {
        guard pid != self.pid || observateur == nil else {
            relais?.changement = changement
            return
        }
        oublier()
        pidVoulu = pid
        guard let pid, pid != ProcessInfo.processInfo.processIdentifier else { return }
        if !installer(pid, changement: changement) {
            nouvelleTentative = Task { [weak self] in
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled, pidVoulu == pid, observateur == nil else { return }
                nouvelleTentative = nil
                _ = installer(pid, changement: changement)
            }
        }
    }

    /// Vrai si au moins une notification a pu être suivie.
    private func installer(_ pid: pid_t, changement: @escaping @MainActor () -> Void) -> Bool {
        var cree: AXObserver?
        guard AXObserverCreate(pid, Self.rappel, &cree) == .success, let cree else { return false }
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, Self.delai)
        let relais = Relais(changement: changement)
        let refcon = Unmanaged.passUnretained(relais).toOpaque()
        var une = false
        for notification in notifications {
            une = AXObserverAddNotification(cree, element, notification as CFString, refcon) == .success || une
        }
        guard une else { return false }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(cree), .defaultMode)
        observateur = cree
        self.element = element
        self.pid = pid
        self.relais = relais
        return true
    }

    private func oublier() {
        nouvelleTentative?.cancel()
        nouvelleTentative = nil
        if let observateur, let element {
            for notification in notifications {
                AXObserverRemoveNotification(observateur, element, notification as CFString)
            }
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observateur), .defaultMode)
        }
        observateur = nil
        element = nil
        pid = nil
        relais = nil
    }

    /// Appelé dans la boucle du fil principal (la source y est ajoutée).
    private static let rappel: AXObserverCallback = { _, _, _, refcon in
        guard let refcon else { return }
        let relais = Unmanaged<Relais>.fromOpaque(refcon).takeUnretainedValue()
        MainActor.assumeIsolated { relais.changement() }
    }

    @MainActor
    private final class Relais {
        var changement: @MainActor () -> Void

        init(changement: @escaping @MainActor () -> Void) {
            self.changement = changement
        }
    }
}
