import CoreGraphics

/// Place libre sur la barre de menus d'un écran, en points depuis son bord gauche.
struct PlaceBarre: Equatable, Sendable {
    /// Largeur de l'écran.
    var largeurEcran: CGFloat
    /// Largeur occupée à gauche par les menus de l'app (logo Apple compris).
    var finMenus: CGFloat
    /// Largeur occupée à droite par les icônes de la barre.
    var debutIcones: CGFloat
    /// Partie de la barre de menus où poser la rangée, sur un écran à encoche (`avecEncoche`) ; `nil` : toute
    /// la largeur.
    var zone: ClosedRange<CGFloat>?
    /// La largeur de chaque côté vient d'une vraie mesure, pas de la place prudente : seul un côté mesuré peut
    /// être recouvert (`recouvrant`), sa fin réelle n'étant pas connue sinon.
    var menusMesures = true
    var iconesMesurees = true

    /// Toutes les valeurs sont finies : sinon, aucune disposition (une position NaN fait lever une
    /// exception à Core Animation).
    var finie: Bool {
        largeurEcran.isFinite && finMenus.isFinite && debutIcones.isFinite
    }

    /// Garde-fou contre une mesure absurde : chaque côté entre 0 et la largeur de l'écran ; un côté
    /// non fini prend la place par défaut de son côté, plutôt que rien.
    func bornee(menusParDefaut: CGFloat, iconesParDefaut: CGFloat) -> PlaceBarre {
        let largeur = largeurEcran.isFinite ? max(0, largeurEcran) : 0
        func borner(_ valeur: CGFloat, parDefaut: CGFloat) -> CGFloat {
            min(largeur, max(0, valeur.isFinite ? valeur : parDefaut))
        }
        return PlaceBarre(
            largeurEcran: largeur,
            finMenus: borner(finMenus, parDefaut: menusParDefaut),
            debutIcones: borner(debutIcones, parDefaut: iconesParDefaut),
            zone: zone,
            menusMesures: menusMesures,
            iconesMesurees: iconesMesurees
        )
    }

    /// Bord gauche de la place libre avec cette marge, en point entier.
    func bordGauche(marge: CGFloat) -> CGFloat {
        let bord = (finMenus + marge).rounded(.up)
        return zone.map { max(bord, $0.lowerBound.rounded(.up)) } ?? bord
    }

    /// Bord droit de la place libre avec cette marge, en point entier.
    func bordDroit(marge: CGFloat) -> CGFloat {
        let bord = (largeurEcran - debutIcones - marge).rounded(.down)
        return zone.map { min(bord, $0.upperBound.rounded(.down)) } ?? bord
    }

    /// Vrai si une barre de `gauche` à `droite` (depuis le bord de l'écran) ne couvre ni les menus, ni les
    /// icônes, ni l'encoche.
    func contient(gauche: CGFloat, droite: CGFloat) -> Bool {
        gauche >= finMenus && droite <= largeurEcran - debutIcones
            && (zone.map { gauche >= $0.lowerBound && droite <= $0.upperBound } ?? true)
    }

    /// La même place avec `largeur` de moins à droite (place réservée à ce qui suit la rangée).
    func reservant(_ largeur: CGFloat) -> PlaceBarre {
        var reduite = self
        reduite.debutIcones += largeur
        if let zone, zone.upperBound < largeurEcran {
            reduite.zone = zone.lowerBound ... max(zone.lowerBound, zone.upperBound - largeur)
        }
        return reduite
    }

    /// Abscisse voulue d'une barre de `largeur` : centrée sur l'écran. Les menus et les icônes sont des limites :
    /// ils la poussent sans la coller à eux, elle ne saute pas d'une app à l'autre.
    func centre(largeur: CGFloat) -> CGFloat {
        ((largeurEcran - largeur) / 2).rounded(.down)
    }

    /// Avance donnée au côté droit de l'encoche quand aucun côté n'est encore retenu.
    static let avanceCoteDroit: CGFloat = 80
    /// Sous cette place, un côté ne garde rien : avec les marges, il ne tiendrait plus rien (constaté avec
    /// une encoche simulée : 39 pt à droite, 107 à gauche, barre cachée).
    static let placeUtileCote: CGFloat = 150
    /// Place de plus qu'il faut à l'autre côté pour que la rangée traverse l'encoche : les menus changent à
    /// chaque app, elle ne doit pas sauter d'un côté à l'autre à chaque ⌘-Tab.
    static let ecartChangementCote: CGFloat = 200

    /// Écran à encoche : les icônes ne la passent pas (`debutIcones` est borné), et la rangée va d'un seul
    /// côté. `aDroite` : côté où elle est déjà, gardé sauf si `ecartChangementCote` le dit ; sans côté retenu,
    /// le plus grand, à droite à peu près à égalité. Elle n'est pas coupée en deux : les menus qui sautent
    /// l'encoche ne laissent souvent qu'un côté.
    func avecEncoche(_ encoche: Encoche, aDroite: Bool? = nil) -> PlaceBarre {
        var place = self
        place.debutIcones = min(debutIcones, max(0, largeurEcran - encoche.fin))
        let gauche = encoche.debut - finMenus
        let droite = largeurEcran - place.debutIcones - max(encoche.fin, finMenus)
        let versLaDroite: Bool = if let aDroite {
            Self.gardeSonCote(ici: aDroite ? droite : gauche, autre: aDroite ? gauche : droite)
                ? aDroite
                : droite >= gauche
        } else {
            droite + (droite >= Self.placeUtileCote ? Self.avanceCoteDroit : 0) >= gauche
        }
        place.zone = versLaDroite ? encoche.zoneDroite(largeurEcran: largeurEcran) : encoche.zoneGauche
        return place
    }

    private static func gardeSonCote(ici: CGFloat, autre: CGFloat) -> Bool {
        ici >= placeUtileCote && autre - ici < ecartChangementCote
    }
}
