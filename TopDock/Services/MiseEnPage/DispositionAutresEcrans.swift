import CoreGraphics

// MARK: - Pastilles des autres écrans (bureaux unifiés)

extension ParametresMiseEnPage {
    /// Les pastilles d'autres écrans (`logos` : leurs logos) ajoutées au bout de la barre `disposition`,
    /// sans toucher aux siennes : à leur largeur de confort, ou à leur part de la place posée pour elles
    /// (`PlacesParties.ecrans`), puis rétrécies ensemble jusqu'à la largeur minimale ; celles qui ne tiennent
    /// toujours pas, en partant de la fin, ne sont pas montrées. Rend la disposition et le nombre de pastilles
    /// ajoutées (0 : aucune). Pur.
    func ajouterPastilles(
        _ disposition: DispositionBarre,
        logos: [Int],
        place: PlaceBarre
    ) -> (disposition: DispositionBarre, ajoutees: Int) {
        let gauche = place.bordGauche(marge: disposition.marge)
        let droite = place.bordDroit(marge: disposition.marge)
        let libre = droite - gauche - disposition.largeur
        for nombre in stride(from: logos.count, through: 1, by: -1) {
            let retenus = Array(logos.prefix(nombre))
            // La place posée vaut pour toutes : moins de pastilles n'en ont pas plus chacune.
            let posee = nombre == logos.count ? placesParties.ecrans : nil
            let voulues = posee.map { largeursRemplies(.ecrans, logos: retenus, place: $0) }
                ?? retenus.map(largeurConfort)
            let dispo = libre - CGFloat(nombre) * ecartPastilles
            let part = (dispo / CGFloat(nombre)).rounded(.down)
            guard part >= largeurMinPastille else { continue }
            let largeurs = voulues.reduce(0, +) <= dispo ? voulues : voulues.map { min($0, part) }
            var avec = disposition
            var x = disposition.largeur - Self.bordInterieur + ecartPastilles
            for (rang, largeur) in largeurs.enumerated() {
                let logos = disposerLogos(logos[rang], largeurPastille: largeur)
                avec.pastilles.append(DispositionPastille(x: x, largeur: largeur, logos: logos))
                x += largeur + ecartPastilles
            }
            avec.largeur = x - ecartPastilles + Self.bordInterieur
            let centre = place.centre(largeur: avec.largeur)
            avec.x = max(gauche, min(droite - avec.largeur, centre))
            return (avec, nombre)
        }
        return (disposition, 0)
    }

    /// Les pastilles de `logos` insérées au rang `rang`, sans déplacer celles d'avant (la souris est sur la
    /// barre) ; la barre grandit vers la droite jusqu'à `limite`, abscisse à l'écran. Autant de pastilles
    /// qu'il en tient, à leur largeur (leur part de la place `posee` quand toutes tiennent) si possible, sinon à la
    /// largeur minimale. Rend la disposition et le nombre de pastilles ajoutées. Pur.
    func insererPastilles(
        _ disposition: DispositionBarre,
        logos: [Int],
        rang: Int,
        limite: CGFloat,
        posee: CGFloat? = nil
    ) -> (disposition: DispositionBarre, ajoutees: Int) {
        guard rang <= disposition.pastilles.count else { return (disposition, 0) }
        let libre = limite - disposition.x - disposition.largeur
        for nombre in stride(from: logos.count, through: 1, by: -1) {
            let dispo = libre - CGFloat(nombre) * ecartPastilles
            let plancher = CGFloat(nombre) * largeurMinPastille
            guard plancher <= dispo else { continue }
            let largeurs = largeursRevelees(
                Array(logos.prefix(nombre)),
                toutes: nombre == logos.count,
                posee: posee,
                dispo: dispo
            )
            var avec = disposition
            let suivantes = Array(avec.pastilles[rang...])
            avec.pastilles.removeSubrange(rang...)
            var x = avec.pastilles.last.map { $0.x + $0.largeur + ecartPastilles } ?? Self.bordInterieur
            for (numero, largeur) in largeurs.enumerated() {
                let logos = disposerLogos(logos[numero], largeurPastille: largeur)
                avec.pastilles.append(DispositionPastille(x: x, largeur: largeur, logos: logos))
                x += largeur + ecartPastilles
            }
            for var suivante in suivantes {
                suivante.x = x
                avec.pastilles.append(suivante)
                x += suivante.largeur + ecartPastilles
            }
            avec.largeur = x - ecartPastilles + Self.bordInterieur
            return (avec, nombre)
        }
        return (disposition, 0)
    }

    /// Les pastilles de `logos` avant toutes les autres, qui gardent leur place à l'écran : la barre grandit
    /// vers la gauche jusqu'à `debut`. Celles qui ne tiennent pas, les plus loin, restent hors de la barre.
    /// `posee` : comme pour `insererPastilles`. Pur.
    func insererAGauche(
        _ disposition: DispositionBarre,
        logos: [Int],
        debut: CGFloat,
        posee: CGFloat? = nil
    ) -> (disposition: DispositionBarre, ajoutees: Int) {
        let libre = disposition.x - debut
        for nombre in stride(from: logos.count, through: 1, by: -1) {
            let retenus = Array(logos.suffix(nombre))
            let dispo = libre - CGFloat(nombre) * ecartPastilles
            guard CGFloat(nombre) * largeurMinPastille <= dispo else { continue }
            let largeurs = largeursRevelees(retenus, toutes: nombre == logos.count, posee: posee, dispo: dispo)
            let decalage = largeurs.reduce(0, +) + CGFloat(nombre) * ecartPastilles
            var avec = disposition
            var x = Self.bordInterieur
            let nouvelles = zip(retenus, largeurs).map { logos, largeur in
                defer { x += largeur + ecartPastilles }
                return DispositionPastille(
                    x: x,
                    largeur: largeur,
                    logos: disposerLogos(logos, largeurPastille: largeur)
                )
            }
            avec.pastilles = nouvelles + disposition.pastilles.map { pastille in
                var pastille = pastille
                pastille.x += decalage
                return pastille
            }
            avec.x -= decalage
            avec.largeur += decalage
            return (avec, nombre)
        }
        return (disposition, 0)
    }

    /// Largeurs des pastilles d'autres écrans qu'un survol fait apparaître, dans `dispo` (leurs écarts déduits) :
    /// leur part de la place posée pour elles (un endroit tiré pendant un survol) quand elles y sont toutes, serrée
    /// s'il le faut jusqu'à leur contenu ; sinon la place de leurs logos ; sinon la largeur minimale.
    private func largeursRevelees(_ logos: [Int], toutes: Bool, posee: CGFloat?, dispo: CGFloat) -> [CGFloat] {
        let ecarts = CGFloat(max(0, logos.count - 1)) * ecartPastilles
        if toutes, let posee {
            let remplies = largeursRemplies(.ecrans, logos: logos, place: min(posee, dispo + ecarts))
            if remplies.reduce(0, +) <= dispo {
                return remplies
            }
        }
        let contenu = logos.map { max(minimumVoulu, largeurContenu($0)) }
        return contenu.reduce(0, +) <= dispo ? contenu : Array(repeating: largeurMinPastille, count: logos.count)
    }
}
