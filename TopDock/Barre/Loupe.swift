import CoreGraphics

/// Effet loupe façon Dock : les logos grossissent selon leur distance à la souris
/// (jusqu'à `agrandissementMax` pour le logo pointé, sur un rayon de deux à trois logos),
/// et leurs voisins s'écartent pour ne pas se recouvrir.
struct Loupe: Equatable, Sendable {
    var agrandissementMax: CGFloat = 2
    /// Rayon d'influence, en nombre de logos.
    var rayonLogos: CGFloat = 2.5
    /// La loupe suit la souris sur toutes les pastilles (réglage « Logos des autres bureaux actifs »),
    /// pas seulement celle du bureau affiché.
    var surToutes = false

    /// Écart entre le bas d'un logo agrandi et la bulle du titre.
    static let ecartBulle: CGFloat = 4
    /// Hauteur de la bulle du titre.
    static let hauteurBulle: CGFloat = 18
    /// Marge sous la bulle, dans la fenêtre agrandie.
    static let margeSousBulle: CGFloat = 4

    /// Cadres agrandis des logos (abscisses depuis le bord de la pastille). Les logos grossissent
    /// vers le bas : le haut de chaque logo reste en place.
    ///
    /// La rangée agrandie reste calée sur la souris, puis est décalée (sans saut) pour rester dans
    /// `zone` si elle y tient, ou pour la couvrir si elle est plus large ; enfin elle est gardée
    /// de la même façon dans `limite` (la fenêtre de la barre, qui couperait les logos).
    ///
    /// - Parameters:
    ///   - positions: abscisse de chaque logo au repos.
    ///   - haut: ordonnée du haut des logos (y vers le bas).
    ///   - pointeur: abscisse de la souris.
    ///   - zone: place des logos dans la pastille.
    ///   - limite: bords de la fenêtre, dans les mêmes coordonnées.
    ///   - blocs: bloc de chaque logo (vide : aucun). Des logos voisins du même bloc (un groupe) sont
    ///     soudés : même agrandissement, celui de leur point le plus proche de la souris, donc aucune
    ///     vague entre eux, et leurs écarts gardés.
    func cadres(
        positions: [CGFloat],
        taille: CGFloat,
        ecart: CGFloat,
        haut: CGFloat,
        pointeur: CGFloat,
        zone: ClosedRange<CGFloat>? = nil,
        limite: ClosedRange<CGFloat>? = nil,
        blocs: [Int?] = []
    ) -> [CGRect] {
        guard !positions.isEmpty else { return [] }
        let rayon = rayonLogos * (taille + ecart)
        let centres = positions.map { $0 + taille / 2 }
        let proximites = Self.souder(
            centres.map { Self.proximite(abs(pointeur - $0), rayon: rayon) },
            centres: centres,
            blocs: blocs,
            pointeur: pointeur,
            rayon: rayon
        )
        let tailles = proximites.map { taille * (1 + (agrandissementMax - 1) * $0) }

        // Disposition agrandie avec le même pas que les logos au repos. Des logos au repos qui se
        // chevauchent (espace négatif) se séparent près de la souris : plus de recouvrement dès qu'un
        // des deux voisins est au tiers de son agrandissement, et rien ne bouge loin de la souris.
        let pasRepos = positions.count > 1 ? positions[1] - positions[0] : taille + ecart
        let espace = pasRepos - taille
        var nouveauxCentres: [CGFloat] = []
        var x: CGFloat = 0
        for (rang, taille) in tailles.enumerated() {
            nouveauxCentres.append(x + taille / 2)
            let voisin = rang + 1 < proximites.count ? proximites[rang + 1] : 0
            let separation = min(1, 3 * max(proximites[rang], voisin))
            x += taille + (espace >= 0 ? espace : espace * (1 - separation))
        }

        // Le point sous la souris reste sous la souris : on cale la nouvelle disposition sur lui.
        let ancre = Self.interpoler(pointeur, de: centres, vers: nouveauxCentres)
        var decalage = pointeur - ancre
        if let premier = nouveauxCentres.first, let dernier = nouveauxCentres.last,
           let taillePremier = tailles.first, let tailleDernier = tailles.last
        {
            let debut = premier - taillePremier / 2 + decalage
            let fin = dernier + tailleDernier / 2 + decalage
            var correction = zone.map { Self.garder(debut ... fin, dans: $0) } ?? 0
            if let limite {
                correction += Self.garder((debut + correction) ... (fin + correction), dans: limite)
            }
            decalage += correction
        }
        return zip(nouveauxCentres, tailles).map { centre, taille in
            CGRect(x: centre + decalage - taille / 2, y: haut, width: taille, height: taille)
        }
    }

    /// Proximité de la souris à `distance` : 1 dessus, 0 au-delà du rayon, en cosinus entre les deux.
    private static func proximite(_ distance: CGFloat, rayon: CGFloat) -> CGFloat {
        guard distance < rayon else { return 0 }
        return (cos(distance / rayon * .pi) + 1) / 2
    }

    /// Chaque suite de logos voisins du même bloc prend une seule proximité : celle de son segment (du
    /// centre du premier au centre du dernier), nulle distance quand la souris est entre eux. Continue
    /// quand la souris bouge : aucun saut à l'entrée ni à la sortie du bloc.
    static func souder(
        _ proximites: [CGFloat],
        centres: [CGFloat],
        blocs: [Int?],
        pointeur: CGFloat,
        rayon: CGFloat
    ) -> [CGFloat] {
        guard blocs.count == proximites.count else { return proximites }
        var soudees = proximites
        var debut = 0
        while debut < blocs.count {
            guard let bloc = blocs[debut] else {
                debut += 1
                continue
            }
            var fin = debut
            while fin + 1 < blocs.count, blocs[fin + 1] == bloc {
                fin += 1
            }
            if fin > debut {
                let distance = max(0, centres[debut] - pointeur, pointeur - centres[fin])
                let commune = proximite(distance, rayon: rayon)
                for rang in debut ... fin {
                    soudees[rang] = commune
                }
            }
            debut = fin + 1
        }
        return soudees
    }

    /// Décalage qui garde `rangee` dans `bornes` si elle y tient, ou qui lui fait couvrir `bornes`
    /// si elle est plus large ; nul si c'est déjà le cas. Continu : pas de saut quand la souris bouge.
    static func garder(_ rangee: ClosedRange<CGFloat>, dans bornes: ClosedRange<CGFloat>) -> CGFloat {
        let versLaGauche = bornes.upperBound - rangee.upperBound
        let versLaDroite = bornes.lowerBound - rangee.lowerBound
        return min(max(0, min(versLaGauche, versLaDroite)), max(versLaGauche, versLaDroite))
    }

    /// Place à ajouter sous la barre de menus pour la pastille étendue par la loupe (ses logos agrandis
    /// et le verre autour d'elle), puis la bulle du titre.
    /// Reprend le placement vertical de `BarreVue.appliquer` (`ParametresMiseEnPage.verticale`, au pixel près sur un
    /// écran de densité `echelle`), logos centrés dans leur pastille, qui descend de leur agrandissement
    /// (`VagueLoupe.descenteMax`).
    /// `avecBulle` faux : sans la place de la bulle (masquée tant que le panneau des aperçus est ouvert).
    static func hauteurSousBarre(
        parametres: ParametresMiseEnPage,
        agrandissement: CGFloat,
        hauteurBarre: CGFloat,
        echelle: CGFloat,
        avecBulle: Bool = true
    ) -> CGFloat {
        let bas = basPastilleEtendue(
            parametres: parametres,
            agrandissement: agrandissement,
            hauteurBarre: hauteurBarre,
            echelle: echelle
        ) + (avecBulle ? ecartBulle + hauteurBulle + margeSousBulle : ParametresMiseEnPage.bordInterieur)
        return max(0, (bas - hauteurBarre).rounded(.up))
    }

    /// Bas de la pastille sous la souris, étendue par la loupe, depuis le haut de la barre de menus.
    static func basPastilleEtendue(
        parametres: ParametresMiseEnPage,
        agrandissement: CGFloat,
        hauteurBarre: CGFloat,
        echelle: CGFloat
    ) -> CGFloat {
        parametres.verticale(hauteurBarre: hauteurBarre, echelle: echelle).hautPastilles
            + parametres.hauteurPastille + parametres.tailleLogo * max(0, agrandissement - 1)
    }

    /// Position dans la nouvelle disposition du point `valeur` de l'ancienne.
    static func interpoler(_ valeur: CGFloat, de anciens: [CGFloat], vers nouveaux: [CGFloat]) -> CGFloat {
        guard anciens.count > 1 else { return nouveaux[0] + (valeur - anciens[0]) }
        if valeur <= anciens[0] {
            return nouveaux[0] - (anciens[0] - valeur)
        }
        if let dernier = anciens.last, valeur >= dernier, let nouveauDernier = nouveaux.last {
            return nouveauDernier + (valeur - dernier)
        }
        let index = (anciens.firstIndex { $0 > valeur } ?? anciens.count) - 1
        let fraction = (valeur - anciens[index]) / (anciens[index + 1] - anciens[index])
        return nouveaux[index] + fraction * (nouveaux[index + 1] - nouveaux[index])
    }
}
