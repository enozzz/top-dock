import AppKit

// MARK: - Miniatures : aperçu taille réelle et clics

extension Apercus {
    /// Survol d'une miniature : aperçu taille réelle après une pause, avec une capture en taille réelle
    /// seulement (jamais une miniature agrandie). Un aperçu déjà montré reste entre deux miniatures (l'écart
    /// de 8 pt ne le fait plus clignoter) et la voisine le remplace sans nouvelle pause, dès que sa capture
    /// arrive ; il s'en va hors du panneau (`quitterPanneau`).
    func survolerMiniature(_ survolee: Int?) {
        // Fenêtre fermée ou qui va l'être (miniature estompée) : comme entre deux miniatures.
        let rang = survolee.flatMap { inerte($0) ? nil : $0 }
        entrerPanneau()
        reperer(rang)
        iconesAlignees.survoler(rang.flatMap { elements[safe: $0]?.fenetre.id })
        suivreSansClic(rang)
        tacheReelle?.cancel()
        tacheReelle = nil
        guard tailleReelle, let rang, let ouverts, rang < elements.count else {
            if tailleReelle, rang == nil {
                // Entre deux miniatures : l'aperçu montré reste, une capture attendue est oubliée.
                dependances.captures.demander([], qualite: .reelle)
            } else {
                cacherReel()
            }
            return
        }
        let fenetre = elements[rang].fenetre
        // Retour sur la miniature déjà montrée : rien à refaire.
        if reel.isVisible, reel.fenetre == fenetre.id {
            dependances.captures.demander([], qualite: .reelle)
            return
        }
        guard let cadreHaut = cadres[fenetre.id] else {
            cacherReel()
            return
        }
        let cadre = Self.cadreAppKit(cadreHaut, ecran: ouverts.ecran)
        let ecran = ouverts.ecran.identifiant
        let bureau = bureauDe[fenetre.id] ?? ouverts.contenu.bureau
        let bureauAffiche = dependances.bureauAffiche
        let surSonBureau = tailleReelleSurSonBureau
        let sonEcran = ailleurs[fenetre.id]?.ecran ?? ouverts.contenu.ecranAutre ?? ecran
        let demande = DemandeCapture(
            fenetre: fenetre.id,
            bureauAffiche: { surSonBureau || bureauAffiche(sonEcran, bureau) },
            recue: { [weak self] capture in self?.montrerReel(capture, fenetre: fenetre, rang: rang, cadre: cadre) },
            manquee: { [weak self] in
                // Aucune image de la voisine : l'aperçu d'une autre fenêtre ne reste pas sous la souris.
                guard let self, panel.vue.survolee == rang, reel.fenetre != fenetre.id else { return }
                reel.cacher()
                panel.vue.retenir(nil)
            }
        )
        // Un aperçu est montré : la voisine le remplace après un court arrêt, pas une nouvelle pause.
        tacheReelle = apres(reel.isVisible ? delais.voisine : delais.tailleReelle) { [weak self] in
            guard let self else { return }
            tacheReelle = nil
            if tailleReelleSurSonBureau {
                visiterBureau?(bureau, sonEcran)
            }
            dependances.captures.demander([demande], qualite: .reelle)
        }
    }

    /// Capture en taille réelle reçue : montrée si la souris est toujours sur cette miniature.
    private func montrerReel(_ capture: CaptureFenetre, fenetre: Fenetre, rang: Int, cadre: CGRect) {
        guard panel.vue.survolee == rang, elements.indices.contains(rang), elements[rang].fenetre == fenetre,
              !inerte(rang)
        else {
            return
        }
        reel.montrer(capture.image, fenetre: fenetre.id, cadre: cadre, ancienne: capture.ancienne, anime: true)
        // Sa miniature reste en surbrillance tant que l'aperçu est montré, souris entre deux miniatures comprise.
        panel.vue.retenir(rang)
    }

    func cacherReel() {
        tacheReelle?.cancel()
        tacheReelle = nil
        dependances.captures.demander([], qualite: .reelle)
        reel.cacher()
        panel.vue.retenir(nil)
        // Sur son bureau pour le bureau même : la visite tient tant que la souris reste sur son aperçu.
        if bureauVisite == nil {
            finirVisite?(nil)
        }
        reprendreAccueil()
    }

    /// Clic sur une miniature : tout se referme, et la fenêtre passe au premier plan ; montrée en taille réelle,
    /// son image reste à sa place jusqu'à ce qu'elle y soit (`relayerReel`).
    /// Sur le point d'être fermée, elle reste ouverte, et rien d'autre ne se passe.
    func cliquer(_ rang: Int) {
        guard let ouverts, rang < elements.count, !disparue(rang), !annulerFermeture(rang) else { return }
        let fenetre = elements[rang].fenetre
        let bureau = bureauDe[fenetre.id] ?? ouverts.contenu.bureau
        relayerReel(fenetre.id)
        // Le clic va sur ce bureau : son écran ne fait pas l'aller-retour.
        finirVisite?(ailleurs[fenetre.id]?.ecran ?? ouverts.contenu.ecranAutre ?? ouverts.ecran.identifiant)
        fermer()
        clic?(fenetre, ouverts.ecran.identifiant, bureau)
    }

    /// Clic du milieu sur une miniature : l'action réglée pour le clic du milieu sur un logo, sur cette fenêtre
    /// (la fermer, par défaut : dans une icône réunie, la seule façon d'en viser une précise sans menu).
    /// Sur une fenêtre qui va se fermer, il l'annule.
    func cliquerMilieu(_ rang: Int) {
        guard let ouverts, rang < elements.count, !disparue(rang), !annulerFermeture(rang) else { return }
        let fenetre = elements[rang].fenetre
        if clicMilieu?(fenetre, ouverts.ecran.identifiant, bureauDe[fenetre.id] ?? ouverts.contenu.bureau) == true {
            cliquer(rang)
        }
    }

    /// Clic droit sur une miniature : le menu du logo de cette fenêtre (`point` : coordonnées de la vue).
    func cliquerDroit(_ rang: Int, point: NSPoint) {
        guard let ouverts, rang < elements.count, !disparue(rang) else { return }
        let cadre = panel.corps
        let ecran = CGPoint(x: cadre.minX + point.x, y: cadre.maxY - point.y)
        let fenetre = elements[rang].fenetre
        clicDroit?(fenetre, ouverts.ecran.identifiant, bureauDe[fenetre.id] ?? ouverts.contenu.bureau, ecran)
    }
}
