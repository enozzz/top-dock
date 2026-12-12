import AppKit
import Foundation

/// Mouvements de la souris lus par un CGEventTap en écoute seule, sur un fil à part, et rendus au fil principal
/// un envoi à la fois : tant qu'un envoi attend le fil principal, une nouvelle position remplace celle qui attend
/// (une souris rapide en envoie bien plus que d'images affichées).
///
/// Un moniteur global d'AppKit (`NSEvent.addGlobalMonitorForEvents`) donnerait les mêmes positions, mais posé, il
/// prive les fenêtres de l'app d'une partie de leurs propres mouvements de la souris (l'app n'est jamais au premier
/// plan) : la barre en reçoit deux à trois fois moins, avec des trous de plusieurs dixièmes de seconde, la loupe
/// avance par à-coups et les menus sautent des éléments. Le tap ne passe pas par la file d'événements d'AppKit.
final class EcouteSouris: @unchecked Sendable {
    private let verrou = NSLock()
    private let livrer: @MainActor (CGPoint) -> Void
    private var ouverte = true
    private var enAttente: CGPoint?
    private var envoiPrevu = false
    private var port: CFMachPort?
    private var fil: FilPort?

    /// Sans tap : pour les tests, qui donnent les positions à `recevoir`.
    init(_ livrer: @escaping @MainActor (CGPoint) -> Void) {
        self.livrer = livrer
    }

    /// Écoute ouverte, ou `nil` si macOS refuse le tap.
    static func ouvrir(_ livrer: @escaping @MainActor (CGPoint) -> Void) -> EcouteSouris? {
        let ecoute = EcouteSouris(livrer)
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .tailAppendEventTap,
            options: .listenOnly,
            eventsOfInterest: CGEventMask(1) << CGEventType.mouseMoved.rawValue,
            callback: rappelEcouteSouris,
            userInfo: Unmanaged.passUnretained(ecoute).toOpaque()
        ) else {
            return nil
        }
        // Connu avant le premier rappel, qui peut avoir à réactiver le tap.
        ecoute.verrou.withLock { ecoute.port = port }
        // L'écoute est retenue par le fil jusqu'à sa fin : aucun rappel ne peut la voir libérée.
        guard let fil = FilPort(port: port, retenu: ecoute, nom: "Top Dock — mouvements de la souris") else {
            return nil
        }
        ecoute.verrou.withLock { ecoute.fil = fil }
        CGEvent.tapEnable(tap: port, enable: true)
        return ecoute
    }

    /// Appelé sur le fil du tap pour chaque événement.
    func recevoir(_ type: CGEventType, _ point: CGPoint) {
        switch type {
        case .mouseMoved:
            let envoyer = verrou.withLock { () -> Bool in
                guard ouverte else { return false }
                enAttente = point
                defer { envoiPrevu = true }
                return !envoiPrevu
            }
            if envoyer {
                DispatchQueue.main.async { MainActor.assumeIsolated { self.vider() } }
            }
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let port = verrou.withLock({ ouverte ? port : nil }) {
                CGEvent.tapEnable(tap: port, enable: true)
            }
        default:
            break
        }
    }

    @MainActor
    private func vider() {
        let point = verrou.withLock { () -> CGPoint? in
            envoiPrevu = false
            defer { enAttente = nil }
            return ouverte ? enAttente : nil
        }
        if let point {
            livrer(point)
        }
    }

    /// Ferme le tap et son fil ; une position qui attend encore le fil principal n'est plus livrée.
    func fermer() {
        let fil = verrou.withLock { () -> FilPort? in
            ouverte = false
            enAttente = nil
            port = nil
            defer { self.fil = nil }
            return self.fil
        }
        fil?.fermer()
    }
}

/// Appelé par macOS sur le fil de l'écoute pour chaque mouvement de la souris ; l'événement n'est jamais retenu.
private func rappelEcouteSouris(
    _: CGEventTapProxy,
    type: CGEventType,
    evenement: CGEvent,
    reference: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if let reference {
        // Coordonnées globales en haut à gauche, comme CGWindowList et CGDisplayBounds.
        Unmanaged<EcouteSouris>.fromOpaque(reference).takeUnretainedValue().recevoir(type, evenement.location)
    }
    return Unmanaged.passUnretained(evenement)
}

/// Mouvements de la souris pour toute l'app, dans l'app et hors d'elle : une seule écoute de macOS pour tous ses
/// abonnés (focus entre écrans, zones de la barre de menus, loupe, aperçus), ouverte tant qu'il en reste un.
/// Chaque position est rendue à chaque abonné, dans l'ordre de leur abonnement.
///
/// L'écoute est un CGEventTap (`EcouteSouris`) ; si macOS le refuse, deux moniteurs d'AppKit le remplacent, au prix
/// des mouvements qu'ils retirent aux fenêtres de l'app (le journal le note, `--diagnostic` le dit).
@MainActor
final class SourceSouris {
    enum Mode: String {
        case fermee = "fermée"
        case tap
        case repli = "repli AppKit (tap refusé)"
    }

    /// Ouverture de l'écoute : celle de macOS, ou une doublure dans les tests.
    struct Ouverture {
        var tap: (@escaping @MainActor (CGPoint) -> Void) -> EcouteSouris?
        var repli: (@escaping @MainActor (CGPoint) -> Void) -> [Any]
        var retirerRepli: ([Any]) -> Void

        static var systeme: Ouverture {
            Ouverture(
                tap: EcouteSouris.ouvrir,
                repli: poserMoniteurs,
                retirerRepli: { $0.forEach(NSEvent.removeMonitor) }
            )
        }

        private static func poserMoniteurs(_ deplacee: @escaping @MainActor (CGPoint) -> Void) -> [Any] {
            let lire = { (evenement: NSEvent) in
                // Coordonnées globales en haut à gauche, comme CGWindowList et CGDisplayBounds.
                guard let point = evenement.cgEvent?.location else { return }
                MainActor.assumeIsolated { deplacee(point) }
            }
            let global = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: lire)
            let local = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { evenement in
                lire(evenement)
                return evenement
            }
            return [global, local].compactMap(\.self)
        }
    }

    private let ouverture: Ouverture
    private var abonnes: [(numero: Int, deplacee: @MainActor (CGPoint) -> Void)] = []
    private var prochain = 0
    private var ecoute: EcouteSouris?
    private var moniteurs: [Any]?
    private(set) var mode = Mode.fermee
    /// Journal d'activité : le repli sur les moniteurs d'AppKit.
    var noter: ((String) -> Void)?

    init(ouverture: Ouverture = .systeme, noter: ((String) -> Void)? = nil) {
        self.ouverture = ouverture
        self.noter = noter
    }

    isolated deinit {
        fermer()
    }

    /// Abonne `deplacee` et ouvre l'écoute si c'est le premier ; rend le numéro à donner à `desabonner`.
    func abonner(_ deplacee: @escaping @MainActor (CGPoint) -> Void) -> Int {
        prochain += 1
        abonnes.append((prochain, deplacee))
        if mode == .fermee {
            ouvrir()
        }
        return prochain
    }

    /// Désabonne, et ferme l'écoute après le dernier.
    func desabonner(_ numero: Int) {
        abonnes.removeAll { $0.numero == numero }
        if abonnes.isEmpty {
            fermer()
        }
    }

    /// Ligne de `--diagnostic`.
    var ligneDiagnostic: String {
        "Écoute de la souris : \(mode.rawValue), \(abonnes.count) abonnés"
    }

    private func ouvrir() {
        if let ecoute = ouverture.tap({ [weak self] point in self?.livrer(point) }) {
            self.ecoute = ecoute
            mode = .tap
        } else {
            moniteurs = ouverture.repli { [weak self] point in self?.livrer(point) }
            mode = .repli
            noter?("écoute de la souris : tap refusé par macOS, moniteurs d'AppKit")
        }
    }

    private func fermer() {
        ecoute?.fermer()
        ecoute = nil
        if let moniteurs {
            ouverture.retirerRepli(moniteurs)
        }
        moniteurs = nil
        mode = .fermee
    }

    /// Un abonné peut se désabonner, ou en abonner un autre, pendant la livraison : seuls ceux encore abonnés au
    /// moment de leur tour reçoivent la position.
    private func livrer(_ point: CGPoint) {
        for abonne in abonnes where abonnes.contains(where: { $0.numero == abonne.numero }) {
            abonne.deplacee(point)
        }
    }
}
