import CoreGraphics
import Foundation
@testable import TopDock

/// Nature de chaque app (ordinaire par défaut), ce que l'accessibilité voit de ses fenêtres, et les apps
/// demandées, dans l'ordre (`FenetresFactices.ax`).
final class ReponsesAXFactices: @unchecked Sendable {
    private let verrou = NSLock()
    private var _natures: [pid_t: NatureApp] = [:]
    private var _fenetres: [pid_t: [CGWindowID: LectureAX]] = [:]
    private var _demandes: [pid_t] = []

    var natures: [pid_t: NatureApp] {
        get { verrou.withLock { _natures } }
        set { verrou.withLock { _natures = newValue } }
    }

    var fenetres: [pid_t: [CGWindowID: LectureAX]] {
        get { verrou.withLock { _fenetres } }
        set { verrou.withLock { _fenetres = newValue } }
    }

    var demandes: [pid_t] {
        verrou.withLock { _demandes }
    }

    func nature(de pid: pid_t) -> NatureApp {
        natures[pid] ?? .reguliere
    }

    /// `nil` (l'app ne répond pas) pour une app absente de `fenetres`.
    func lire(pid: pid_t, voulues: Set<CGWindowID>) -> [CGWindowID: LectureAX]? {
        verrou.withLock {
            _demandes.append(pid)
            return _fenetres[pid]?.filter { voulues.contains($0.key) }
        }
    }
}
