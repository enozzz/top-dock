import CoreGraphics

/// Pastilles voulues dans une barre : `presentes` donne, pour chacune, son rang actuel (`nil` : elle entre).
struct PastillesEntrantes {
    var presentes: [Int?]
    var logos: [Int]
    /// L'étagère, qui a sa propre largeur minimale.
    var sansNumero: [Bool]
}

/// Défilement sur une barre étendue qui manque de place, entre le défilement et le zoom : le curseur coupe la
/// barre en deux, un côté se déploie, l'autre se comprime. Ce qui bute sur le bord de la zone y reste collé et
/// la compression gagne vers le milieu ; rien ne sort jamais de la zone. Logique pure.
enum OndeBarre {
    /// Largeurs après le passage de `quantite` points vers le début de la liste (le côté qui se déploie).
    ///
    /// Les pastilles se déploient depuis le bord du côté déployé vers le milieu. Celles après `coupure` et celle
    /// sous le curseur (`coupure`) se compriment, depuis l'autre bord vers le milieu : sous le curseur, on réduit
    /// d'abord. Une fois le côté déployé entier, le déploiement continue au-delà du milieu, jusqu'à l'autre bord.
    /// `libre` : place vide de la zone, prise avant de comprimer quoi que ce soit.
    static func transferer(
        _ largeurs: [CGFloat],
        limites: (minimums: [CGFloat], maximums: [CGFloat]),
        coupure: Int,
        quantite: CGFloat,
        libre: CGFloat
    ) -> [CGFloat] {
        var resultat = largeurs
        var reste = quantite
        var vide = libre
        let (minimums, maximums) = limites
        while reste > 0 {
            guard let receveuse = resultat.indices.first(where: { resultat[$0] < maximums[$0] }) else { break }
            var prise = min(reste, maximums[receveuse] - resultat[receveuse])
            if vide > 0 {
                prise = min(prise, vide)
                vide -= prise
            } else {
                let debut = min(max(coupure, receveuse + 1), resultat.count)
                guard let source = (debut ..< resultat.count).last(where: { resultat[$0] > minimums[$0] }) else {
                    break
                }
                prise = min(prise, resultat[source] - minimums[source])
                resultat[source] -= prise
            }
            resultat[receveuse] += prise
            reste -= prise
        }
        return resultat
    }
}

extension ParametresMiseEnPage {
    /// La barre après un défilement de `delta` points : positif, le contenu est poussé vers la droite (la gauche se
    /// déploie, la droite se comprime). `pivot` : abscisse du curseur depuis le bord de l'écran. `zone` : ce que la
    /// barre ne quitte jamais. `nil` si rien ne change, en particulier si tout est déjà montré en entier.
    func defiler(
        _ disposition: DispositionBarre,
        logos: [Int],
        pivot: CGFloat,
        delta: CGFloat,
        zone: ClosedRange<CGFloat>
    ) -> DispositionBarre? {
        let pastilles = disposition.pastilles
        guard delta != 0, logos.count == pastilles.count, !pastilles.isEmpty else { return nil }
        let minimums = pastilles.map { pour($0).largeurMinPastille }
        let maximums = zip(pastilles, logos).map { max($0.largeur, pour($0).largeurPourLogos($1)) }
        let largeurs = pastilles.map(\.largeur)
        guard largeurs != maximums else { return nil }
        let rangPivot = pastilles.firstIndex { disposition.x + $0.x + $0.largeur + ecartPastilles / 2 > pivot }
            ?? pastilles.count - 1
        let libre = max(0, zone.upperBound - zone.lowerBound - disposition.largeur).rounded(.down)
        // Toujours vu depuis le côté qui se déploie, en tête de liste.
        let versDroite = delta > 0
        let orientees: ([CGFloat]) -> [CGFloat] = { versDroite ? $0 : $0.reversed() }
        let neuves = orientees(OndeBarre.transferer(
            orientees(largeurs),
            limites: (orientees(minimums), orientees(maximums)),
            coupure: versDroite ? rangPivot : pastilles.count - 1 - rangPivot,
            quantite: abs(delta),
            libre: libre
        ))
        var nouvelle = avecLargeurs(disposition, largeurs: neuves, logos: logos)
        // Le côté comprimé va vers son bord, puis y reste collé ; l'autre prend ce qui reste.
        let voulu = versDroite
            ? min(zone.upperBound, disposition.x + disposition.largeur + delta) - nouvelle.largeur
            : max(zone.lowerBound, disposition.x + delta)
        // Point entier : une zone à encoche peut avoir des bornes fractionnaires.
        nouvelle.x = max(zone.lowerBound.rounded(.up), min(voulu, zone.upperBound - nouvelle.largeur).rounded(.down))
        return nouvelle == disposition ? nil : nouvelle
    }

    /// La même barre aux largeurs données : la même abscisse, le « + » après sa pastille.
    func avecLargeurs(_ disposition: DispositionBarre, largeurs: [CGFloat], logos: [Int]) -> DispositionBarre {
        var nouvelle = disposition
        for index in nouvelle.pastilles.indices {
            nouvelle.pastilles[index].largeur = largeurs[index]
            nouvelle.pastilles[index].logos = disposerLogos(logos[index], dans: nouvelle.pastilles[index])
        }
        enchainer(&nouvelle)
        return nouvelle
    }

    /// La barre où la pastille `rang` a la largeur de tous ses logos, ou ce qui s'en approche : la place vide de la
    /// zone d'abord, puis, avec `prendre`, celle des pastilles les plus larges, jusqu'à leur largeur minimale. Le bord
    /// gauche ne bouge que si la zone l'exige. `nil` si elle ne gagne rien.
    func deployer(
        _ disposition: DispositionBarre,
        rang: Int,
        logos: [Int],
        zone: ClosedRange<CGFloat>,
        prendre: Bool
    ) -> DispositionBarre? {
        let pastilles = disposition.pastilles
        guard logos.count == pastilles.count, let pastille = pastilles[safe: rang] else { return nil }
        var largeurs = pastilles.map(\.largeur)
        let manque = pour(pastille).largeurPourLogos(logos[rang]) - pastille.largeur
        guard manque > 0 else { return nil }
        let libre = max(0, zone.upperBound - zone.lowerBound - disposition.largeur).rounded(.down)
        var reste = max(0, manque - libre)
        let minimums = pastilles.map { pour($0).largeurMinPastille }
        let autres = pastilles.indices.filter { $0 != rang }
        for autre in autres.sorted(by: { largeurs[$0] - minimums[$0] > largeurs[$1] - minimums[$1] })
            where prendre && reste > 0
        {
            let cede = min(reste, max(0, largeurs[autre] - minimums[autre]))
            largeurs[autre] -= cede
            reste -= cede
        }
        let gagne = prendre ? manque - reste : min(manque, libre)
        guard gagne > 0 else { return nil }
        largeurs[rang] += gagne
        var nouvelle = avecLargeurs(disposition, largeurs: largeurs, logos: logos)
        nouvelle.x = max(
            zone.lowerBound.rounded(.up),
            min(disposition.x, zone.upperBound - nouvelle.largeur).rounded(.down)
        )
        return nouvelle
    }

    /// Bureaux de la rangée qu'une barre d'une seule pastille peut révéler, celle du bureau courant ne bougeant pas :
    /// tous si chaque côté en a la place à leur largeur minimale, sinon les plus proches d'elle. `nil` : aucun.
    func bureauxRevelables(
        _ disposition: DispositionBarre,
        nombre: Int,
        rang: Int,
        zone: ClosedRange<CGFloat>
    ) -> Range<Int>? {
        guard let courante = disposition.pastilles.first, nombre > 1, (0 ..< nombre).contains(rang) else { return nil }
        let suivantes = disposition.pastilles.dropFirst().reduce(0) { $0 + $1.largeur + ecartPastilles }
        let debutCourante = disposition.x + courante.x
        let parPastille = largeurMinPastille + ecartPastilles
        let placeGauche = debutCourante - zone.lowerBound - Self.bordInterieur
        let placeDroite = zone.upperBound - debutCourante - courante.largeur - Self.bordInterieur - suivantes
        let tenues: (CGFloat) -> Int = { Int(max(0, ($0 / parPastille).rounded(.down))) }
        let gauche = min(rang, tenues(placeGauche))
        let droite = min(nombre - 1 - rang, tenues(placeDroite))
        return gauche + droite > 0 ? rang - gauche ..< rang + droite + 1 : nil
    }

    /// La barre avec les pastilles de `entrees` : celles qui n'y sont pas encore entrent à leur largeur minimale, les
    /// plus larges cèdent ce qu'il faut. `nil` si la zone ne les tient pas toutes, même à leur largeur minimale.
    func avecPastilles(
        _ disposition: DispositionBarre,
        _ entrees: PastillesEntrantes,
        boutonAjout: Int?,
        zone: ClosedRange<CGFloat>
    ) -> DispositionBarre? {
        var base = disposition
        base.pastilles = zip(entrees.presentes, entrees.sansNumero).map { rang, sansNumero in
            if let rang {
                return disposition.pastilles[rang]
            }
            var pastille = DispositionPastille(x: 0, largeur: 0, logos: DispositionLogos(positions: [], reste: 0))
            pastille.sansNumero = sansNumero
            pastille.largeur = pour(pastille).largeurMinPastille
            return pastille
        }
        // Le « + » après la pastille voulue de la nouvelle rangée, ou plus de « + ». Ses places gardées suivent leur
        // pastille, sauf si des pastilles entrent juste après elle : elle resterait au milieu de leur groupe.
        base.boutonAjout = boutonAjout.map { apres in
            PlaceBoutonAjout(x: 0, largeur: largeurBoutonAjout, debutZone: 0, apres: apres)
        }
        let presentes = entrees.presentes
        base.placesAjoutGardees = Set(disposition.placesAjoutGardees.compactMap { gardee in
            presentes.firstIndex(of: gardee).flatMap { rang in
                let entreeApres = presentes.indices.contains(rang + 1) && presentes[rang + 1] == nil
                return rang == boutonAjout || entreeApres ? nil : rang
            }
        })
        var largeurs = base.pastilles.map(\.largeur)
        let minimums = base.pastilles.map { pour($0).largeurMinPastille }
        let logos = entrees.logos
        var exces = avecLargeurs(base, largeurs: largeurs, logos: logos).largeur - (zone.upperBound - zone.lowerBound)
        // Les plus larges d'abord : ce sont celles qui ont le plus à donner.
        for rang in largeurs.indices.sorted(by: { largeurs[$0] - minimums[$0] > largeurs[$1] - minimums[$1] })
            where exces > 0
        {
            let cede = min(exces, largeurs[rang] - minimums[rang])
            largeurs[rang] -= cede
            exces -= cede
        }
        guard exces <= 0 else { return nil }
        var nouvelle = avecLargeurs(base, largeurs: largeurs, logos: logos)
        nouvelle.x = max(zone.lowerBound, min(disposition.x, zone.upperBound - nouvelle.largeur))
        return nouvelle
    }
}
