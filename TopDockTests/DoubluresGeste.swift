import AppKit
@testable import TopDock

// Doublures du glisser-déposer dans la barre.

/// Rangement noté, terminé quand le test le décide (`finir`), ou tout de suite (`immediat`).
@MainActor
final class RangementFactice: ServiceRangementFenetres {
    enum Demande: Equatable {
        case fermer([Fenetre], bureau: UInt64, ecran: String, retour: UInt64?)
    }

    private(set) var demandes: [Demande] = []
    private(set) var annulations = 0
    private(set) var arretsApresEtape = 0
    /// Bilan rendu à la fin (par défaut : tout réussi).
    var bilan: BilanRangement?
    var immediat = true
    private var suite: CheckedContinuation<BilanRangement, Never>?
    private var total = 0

    var enCours: Bool {
        suite != nil
    }

    func fermer(_ fenetres: [Fenetre], bureau: UInt64, ecran: String, retour: UInt64?) async -> BilanRangement {
        demandes.append(.fermer(fenetres, bureau: bureau, ecran: ecran, retour: retour))
        return await attendre(total: fenetres.count)
    }

    func arreterApresEtape() {
        arretsApresEtape += 1
    }

    func annuler() {
        annulations += 1
        finir(BilanRangement(reussis: 0, total: total, annule: true))
    }

    /// Termine le rangement en attente.
    func finir(_ bilan: BilanRangement? = nil) {
        let suite = suite
        self.suite = nil
        suite?.resume(returning: bilan ?? self.bilan ?? BilanRangement(reussis: total, total: total))
    }

    private func attendre(total: Int) async -> BilanRangement {
        self.total = total
        if immediat {
            return bilan ?? BilanRangement(reussis: total, total: total)
        }
        return await withCheckedContinuation { self.suite = $0 }
    }
}

/// Échap et vrais appuis simulés.
@MainActor
final class EchapFactice: SurveillanceEchap {
    private var rappel: (@MainActor (EvenementSurveille) -> Void)?
    private(set) var demarrages = 0

    var active: Bool {
        rappel != nil
    }

    func demarrer(_ rappel: @escaping @MainActor (EvenementSurveille) -> Void) {
        demarrages += 1
        self.rappel = rappel
    }

    func arreter() {
        rappel = nil
    }

    /// Où Échap serait avalé (`nil` : partout).
    private(set) var zones: [CGRect]?

    func definirZones(_ zones: [CGRect]?) {
        self.zones = zones
    }

    /// Échap au clavier (avalé par la vraie surveillance).
    func appuyer() {
        rappel?(.echap)
    }

    /// Un vrai appui de la souris (par défaut loin des barres).
    func appuiReel(en point: CGPoint = CGPoint(x: -5000, y: -5000)) {
        rappel?(.appuiReel(point))
    }
}

/// Envoi de fenêtres sur un autre bureau : noté, réussi sauf pour `refusees`.
final class DeplacementFactice: DeplacementFenetres, @unchecked Sendable {
    private let verrou = NSLock()
    private var _disponible = true
    private var _refusees: Set<CGWindowID> = []
    private var _demandes: [Demande] = []

    struct Demande: Equatable {
        let fenetres: [CGWindowID]
        let bureau: UInt64
    }

    var disponible: Bool {
        get { verrou.withLock { _disponible } }
        set { verrou.withLock { _disponible = newValue } }
    }

    /// Fenêtres que macOS ne déplace pas.
    var refusees: Set<CGWindowID> {
        get { verrou.withLock { _refusees } }
        set { verrou.withLock { _refusees = newValue } }
    }

    var demandes: [Demande] {
        verrou.withLock { _demandes }
    }

    func deplacer(_ fenetres: [CGWindowID], vers bureau: UInt64) async -> BilanDeplacement {
        verrou.withLock {
            _demandes.append(Demande(fenetres: fenetres, bureau: bureau))
            return BilanDeplacement(
                deplacees: fenetres.filter { !_refusees.contains($0) },
                echouees: fenetres.filter { _refusees.contains($0) }
            )
        }
    }
}

/// Le pont de macOS : noté ; `effet` fait arriver les fenêtres (ou non).
final class PontFactice: PontDeplacement, @unchecked Sendable {
    private let verrou = NSLock()
    private var _demandes: [(fenetres: [CGWindowID], bureau: UInt64)] = []
    let disponible: Bool
    let accepte: Bool
    let effet: @Sendable ([CGWindowID], UInt64) -> Void

    init(disponible: Bool = true, accepte: Bool = true, effet: @escaping @Sendable ([CGWindowID], UInt64) -> Void) {
        self.disponible = disponible
        self.accepte = accepte
        self.effet = effet
    }

    var demandes: [(fenetres: [CGWindowID], bureau: UInt64)] {
        verrou.withLock { _demandes }
    }

    func demander(_ fenetres: [CGWindowID], vers bureau: UInt64) -> Bool {
        verrou.withLock { _demandes.append((fenetres, bureau)) }
        guard accepte else { return false }
        effet(fenetres, bureau)
        return true
    }
}
