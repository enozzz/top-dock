import AppKit

// MARK: - Raccourcis globaux

extension Coordinateur {
    /// Raccourcis du module Actions enregistrés auprès de macOS (remplacés à chaque changement).
    func appliquerRaccourcis(_ reglages: Reglages) {
        adaptateurs.raccourcisGlobaux?.enregistrer(reglages.raccourcis) { [weak self] nom in
            guard let self, let action = Reglages.ActionRaccourci(rawValue: nom) else { return }
            activite.noter(.raccourci, action.rawValue)
            if let numero = action.numeroBureau {
                barres.allerAuBureau(numero: numero)
            } else if action == .montrerCacher {
                basculerPause()
            } else if action == .rapport {
                enregistrerRapport()
            } else {
                ouvrirPreferences()
            }
        }
    }

    /// Vrai si seuls des réglages sans effet sur les barres diffèrent.
    static func memesPourLesBarres(_ premiers: Reglages, _ seconds: Reglages) -> Bool {
        var premiers = premiers
        premiers.lancementALOuverture = seconds.lancementALOuverture
        premiers.autorisationsAuDemarrage = seconds.autorisationsAuDemarrage
        return premiers == seconds
    }
}
