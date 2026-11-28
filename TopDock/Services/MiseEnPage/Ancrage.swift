import CoreGraphics

/// Règle « rien ne se dérobe sous le curseur » : pendant un survol, quand la disposition d'une barre
/// change (révélation des autres bureaux ou des apps gardées, étagère, « + », logos qui arrivent ou
/// partent, mesure de la place), l'élément sous la souris (logo, puis pastille, puis « + ») garde
/// exactement son abscisse : toute la barre est translatée d'autant. Ce qui arrive s'ajoute donc du côté
/// où il y a de la place, loin du curseur ; si l'écran manque, la barre bute sur son bord (le côté
/// opposé cède). Logique pure.
enum Ancrage {
    enum Cible: Hashable {
        case logo(bureau: UInt64, fenetre: CGWindowID)
        /// Le « + », avec le bureau de la pastille qu'il suit : parti après d'autres bureaux, ce n'est plus le même
        /// repère (il ne reste pas sous la souris).
        case plus(apres: UInt64)
        case pastille(UInt64)

        /// Ordre de recherche sous la souris : un logo avant sa pastille, une pastille avant le « + », comme la barre
        /// (`BarreVue.suivre` : la pastille sous la souris d'abord, le « + » ensuite).
        var rang: Int {
            switch self {
            case .logo: 0
            case .pastille: 1
            case .plus: 2
            }
        }
    }

    /// Un élément placé : sa cible et son étendue horizontale, en coordonnées de l'écran.
    struct Element: Equatable {
        let cible: Cible
        let debut: CGFloat
        let largeur: CGFloat

        func contient(_ x: CGFloat) -> Bool {
            x >= debut && x < debut + largeur
        }
    }

    /// Éléments d'une disposition (abscisses depuis le bord gauche de l'écran) : pastilles, logos montrés,
    /// « + ». `contenus` : un par pastille, dans l'ordre.
    static func elements(
        _ disposition: DispositionBarre,
        contenus: [ContenuPastille],
        tailleLogo: CGFloat
    ) -> [Element] {
        var elements: [Element] = []
        for (pastille, contenu) in zip(disposition.pastilles, contenus) {
            let debut = disposition.x + pastille.x
            elements.append(Element(cible: .pastille(contenu.bureau), debut: debut, largeur: pastille.largeur))
            for (position, fenetre) in zip(pastille.logos.positions, contenu.fenetres) {
                let cible = Cible.logo(bureau: contenu.bureau, fenetre: fenetre.id)
                elements.append(Element(cible: cible, debut: debut + position, largeur: tailleLogo))
            }
        }
        if let bouton = disposition.boutonAjout, let suivie = contenus[safe: bouton.apres] {
            let cible = Cible.plus(apres: suivie.bureau)
            elements.append(Element(cible: cible, debut: disposition.x + bouton.x, largeur: bouton.largeur))
        }
        return elements
    }

    /// L'élément visé à l'abscisse `x` : le plus petit qui la contient (un logo avant sa pastille ; entre
    /// deux logos qui se chevauchent, le premier, qui passe dessus).
    static func cible(a x: CGFloat, dans elements: [Element]) -> Element? {
        elements.filter { $0.contient(x) }.min { $0.cible.rang < $1.cible.rang }
    }

    /// Décalage à donner à la nouvelle disposition pour que l'élément sous la souris (lu dans `avant`)
    /// garde son abscisse ; 0 s'il n'y en a pas ou s'il a disparu.
    static func decalage(souris x: CGFloat, avant: [Element], apres: [Element]) -> CGFloat {
        guard let visee = cible(a: x, dans: avant),
              let arrivee = apres.first(where: { $0.cible == visee.cible })
        else {
            return 0
        }
        return visee.debut - arrivee.debut
    }

    /// Où la barre se trouve : largeur de son écran (bord droit de sa zone sur un écran à encoche), taille
    /// de ses logos et bord gauche de sa zone.
    struct Cadre {
        let largeurEcran: CGFloat
        let tailleLogo: CGFloat
        var debut: CGFloat = 0
    }

    /// La disposition `apres`, translatée pour que l'élément sous la souris ne bouge pas, puis gardée
    /// dans l'écran ; le déplacement qui reste à l'élément visé (0, sauf contre un bord de l'écran ;
    /// `nil` sans élément visé) ; et cet élément.
    /// - Parameter vises: les éléments tels que la souris les vise (loupe ouverte, `BarreVue.elementsVises`) :
    ///   l'élément visé y est cherché, puis son déplacement est lu de `avant` (cadres voulus) à `apres`. Sans eux,
    ///   il est cherché dans `avant`. Un « + » visé dans `vises` mais parti suivre d'autres bureaux (absent de
    ///   `apres`) est remplacé par l'élément sous la souris au repos : la barre ne suit pas ce qui part. Pas un logo
    ///   fermé sous la souris : la barre reste en place, sans prendre son voisin pour repère.
    static func ancrer(
        _ apres: DispositionBarre,
        contenus: [ContenuPastille],
        avant: [Element],
        vises: [Element]? = nil,
        souris x: CGFloat,
        cadre: Cadre
    ) -> Ancree {
        let elementsApres = elements(apres, contenus: contenus, tailleLogo: cadre.tailleLogo)
        var cherchees = [cible(a: x, dans: vises ?? avant)]
        if vises != nil, case .plus = cherchees.first??.cible {
            cherchees.append(cible(a: x, dans: avant))
        }
        let trouvee = cherchees.lazy.compactMap { cherchee -> (visee: Element, arrivee: Element)? in
            guard let cherchee, let visee = avant.first(where: { $0.cible == cherchee.cible }),
                  let arrivee = elementsApres.first(where: { $0.cible == visee.cible })
            else {
                return nil
            }
            return (visee, arrivee)
        }.first
        guard let (visee, arrivee) = trouvee else { return Ancree(disposition: apres, reste: nil, cible: nil) }
        var ancree = apres
        // Point entier, comme toutes les places de la barre (fenêtre au pixel près) : reste ≤ 0,5 pt.
        let voulu = (apres.x + visee.debut - arrivee.debut).rounded()
        ancree.x = min(max(cadre.debut, voulu), max(cadre.debut, cadre.largeurEcran - apres.largeur))
        let reste = abs(ancree.x - (apres.x + visee.debut - arrivee.debut))
        return Ancree(disposition: ancree, reste: reste, cible: visee.cible)
    }

    /// Résultat de `ancrer` : la disposition translatée, le déplacement qui reste à l'élément tenu en place et cet
    /// élément (`nil` tous deux sans élément visé).
    struct Ancree {
        let disposition: DispositionBarre
        let reste: CGFloat?
        let cible: Cible?
    }
}

/// Déplacements de l'élément visé pendant un survol, à chaque nouvelle disposition (`Ancrage`). Ligne de
/// `--diagnostic` : `Visé (survol) <écran> : N dispositions, déplacement max D pt`.
struct SuiviVise: Equatable {
    private(set) var parEcran: [String: (nombre: Int, max: CGFloat)] = [:]

    mutating func noter(ecran: String, deplacement: CGFloat) {
        let avant = parEcran[ecran] ?? (0, 0)
        parEcran[ecran] = (avant.nombre + 1, max(avant.max, deplacement))
    }

    func lignes() -> [String] {
        parEcran.keys.sorted().compactMap { ecran in
            parEcran[ecran].map { suivi in
                String(
                    format: "Visé (survol) \(ecran) : %d dispositions, déplacement max %.1f pt",
                    suivi.nombre,
                    suivi.max
                )
            }
        }
    }

    static func == (gauche: SuiviVise, droite: SuiviVise) -> Bool {
        gauche.lignes() == droite.lignes()
    }
}
