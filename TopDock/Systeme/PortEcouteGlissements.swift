import CoreGraphics
import Foundation

/// Port de l'écoute des glissements : CGEventTap en écoute seule, qui ne peut rien avaler.
final class PortEcouteGlissements: PortInterception, @unchecked Sendable {
    private let fil: FilPort

    /// Écoute seule : un relâchement ne peut être ni avalé ni transformé.
    static let options: CGEventTapOptions = .listenOnly
    /// Après les autres interceptions : un appui avalé sur une pastille n'est pas vu.
    static let place: CGEventTapPlacement = .tailAppendEventTap
    static let types: [CGEventType] = [.leftMouseDown, .leftMouseDragged, .leftMouseUp]

    private init(fil: FilPort) {
        self.fil = fil
    }

    static func creer(_ etat: EtatGlissements) -> PortInterception? {
        let masque = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: place,
            options: options,
            eventsOfInterest: masque,
            callback: rappelGlissements,
            userInfo: Unmanaged.passUnretained(etat).toOpaque()
        ),
            let fil = FilPort(port: port, retenu: etat, nom: "Top Dock — écoute des glissements de fenêtres")
        else {
            return nil
        }
        CGEvent.tapEnable(tap: port, enable: true)
        return PortEcouteGlissements(fil: fil)
    }

    var actif: Bool {
        CGEvent.tapIsEnabled(tap: fil.port)
    }

    func activer() {
        CGEvent.tapEnable(tap: fil.port, enable: true)
    }

    func fermer() {
        CGEvent.tapEnable(tap: fil.port, enable: false)
        fil.fermer()
    }
}

/// Appelé par macOS sur le fil de l'écoute : l'événement continue toujours son chemin.
private func rappelGlissements(
    _: CGEventTapProxy,
    type: CGEventType,
    evenement: CGEvent,
    reference: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if let reference {
        let etat = Unmanaged<EtatGlissements>.fromOpaque(reference).takeUnretainedValue()
        etat.traiter(
            type,
            en: evenement.location,
            fenetre: Int(evenement.getIntegerValueField(.mouseEventWindowUnderMousePointer)),
            instant: ProcessInfo.processInfo.systemUptime
        )
    }
    return Unmanaged.passUnretained(evenement)
}
