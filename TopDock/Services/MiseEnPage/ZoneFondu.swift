import CoreGraphics

/// Partie de la barre de menus laissée libre par les menus et les icônes, en points depuis le bord gauche de
/// l'écran, en mode « fondu » (`ChevauchementZones.fondu`) : Top Dock y est intact, s'efface progressivement en
/// s'approchant de ses bords, et n'existe plus au-delà, où les menus et les icônes restent lisibles et cliquables.
struct ZoneFondu: Equatable, Sendable {
    /// Dessous, rien de Top Dock ; au-dessus, il monte jusqu'à son opacité sur `longueur`.
    var debut: CGFloat
    /// Au-dessus, rien de Top Dock.
    var fin: CGFloat

    /// Longueur du dégradé.
    static let longueur: CGFloat = 40
    /// Avance du fondu des numéros et des séparateurs sur le dégradé, vers le centre de la zone : pleins et
    /// contrastés, ils resteraient lisibles sur un fond de pastille déjà effacé.
    static let avanceDetails: CGFloat = 24
    /// Air laissé après les menus.
    static let ecartMenus: CGFloat = 6
    /// Air laissé avant les icônes : plus qu'un pas de la sonde des icônes (16 pt), qui voit ainsi un trou avant
    /// la fenêtre de Top Dock et trouve leur vrai bord.
    static let ecartIcones: CGFloat = 20
    /// Bout de la zone montré à la sonde des icônes : plus qu'un pas, pour qu'une sonde y tombe forcément.
    static let boutSonde: CGFloat = 24
    /// Sous cette largeur, plus rien ne se lirait : la barre reste entre les menus et les icônes.
    static let largeurMin: CGFloat = 80
    /// Une fenêtre ne peut pas être vide : Top Dock entièrement sous les menus garde ce point, transparent.
    static let largeurFenetreMin: CGFloat = 1

    /// La zone de cette place stricte. Des menus non mesurés ne sont pas fondus : leur fin réelle n'est pas connue.
    /// Les icônes si : leur place prudente en couvre assez, et c'est une fenêtre arrêtée avant elles qui permet à la
    /// sonde de les mesurer (après un lancement, une barre posée dessus la laisserait « masquée » pour toujours, et le
    /// survol n'y ferait rien). `devant` : côtés où Top Dock passe devant, chacun
    /// jusqu'à ce qui reste visible depuis le bord de l'écran (`RecouvrementZones.limiteMenus`) ; il ne s'y efface
    /// qu'au-delà, ou pas du tout s'il n'y arrive pas.
    init?(stricte: PlaceBarre, devant: (menus: CGFloat?, icones: CGFloat?) = (nil, nil)) {
        guard stricte.finie else { return nil }
        let menus = (stricte.finMenus + Self.ecartMenus).rounded(.up)
        debut = stricte.menusMesures ? min(menus, devant.menus ?? menus) : -Self.longueur
        let icones = (stricte.largeurEcran - stricte.debutIcones - Self.ecartIcones).rounded(.down)
        fin = max(icones, devant.icones.map { stricte.largeurEcran - $0 } ?? icones)
        guard fin - debut >= Self.largeurMin else { return nil }
    }

    /// Ce qui reste de `etendue` (depuis le bord gauche de l'écran) dans la zone.
    func coupe(_ etendue: ClosedRange<CGFloat>) -> ClosedRange<CGFloat> {
        let gauche = min(max(etendue.lowerBound, debut), fin - Self.largeurFenetreMin)
        return gauche ... max(gauche + Self.largeurFenetreMin, min(etendue.upperBound, fin))
    }

    /// Opacité à `x` : montée douce, sans cassure aux deux bouts du dégradé.
    func opacite(a x: CGFloat) -> CGFloat {
        min(Self.montee(x - debut), Self.montee(fin - x))
    }

    /// Opacité d'un numéro ou d'un séparateur centré à `x`, qui s'ajoute au dégradé : le même, avancé vers le centre
    /// de `avanceDetails`. Rien à gauche d'une zone sans dégradé de ce côté (menus non mesurés).
    func opaciteDetails(a x: CGFloat) -> CGFloat {
        let gauche = debut < 0 ? 1 : Self.montee(x - debut - Self.avanceDetails)
        return min(gauche, Self.montee(fin - x - Self.avanceDetails))
    }

    private static func montee(_ distance: CGFloat) -> CGFloat {
        let part = min(1, max(0, distance / longueur))
        return part * part * (3 - 2 * part)
    }

    /// Une fenêtre sur `etendue` (depuis le bord gauche de l'écran) touche un dégradé : elle a besoin du masque.
    func fond(fenetre etendue: ClosedRange<CGFloat>) -> Bool {
        etendue.lowerBound < debut + Self.longueur || etendue.upperBound > fin - Self.longueur
    }

    /// La zone qui couvre celle-ci et `autre` : la fenêtre pendant que les bords glissent de l'une à l'autre.
    func union(_ autre: ZoneFondu) -> ZoneFondu {
        var zone = self
        zone.debut = min(debut, autre.debut)
        zone.fin = max(fin, autre.fin)
        return zone
    }
}

extension PlaceBarre {
    /// La place que le mode « fondu » donne à la barre : sans les menus ni les icônes mesurés, pour que ni sa
    /// largeur ni sa position n'en dépendent. Des menus non mesurés restent comptés, comme dans `ZoneFondu`, et
    /// l'encoche reste respectée.
    var sansMenusNiIcones: PlaceBarre {
        var place = self
        if menusMesures {
            place.finMenus = 0
        }
        place.debutIcones = 0
        return place
    }
}
