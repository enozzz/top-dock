import Foundation

/// Retards du fil principal pendant un menu contextuel. Le menu suit la souris sur ce fil : retenu ailleurs
/// (lecture de macOS, redisposition), il saute des éléments sous une souris rapide. Une minuterie de 20 ms dans
/// tous les modes de la boucle (le menu tourne dans le mode du suivi des événements), seulement le temps du menu ;
/// son retard au-delà de sa période est celui du fil. Le bilan va au journal à la fermeture du menu.
@MainActor
final class RetardsPendantMenu {
    static let periode: TimeInterval = 0.02
    /// Retard compté : au-delà, le menu a perdu plus d'une image de l'écran.
    static let seuil: TimeInterval = 0.025

    private var minuterie: Timer?
    private var precedent: TimeInterval?
    private(set) var pire: TimeInterval = 0
    private(set) var nombre = 0
    private(set) var tours = 0

    func demarrer() {
        precedent = ProcessInfo.processInfo.systemUptime
        let minuterie = Timer(timeInterval: Self.periode, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.noterTour(a: ProcessInfo.processInfo.systemUptime) }
        }
        RunLoop.main.add(minuterie, forMode: .common)
        self.minuterie = minuterie
    }

    /// Un tour de la minuterie à `instant` (secondes depuis le démarrage du système).
    func noterTour(a instant: TimeInterval) {
        defer { precedent = instant }
        tours += 1
        guard let precedent else { return }
        let retard = instant - precedent - Self.periode
        pire = max(pire, retard)
        if retard > Self.seuil {
            nombre += 1
        }
    }

    /// Arrête la minuterie ; le bilan pour le journal : « fil principal retenu N ms au plus, M fois plus de 25 ms
    /// en T tours ».
    func arreter() -> String {
        minuterie?.invalidate()
        minuterie = nil
        return "fil principal retenu \(Int((pire * 1000).rounded())) ms au plus, \(nombre) fois plus de "
            + "\(Int(Self.seuil * 1000)) ms en \(tours) tours"
    }
}
