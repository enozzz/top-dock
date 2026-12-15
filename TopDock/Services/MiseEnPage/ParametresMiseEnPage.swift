import CoreGraphics

/// Valeurs des règles de mise en page (en points).
struct ParametresMiseEnPage: Equatable, Sendable {
    var largeurMinPastille: CGFloat
    var largeurMaxPastille: CGFloat
    var hauteurPastille: CGFloat
    var ecartPastilles: CGFloat
    var margeNormale: CGFloat
    var margeReduite: CGFloat
    var tailleLogo: CGFloat
    var ecartLogos: CGFloat
    /// « Icônes seules » : pastille sans numéro, les logos commencent près de son bord gauche.
    var sansNumero = false
    /// Largeur minimale d'une pastille choisie dans les Préférences, quand la place ne manque pas ; 0 : son numéro
    /// et une icône (`largeurBase`).
    var largeurMinVoulue: CGFloat = 0
    /// Place de chaque partie de la barre, posée en tirant ses traits (`PlacesParties`).
    var placesParties = PlacesParties()
    /// Logos posés depuis le bord gauche, sans être centrés dans une place plus large qu'eux (l'étagère).
    var logosAGauche = false
    /// « Pastilles vides : garder la largeur d'une icône » (`Reglages.pastillesConfort`) : coupé, une pastille vide
    /// garde la place de son numéro, même dans une place posée (`largeursRemplies`).
    var pastillesConfort = true
    /// « Apps sans fenêtre : peuvent passer en « +n » » : coupé, une place posée ne serre pas l'étagère sous ses
    /// apps (`bornesPartie`).
    var etagerePlusN = true
    /// Pendant le tirage du trait entre l'étagère et la partie à sa gauche, la largeur de l'étagère sous la souris :
    /// elle la prend telle quelle, même plus large que ses apps (`largeurEtagereVoulue`), et ne cède à sa voisine que
    /// ce que sa place posée a de plus (`ajusterEtagere`, une voisine au-delà de son maximum) : le trait suit la
    /// souris.
    var etagereTiree: CGFloat?

    static let standard = ParametresMiseEnPage(
        largeurMinPastille: 26,
        largeurMaxPastille: 240,
        hauteurPastille: 24,
        ecartPastilles: 4,
        margeNormale: 60,
        margeReduite: 30,
        tailleLogo: 20,
        ecartLogos: 3
    )

    /// Place verticale des pastilles et du verre de la barre au repos, dans la barre de menus de hauteur
    /// `hauteurBarre` (y vers le bas), sur un écran de densité `echelle`. Le verre s'arrête un pixel au-dessus du bas
    /// de la barre de menus : son liseré, dessiné un pixel dehors, n'en sort pas.
    /// - La rangée y tient avec son bord intérieur : elle y est centrée, son verre a ses quatre coins arrondis.
    /// - Sinon (grands logos, barre de menus basse) : le verre prend toute la hauteur de la barre de menus, du haut
    ///   de l'écran à son bas, ses quatre coins arrondis entiers, comme tout verre Liquid Glass. Avant, il commençait
    ///   au-dessus de l'écran : les deux bouts de la barre y gardaient un morceau de coin arrondi, comme rognés ;
    ///   pendu plus haut, côtés droits jusqu'en haut, ses bouts faisaient deux traits nets. Les pastilles sont
    ///   centrées dans le verre, au pixel près, le pixel de reste dessous. Une pastille plus haute que la barre de
    ///   menus commence en haut, son verre dessous.
    func verticale(hauteurBarre: CGFloat, echelle: CGFloat) -> VerticaleBarre {
        let echelle = max(1, echelle)
        let hauteurRangee = hauteurPastille + 2 * Self.bordInterieur
        let basVerre = hauteurBarre - 1 / echelle
        guard hauteurRangee > hauteurBarre else {
            let haut = ((hauteurBarre - hauteurRangee) / 2).rounded(.down)
            return VerticaleBarre(
                hautPastilles: haut + Self.bordInterieur,
                verre: haut ... max(haut, min(haut + hauteurRangee, basVerre))
            )
        }
        let libre = max(0, basVerre - hauteurPastille)
        let haut = (libre / 2 * echelle).rounded(.down) / echelle
        // Pastilles qui atteignent le bas du verre : il descend sous elles comme sous une pastille de la loupe
        // (`VerreVague.bosse`). Au repos, la fenêtre le coupe ; agrandie (loupe, aperçus), la rangée entière garde
        // son verre, au lieu de pastilles poussées qui pendaient sans verre derrière.
        let basPastilles = haut + hauteurPastille
        let bas = basPastilles >= basVerre ? basPastilles + Self.bordInterieur - 1 / echelle : basVerre
        return VerticaleBarre(hautPastilles: haut, verre: 0 ... max(0, bas))
    }
}

/// Place verticale de la barre au repos (`ParametresMiseEnPage.verticale`), y vers le bas depuis le haut de l'écran.
struct VerticaleBarre: Equatable, Sendable {
    /// Haut des pastilles.
    var hautPastilles: CGFloat
    /// Haut et bas du verre de la barre, jamais au-dessus de l'écran.
    var verre: ClosedRange<CGFloat>
}
