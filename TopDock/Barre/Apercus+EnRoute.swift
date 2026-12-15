import AppKit

/// Bureaux côte à côte : la souris qui descend en biais d'une pastille vers ses aperçus traverse sa pastille ou la
/// voisine sans que la rangée ni les aperçus bougent ; arrêtée sur la barre, ou si elle n'y va plus, ils la suivent.
/// D'un geste vif presque à plat, rien ne la distingue de la souris qui parcourt les pastilles : tout la suit, et
/// l'aperçu visé revient à l'arrivée sur le panneau (`rattraperGesteVif`).
extension Apercus {
    /// Mêmes aperçus : la rangée glisse vers la pastille du logo et la suit sous la souris, sauf en route vers eux.
    func suivreMemesApercus(_ logo: LogoSurvole, ouverts: LogoSurvole, loupe: Bool, trajet: TrajetSouris?) {
        changementApp?.cancel()
        changementApp = nil
        survolDiffere = nil
        if retenirEnRoute(logo, ouverts: ouverts, loupe: loupe, trajet: trajet) {
            return
        }
        suivrePastille(logo, ouverts: ouverts)
        panel.vue.marquer(logo.marque ? elements.firstIndex { $0.fenetre.id == logo.fenetre.id } : nil)
        panel.vue.regler(visee: visee)
        suivreCurseur(logo.ancre)
        viserCase()
    }

    /// Mêmes aperçus, la souris en route vers eux (`enRouteVersLesApercus`) : la rangée ne glisse pas (elle ne suit
    /// pas non plus la souris, `suivreSouris`). Un logo traversé de leur pastille ne l'y ramène pas, et la pastille
    /// voisine traversée en route ne les emmène qu'arrêtée dessus, après la visée. Vrai si le survol s'arrête là.
    private func retenirEnRoute(
        _ logo: LogoSurvole,
        ouverts: LogoSurvole,
        loupe: Bool,
        trajet: TrajetSouris?
    ) -> Bool {
        guard let trajet, enRouteVersLesApercus(trajet) else { return false }
        if ouverts.autrePastille(que: logo) {
            suivreApresLaVisee(logo, loupe: loupe, trajet: trajet)
        } else {
            panel.vue.marquer(logo.marque ? elements.firstIndex { $0.fenetre.id == logo.fenetre.id } : nil)
        }
        return true
    }

    /// Mêmes aperçus, pastille traversée en allant vers eux : ils la suivent si la souris y est encore après la
    /// visée (annulée si elle entre sur le panneau), ou dès qu'elle n'y va plus ou s'y arrête (`suivreSouris`).
    private func suivreApresLaVisee(_ logo: LogoSurvole, loupe: Bool, trajet: TrajetSouris) {
        let bureau = logo.contenu.bureau
        journal?("aperçus : pastille du bureau \(bureau) traversée vers les aperçus (\(Self.decrire(trajet))), visée")
        survolDiffere = (logo, loupe)
        changementApp = apres(delais.visee) { [weak self] in
            self?.suivreDiffere(raison: "après la visée")
        }
    }

    /// La pastille traversée en route (`survolDiffere`), si la souris y est encore : les aperçus la suivent.
    private func suivreDiffere(raison: String) {
        guard let differe = survolDiffere, differe.logo == logo, changementApp != nil else { return }
        changementApp?.cancel()
        changementApp = nil
        survolDiffere = nil
        journal?("aperçus : pastille du bureau \(differe.logo.contenu.bureau) suivie (\(raison))")
        survoler(differe.logo, loupe: differe.loupe)
    }

    /// Vitesse et angle du trajet, pour le journal.
    static func decrire(_ trajet: TrajetSouris) -> String {
        let vitesse = trajet.vitesse.map { "\(Int($0)) pt/s" } ?? "vitesse inconnue"
        return vitesse + ", " + (trajet.angle.map { "\($0)°" } ?? "angle inconnu")
    }

    /// La souris a bougé sur la barre, à l'abscisse `abscisse` (écran) que la rangée peut suivre (`nil` : aucune).
    /// La rangée la suit, sauf quand elle descend en biais vers les aperçus (`enRouteVersLesApercus`) : en route, la
    /// souris traverse sa pastille ou la voisine, et la rangée glissait sous elle le temps qu'elle arrive (l'aperçu
    /// visé partait, un aperçu voisin venait à sa place). Arrêtée là, toujours sur la barre, elle y est restée : la
    /// rangée la rejoint un peu après la visée (`relance`), après les aperçus d'une pastille où elle s'est arrêtée
    /// (`suivreApresLaVisee`, qui les met au milieu de sa pastille). Si elle n'y va plus (elle ralentit, remonte), la
    /// pastille traversée et la rangée la suivent aussitôt.
    func suivreSouris(_ abscisse: CGFloat?, trajet: TrajetSouris) {
        relanceSuivi?.cancel()
        relanceSuivi = nil
        noterGesteVif(dansLaBande: abscisse != nil, trajet: trajet)
        guard let abscisse else { return }
        guard enRouteVersLesApercus(trajet) else {
            suivreDiffere(raison: "n'y va plus, " + Self.decrire(trajet))
            suivreCurseur(abscisse)
            return
        }
        relanceSuivi = apres(delais.visee + Self.relance) { [weak self] in
            guard let self, logo != nil else { return }
            relanceSuivi = nil
            suivreCurseur(abscisse)
        }
    }

    /// Écart entre la visée et le moment où la rangée rejoint la souris arrêtée sur la barre (`suivreSouris`).
    static let relance: Duration = .milliseconds(20)

    /// La souris va vers les aperçus : elle descend en biais vers le panneau (`TrajetSouris.versLePanneau`).
    func enRouteVersLesApercus(_ trajet: TrajetSouris) -> Bool {
        trajet.versLePanneau(panel.corps)
    }
}
