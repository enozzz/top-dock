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

    /// Ajout d'une notification et attente avant une reprise (remplacés dans les tests).
    private let ajouter: (AXObserver, AXUIElement, CFString, UnsafeMutableRawPointer) -> AXError
    private let attendre: @MainActor (Duration) async throws -> Void

    init(
        notifications: [String] = ObservationAX.notificationsMenus,
        ajouter: @escaping (AXObserver, AXUIElement, CFString, UnsafeMutableRawPointer) -> AXError = {
            AXObserverAddNotification($0, $1, $2, $3)
        },
        attendre: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.notifications = notifications
        self.ajouter = ajouter
        self.attendre = attendre
    }

    private var observateur: AXObserver?
    private var element: AXUIElement?
    private var pid: pid_t?
    /// Relais gardé en vie tant que l'observateur l'est (son adresse est passée à l'observateur).
    private var relais: Relais?
    /// Nouvelles tentatives pour une app qui démarre ou qui ne répond pas (`reprises`).
    private var nouvelleTentative: Task<Void, Never>?
    private var pidVoulu: pid_t?

    /// Délai court sur l'élément de l'app : une app figée ne bloque pas le fil principal.
    static let delai: Float = 0.05
    /// Attentes avant chaque nouvelle tentative, puis plus rien jusqu'à la prochaine app suivie.
    static let reprises: [Duration] = [.seconds(1), .seconds(3), .seconds(10)]

    func suivre(_ pid: pid_t?, changement: @escaping @MainActor () -> Void) {
        guard pid != self.pid || observateur == nil else {
            relais?.changement = changement
            return
        }
        oublier()
        pidVoulu = pid
        guard let pid, pid != ProcessInfo.processInfo.processIdentifier else { return }
        if !installer(pid, partielle: false, changement: changement) {
            nouvelleTentative = Task { [weak self, attendre] in
                for attente in Self.reprises {
                    try? await attendre(attente)
                    guard let self, !Task.isCancelled, pidVoulu == pid, observateur == nil else { return }
                    guard installer(pid, partielle: true, changement: changement) else { continue }
                    nouvelleTentative = nil
                    // Rien n'était suivi en attendant : ce qui a changé entre-temps est relu.
                    changement()
                    return
                }
                self?.nouvelleTentative = nil
            }
        }
    }

    /// Ajoute (ou retire) chaque notification, et s'arrête à la première demande restée sans réponse :
    /// chacune retient le fil principal pendant `delai`, et les suivantes attendraient autant.
    /// `reussies` : demandes acceptées ; `complet` : l'app a répondu à toutes.
    static func demander(
        _ notifications: [String],
        par demande: (CFString) -> AXError
    ) -> (reussies: Int, complet: Bool) {
        var reussies = 0
        for notification in notifications {
            switch demande(notification as CFString) {
            case .success: reussies += 1
            case .cannotComplete: return (reussies, false)
            default: break
            }
        }
        return (reussies, true)
    }

    /// Vrai si au moins une notification a pu être suivie ; `partielle` : même si l'app a cessé de
    /// répondre en route (sinon une nouvelle tentative les demandera toutes).
    private func installer(
        _ pid: pid_t,
        partielle: Bool,
        changement: @escaping @MainActor () -> Void
    ) -> Bool {
        var cree: AXObserver?
        guard AXObserverCreate(pid, Self.rappel, &cree) == .success, let cree else { return false }
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, Self.delai)
        let relais = Relais(changement: changement)
        let refcon = Unmanaged.passUnretained(relais).toOpaque()
        let ajout = Self.demander(notifications) { ajouter(cree, element, $0, refcon) }
        guard ajout.reussies > 0, ajout.complet || partielle else { return false }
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
            _ = Self.demander(notifications) { AXObserverRemoveNotification(observateur, element, $0) }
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
