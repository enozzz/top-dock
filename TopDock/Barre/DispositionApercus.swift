import CoreGraphics

// MARK: - Choix des fenêtres

/// Fenêtres montrées en miniatures au survol d'un logo : celles de la même app sur le bureau de la
/// pastille, dans l'ordre de ses logos. Logique pure.
enum ChoixApercus {
    /// Au plus 12 miniatures ; les autres sont comptées dans « +N ».
    static let maximum = 12

    /// Fenêtres de la pastille montrées pour `fenetre` (vide si elles n'y sont plus) : celles de son logo
    /// (une icône réunie en a plusieurs), celles de la même app, ou toutes ; jamais une icône placée. Les
    /// fenêtres secondaires rattachées à ces logos (dialogues, palettes, Coup d'œil) viennent après les
    /// fenêtres normales : les documents restent devant, même au-delà du plafond.
    static func memeApp(
        que fenetre: Fenetre,
        dans contenu: ContenuPastille,
        quoi: Reglages.QuoiApercus = .memeApp
    ) -> [Fenetre] {
        let normales = contenu.toutesLesFenetres.filter { contenu.placees[$0.id] == nil }
        let reelles = normales + contenu.toutesLesSecondaires
        switch quoi {
        case .fenetre:
            let logo = contenu.representees(par: fenetre)
            let siennes = Set((logo + contenu.secondairesDuLogo(fenetre)).map(\.id))
            return reelles.filter { siennes.contains($0.id) }
        case .memeApp:
            // Coup d'œil a son propre bundle : il suit le logo de l'app à laquelle il est rattaché.
            let logos = normales.filter { $0.bundle == fenetre.bundle }
            return logos + logos.flatMap { contenu.secondaires[$0.id] ?? [] }
        case .toutes:
            // Dans l'ordre des logos, quel que soit le logo survolé : les miniatures se lisent comme la
            // pastille, et le passage d'un logo à l'autre garde le même panneau.
            return reelles
        }
    }

    /// Fenêtres du bureau du logo (`ici`) placées parmi celles d'ailleurs, dans l'ordre réel des bureaux :
    /// après les `avant` premières (bureaux précédents de son écran), chaque bureau groupé.
    static func dansLOrdreDesBureaux(ici: [Fenetre], ailleurs: [Fenetre], avant: Int) -> [Fenetre] {
        let coupure = min(max(0, avant), ailleurs.count)
        return Array(ailleurs.prefix(coupure)) + ici + ailleurs.dropFirst(coupure)
    }

    /// Fenêtres montrées, au moins celle du logo survolé (fermée entre-temps : elle seule).
    static func fenetres(
        de fenetre: Fenetre,
        dans contenu: ContenuPastille,
        quoi: Reglages.QuoiApercus = .memeApp
    ) -> [Fenetre] {
        let choisies = memeApp(que: fenetre, dans: contenu, quoi: quoi)
        return choisies.isEmpty ? [fenetre] : choisies
    }

    /// Les `maximum` premières, la fenêtre `gardee` toujours parmi elles, et le nombre de celles qui
    /// restent. L'ordre des logos est gardé : la fenêtre gardée prend sa place parmi les autres, la
    /// dernière qui la précède cède la sienne.
    static func plafonner(
        _ fenetres: [Fenetre],
        garder gardee: Fenetre,
        maximum: Int = maximum
    ) -> (montrees: [Fenetre], reste: Int) {
        guard fenetres.count > maximum else { return (fenetres, 0) }
        var montrees = Array(fenetres.prefix(maximum))
        if !montrees.contains(gardee), fenetres.contains(gardee), maximum > 0 {
            montrees[maximum - 1] = gardee
        }
        return (montrees, fenetres.count - maximum)
    }
}

// MARK: - Disposition

/// Place des miniatures sous la barre : une rangée centrée sous le logo survolé, gardée dans le cadre
/// visible de l'écran ; réduite si elle ne tient pas, puis sur plusieurs rangées, et bornée en hauteur.
/// Logique pure, en coordonnées d'AppKit pour le panneau (origine en bas à gauche) et retournées
/// (y vers le bas) dans le panneau.
struct DispositionApercus: Equatable, Sendable {
    /// Cadre du panneau, en coordonnées d'AppKit.
    var panneau: CGRect
    /// Cadre de chaque miniature (image et titre) dans le panneau, y vers le bas.
    var cellules: [CGRect]
    /// Cadre de l'image dans chaque cellule (même repère que les cellules).
    var images: [CGRect]
    /// Place du « +N » (fenêtres non montrées), s'il y en a.
    var plus: CGRect?
    /// Aperçu d'un groupe : le cadre unique (le bureau en réduction) où les fenêtres sont posées à leur
    /// place, superposées (les cellules vont de la plus en arrière à la plus en avant), et la légende
    /// sous lui. `nil` pour les miniatures côte à côte.
    var cadreCommun: CGRect?
    var legende: CGRect?
    /// Miniatures trop nombreuses : posées sur une bande qui défile dans le panneau (`BandeApercus`) ;
    /// les cellules et les images sont alors à leur place défilée. `nil` : tout est montré.
    var bande: BandeApercus?
    /// Groupes montrés au milieu des autres fenêtres (aperçu de toutes les fenêtres), dans le même repère.
    var groupesInclus: [GroupeInclus] = []
    /// Traits entre les aperçus de deux écrans (`avecSeparateursEcrans`), dans le même repère.
    var separateursEcrans: [CGRect] = []

    /// Tailles, en points.
    struct Parametres: Equatable, Sendable {
        var hauteurImage: CGFloat = 120
        var largeurMin: CGFloat = 110
        var largeurMax: CGFloat = 220
        var hauteurTitre: CGFloat = 16
        var ecartTitre: CGFloat = 6
        /// Écart entre deux miniatures, et marge intérieure du panneau.
        var ecart: CGFloat = 8
        var marge: CGFloat = 10
        /// Marge gardée avec les bords du cadre visible.
        var bordEcran: CGFloat = 8
        /// Réduction maximale avant de passer sur plusieurs rangées.
        var reductionMin: CGFloat = 0.6
        /// Réduction maximale pour tenir en hauteur.
        var reductionExtreme: CGFloat = 0.3
        /// Largeur de la case « +N ».
        var largeurPlus: CGFloat = 56
        /// Taille des aperçus (réglage) : miniatures et cadres communs, × cette valeur.
        var facteur: CGFloat = 1

        static let standard = Parametres()

        /// Les tailles des miniatures multipliées par `facteur`.
        var agrandis: Parametres {
            var parametres = self
            parametres.hauteurImage = (hauteurImage * facteur).rounded()
            parametres.largeurMin = (largeurMin * facteur).rounded()
            parametres.largeurMax = (largeurMax * facteur).rounded()
            parametres.facteur = 1
            return parametres
        }
    }

    /// - Parameters:
    ///   - proportions: largeur / hauteur de chaque fenêtre (1,6 si inconnue).
    ///   - reste: fenêtres non montrées (« +N » si plus de zéro).
    ///   - ancre: abscisse sous laquelle centrer les miniatures (le logo survolé).
    ///   - haut: ordonnée du haut du panneau (bas de la barre), coordonnées d'AppKit.
    ///   - ecran: cadre visible de l'écran de la barre (sans le Dock), coordonnées d'AppKit.
    static func disposer(
        proportions: [CGFloat],
        reste: Int = 0,
        ancre: CGFloat,
        haut: CGFloat,
        ecran: CGRect,
        parametres: Parametres = .standard
    ) -> DispositionApercus {
        let parametres = parametres.agrandis
        let largeurDispo = max(1, ecran.width - 2 * parametres.bordEcran - 2 * parametres.marge)
        let hauteurDispo = max(1, haut - ecran.minY - parametres.bordEcran - 2 * parametres.marge)
        let proportions = proportions.map { $0.isFinite && $0 > 0 ? $0 : 1.6 }
        let largeursPleines = proportions.map { proportion in
            min(parametres.largeurMax, max(parametres.largeurMin, parametres.hauteurImage * proportion))
        } + (reste > 0 ? [parametres.largeurPlus] : [])
        let total = largeursPleines.reduce(0, +) + parametres.ecart * CGFloat(max(0, largeursPleines.count - 1))
        // Réduite pour tenir sur une rangée, sans descendre sous `reductionMin`, puis davantage s'il le
        // faut pour tenir en hauteur.
        var echelle = total > largeurDispo ? max(parametres.reductionMin, largeurDispo / total) : 1
        var rangees = repartir(largeursPleines.map { $0 * echelle }, largeur: largeurDispo, ecart: parametres.ecart)
        while echelle > parametres.reductionExtreme,
              hauteur(rangees: rangees.count, echelle: echelle, parametres: parametres) > hauteurDispo
        {
            echelle = max(parametres.reductionExtreme, echelle * 0.9)
            rangees = repartir(largeursPleines.map { $0 * echelle }, largeur: largeurDispo, ecart: parametres.ecart)
        }
        let hauteurImage = (parametres.hauteurImage * echelle).rounded()
        let largeurs = largeursPleines.map { min(largeurDispo, ($0 * echelle).rounded()) }
        let hauteurCellule = hauteurImage + parametres.ecartTitre + parametres.hauteurTitre

        let largeursRangees = rangees.map { rangee in
            rangee.map { largeurs[$0] }.reduce(0, +) + parametres.ecart * CGFloat(max(0, rangee.count - 1))
        }
        let largeurContenu = largeursRangees.max() ?? 0
        let hauteurContenu = hauteur(rangees: rangees.count, echelle: echelle, parametres: parametres)

        var cases = Array(repeating: CGRect.zero, count: largeurs.count)
        for (numero, rangee) in rangees.enumerated() {
            // Chaque rangée est centrée dans le panneau.
            var x = parametres.marge + (largeurContenu - largeursRangees[numero]) / 2
            let y = parametres.marge + CGFloat(numero) * (hauteurCellule + parametres.ecart)
            for rang in rangee {
                cases[rang] = CGRect(x: x, y: y, width: largeurs[rang], height: hauteurCellule)
                x += largeurs[rang] + parametres.ecart
            }
        }
        let cellules = Array(cases.prefix(proportions.count))
        let images = zip(cellules, proportions).map { cellule, proportion in
            Self.ajuster(
                proportion: proportion,
                dans: CGRect(x: cellule.minX, y: cellule.minY, width: cellule.width, height: hauteurImage)
            )
        }
        let plus = reste > 0 ? cases.last.map { CGRect(x: $0.minX, y: $0.minY, width: $0.width, height: hauteurImage) }
            : nil

        let largeurPanneau = largeurContenu + 2 * parametres.marge
        let hauteurPanneau = hauteurContenu + 2 * parametres.marge
        // Centré sous le logo, gardé dans le cadre visible.
        let gauche = ecran.minX + parametres.bordEcran
        let droite = ecran.maxX - parametres.bordEcran - largeurPanneau
        let x = min(max(gauche, ancre - largeurPanneau / 2), max(gauche, droite))
        let panneau = CGRect(x: x.rounded(), y: haut - hauteurPanneau, width: largeurPanneau, height: hauteurPanneau)
        return DispositionApercus(panneau: panneau, cellules: cellules, images: images, plus: plus)
    }

    /// Rangées remplies de gauche à droite.
    private static func repartir(_ largeurs: [CGFloat], largeur: CGFloat, ecart: CGFloat) -> [[Int]] {
        var rangees: [[Int]] = [[]]
        var largeurRangee: CGFloat = 0
        for (rang, largeurCase) in largeurs.enumerated() {
            let ajout = (rangees[rangees.count - 1].isEmpty ? 0 : ecart) + largeurCase
            if !rangees[rangees.count - 1].isEmpty, largeurRangee + ajout > largeur {
                rangees.append([rang])
                largeurRangee = largeurCase
            } else {
                rangees[rangees.count - 1].append(rang)
                largeurRangee += ajout
            }
        }
        return rangees
    }

    private static func hauteur(rangees: Int, echelle: CGFloat, parametres: Parametres) -> CGFloat {
        let cellule = (parametres.hauteurImage * echelle).rounded() + parametres.ecartTitre + parametres.hauteurTitre
        return CGFloat(rangees) * cellule + parametres.ecart * CGFloat(max(0, rangees - 1))
    }

    /// Plus grand rectangle de cette proportion centré dans `boite`.
    static func ajuster(proportion: CGFloat, dans boite: CGRect) -> CGRect {
        let proportion = proportion.isFinite && proportion > 0 ? proportion : 1.6
        var taille = CGSize(width: boite.width, height: boite.width / proportion)
        if taille.height > boite.height {
            taille = CGSize(width: boite.height * proportion, height: boite.height)
        }
        return CGRect(
            x: (boite.midX - taille.width / 2).rounded(),
            y: (boite.midY - taille.height / 2).rounded(),
            width: taille.width.rounded(),
            height: taille.height.rounded()
        )
    }

    /// Miniature sous `point` (coordonnées du panneau, y vers le bas) ; dans le cadre commun d'un groupe,
    /// celle remontée au-dessus des autres (`devant`) si elle contient le point (elle est dessinée devant),
    /// sinon la plus en avant (la dernière).
    /// `associees` : celles remontées juste derrière `devant` (son groupe, son app), qui passent avant
    /// les autres, dans l'ordre où elles sont dessinées ; sans elles, une fenêtre hors du groupe restée
    /// derrière était choisie à leur place.
    func cellule(a point: CGPoint, devant: Int? = nil, associees: Set<Int> = []) -> Int? {
        guard cadreCommun != nil else {
            // Un groupe superposé parmi les miniatures : sa case suit la règle du cadre commun.
            if let groupe = groupesInclus.first(where: { $0.superpose && $0.cadre.contains(point) }) {
                return celluleSuperposee(a: point, parmi: groupe.rangs, devant: devant, associees: associees)
            }
            return cellules.firstIndex { $0.contains(point) }
        }
        if let devant, cellules.indices.contains(devant), cellules[devant].contains(point) {
            return devant
        }
        if let associee = cellules.indices.last(where: { associees.contains($0) && cellules[$0].contains(point) }) {
            return associee
        }
        return cellules.lastIndex { $0.contains(point) }
    }

    /// Dans une case de fenêtres superposées : celle de devant, puis ses compagnes, puis la plus en avant.
    private func celluleSuperposee(a point: CGPoint, parmi rangs: [Int], devant: Int?, associees: Set<Int>) -> Int? {
        let dessous = rangs.filter { cellules.indices.contains($0) && cellules[$0].contains(point) }
        if let devant, dessous.contains(devant) {
            return devant
        }
        return dessous.last { associees.contains($0) } ?? dessous.last
    }
}
