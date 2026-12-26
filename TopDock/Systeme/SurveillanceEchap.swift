import AppKit
import ApplicationServices

/// Ce que la surveillance d'un geste signale.
enum EvenementSurveille: Equatable, Sendable {
    /// Échap (avalé, sauf hors des zones données pour une sélection : l'app au premier plan le reçoit alors).
    case echap
    /// Un vrai appui de la souris, en coordonnées du haut : l'utilisateur reprend la main.
    case appuiReel(CGPoint)
}

/// Échap et les vrais appuis de la souris pendant un glisser-déposer dans la barre et le rangement qui
/// suit (l'app au premier plan garde le clavier). Active seulement le temps du geste : rien au repos.
@MainActor
protocol SurveillanceEchap: AnyObject {
    var active: Bool { get }
    /// Appelle `rappel` sur le fil principal, jusqu'à `arreter`.
    func demarrer(_ rappel: @escaping @MainActor (EvenementSurveille) -> Void)
    func arreter()
    /// Où Échap est avalé (coordonnées du haut) : `nil`, partout (geste, rangement) ; sinon seulement la
    /// souris dans l'une des zones (barres et aperçus, pour une sélection), ailleurs il est signalé
    /// sans être avalé.
    func definirZones(_ zones: [CGRect]?)
}

/// Décision pour chaque événement vu par la surveillance. Logique pure, touchée par le seul fil du tap.
struct FiltreSurveillance {
    /// Code de la touche Échap.
    static let echap: Int64 = 53

    /// Échap avalé à l'appui : son relâchement l'est aussi (et seulement alors).
    private(set) var echapAvale = false

    /// ⌘, ⌥ ou ⌃ avec Échap (⌥⌘Échap : Forcer à quitter) : jamais avalé ni signalé.
    static let modificateursLibres: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl]

    /// Vrai pour avaler l'événement ; et ce qu'il faut signaler. `point` : la souris ; `zones` : voir
    /// `SurveillanceEchap.definirZones`.
    mutating func traiter(
        _ type: CGEventType,
        touche: Int64,
        point: CGPoint = .zero,
        drapeaux: CGEventFlags = [],
        zones: [CGRect]? = nil
    ) -> (avaler: Bool, signal: EvenementSurveille?) {
        switch type {
        case .keyDown where touche == Self.echap:
            guard drapeaux.isDisjoint(with: Self.modificateursLibres) else {
                echapAvale = false
                return (false, nil)
            }
            if let zones, !zones.contains(where: { FiltreClics.contient($0, point) }) {
                echapAvale = false
                return (false, .echap)
            }
            echapAvale = true
            return (true, .echap)
        case .keyUp where touche == Self.echap:
            defer { echapAvale = false }
            return (echapAvale, nil)
        case .leftMouseDown, .rightMouseDown:
            return (false, .appuiReel(point))
        default:
            return (false, nil)
        }
    }
}

/// Tap de la surveillance : de quoi l'allumer ou le couper, savoir s'il l'est, et le retirer.
struct TapSurveillance {
    let activer: (Bool) -> Void
    /// Faux après `activer(true)` : macOS a invalidé le tap, il ne se rallumera plus.
    let actif: () -> Bool
    let fermer: () -> Void
}

/// CGEventTap actif sur Échap et les appuis de la souris, sur son propre fil : créé une seule fois, à la
/// première utilisation, puis seulement activé pendant un geste et désactivé au repos (`tapEnable`) ;
/// invalidé par macOS entre-temps, il est refait au geste suivant.
/// Sans Accessibilité, rien n'est installé (Échap n'annule pas).
@MainActor
final class EchapCGEventTap: SurveillanceEchap {
    /// Crée le tap pour cet état (`nil` sans Accessibilité) ; remplacé dans les tests.
    typealias Creation = @MainActor (EtatSurveillance) -> TapSurveillance?

    private let creer: Creation
    /// Le tap créé (il retient son fil).
    private var tap: TapSurveillance?
    private var etat: EtatSurveillance?

    private(set) var active = false
    /// Zones données avant la création du tap.
    private var zonesEnAttente: [CGRect]?
    /// Numéro du démarrage : un signal livré après `arreter` (ou d'un démarrage précédent) est jeté.
    private var generation = 0

    init(creer: @escaping Creation = EchapCGEventTap.creerTap) {
        self.creer = creer
    }

    func demarrer(_ rappel: @escaping @MainActor (EvenementSurveille) -> Void) {
        if !lancer(rappel) {
            // Tap invalidé par macOS (Accessibilité retirée puis rendue) : un neuf, une fois.
            retirer()
            _ = lancer(rappel)
        }
    }

    /// Allume le tap pour ce rappel ; faux s'il ne se rallume pas. Sans Accessibilité, rien à refaire (vrai).
    private func lancer(_ rappel: @escaping @MainActor (EvenementSurveille) -> Void) -> Bool {
        guard let (tap, etat) = installer() else { return true }
        generation &+= 1
        let numero = generation
        etat.definir { [weak self] signal in
            let principale = CFRunLoopGetMain()
            CFRunLoopPerformBlock(principale, CFRunLoopMode.commonModes.rawValue) {
                MainActor.assumeIsolated {
                    guard let self, self.active, self.generation == numero else { return }
                    rappel(signal)
                }
            }
            CFRunLoopWakeUp(principale)
        }
        etat.reprendre()
        tap.activer(true)
        active = true
        return tap.actif()
    }

    private func retirer() {
        active = false
        etat?.definir(nil)
        etat?.port = nil
        tap?.fermer()
        tap = nil
        etat = nil
    }

    func arreter() {
        guard active, let tap, let etat else { return }
        active = false
        generation &+= 1
        etat.definir(nil)
        // Un Échap avalé attend son relâchement : le tap le prend encore, puis se coupe lui-même.
        if etat.couperMaintenant() {
            tap.activer(false)
        }
    }

    func definirZones(_ zones: [CGRect]?) {
        zonesEnAttente = zones
        etat?.zones = zones
    }

    /// Le tap, créé à la première utilisation (désactivé jusqu'à `demarrer`).
    private func installer() -> (TapSurveillance, EtatSurveillance)? {
        if let tap, let etat {
            return (tap, etat)
        }
        let etat = EtatSurveillance()
        etat.zones = zonesEnAttente
        guard let tap = creer(etat) else { return nil }
        self.tap = tap
        self.etat = etat
        return (tap, etat)
    }

    /// Le vrai tap, sur son propre fil (Accessibilité exigée).
    static func creerTap(_ etat: EtatSurveillance) -> TapSurveillance? {
        guard AXIsProcessTrusted() else { return nil }
        let types: [CGEventType] = [.keyDown, .keyUp, .leftMouseDown, .rightMouseDown]
        let masque = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: masque,
            callback: rappelSurveillance,
            userInfo: Unmanaged.passUnretained(etat).toOpaque()
        ) else {
            return nil
        }
        CGEvent.tapEnable(tap: port, enable: false)
        // Le port est connu de l'état avant que le fil ne tourne.
        etat.port = port
        guard let fil = FilPort(port: port, retenu: etat, nom: "Top Dock — Échap pendant un geste") else { return nil }
        return TapSurveillance(
            activer: { CGEvent.tapEnable(tap: fil.port, enable: $0) },
            actif: { CGEvent.tapIsEnabled(tap: fil.port) },
            fermer: { fil.fermer() }
        )
    }
}

/// État partagé avec le fil de la surveillance.
final class EtatSurveillance: @unchecked Sendable {
    private let verrou = NSLock()
    private var rappel: (@Sendable (EvenementSurveille) -> Void)?
    private var _port: CFMachPort?
    /// Touché par le seul fil du tap.
    var filtre = FiltreSurveillance()
    private var _zones: [CGRect]?
    /// Relâchement d'un Échap avalé encore attendu, et coupure demandée entre-temps.
    private var relachementAttendu = false
    private var coupureDifferee = false

    var zones: [CGRect]? {
        get { verrou.withLock { _zones } }
        set { verrou.withLock { _zones = newValue } }
    }

    /// Arrêt demandé : vrai s'il faut couper le tap tout de suite, faux si le relâchement d'un Échap
    /// avalé est encore attendu (il sera avalé, puis le tap se coupera : `apresEvenement`).
    func couperMaintenant() -> Bool {
        verrou.withLock {
            coupureDifferee = relachementAttendu
            return !relachementAttendu
        }
    }

    /// Après chaque événement (fil du tap) : vrai s'il faut couper le tap maintenant.
    func apresEvenement(echapAvale: Bool) -> Bool {
        verrou.withLock {
            relachementAttendu = echapAvale
            guard coupureDifferee, !echapAvale, rappel == nil else { return false }
            coupureDifferee = false
            return true
        }
    }

    /// Le tap redémarre : plus de coupure en attente. Un relâchement d'Échap encore attendu le reste
    /// (son appui a été avalé : il doit l'être aussi).
    func reprendre() {
        verrou.withLock { coupureDifferee = false }
    }

    var port: CFMachPort? {
        get { verrou.withLock { _port } }
        set { verrou.withLock { _port = newValue } }
    }

    /// Surveillance active (un rappel est défini).
    var actif: Bool {
        verrou.withLock { rappel != nil }
    }

    func definir(_ rappel: (@Sendable (EvenementSurveille) -> Void)?) {
        verrou.withLock { self.rappel = rappel }
    }

    func signaler(_ signal: EvenementSurveille) {
        verrou.withLock { rappel }?(signal)
    }
}

func rappelSurveillance(
    _: CGEventTapProxy,
    type: CGEventType,
    evenement: CGEvent,
    reference: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let reference else { return Unmanaged.passUnretained(evenement) }
    let etat = Unmanaged<EtatSurveillance>.fromOpaque(reference).takeUnretainedValue()
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        // Relancée seulement pendant un geste : au repos, elle reste désactivée.
        if etat.actif, let port = etat.port {
            CGEvent.tapEnable(tap: port, enable: true)
        }
        return Unmanaged.passUnretained(evenement)
    }
    let decision = etat.filtre.traiter(
        type,
        touche: evenement.getIntegerValueField(.keyboardEventKeycode),
        point: evenement.location,
        drapeaux: evenement.flags,
        zones: etat.zones
    )
    // Le relâchement attendu est noté avant le signal : un arrêt demandé en réponse le voit déjà.
    let couper = etat.apresEvenement(echapAvale: etat.filtre.echapAvale)
    if let signal = decision.signal {
        etat.signaler(signal)
    }
    if couper, let port = etat.port {
        CGEvent.tapEnable(tap: port, enable: false)
    }
    return decision.avaler ? nil : Unmanaged.passUnretained(evenement)
}
