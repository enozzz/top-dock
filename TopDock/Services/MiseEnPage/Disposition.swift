import CoreGraphics

/// Position des logos d'une pastille.
struct DispositionLogos: Equatable, Sendable {
    /// Abscisse de chaque logo montré, depuis le bord gauche de la pastille.
    var positions: [CGFloat]
    /// Nombre de logos cachés (0 : aucun).
    var reste: Int
    /// Abscisse du « +n », depuis le bord gauche de la pastille ; `nil` s'il n'est pas affiché
    /// (aucun logo caché, ou pastille trop étroite pour lui).
    var positionReste: CGFloat?
    /// Décalage du numéro vers la droite : place d'une cible ouverte à gauche pendant un glisser-déposer
    /// (`ouvrirCibles`) ; les positions des logos et du « +n » l'incluent déjà.
    var decalage: CGFloat = 0
}

/// Une pastille placée.
struct DispositionPastille: Equatable, Sendable {
    /// Abscisse depuis le bord gauche de la barre.
    var x: CGFloat
    var largeur: CGFloat
    var logos: DispositionLogos
    /// Cibles du glisser-déposer ouvertes dans cette pastille pendant un geste (`ouvrirCibles`).
    var cibles: PlaceCibles?
    /// Pastille sans numéro (l'étagère) : ses logos partent près de son bord, même quand la barre est
    /// étendue, révélée ou que ses logos sont redisposés (`disposerLogos(_:dans:)`).
    var sansNumero = false
}

/// Cibles d'un glisser-déposer ouvertes dans la pastille d'origine : une à gauche (dupliquer), une ou
/// deux à droite (cisaille, poubelle). La pastille s'élargit de leur place des deux côtés ; ses logos
/// gardent leur place à l'écran (sauf si la barre bute sur un bord de l'écran).
struct PlaceCibles: Equatable, Sendable {
    var gauche: Int
    var droite: Int
    /// Déplacement de la barre à l'ouverture, défait à la fermeture (`fermerCibles`).
    var decalageBarre: CGFloat
    /// Ce que chaque pastille a cédé à l'ouverture (barre qui remplit sa place), rendu à la fermeture.
    var cedees: [CGFloat] = []
}

/// Disposition d'une barre de pastilles sur un écran.
struct DispositionBarre: Equatable, Sendable {
    /// Abscisse de la barre depuis le bord gauche de l'écran.
    var x: CGFloat
    var largeur: CGFloat
    var pastilles: [DispositionPastille]
    /// Marge retenue avec les menus et les icônes (60 pt, ou 30 pt en dernier recours).
    var marge: CGFloat
    /// Bouton « + » à droite des bureaux de l'écran survolé, seulement pendant un survol (`etendre`) ;
    /// jamais de place réservée hors survol.
    var boutonAjout: PlaceBoutonAjout?
    /// Pastilles suivies chacune par le « + » de ses bureaux, quitté par celui de la barre, jusqu'à la fin du survol
    /// (`sansBouton`, `etendre`, `boutonsGardes`).
    var placesAjoutGardees: Set<Int> = []

    /// Fin de la zone sensible de la dernière pastille, depuis le bord gauche de la barre : le bord
    /// droit de la barre, ou le début de la zone du bouton « + » s'il la suit.
    var finZonesPastilles: CGFloat {
        guard let boutonAjout, boutonAjout.dernier(pastilles.count) else { return largeur }
        return boutonAjout.debutZone
    }
}

extension ParametresMiseEnPage {
    /// Espace intérieur de la barre autour des pastilles.
    static let bordInterieur: CGFloat = 3
    /// Place réservée au numéro, à gauche de la pastille.
    static let placeNumero: CGFloat = 24
    /// Place laissée libre à droite des logos.
    static let finPastille: CGFloat = 6
    /// Part minimale visible d'un logo qui en chevauche un autre.
    static let partVisibleMin: CGFloat = 0.45
    /// Largeur du « +n » (texte de 10 pt), la même pour la disposition et la vue.
    static let largeurPlusN: CGFloat = 24
    /// Écart entre le dernier logo montré et le « +n ».
    static let ecartPlusN: CGFloat = 2

    /// Début des logos dans une pastille : après le numéro, ou près du bord sans numéro.
    var debutLogos: CGFloat {
        sansNumero ? Self.finPastille : Self.placeNumero
    }

    /// Largeur d'une pastille qui montre `logos` logos sans chevauchement (arrondie au point entier).
    func largeurPourLogos(_ logos: Int) -> CGFloat {
        let largeurLogos = logos > 0 ? CGFloat(logos) * tailleLogo + CGFloat(logos - 1) * ecartLogos : 0
        return max(largeurMinPastille, debutLogos + largeurLogos + Self.finPastille).rounded(.up)
    }

    /// Logos dans une pastille de largeur donnée : côte à côte, puis chevauchés jusqu'à n'en montrer
    /// que 45 % chacun, puis « +n » au dernier emplacement. Tout tient entre le numéro et la fin de la
    /// pastille (`placeNumero` … `largeurPastille - finPastille`) : sans la place d'un logo, seul le
    /// « +n » est montré s'il tient, sinon rien (`positionReste` à `nil`).
    func disposerLogos(_ nombre: Int, largeurPastille: CGFloat) -> DispositionLogos {
        let zoneX = debutLogos
        let zoneL = largeurPastille - debutLogos - Self.finPastille
        guard nombre > 0 else { return DispositionLogos(positions: [], reste: 0, positionReste: nil) }
        guard zoneL >= tailleLogo else {
            let positionReste: CGFloat? = zoneL >= Self.largeurPlusN ? zoneX : nil
            return DispositionLogos(positions: [], reste: nombre, positionReste: positionReste)
        }
        var montres = nombre
        var pas = tailleLogo + ecartLogos
        var reste = 0
        if nombre > 1, CGFloat(nombre) * tailleLogo + CGFloat(nombre - 1) * ecartLogos > zoneL {
            pas = (zoneL - tailleLogo) / CGFloat(nombre - 1)
            if pas < tailleLogo * Self.partVisibleMin {
                pas = tailleLogo * Self.partVisibleMin
                // Logos montrés en laissant la place du « +n » (et de son écart) au dernier emplacement.
                let place = zoneL - Self.ecartPlusN - Self.largeurPlusN - tailleLogo
                montres = place >= 0 ? min(nombre - 1, Int((place / pas).rounded(.down)) + 1) : 0
                reste = nombre - montres
            }
        }
        if montres == 0, zoneL < Self.largeurPlusN {
            return DispositionLogos(positions: [], reste: reste, positionReste: nil)
        }
        let largeurReste = reste == 0 ? 0 : Self.largeurPlusN + (montres > 0 ? Self.ecartPlusN : 0)
        let largeurLogos = (montres > 0 ? tailleLogo + CGFloat(montres - 1) * pas : 0) + largeurReste
        // Point entier : logos nets en 1×. L'étagère les garde contre son trait : une app de plus ne déplace pas
        // les autres.
        let x0 = (zoneX + (logosAGauche ? 0 : max(0, (zoneL - largeurLogos) / 2))).rounded(.down)
        let positions = (0 ..< montres).map { x0 + CGFloat($0) * pas }
        let positionReste: CGFloat? = reste == 0
            ? nil
            : positions.last.map { $0 + tailleLogo + Self.ecartPlusN } ?? x0
        return DispositionLogos(positions: positions, reste: reste, positionReste: positionReste)
    }

    /// Largeur de base d'une pastille : son numéro et un logo, ou la largeur minimale choisie si elle est plus grande.
    /// Les bureaux vides ou presque ont tous celle-ci. Jamais plus que la largeur maximale.
    var largeurBase: CGFloat {
        min(largeurMaxPastille, max(largeurPourLogos(1), largeurMinVoulue.rounded(.up)))
    }

    /// Place du contenu d'une pastille : tous ses logos sans chevauchement, ou sa largeur maximale.
    func largeurContenu(_ logos: Int) -> CGFloat {
        max(largeurMinPastille, min(largeurMaxPastille, largeurPourLogos(logos)))
    }

    /// Largeur d'une pastille quand la place ne manque pas : la largeur de base, ou celle de son contenu.
    func largeurConfort(_ logos: Int) -> CGFloat {
        max(largeurBase, largeurContenu(logos))
    }

    /// Largeur minimale choisie, sans la largeur de base : elle tient même quand « Pastilles vides » est coupé.
    var minimumVoulu: CGFloat {
        min(largeurMaxPastille, largeurMinVoulue.rounded(.up))
    }

    /// Largeur d'une pastille au repos : celle de confort, ou, « Pastilles vides » coupé (`confort` faux), celle de
    /// son contenu (`sansConfort`).
    func largeurRepos(_ logos: Int, confort: Bool) -> CGFloat {
        confort ? largeurConfort(logos) : min(largeurConfort(logos), max(minimumVoulu, largeurContenu(logos)))
    }

    /// Dispose les pastilles d'un écran. La largeur d'une pastille ne dépend que de ses propres logos, jamais
    /// du bureau affiché, et de la place seulement si elle manque : à contenu égal, changer de bureau ne
    /// déplace rien (seuls changent les réglages qui montrent un contenu par bureau, `IconesDe.bureauCourant`).
    ///
    /// 1. chaque pastille a sa largeur de confort (`largeurConfort`), ou, si la place des bureaux est posée
    ///    (`PlacesParties.bureaux`), sa part de cette place (`largeursRemplies`) ;
    /// 2. place trop juste : le vide cède, les pastilles sous la largeur de base rétrécissent ensemble (celles
    ///    qui ont reçu le plus de la place posée d'abord) ; une place posée qui ne tient pas telle quelle passe
    ///    d'abord à la marge réduite ;
    /// 3. puis la marge passe de la normale à la réduite ;
    /// 4. en dernier recours, seules les pastilles les plus longues rétrécissent, à une même limite, et leurs
    ///    logos se chevauchent, puis passent en « +n » ; les autres ne bougent pas ;
    /// 5. si rien ne rentre, pas de barre (`nil`).
    ///
    /// La rangée est centrée sur l'écran, décalée vers le côté qui a de la place.
    ///
    /// - Parameter logos: nombre de logos de chaque pastille, dans l'ordre des bureaux.
    func disposer(logos: [Int], place: PlaceBarre) -> DispositionBarre? {
        let nombre = logos.count
        guard nombre > 0, place.finie else { return nil }
        let interieur = 2 * Self.bordInterieur + CGFloat(nombre - 1) * ecartPastilles
        let reels = logos.map(largeurContenu)
        let voulues = placesParties.bureaux.map { largeursRemplies(.bureaux, logos: logos, place: $0) } ?? logos
            .map(largeurConfort)
        // Une pastille que la place posée serre plus que ses logos n'a pas à les montrer tous.
        let contenus = zip(reels, voulues).map { min($0, $1) }
        // Une place posée tient d'abord telle quelle à la marge normale ; sinon la marge passe aussitôt à la réduite,
        // avant que son vide cède : la barre garde la largeur qu'on lui a donnée en tirant un endroit, et se serre
        // peu à peu quand la place diminue.
        let essais: [(marge: CGFloat, essai: EssaiLargeurs)] = placesParties.bureaux == nil
            ? [(margeNormale, .cedant), (margeReduite, .dernierRecours)]
            : [(margeNormale, .tellesQuelles), (margeReduite, .dernierRecours)]
        for (marge, essai) in essais {
            // Bornes en points entiers : la barre (de largeur entière) tient entre elles une fois arrondie.
            let gauche = place.bordGauche(marge: marge)
            let droite = place.bordDroit(marge: marge)
            let dispo = droite - gauche - interieur
            let trouvees = essai == .tellesQuelles
                ? (voulues.reduce(0, +) <= dispo ? voulues : nil)
                : largeurs(confort: voulues, contenus: contenus, dispo: dispo, dernierRecours: essai == .dernierRecours)
            guard let largeurs = trouvees else { continue }

            var pastilles: [DispositionPastille] = []
            var x = Self.bordInterieur
            for (nombreLogos, largeur) in zip(logos, largeurs) {
                let disposition = disposerLogos(nombreLogos, largeurPastille: largeur)
                pastilles.append(DispositionPastille(x: x, largeur: largeur, logos: disposition))
                x += largeur + ecartPastilles
            }
            let largeurBarre = x - ecartPastilles + Self.bordInterieur
            let centre = place.centre(largeur: largeurBarre)
            let xBarre = max(gauche, min(droite - largeurBarre, centre))
            return DispositionBarre(x: xBarre, largeur: largeurBarre, pastilles: pastilles, marge: marge)
        }
        return nil
    }

    /// Ce qu'un essai de `disposer` permet : largeurs voulues telles quelles, vide qui cède, ou dernier recours.
    private enum EssaiLargeurs {
        case tellesQuelles, cedant, dernierRecours
    }

    /// Largeur de chaque pastille pour une place disponible (étapes 1, 2 et 4) ; leur somme ne dépasse jamais
    /// `dispo`. `confort` : les largeurs voulues ; `contenus` : celles qui montrent leurs logos (jamais plus que
    /// `confort`). `nil` : rien ne tient à cette marge.
    private func largeurs(
        confort: [CGFloat],
        contenus: [CGFloat],
        dispo: CGFloat,
        dernierRecours: Bool
    ) -> [CGFloat]? {
        guard contenus.reduce(0, +) > dispo else {
            guard confort.reduce(0, +) > dispo else { return confort }
            // Le vide cède : chaque pastille descend vers ses logos, les plus larges d'abord, à un même niveau.
            let serrer: (CGFloat) -> [CGFloat] = { niveau in
                zip(confort, contenus).map { min($0, max($1, niveau)) }
            }
            let niveau = Self.niveau(de: largeurMinPastille, a: confort.max() ?? largeurMinPastille) { niveau in
                serrer(niveau).reduce(0, +) <= dispo
            }
            return niveau.map(serrer)
        }
        guard dernierRecours else { return nil }
        let niveau = Self.niveau(de: largeurMinPastille, a: largeurMaxPastille) { niveau in
            contenus.reduce(0) { $0 + min($1, niveau) } <= dispo
        }
        return niveau.map { niveau in contenus.map { min($0, niveau) } }
    }

    /// Plus grand niveau de `bas` à `haut` (par points entiers depuis `bas`) qui tient. `tient` passe de vrai à
    /// faux une seule fois. `nil` : `bas` ne tient pas.
    static func niveau(de bas: CGFloat, a haut: CGFloat, tient: (CGFloat) -> Bool) -> CGFloat? {
        guard tient(bas) else { return nil }
        var plancher: CGFloat = 0
        var plafond = (haut - bas).rounded(.down)
        while plancher < plafond {
            let milieu = ((plancher + plafond) / 2).rounded(.up)
            if tient(bas + milieu) {
                plancher = milieu
            } else {
                plafond = milieu - 1
            }
        }
        return bas + plancher
    }
}

extension ParametresMiseEnPage {
    /// Largeur du bouton « + » : celle de la plus petite pastille.
    var largeurBoutonAjout: CGFloat {
        largeurMinPastille
    }

    /// Extension au survol : chaque pastille prend la largeur qui montre tous ses logos, quitte à passer
    /// devant les menus et les icônes. La pastille `ancre` (sous la souris) garde son bord gauche :
    /// les pastilles à sa gauche s'étendent vers la gauche, elle et les suivantes vers la droite.
    /// Chaque côté ne grandit que dans la place restante de l'écran ; s'il en manque, elle va d'abord aux
    /// pastilles les plus importantes (`priorites`, le plus petit rang en premier), partagée en proportion entre
    /// celles de même rang, et des logos restent chevauchés.
    ///
    /// `boutonAjout` : le bouton « + » s'ajoute après cette pastille (la dernière des bureaux de l'écran
    /// survolé), sa place prise d'abord sur celle de son côté de l'ancre (il manque seulement si l'écran n'a
    /// plus cette place) ; ce qui la suit glisse d'autant. `logosEntiers`
    /// à faux : les pastilles gardent leur largeur (réglage « Étendre au survol » décoché).
    /// `debut` et `largeurEcran` bornent la barre (les deux bords de sa zone, sur un écran à encoche).
    /// Renvoie `nil` si rien ne change (rien de coupé, pas de bouton, ou aucune place).
    func etendre(
        _ disposition: DispositionBarre,
        logos: [Int],
        ancre: Int,
        largeurEcran: CGFloat,
        debut: CGFloat = 0,
        boutonAjout: Int? = nil,
        logosEntiers: Bool = true,
        priorites: [Int] = []
    ) -> DispositionBarre? {
        guard logos.count == disposition.pastilles.count, disposition.pastilles.indices.contains(ancre) else {
            return nil
        }
        let anciennes = disposition.pastilles.map(\.largeur)
        let voulues = logosEntiers
            ? zip(disposition.pastilles, logos).map { max($0.largeur, pour($0).largeurPourLogos($1)) }
            : anciennes
        var largeurs = anciennes
        var placeDroite = max(0, largeurEcran - disposition.x - disposition.largeur)
        var placeGauche = max(0, disposition.x - debut)
        // Avant l'ancre, le « + » pousse la barre vers la gauche ; après, vers la droite ; sa place gardée, rien.
        let apres = boutonAjout.map { min(max($0, 0), anciennes.count - 1) }
        let dansSaPlace = apres.map { disposition.placesAjoutGardees.contains($0) } ?? false
        let placeBouton = dansSaPlace ? 0 : largeurBoutonAjout + ecartPastilles
        let aGauche = apres.map { $0 < ancre } ?? false
        let avecBouton = apres != nil && (aGauche ? placeGauche : placeDroite) >= placeBouton
        if avecBouton {
            if aGauche {
                placeGauche -= placeBouton
            } else {
                placeDroite -= placeBouton
            }
        }
        Self.grandir(&largeurs, vers: voulues, rangs: 0 ..< ancre, place: placeGauche, priorites: priorites)
        Self.grandir(
            &largeurs,
            vers: voulues,
            rangs: ancre ..< anciennes.count,
            place: placeDroite,
            priorites: priorites
        )
        guard largeurs != anciennes || avecBouton else { return nil }

        var etendue = DispositionBarre(
            x: disposition.x,
            largeur: 0,
            pastilles: zip(disposition.pastilles, zip(largeurs, logos)).map { avant, nouvelle in
                // Cibles d'un glisser-déposer ouvertes : gardées, les logos restent entre elles.
                var pastille = avant
                pastille.largeur = nouvelle.0
                pastille.logos = disposerLogos(nouvelle.1, dans: pastille)
                return pastille
            },
            marge: disposition.marge,
            boutonAjout: avecBouton
                ? apres.map { PlaceBoutonAjout(x: 0, largeur: largeurBoutonAjout, debutZone: 0, apres: $0) }
                : nil,
            // Revenu dans une place gardée, le « + » la reprend.
            placesAjoutGardees: disposition.placesAjoutGardees.filter { !avecBouton || $0 != apres }
        )
        enchainer(&etendue)
        // La pastille sous la souris garde son bord gauche à l'écran.
        etendue.x = disposition.x + disposition.pastilles[ancre].x - etendue.pastilles[ancre].x
        return etendue
    }

    /// « Courant seul, les autres au survol » : la barre d'une seule pastille (celle du bureau courant)
    /// reçoit celles des autres bureaux de part et d'autre. La pastille du bureau courant garde sa place
    /// et sa largeur à l'écran, donc ses logos ne bougent pas sous la souris ; les autres prennent la
    /// largeur qui montre leurs logos (jusqu'à la largeur maximale) dans la place de l'écran de leur
    /// côté, au moins la largeur minimale. `logos` : nombre de logos de chaque pastille, `rang` : place
    /// de celle du bureau courant parmi elles. Renvoie `nil` s'il n'y a rien à révéler ou si un côté
    /// n'a pas la place de ses pastilles à leur largeur minimale. `debut` : bord gauche de sa zone (écran
    /// à encoche), comme pour `etendre`.
    func reveler(
        _ disposition: DispositionBarre,
        logos: [Int],
        rang: Int,
        largeurEcran: CGFloat,
        debut: CGFloat = 0
    ) -> DispositionBarre? {
        guard let courante = disposition.pastilles.first, logos.count > 1, logos.indices.contains(rang) else {
            return nil
        }
        // Pastilles hors de la rangée (étagère, autres écrans) : gardées au bout, à leur largeur.
        let suivantes = disposition.pastilles.dropFirst()
        let largeurSuivantes = suivantes.reduce(0) { $0 + $1.largeur + ecartPastilles }
        // La largeur minimale choisie compte aussi pour les pastilles révélées, tant que la place le permet.
        var voulues = logos.map { max(minimumVoulu, largeurContenu($0)) }
        voulues[rang] = courante.largeur
        var largeurs = logos.map { _ in largeurMinPastille }
        largeurs[rang] = courante.largeur
        let gauches = 0 ..< rang
        let droites = rang + 1 ..< logos.count
        let debutCourante = disposition.x + courante.x
        let parPastille = largeurMinPastille + ecartPastilles
        let placeGauche = debutCourante - debut - Self.bordInterieur - CGFloat(gauches.count) * parPastille
        let placeDroite = largeurEcran - debutCourante - courante.largeur - Self.bordInterieur
            - CGFloat(droites.count) * parPastille - largeurSuivantes
        guard placeGauche >= 0, placeDroite >= 0 else { return nil }
        Self.grandir(&largeurs, vers: voulues, rangs: gauches, place: placeGauche)
        Self.grandir(&largeurs, vers: voulues, rangs: droites, place: placeDroite)

        var pastilles: [DispositionPastille] = []
        var x = Self.bordInterieur
        for (index, largeur) in largeurs.enumerated() {
            var pastille = DispositionPastille(x: x, largeur: largeur, logos: DispositionLogos(positions: [], reste: 0))
            pastille.logos = index == rang ? courante.logos : disposerLogos(logos[index], largeurPastille: largeur)
            pastilles.append(pastille)
            x += largeur + ecartPastilles
        }
        for var suivante in suivantes {
            suivante.x = x
            pastilles.append(suivante)
            x += suivante.largeur + ecartPastilles
        }
        let largeurBarre = x - ecartPastilles + Self.bordInterieur
        return DispositionBarre(
            x: debutCourante - pastilles[rang].x,
            largeur: largeurBarre,
            pastilles: pastilles,
            marge: disposition.marge
        )
    }

    /// Fait grandir les pastilles `rangs` vers leur largeur voulue, sans dépasser `place` en tout
    /// (croissance partagée en proportion, en points entiers). Avec `priorites`, le plus petit rang est servi
    /// entier avant le suivant.
    private static func grandir(
        _ largeurs: inout [CGFloat],
        vers voulues: [CGFloat],
        rangs: Range<Int>,
        place: CGFloat,
        priorites: [Int] = []
    ) {
        var reste = place
        let niveau: (Int) -> Int = { priorites.indices.contains($0) ? priorites[$0] : 0 }
        for rangNiveau in Set(rangs.map(niveau)).sorted() {
            let membres = rangs.filter { niveau($0) == rangNiveau }
            let croissance = membres.reduce(CGFloat(0)) { $0 + voulues[$1] - largeurs[$1] }
            guard croissance > 0, reste > 0 else { continue }
            let part = min(1, reste / croissance)
            for rang in membres {
                let gain = ((voulues[rang] - largeurs[rang]) * part).rounded(.down)
                largeurs[rang] += gain
                reste -= gain
            }
        }
    }
}

extension DispositionBarre {
    /// Disposition affichable pour `nombre` pastilles : une par contenu, cadres finis et non vides. Une
    /// barre ne publie jamais une disposition qui ne l'est pas (elle garde la dernière bonne).
    func valide(pour nombre: Int) -> Bool {
        let finie = [x, largeur].allSatisfy(\.isFinite) && largeur > 0
        return finie && pastilles.count == nombre && pastilles.allSatisfy { pastille in
            pastille.x.isFinite && pastille.largeur.isFinite && pastille.largeur > 0
                && pastille.logos.positions.allSatisfy(\.isFinite)
        }
    }
}

extension ParametresMiseEnPage {
    /// Chaque pastille a la place de son contenu réel (tous ses logos sans chevauchement, ou sa largeur
    /// maximale) : rien n'est caché ni chevauché.
    func couvreLeContenu(_ disposition: DispositionBarre, logos: [Int]) -> Bool {
        zip(disposition.pastilles, logos).allSatisfy { pastille, nombre in
            pastille.logos.reste == 0 && pastille.largeur >= min(
                largeurMaxPastille,
                pour(pastille).largeurPourLogos(nombre)
            )
        }
    }
}

extension ParametresMiseEnPage {
    /// La même rangée sans largeur de base : chaque pastille ramenée à la place de son contenu réel (au
    /// moins la largeur minimale, jamais élargie), la rangée resserrée et recentrée dans sa place. Ce que
    /// les pastilles laissent ainsi revient aux éléments qui ont du contenu (l'étagère).
    func sansConfort(_ disposition: DispositionBarre, logos: [Int], place: PlaceBarre) -> DispositionBarre {
        guard logos.count == disposition.pastilles.count else { return disposition }
        var pastilles: [DispositionPastille] = []
        var x = Self.bordInterieur
        for (pastille, nombre) in zip(disposition.pastilles, logos) {
            var resserree = pastille
            resserree.largeur = min(pastille.largeur, max(minimumVoulu, pour(pastille).largeurContenu(nombre)))
            resserree.x = x
            resserree.logos = disposerLogos(nombre, dans: resserree)
            pastilles.append(resserree)
            x += resserree.largeur + ecartPastilles
        }
        let largeur = x - ecartPastilles + Self.bordInterieur
        let gauche = place.bordGauche(marge: disposition.marge)
        let droite = place.bordDroit(marge: disposition.marge)
        let centre = place.centre(largeur: largeur)
        return DispositionBarre(
            x: max(gauche, min(droite - largeur, centre)),
            largeur: largeur,
            pastilles: pastilles,
            marge: disposition.marge
        )
    }
}
