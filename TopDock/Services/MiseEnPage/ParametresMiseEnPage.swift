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

    /// Haut de la rangée des pastilles dans la barre de menus de hauteur `hauteurBarre` (y vers le bas) :
    /// centrée, mais une pastille plus haute que la barre (grands logos) descend au lieu de sortir de
    /// l'écran par le haut.
    func hautRangee(hauteurBarre: CGFloat) -> CGFloat {
        let hauteurRangee = hauteurPastille + 2 * Self.bordInterieur
        return max(-Self.bordInterieur, ((hauteurBarre - hauteurRangee) / 2).rounded(.down))
    }
}
