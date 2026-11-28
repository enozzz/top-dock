import CoreGraphics

// MARK: - Étagère des apps sans fenêtre

extension ParametresMiseEnPage {
    /// Les mêmes réglages pour l'étagère : pas de numéro, ses icônes partent près de son bord.
    private var etagere: ParametresMiseEnPage {
        var etagere = self
        etagere.sansNumero = true
        etagere.logosAGauche = true
        return etagere
    }

    /// Réglages d'une pastille : ceux de l'étagère pour une pastille sans numéro.
    func pour(_ pastille: DispositionPastille) -> ParametresMiseEnPage {
        pastille.sansNumero ? etagere : self
    }

    /// Largeur de l'étagère qui montre `logos` apps sans chevauchement.
    func largeurEtagere(_ logos: Int) -> CGFloat {
        etagere.largeurPourLogos(logos)
    }

    /// La plus petite étagère : son « +n » seul.
    static var largeurEtagereMin: CGFloat {
        2 * finPastille + largeurPlusN
    }

    /// Largeur voulue de l'étagère : sa place posée (`PlacesParties.etagere`), même plus large que ses apps, sinon
    /// celle qui les montre toutes.
    func largeurEtagereVoulue(_ logos: Int) -> CGFloat {
        placesParties.etagere.map { place in
            let bornes = bornesPartie(.etagere, logos: [logos])
            return min(max(place, bornes.lowerBound), bornes.upperBound).rounded(.down)
        } ?? largeurEtagere(logos)
    }

    /// L'étagère ajoutée au bout de la barre `disposition`, sans toucher aux pastilles : à sa largeur voulue
    /// (`largeurEtagereVoulue`), puis ses icônes chevauchées, puis le seul « +n » ; `nil` s'il n'y a pas même la
    /// place du « +n ». La rangée reste centrée (décalée vers le côté qui a de la place), dans les bornes de sa marge.
    func ajouterEtagere(_ disposition: DispositionBarre, logos: Int, place: PlaceBarre) -> DispositionBarre? {
        guard logos > 0 else { return nil }
        let gauche = place.bordGauche(marge: disposition.marge)
        let droite = place.bordDroit(marge: disposition.marge)
        let libre = (droite - gauche - disposition.largeur - ecartPastilles).rounded(.down)
        let entiere = largeurEtagereVoulue(logos)
        let largeur = min(entiere, libre)
        // Une seule petite app tient parfois en moins que le « +n » seul.
        guard largeur >= min(entiere, Self.largeurEtagereMin) else { return nil }
        var avec = disposition
        let x = disposition.largeur - Self.bordInterieur + ecartPastilles
        avec.pastilles.append(DispositionPastille(
            x: x,
            largeur: largeur,
            logos: etagere.disposerLogos(logos, largeurPastille: largeur),
            sansNumero: true
        ))
        avec.largeur = x + largeur + Self.bordInterieur
        let centre = place.centre(largeur: avec.largeur)
        avec.x = max(gauche, min(droite - avec.largeur, centre))
        return avec
    }
}
