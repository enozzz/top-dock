import AppKit

// MARK: - Panneau

/// Entrée et sortie de la souris sur le panneau, grâce et fermeture.
extension Apercus {
    func annulerFermeture() {
        fermeture?.cancel()
        fermeture = nil
    }

    /// La souris sur le panneau : à son arrivée (`arrivee`, une fois par entrée), ou sur une autre miniature.
    func entrerPanneau(arrivee: Bool = false) {
        annulerFermeture()
        // La souris est arrivée : le passage sur un autre logo en route ne compte pas, ni l'arrêt sur la barre.
        changementApp?.cancel()
        changementApp = nil
        survolDiffere = nil
        relanceSuivi?.cancel()
        relanceSuivi = nil
        if rangee != nil {
            let cause = mouvementsRangee.derniere ?? "aucun"
            let arretee = arrivee && suiviDuCurseurEnCours
            journal?("aperçus : souris sur le panneau, rangée à \(Int(origineRangee)) vers \(Int(origineVisee)) "
                + "(dernier mouvement : \(cause))" + (arretee ? ", arrêtée" : ""))
            // À l'arrivée sur les aperçus, la rangée encore en route vers la souris de la barre s'arrête où elle
            // est. Venue vite et en biais, la souris passait dans la bande sur la pastille voisine, et l'aperçu
            // de ce bureau glissait sous elle à la place de celui qu'elle venait de quitter. Un glissement lancé
            // sur les aperçus (aperçu coupé qui entre en entier, languette) continue.
            if arretee {
                arreterSuivi()
                changement?()
            }
        }
        if arrivee {
            rattraperGesteVif()
        }
        // La fenêtre visée depuis le logo reste choisie un instant (trajet en biais vers elle).
        oublierMaintien()
        if let maintien = superposition.maintien, panel.vue.etatEcart.maintenue != nil {
            tacheMaintien = apres(maintien) { [weak self] in
                self?.tacheMaintien = nil
                self?.panel.vue.relacher()
            }
        }
        aligner()
    }

    func oublierMaintien() {
        tacheMaintien?.cancel()
        tacheMaintien = nil
    }

    /// La rangée est en route vers la position que lui donne la souris sur la barre (l'horloge peut aussi ne tourner
    /// que pour le grossissement des cases).
    private var suiviDuCurseurEnCours: Bool {
        guard origineVisee != origineRangee, let cause = mouvementsRangee.mouvements.last?.cause else { return false }
        if case .suivi = cause {
            return true
        }
        return false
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
        // Souris partie sans que la vue l'ait vue (sous la frise, la fenêtre est transparente) : la prochaine
        // ouverture ne la croit pas sur le panneau.
        if panel.vue.sourisDedans, !contient(dependances.ecrans.souris) {
            panel.vue.sourisDedans = false
        }
        desaligner()
        repere.cacher()
        arreterSuivi()
        [ouverture, fermeture, changementApp, relanceSuivi, tacheReelle].forEach { $0?.cancel() }
        ouverture = nil
        fermeture = nil
        changementApp = nil
        survolDiffere = nil
        gesteVif = GesteVif()
        relanceSuivi = nil
        tacheReelle = nil
        oublierMaintien()
        oublierLanguette()
        oublierSansClic()
        oublierCases()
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
        // Sous la frise, seules les encoches sont au panneau.
        var cadre = panel.corps
        let bas = basFrise
        cadre.size.height = max(cadre.maxY, ouverts.pont) - bas
        cadre.origin.y = bas
        return BarresController.contient(cadre, point) || dansLaForme(point) || retenueParLeMur(point)
    }
}
