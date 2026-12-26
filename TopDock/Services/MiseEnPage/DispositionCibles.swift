import CoreGraphics

// MARK: - Cibles du glisser-déposer

extension ParametresMiseEnPage {
    /// Écart entre deux cibles voisines (7 pt : la poubelle ne se vise pas par mégarde depuis sa voisine).
    static let ecartCibles: CGFloat = 7
    /// Écart entre une cible et le bord de la pastille.
    static let bordCibles: CGFloat = 2

    /// Côté d'une cible : celui d'un logo.
    var largeurCible: CGFloat {
        tailleLogo
    }

    /// Place ajoutée à gauche pour `nombre` cibles : la cible, puis l'écart avec le numéro (4 pt).
    func placeGauche(_ nombre: Int) -> CGFloat {
        nombre > 0 ? CGFloat(nombre) * (largeurCible + 4) : 0
    }

    /// Place ajoutée à droite pour `nombre` cibles, bord compris.
    func placeDroite(_ nombre: Int) -> CGFloat {
        nombre > 0 ? CGFloat(nombre) * (largeurCible + Self.ecartCibles) + Self.bordCibles : 0
    }

    /// Abscisses des cibles depuis le bord gauche de la pastille ouverte de largeur `largeur` : à
    /// gauche de gauche à droite, à droite de droite à gauche (la première est au bord : la poubelle).
    func abscissesCibles(_ cibles: PlaceCibles, largeur: CGFloat) -> (gauche: [CGFloat], droite: [CGFloat]) {
        let pas = largeurCible + Self.ecartCibles
        let gauche = (0 ..< cibles.gauche).map { Self.bordCibles + CGFloat($0) * pas }
        let droite = (0 ..< cibles.droite).map { largeur - Self.bordCibles - largeurCible - CGFloat($0) * pas }
        return (gauche, droite)
    }

    /// Logos d'une pastille, cibles ouvertes comprises : disposés dans sa largeur sans les cibles,
    /// décalés de la place de gauche.
    func disposerLogos(_ nombre: Int, dans pastille: DispositionPastille) -> DispositionLogos {
        let parametres = pour(pastille)
        guard let cibles = pastille.cibles else {
            return parametres.disposerLogos(nombre, largeurPastille: pastille.largeur)
        }
        let gauche = placeGauche(cibles.gauche)
        let largeur = pastille.largeur - gauche - placeDroite(cibles.droite)
        return Self.decaler(parametres.disposerLogos(nombre, largeurPastille: largeur), de: gauche)
    }

    private static func decaler(_ logos: DispositionLogos, de dx: CGFloat) -> DispositionLogos {
        DispositionLogos(
            positions: logos.positions.map { $0 + dx },
            reste: logos.reste,
            positionReste: logos.positionReste.map { $0 + dx },
            decalage: logos.decalage + dx
        )
    }

    /// Ouvre les cibles dans la pastille `index` : elle s'élargit de leur place à gauche et à droite, ses
    /// voisines s'écartent, et ses logos gardent leur place à l'écran (la barre se décale de la place de
    /// gauche), sauf si la barre bute sur un bord de l'écran de largeur `largeurEcran` (ou de sa zone,
    /// de `debut` à `largeurEcran`, sur un écran à encoche). Renvoie `nil` si la pastille n'existe pas, si des cibles
    /// sont déjà ouvertes, ou s'il n'y a aucune cible.
    func ouvrirCibles(
        _ disposition: DispositionBarre,
        pastille index: Int,
        gauche: Int,
        droite: Int,
        largeurEcran: CGFloat,
        debut: CGFloat = 0
    ) -> DispositionBarre? {
        guard disposition.pastilles.indices.contains(index), gauche + droite > 0,
              disposition.pastilles.allSatisfy({ $0.cibles == nil })
        else {
            return nil
        }
        let placeG = placeGauche(gauche)
        let total = placeG + placeDroite(droite)
        var ouverte = disposition
        ouverte.largeur += total
        var pastille = disposition.pastilles[index]
        pastille.largeur += total
        pastille.logos = Self.decaler(pastille.logos, de: placeG)
        ouverte.pastilles[index] = pastille
        for rang in ouverte.pastilles.indices where rang > index {
            ouverte.pastilles[rang].x += total
        }
        if var bouton = ouverte.boutonAjout, bouton.apres >= index {
            bouton.x += total
            bouton.debutZone += total
            ouverte.boutonAjout = bouton
        }
        // Barre étendue qui remplit sa zone : ses voisines cèdent la place des cibles.
        let avant = ouverte.pastilles.map(\.largeur)
        resserrer(&ouverte, sauf: index, de: ouverte.largeur - (largeurEcran - debut))
        let cedees = zip(avant, ouverte.pastilles).map { $0 - $1.largeur }
        let voulu = disposition.x - placeG
        let x = max(debut, min(voulu, largeurEcran - ouverte.largeur)).rounded(.down)
        ouverte.x = x
        ouverte.pastilles[index].cibles = PlaceCibles(
            gauche: gauche,
            droite: droite,
            decalageBarre: x - disposition.x,
            cedees: cedees
        )
        return ouverte
    }

    /// Retire `exces` aux pastilles autres que `index`, jusqu'à leur largeur minimale, de la plus large à la
    /// plus étroite ; la rangée se resserre, ses logos se redisposent. Rien sans excès.
    private func resserrer(_ disposition: inout DispositionBarre, sauf index: Int, de exces: CGFloat) {
        var reste = exces.rounded(.up)
        guard reste > 0 else { return }
        let rangs = disposition.pastilles.indices.filter { $0 != index }
            .sorted { disposition.pastilles[$0].largeur > disposition.pastilles[$1].largeur }
        for rang in rangs where reste > 0 {
            let cede = min(reste, max(0, disposition.pastilles[rang].largeur - largeurMinPastille))
            guard cede > 0 else { continue }
            let nombre = disposition.pastilles[rang].logos.positions.count + disposition.pastilles[rang].logos.reste
            disposition.pastilles[rang].largeur -= cede
            disposition.pastilles[rang].logos = disposerLogos(nombre, dans: disposition.pastilles[rang])
            reste -= cede
        }
        enchainer(&disposition)
    }

    /// Referme les cibles ouvertes par `ouvrirCibles` : la pastille reprend sa largeur, ses logos (au
    /// nombre qu'elle montre maintenant) leur disposition, la barre sa place. `nil` sans cibles.
    func fermerCibles(_ disposition: DispositionBarre) -> DispositionBarre? {
        guard let index = disposition.pastilles.firstIndex(where: { $0.cibles != nil }),
              let cibles = disposition.pastilles[index].cibles
        else {
            return nil
        }
        let total = placeGauche(cibles.gauche) + placeDroite(cibles.droite)
        var fermee = disposition
        fermee.largeur -= total
        fermee.x -= cibles.decalageBarre
        var pastille = disposition.pastilles[index]
        let nombre = pastille.logos.positions.count + pastille.logos.reste
        pastille.largeur -= total
        pastille.cibles = nil
        pastille.logos = disposerLogos(nombre, largeurPastille: pastille.largeur)
        fermee.pastilles[index] = pastille
        for rang in fermee.pastilles.indices where rang > index {
            fermee.pastilles[rang].x -= total
        }
        if var bouton = fermee.boutonAjout, bouton.apres >= index {
            bouton.x -= total
            bouton.debutZone -= total
            fermee.boutonAjout = bouton
        }
        rendre(cibles.cedees, a: &fermee)
        return fermee
    }

    /// Rend à chaque pastille ce qu'elle a cédé à l'ouverture des cibles. Rien si des pastilles sont arrivées ou
    /// parties entre-temps : les rangs ne sont plus les mêmes.
    private func rendre(_ cedees: [CGFloat], a disposition: inout DispositionBarre) {
        guard cedees.count == disposition.pastilles.count, cedees.contains(where: { $0 > 0 }) else { return }
        for (rang, cedee) in cedees.enumerated() where cedee > 0 {
            let logos = disposition.pastilles[rang].logos
            disposition.pastilles[rang].largeur += cedee
            disposition.pastilles[rang].logos = disposerLogos(
                logos.positions.count + logos.reste,
                dans: disposition.pastilles[rang]
            )
        }
        enchainer(&disposition)
    }
}
