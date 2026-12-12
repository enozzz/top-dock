import AppKit
import SkyLightPrive

/// Transitions annoncées par le serveur de fenêtres (notification 1508 de SkyLight, relevée sur macOS 27.2) :
/// ouverture et fermeture de Mission Control et d'App Exposé, changement de bureau. Elle arrive au tout début
/// de l'ouverture de Mission Control, quelques millisecondes avant son arbre d'accessibilité, quand la fenêtre
/// témoin n'est cachée qu'à la fin de l'animation. Rien n'est relu au repos : macOS appelle le rappel.
@MainActor
final class TransitionsSkyLight: SignauxMissionControl {
    /// Type de la notification (privé, à revérifier à chaque version de macOS).
    nonisolated static let typeTransition: UInt32 = 1508

    /// Reçoit le rappel de SkyLight, qui la retrouve par son adresse. L'inscription la retient (rendue par
    /// `arreter`), et chaque rappel aussi jusqu'à son arrivée sur le fil principal : jamais d'adresse pendante,
    /// même si ce service disparaissait sans `arreter`.
    private final class Boite {
        var signal: (@MainActor (SignalMC) -> Void)?
    }

    private let boite = Boite()
    /// Retenue de la boîte par l'inscription, et contexte passé à SkyLight.
    private var inscription: Unmanaged<Boite>?

    var enPlace: Bool {
        inscription != nil
    }

    func demarrer(_ signal: @escaping @MainActor (SignalMC) -> Void) {
        boite.signal = signal
        guard inscription == nil, SLSNotificationsConnexionDisponibles() else { return }
        let retenue = Unmanaged.passRetained(boite)
        guard SLSRegisterConnectionNotifyProc(
            SLSMainConnectionID(), Self.rappel, Self.typeTransition, retenue.toOpaque()
        ) == .success else {
            retenue.release()
            return
        }
        inscription = retenue
    }

    func arreter() {
        boite.signal = nil
        guard let retenue = inscription else { return }
        _ = SLSRemoveConnectionNotifyProc(SLSMainConnectionID(), Self.rappel, Self.typeTransition, retenue.toOpaque())
        inscription = nil
        retenue.release()
    }

    private static let rappel: SLSRappelNotification = { _, _, _, contexte in
        guard let contexte else { return }
        // Retenue pour le trajet jusqu'au fil principal (seule l'adresse passe d'un fil à l'autre).
        let adresse = Int(bitPattern: Unmanaged<Boite>.fromOpaque(contexte).retain().toOpaque())
        if Thread.isMainThread {
            MainActor.assumeIsolated { transmettre(adresse) }
        } else {
            DispatchQueue.main.async { MainActor.assumeIsolated { transmettre(adresse) } }
        }
    }

    private static func transmettre(_ adresse: Int) {
        guard let pointeur = UnsafeMutableRawPointer(bitPattern: adresse) else { return }
        Unmanaged<Boite>.fromOpaque(pointeur).takeRetainedValue().signal?(.transition)
    }
}
