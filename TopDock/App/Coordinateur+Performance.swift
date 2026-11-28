import Foundation

// MARK: - Mode performance et rythme des lectures

extension Coordinateur {
    /// Réglages enregistrés. Pour comparer des mesures : mode allumé sans rien écrire,
    /// sauf si un réglage change pendant ce lancement.
    static func reglagesDeDepart(_ adaptateurs: AdaptateursSysteme) -> Reglages {
        var reglages = adaptateurs.magasin.charger()
        if adaptateurs.arguments.contains(Diagnostic.optionModePerformance) {
            reglages.modePerformance = true
        }
        return reglages
    }

    func lancerFilets() {
        filets.forEach { $0.cancel() }
        let rythme = reglages.rythme
        filets = [
            // Filet : bureaux ajoutés ou supprimés dans Mission Control, réveil.
            repeter(rythme.barres) {
                $0.suiviBarreMenus.verifier()
                $0.barres.rafraichir(deFond: true)
            },
            // Un seul réveil pour les deux mesures, en dernier recours.
            repeter(rythme.mesures) { $0.declencheurs.filet() },
        ]
    }

    /// Rythme des lectures de macOS selon les réglages ; les filets en marche sont relancés.
    func appliquerRythme() {
        let rythme = reglages.rythme
        suiviBarreMenus.attenteLoin = rythme.barreMenus
        indexFenetres.periode = rythme.fenetres
        if !filets.isEmpty {
            lancerFilets()
        }
    }

    /// Le menu de l'icône allume ou coupe le mode performance.
    func basculerModePerformance() {
        var nouveaux = reglages
        nouveaux.modePerformance.toggle()
        appliquer(nouveaux)
        // Les Préférences ouvertes reprennent ce réglage (sinon leur prochain changement l'écrase).
        preferences?.modele.reprendre(reglages)
    }
}

// MARK: - Réglages changés depuis la barre

extension Coordinateur {
    /// Un geste dans la barre change les réglages (bord tiré) : appliqués et montrés dans la fenêtre ouverte.
    func retenir(_ changement: (inout Reglages) -> Void) {
        var demandes = reglages
        changement(&demandes)
        appliquer(demandes)
        preferences?.modele.reprendre(reglages)
    }
}
