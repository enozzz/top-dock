import CoreGraphics

/// Rangs de l'étagère et de la partie qui est à sa gauche au repos, dans une barre étendue par un survol (les bureaux
/// d'un autre écran peuvent apparaître entre elles).
struct RangsEtagere: Equatable, Sendable {
    let etagere: Int
    let voisine: Int
}

extension [PartiePlacee] {
    /// Les parties affichées comptées en places posées loin de l'étagère, pour la course d'un endroit `effet` qui ne
    /// la touche pas : ce que l'étagère cède (`cession`) lui revient, et la voisine va jusqu'à ses propres bornes, ce
    /// qu'elle reçoit en plus, même au-delà de son maximum, comme ce que le tirage retient (`TirageEndroit.places`).
    /// Pur.
    func enPlacesPosees(_ cession: CessionEtagere?, effet: EffetResize) -> [PartiePlacee] {
        guard let cession, last?.partie == .etagere, !effet.parties.contains(count - 1) else { return self }
        return map { $0.elargie(cession.ecart($0.partie)) }
    }
}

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

    /// Place de l'étagère dans la barre : sa place posée (`PlacesParties.etagere`), dans ses bornes, sinon celle qui
    /// montre toutes ses apps. Posée, c'est un maximum : l'étagère n'y prend que la largeur de ses apps
    /// (`largeurEtagereVoulue`), la partie à sa gauche prend le reste (`ajusterEtagere`). Ce que la barre réserve
    /// pour elle quand il faut savoir quelle largeur elle veut.
    func placeEtagere(_ logos: Int) -> CGFloat {
        placesParties.etagere.map { place in
            let bornes = bornesPartie(.etagere, logos: [logos])
            return min(max(place, bornes.lowerBound), bornes.upperBound).rounded(.down)
        } ?? largeurEtagere(logos)
    }

    /// Largeur voulue de l'étagère : celle qui montre toutes ses apps, au plus sa place (`placeEtagere`), où ses
    /// icônes se chevauchent. Pendant le tirage du trait entre elle et la partie à sa gauche (`etagereTiree`), sa
    /// largeur sous la souris, même plus large que ses apps : le trait suit la souris.
    func largeurEtagereVoulue(_ logos: Int) -> CGFloat {
        let place = placeEtagere(logos)
        return min(place, etagereTiree ?? largeurEtagere(logos))
    }

    /// Ce que la place de l'étagère laisse au-delà de ses apps : la partie à sa gauche le prend (`ajusterEtagere`).
    func excedentEtagere(_ logos: Int) -> CGFloat {
        max(0, placeEtagere(logos) - largeurEtagereVoulue(logos))
    }

    /// L'étagère ajoutée au bout de la barre `disposition`, sans toucher aux pastilles : à sa largeur voulue
    /// (`largeurEtagereVoulue`), puis ses icônes chevauchées, puis le seul « +n » ; `nil` s'il n'y a pas même la
    /// place du « +n ». Posée, elle essaie aussi la marge réduite avant de se serrer, comme une place posée
    /// (`disposer`). La rangée reste centrée (décalée vers le côté qui a de la place), dans les bornes de sa marge.
    func ajouterEtagere(_ disposition: DispositionBarre, logos: Int, place: PlaceBarre) -> DispositionBarre? {
        guard logos > 0 else { return nil }
        let entiere = largeurEtagereVoulue(logos)
        let libre = { (marge: CGFloat) in
            (place.bordDroit(marge: marge) - place.bordGauche(marge: marge) - disposition.largeur - ecartPastilles)
                .rounded(.down)
        }
        var marge = disposition.marge
        if placesParties.etagere != nil, libre(marge) < entiere, margeReduite < marge {
            marge = libre(margeReduite) > libre(marge) ? margeReduite : marge
        }
        let gauche = place.bordGauche(marge: marge)
        let droite = place.bordDroit(marge: marge)
        let largeur = min(entiere, libre(marge))
        // Une seule petite app tient parfois en moins que le « +n » seul.
        guard largeur >= min(entiere, Self.largeurEtagereMin) else { return nil }
        var avec = disposition
        avec.marge = marge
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

    /// La barre `disposition` (parties `parties`, l'étagère au bout) quand la place de l'étagère est plus large que
    /// ses apps : ce qui reste (`excedentEtagere`) va à la partie à sa gauche, qui s'élargit d'autant, l'étagère
    /// restant à la largeur de ses apps. Le trait entre elles est donc au plus loin vers la gauche à la place posée :
    /// une app de plus l'y pousse, une de moins le ramène. La partie de gauche prend tout, au-delà de la largeur
    /// maximale de ses pastilles s'il le faut (`etirerVoisine`) : l'étagère ne garde jamais de vide et la barre garde
    /// sa largeur. Seule sa place la borne, jusqu'à la marge réduite comme une place posée (`disposer`) : ce qui n'y
    /// tient pas rend la barre d'autant plus étroite. Recentrée comme `ajouterEtagere`, avant d'aller à sa position
    /// (`positionner`).
    ///
    /// Rend aussi ce que la partie de gauche a reçu (0 : rien n'a changé). Pur.
    func ajusterEtagere(
        _ disposition: DispositionBarre,
        parties: [PartiePlacee],
        place: PlaceBarre
    ) -> (disposition: DispositionBarre, cession: CGFloat) {
        guard parties.count >= 2, let derniere = parties.last, derniere.partie == .etagere else {
            return (disposition, 0)
        }
        let rang = parties.count - 2
        let voisine = parties[rang]
        let logos = derniere.logos.first ?? 0
        // Serrée faute de place, elle n'a rien à céder : la place qui manque est d'abord la sienne.
        guard derniere.largeur >= largeurEtagereVoulue(logos) else { return (disposition, 0) }
        let excedent = excedentEtagere(logos)
        let marge = min(disposition.marge, margeReduite)
        let libre = place.bordDroit(marge: marge) - place.bordGauche(marge: marge) - disposition.largeur
        let cession = min(excedent, libre).rounded(.down)
        guard cession > 0, voisine.partie != .etagere else { return (disposition, 0) }
        var ajustee = etirerVoisine(disposition, parties: parties, rang: rang, delta: cession)
        // Comme une place posée qui ne tient pas à la marge normale.
        if ajustee.largeur > place.bordDroit(marge: ajustee.marge) - place.bordGauche(marge: ajustee.marge) {
            ajustee.marge = marge
        }
        let gauche = place.bordGauche(marge: ajustee.marge)
        let droite = place.bordDroit(marge: ajustee.marge)
        ajustee.x = max(gauche, min(droite - ajustee.largeur, place.centre(largeur: ajustee.largeur)))
        return (ajustee, cession)
    }

    /// Course d'un endroit de l'étagère (`effet`) quand elle est la dernière de `parties` (affichées à l'appui), la
    /// partie qui est à sa gauche au repos (`repos`) prenant ce qu'elle laisse.
    ///
    /// Le bord droit, tiré vers l'extérieur, change son maximum, mais elle ne s'élargit que jusqu'à ses apps, puis la
    /// voisine prend la suite, au-delà de la largeur maximale de ses pastilles s'il le faut : seuls la place et la
    /// zone de la barre (`course`) et la plus grande place de l'étagère le bornent. Vers l'intérieur, la voisine rend
    /// d'abord ce que l'étagère lui cédait (`cession`), puis l'étagère se serre jusqu'à son « +n ».
    ///
    /// Un trait de l'étagère, tiré vers la droite, la serre et la voisine prend ce qu'elle perd jusqu'à ce qu'elle
    /// peut prendre (`TirageEndroit.places`), comme au repos : pendant un survol aussi, quand les bureaux d'un autre
    /// écran les séparent et que la course se borne sur eux. Pur.
    func courseEtagere(
        _ course: ClosedRange<CGFloat>,
        effet: EffetResize,
        parties: [PartiePlacee],
        repos: [PartiePlacee],
        cession: CGFloat
    ) -> ClosedRange<CGFloat> {
        guard let voisine = TirageEndroit.voisineRepos(parties: parties, repos: repos), let etagere = parties.last
        else {
            return course
        }
        switch effet {
        case let .bord(rang, .droite, true) where rang == parties.count - 1:
            // Sa place posée, ce qu'elle cède compris, reste dans ses bornes.
            let plafond = bornesPartie(.etagere, logos: etagere.logos).upperBound - etagere.largeur - cession
            let haut = min(course.upperBound, plafond.rounded(.down))
            let bas = (course.lowerBound - cession).rounded(.up)
            return min(0, bas) ... max(0, haut)
        case let .partage(_, droite) where droite == parties.count - 1:
            let prise = bornesPartie(voisine.partie.partie, logos: voisine.partie.logos).upperBound
                - voisine.partie.largeur
            let haut = min(course.upperBound, max(0, prise.rounded(.down)))
            return course.lowerBound ... max(course.lowerBound, haut)
        default:
            return course
        }
    }

    // MARK: Barre étendue par un survol

    /// La barre étendue par un survol `etalee` (parties `parties`, l'étagère et la partie qui est à sa gauche au
    /// repos aux rangs `rangs`) dont le bord droit est tiré de `delta` : l'étagère y prend la largeur qu'elle aura au
    /// repos avec ce maximum (sa place affichée à l'appui, plus ce qu'elle cédait, `cession`, et le déplacement),
    /// sans aller au-delà de ses apps ; la voisine prend ou rend la différence (`etirerVoisine`, au-delà de son
    /// maximum s'il le faut), ce qui est entre elles suivant. La barre étendue ne se redispose pas avec la place
    /// posée : comme au repos, l'étagère reste ajustée et le bout droit suit la souris. Pur.
    func etirerBordEtagere(
        _ etalee: DispositionBarre,
        parties: [PartiePlacee],
        rangs: RangsEtagere,
        cession: CGFloat,
        delta: CGFloat
    ) -> DispositionBarre {
        let (etagere, voisine) = (rangs.etagere, rangs.voisine)
        let bord = EffetResize.bord(partie: etagere, cote: .droite, repos: true)
        guard let partie = parties[safe: etagere], partie.partie == .etagere, voisine < etagere else {
            return etirer(etalee, parties: parties, effet: bord, delta: delta)
        }
        let logos = partie.logos.first ?? 0
        let bas = bornesPartie(.etagere, logos: [logos]).lowerBound
        let voulue = max(bas, min(partie.largeur + cession + delta, max(partie.largeur, largeurEtagere(logos))))
        // Chacune de son côté, l'étagère d'abord : aucune ne passe par une largeur hors de ses bornes.
        let changement = (voulue - partie.largeur).rounded()
        let etiree = etirer(etalee, parties: parties, effet: bord, delta: changement)
        let reste = delta - changement
        guard reste != 0 else { return etiree }
        return etirerVoisine(etiree, parties: parties, rang: voisine, delta: reste)
    }

    /// La barre `disposition` (parties `parties`) dont la partie au rang `rang`, à gauche de l'étagère, prend `delta`
    /// de plus, ou rend (négatif), comme son bord droit tiré (`etirer`) : au-delà de ce qu'elle peut prendre
    /// (`bornesPartie`), ses pastilles vont à leur largeur maximale, puis au-delà en parts égales
    /// (`largeursComblees`). Elle prend toujours tout ce que l'étagère laisse : aucun vide. Pur.
    func etirerVoisine(
        _ disposition: DispositionBarre,
        parties: [PartiePlacee],
        rang: Int,
        delta: CGFloat
    ) -> DispositionBarre {
        let bord = EffetResize.bord(partie: rang, cote: .droite, repos: false)
        guard delta > 0, let partie = parties[safe: rang], partie.partie != .etagere else {
            return etirer(disposition, parties: parties, effet: bord, delta: delta)
        }
        // D'abord jusqu'à son maximum, où ses pastilles ont les largeurs d'une place posée : la suite est partagée
        // comme au repos, quelle que soit la façon dont elles y sont arrivées.
        let maximum = bornesPartie(partie.partie, logos: partie.logos).upperBound - partie.largeur
        let jusquAuMaximum = min(delta, max(0, maximum.rounded(.down)))
        guard jusquAuMaximum > 0, jusquAuMaximum < delta else {
            return etirer(disposition, parties: parties, effet: bord, delta: delta)
        }
        let auMaximum = etirer(disposition, parties: parties, effet: bord, delta: jusquAuMaximum)
        return etirer(auMaximum, parties: parties, effet: bord, delta: delta - jusquAuMaximum)
    }

    /// La barre étendue par un survol `etalee` (parties `parties`) après le tirage de `delta` d'un trait entre
    /// l'étagère et une partie à sa gauche (`effet`) : l'étagère n'y garde que ce qui montre de ses apps, la partie
    /// qui est à sa gauche au repos prenant ce qu'elle laisse (`rangs`), comme au repos après le relâchement ; une
    /// étagère que le trait a serrée le reste. Ce qui est entre elles revient à sa place. Pur.
    func resserrerApresTrait(
        _ etalee: DispositionBarre,
        parties: [PartiePlacee],
        effet: EffetResize,
        rangs: RangsEtagere,
        delta: CGFloat
    ) -> DispositionBarre {
        let (etagere, voisine) = (rangs.etagere, rangs.voisine)
        guard let partie = parties[safe: etagere], partie.partie == .etagere, voisine < etagere else {
            return etalee
        }
        let gain = effet.changement(etagere, delta: delta)
        let place = max(0, largeurEtagere(partie.logos.first ?? 0) - partie.largeur)
        let garde = gain > 0 ? min(gain, place) : gain
        guard garde != 0 else { return etalee }
        return etirer(etalee, parties: parties, effet: .partage(gauche: voisine, droite: etagere), delta: -garde)
    }
}
