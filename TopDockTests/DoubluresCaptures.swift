import AppKit
@testable import TopDock

/// ScreenCaptureKit sans macOS : une image par fenêtre (ou aucune), un délai ou un blocage jusqu'à
/// libération, un refus à la demande, et le compte des captures (en cours au plus, annulées).
final class CaptureurFactice: CaptureurFenetres, @unchecked Sendable {
    private let verrou = NSLock()
    private var _images: [CGWindowID: CGImage] = [:]
    private var _appels: [(fenetre: CGWindowID, boite: CGSize?)] = []
    private var _oublis = 0
    private var _delai: Duration = .zero
    private var _bloque = false
    private var _refus = false
    private var _enCours = 0
    private var _maxEnCours = 0
    private var _annulees = 0

    /// Image rendue pour chaque fenêtre (absente : échec).
    var images: [CGWindowID: CGImage] {
        get { verrou.withLock { _images } }
        set { verrou.withLock { _images = newValue } }
    }

    /// Durée d'une capture.
    var delai: Duration {
        get { verrou.withLock { _delai } }
        set { verrou.withLock { _delai = newValue } }
    }

    /// Captures bloquées jusqu'à `bloque = false` (ou leur annulation).
    var bloque: Bool {
        get { verrou.withLock { _bloque } }
        set { verrou.withLock { _bloque = newValue } }
    }

    /// macOS refuse les captures.
    var refus: Bool {
        get { verrou.withLock { _refus } }
        set { verrou.withLock { _refus = newValue } }
    }

    var appels: [(fenetre: CGWindowID, boite: CGSize?)] {
        verrou.withLock { _appels }
    }

    var oublis: Int {
        verrou.withLock { _oublis }
    }

    /// Plus grand nombre de captures en cours en même temps.
    var maxEnCours: Int {
        verrou.withLock { _maxEnCours }
    }

    var enCours: Int {
        verrou.withLock { _enCours }
    }

    var annulees: Int {
        verrou.withLock { _annulees }
    }

    func capturer(_ fenetre: CGWindowID, boite: CGSize?) async -> ResultatCapture {
        let delai = verrou.withLock {
            _appels.append((fenetre, boite))
            _enCours += 1
            _maxEnCours = max(_maxEnCours, _enCours)
            return _delai
        }
        defer { verrou.withLock { _enCours -= 1 } }
        while bloque, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(5))
        }
        if delai > .zero {
            try? await Task.sleep(for: delai)
        }
        if Task.isCancelled {
            verrou.withLock { _annulees += 1 }
            return .echec
        }
        return verrou.withLock {
            if _refus {
                return .refus
            }
            return _images[fenetre].map(ResultatCapture.image) ?? .echec
        }
    }

    func oublier() async {
        verrou.withLock { _oublis += 1 }
    }

    /// Image unie de `largeur` × `hauteur` pixels (opaque, ou transparente).
    static func image(largeur: Int = 32, hauteur: Int = 20, opaque: Bool = true) -> CGImage? {
        guard let contexte = CGContext(
            data: nil,
            width: largeur,
            height: hauteur,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        if opaque {
            contexte.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1))
            contexte.fill(CGRect(x: 0, y: 0, width: largeur, height: hauteur))
        }
        return contexte.makeImage()
    }
}

/// Horloge réglable pour la limite de fréquence et les durées bornées.
@MainActor
final class HorlogeFactice {
    var maintenant = Date(timeIntervalSinceReferenceDate: 1000)

    func avancer(_ secondes: TimeInterval) {
        maintenant = maintenant.addingTimeInterval(secondes)
    }
}

/// Demandes de capture reçues, pour les tests de la file.
@MainActor
final class Recues {
    private(set) var captures: [(fenetre: CGWindowID, capture: CaptureFenetre)] = []

    func demande(_ fenetre: CGWindowID, affiche: @escaping @MainActor () -> Bool = { true }) -> DemandeCapture {
        DemandeCapture(
            fenetre: fenetre,
            bureauAffiche: affiche,
            recue: { [weak self] capture in self?.captures.append((fenetre, capture)) }
        )
    }

    var fenetres: [CGWindowID] {
        captures.map(\.fenetre)
    }
}

/// Attente pilotée à la main : les délais (filet de la souris, aperçus) ne s'écoulent qu'avec `avancer`.
@MainActor
final class AttenteFactice {
    private struct Attente {
        let numero: Int
        let fin: Duration
        let suite: CheckedContinuation<Void, Error>
    }

    private var attentes: [Attente] = []
    private var compteur = 0
    /// Temps écoulé depuis le début du test.
    private(set) var ecoule: Duration = .zero
    /// Délais demandés, dans l'ordre.
    private(set) var demandees: [Duration] = []

    /// Délais encore en cours.
    var enCours: Int {
        attentes.count
    }

    func attendre(_ duree: Duration) async throws {
        try Task.checkCancellation()
        demandees.append(duree)
        compteur += 1
        let numero = compteur
        let fin = ecoule + duree
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { suite in
                attentes.append(Attente(numero: numero, fin: fin, suite: suite))
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.annuler(numero) }
        }
    }

    /// Fait passer `duree` : les attentes échues reprennent, dans l'ordre de leur fin, puis les tâches
    /// réveillées s'exécutent.
    func avancer(_ duree: Duration, par pas: Duration = .milliseconds(10)) async {
        // Les tâches déjà lancées enregistrent d'abord leur attente.
        await laisserTourner()
        let cible = ecoule + duree
        while ecoule < cible {
            ecoule = min(cible, ecoule + pas)
            let echues = attentes.filter { $0.fin <= ecoule }.sorted { $0.fin < $1.fin }
            attentes.removeAll { $0.fin <= ecoule }
            echues.forEach { $0.suite.resume() }
            await laisserTourner()
        }
    }

    /// Laisse les tâches du fil principal s'exécuter (sans temps qui passe).
    func laisserTourner() async {
        for _ in 0 ..< 20 {
            await Task.yield()
        }
    }

    private func annuler(_ numero: Int) {
        guard let rang = attentes.firstIndex(where: { $0.numero == numero }) else { return }
        attentes.remove(at: rang).suite.resume(throwing: CancellationError())
    }
}
