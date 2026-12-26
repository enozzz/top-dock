import AppKit

// MARK: - Outils du coordinateur

extension Coordinateur {
    /// Répète `action` toutes les `periode` jusqu'à l'annulation de la tâche (filets).
    func repeter(_ periode: Duration, _ action: @escaping @MainActor (Coordinateur) -> Void) -> Task<
        Void,
        Never
    > {
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: periode, tolerance: periode / 4)
                guard let self, !Task.isCancelled else { return }
                action(self)
            }
        }
    }

    /// Relance Top Dock : un petit script attend la fin de ce processus, puis rouvre l'app.
    func relancer() {
        let pid = ProcessInfo.processInfo.processIdentifier
        let processus = Process()
        processus.executableURL = URL(fileURLWithPath: "/bin/sh")
        processus.arguments = [
            "-c",
            "while /bin/kill -0 \(pid) 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open \"$0\"",
            Bundle.main.bundleURL.path,
        ]
        do {
            try processus.run()
            NSApp.terminate(nil)
        } catch {
            NSSound.beep()
        }
    }

    /// Relie la mesure de la place libre et les barres (une fois, à la création).
    func brancherMiseEnPage() {
        miseEnPage.cadresBarres = { [weak barres] in barres?.cadresHorsSurvol() }
        miseEnPage.cadresRecouvrants = { [weak barres] in barres?.cadresRecouvrants() ?? [:] }
        barres.retenirReglages = { [weak self] in self?.retenir($0) }
        miseEnPage.barresMenusCachees = { [weak barres] in barres?.barresMenusCachees ?? [] }
        barres.barreMenusMasqueeParMacOS = { [weak self] in self?.suiviBarreMenus.masquageAuto ?? false }
        miseEnPage.memoireIcones = .reglages
        miseEnPage.suiteDeMesure = { [weak self] in self?.declencheurs.iconesChangees(apres: .milliseconds(50)) }
    }
}
