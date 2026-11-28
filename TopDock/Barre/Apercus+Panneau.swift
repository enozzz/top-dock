import AppKit

// MARK: - Panneau

/// Entrée et sortie de la souris sur le panneau, grâce et fermeture.
extension Apercus {
    func annulerFermeture() {
        fermeture?.cancel()
        fermeture = nil
    }

    func entrerPanneau() {
        annulerFermeture()
        // La souris est arrivée : le passage sur un autre logo en route ne compte pas.
        changementApp?.cancel()
        changementApp = nil
        // La fenêtre visée depuis le logo reste choisie un instant (trajet en biais vers elle).
        tacheMaintien?.cancel()
        tacheMaintien = nil
        if let maintien = superposition.maintien, panel.vue.etatEcart.maintenue != nil {
            tacheMaintien = apres(maintien) { [weak self] in
                self?.tacheMaintien = nil
                self?.panel.vue.relacher()
            }
        }
        if rangee != nil {
            let cause = mouvementsRangee.derniere ?? "aucun"
            journal?("aperçus : souris sur le panneau, rangée à \(Int(origineRangee)) vers \(Int(origineVisee)) "
                + "(dernier mouvement : \(cause))")
        }
        aligner()
    }

    /// La souris a quitté le panneau : rien si elle est revenue sur un logo de la même app (la barre
    /// l'a déjà signalé), sinon fermeture après la grâce.
    func quitterPanneau() {
        defer { oublierBureauDesigne() }
        departDecalage = nil
        caseSurvolee = nil
        desaligner()
        repere.cacher()
        if confirmerSansClic() {
            return
        }
        oublierVisite()
        cacherReel()
        panel.vue.surligner(nil)
        if let logo, let ouverts, logo.memesApercus(que: ouverts) {
            return
        }
        fermerBientot()
    }

    /// Fermeture après la grâce, sauf si la souris est revenue ou qu'elle est entre la barre de menus et le
    /// panneau (`passage`) : elle peut y rester, viser et cliquer ce qui est dessous ; partie ailleurs, le
    /// filet des barres referme le panneau.
    func fermerBientot() {
        guard fermeture == nil else { return }
        fermeture = apres(delais.grace) { [weak self] in
            guard let self else { return }
            fermeture = nil
            let souris = dependances.ecrans.souris
            // Revenue sur le panneau (qui signalera sa sortie), sur un logo de la même app ou dans le passage.
            if contient(souris) {
                return
            }
            if let logo, let ouverts, logo.memesApercus(que: ouverts) {
                return
            }
            fermerEtSortir()
        }
    }

    func fermerEtSortir() {
        guard ouverts != nil else { return }
        fermer()
        sortie?()
    }

    /// Ferme tout, sans animation ; les calques et les images sont libérés.
    func fermer() {
        defer { oublierBureauDesigne() }
        desaligner()
        repere.cacher()
        arreterSuivi()
        [ouverture, fermeture, changementApp, tacheReelle, tacheMaintien].forEach { $0?.cancel() }
        ouverture = nil
        fermeture = nil
        changementApp = nil
        tacheReelle = nil
        tacheMaintien = nil
        oublierLanguette()
        oublierSansClic()
        tacheVisite?.cancel()
        tacheVisite = nil
        bureauVisite = nil
        guard ouverts != nil else { return }
        ouverts = nil
        panel.vue.annoncerFermeture()
        elements = []
        toutes = []
        cadres = [:]
        bureauDe = [:]
        ailleurs = [:]
        cadrePanneau = nil
        panneauDeBase = nil
        panel.orderOut(nil)
        panel.vue.vider()
        panel.vue.ecarts.vider()
        ajusterButee()
        reel.cacher()
        finirVisite?(nil)
        dependances.captures.terminer()
        changement?()
    }

    /// Vrai si `point` (coordonnées d'AppKit) est sur le panneau ouvert ou entre lui et la barre de
    /// menus ; le bord haut compte.
    func contient(_ point: CGPoint) -> Bool {
        guard let ouverts, panel.isVisible else { return false }
        var cadre = panel.corps
        cadre.size.height = max(cadre.height, ouverts.pont - cadre.minY)
        return BarresController.contient(cadre, point)
    }
}
