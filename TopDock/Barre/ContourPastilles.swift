import CoreGraphics

/// Contour de sélection d'une série de pastilles contiguës, qui suit leurs formes telles que la loupe les étend
/// (une pastille descendue fait une marche dans le contour) : calculs purs.
///
/// Le contour est fait de pièces droites (fond, traits) et de coins arrondis, chacune un calque posé dans la
/// transaction qui change les formes : leurs glissements additifs sont ceux des formes, et le contour les suit
/// à chaque image, sans animation propre. Pour une série donnée, le nombre de pièces ne change pas : une marche
/// qui disparaît garde ses pièces, réduites à rien.
///
/// Les traits empiètent un peu sur les coins et les traits voisins (`chevauchement`) : opaques dans un groupe, leurs
/// chevauchements ne se voient pas, alors que deux bords jointifs, lissés, laisseraient un point plus clair.
///
/// Repère de la rangée ; le haut des pastilles (`minY`) est commun à la série, et une pastille étendue descend
/// vers `maxY`.
enum ContourPastilles {
    /// Empiètement d'un trait sur ses voisins, en points (au plus la moitié du rayon d'un coin : le trait reste
    /// dans l'arc).
    static let chevauchement: CGFloat = 1
    /// Une pastille de la série : sa forme élargie de la marge du cadre, et le rayon de ses coins.
    struct Forme: Equatable {
        var cadre: CGRect
        var rayon: CGFloat
    }

    /// Coin arrondi du contour : sa boîte (de côté le rayon) et le coin du cercle qui s'y montre.
    struct Coin: Equatable {
        var boite: CGRect
        /// Coin du côté `minX` (sinon `maxX`).
        var gauche: Bool
        /// Coin du côté `minY`, le haut des pastilles (sinon `maxY`).
        var haut: Bool
    }

    struct Geometrie: Equatable {
        /// Boîte qui englobe la série (repère de la rangée) : le cadre du calque, auquel le reste est rapporté.
        var boite: CGRect
        /// Pièces du fond, opaques dans un masque : leur union est la forme de la série (les pastilles, puis, par
        /// jonction, le pont et, de chaque côté, le disque et la bande qui suivent le coin de la marche).
        var fond: [Forme]
        /// Traits droits du contour, à l'intérieur de la forme.
        var traits: [CGRect]
        var coins: [Coin]
    }

    /// Le contour des formes `formes`, de gauche à droite (au moins une), en traits d'épaisseur `epaisseur` ;
    /// `nil` sans forme.
    static func geometrie(_ formes: [Forme], epaisseur: CGFloat) -> Geometrie? {
        guard let premiere = formes.first else { return nil }
        let pieces = formes.map { forme in
            Forme(cadre: forme.cadre, rayon: max(0, min(forme.rayon, forme.cadre.width / 2, forme.cadre.height / 2)))
        }
        let boite = pieces.dropFirst().reduce(premiere.cadre) { $0.union($1.cadre) }
        let haut = boite.minY
        var resultat = Geometrie(boite: boite, fond: pieces, traits: [], coins: [])
        let (gauche, droite) = (pieces[0], pieces[pieces.count - 1])
        let (dg, dd) = (empietement(gauche.rayon), empietement(droite.rayon))
        // Bord du haut, côtés extérieurs et coins extérieurs.
        resultat.traits = [
            rect(gauche.cadre.minX + gauche.rayon - dg, droite.cadre.maxX - droite.rayon + dd, haut, haut + epaisseur),
            rect(
                gauche.cadre.minX,
                gauche.cadre.minX + epaisseur,
                haut + gauche.rayon - dg,
                gauche.cadre.maxY - gauche.rayon + dg
            ),
            rect(
                droite.cadre.maxX - epaisseur,
                droite.cadre.maxX,
                haut + droite.rayon - dd,
                droite.cadre.maxY - droite.rayon + dd
            ),
        ]
        resultat.coins = [
            coin(x: gauche.cadre.minX, y: haut, rayon: gauche.rayon, gauche: true, haut: true),
            coin(x: droite.cadre.maxX, y: haut, rayon: droite.rayon, gauche: false, haut: true),
            coin(x: gauche.cadre.minX, y: gauche.cadre.maxY, rayon: gauche.rayon, gauche: true, haut: false),
            coin(x: droite.cadre.maxX, y: droite.cadre.maxY, rayon: droite.rayon, gauche: false, haut: false),
        ]
        // Bas de chaque pastille, entre ses coins (arrondis ou rendus carrés par la voisine).
        var debuts = [gauche.cadre.minX + gauche.rayon - dg]
        var fins: [CGFloat] = []
        for (avant, apres) in zip(pieces, pieces.dropFirst()) {
            let jonction = Jonction(avant, apres, haut: haut, epaisseur: epaisseur)
            resultat.fond += jonction.fond
            resultat.traits += jonction.traits
            resultat.coins += jonction.coins
            fins.append(avant.cadre.maxX - jonction.coinGauche + empietement(jonction.coinGauche))
            debuts.append(apres.cadre.minX + jonction.coinDroit - empietement(jonction.coinDroit))
        }
        fins.append(droite.cadre.maxX - droite.rayon + dd)
        for (piece, (debut, fin)) in zip(pieces, zip(debuts, fins)) {
            resultat.traits.append(rect(debut, fin, piece.cadre.maxY - epaisseur, piece.cadre.maxY))
        }
        return resultat
    }

    /// Empiètement d'un trait sur un coin de rayon `rayon` : aucun sans coin.
    static func empietement(_ rayon: CGFloat) -> CGFloat {
        min(chevauchement, rayon / 2)
    }

    /// Entre deux pastilles voisines : le pont qui les relie jusqu'au bas de la moins descendue, son trait du
    /// bas, et la marche de chaque côté (côté de la plus descendue, sous le pont, avec son coin arrondi).
    private struct Jonction {
        /// Le pont, puis le disque et la bande de chaque côté.
        let fond: [Forme]
        let traits: [CGRect]
        let coins: [Coin]
        /// Rayon du coin du bas, côté jonction, de la pastille de gauche (0 si elle ne descend pas plus bas).
        let coinGauche: CGFloat
        let coinDroit: CGFloat

        init(_ avant: Forme, _ apres: Forme, haut: CGFloat, epaisseur: CGFloat) {
            let bas = min(avant.cadre.maxY, apres.cadre.maxY)
            coinGauche = min(avant.rayon, max(0, avant.cadre.maxY - apres.cadre.maxY))
            coinDroit = min(apres.rayon, max(0, apres.cadre.maxY - avant.cadre.maxY))
            // Le pont couvre aussi les coins arrondis qu'il rend carrés.
            let pont = Forme(
                cadre: ContourPastilles.rect(avant.cadre.maxX - avant.rayon, apres.cadre.minX + apres.rayon, haut, bas),
                rayon: 0
            )
            fond = [pont]
                + Self.coinDeMarche(avant, coin: coinGauche, gauche: false)
                + Self.coinDeMarche(apres, coin: coinDroit, gauche: true)
            let (dg, dd) = (ContourPastilles.empietement(coinGauche), ContourPastilles.empietement(coinDroit))
            traits = [
                // Prolongé d'une épaisseur de chaque côté : il recouvre le bas des pastilles ou le pied des marches.
                ContourPastilles.rect(avant.cadre.maxX - epaisseur, apres.cadre.minX + epaisseur, bas - epaisseur, bas),
                ContourPastilles.rect(
                    avant.cadre.maxX - epaisseur, avant.cadre.maxX, bas - epaisseur, avant.cadre.maxY - coinGauche + dg
                ),
                ContourPastilles.rect(
                    apres.cadre.minX, apres.cadre.minX + epaisseur, bas - epaisseur, apres.cadre.maxY - coinDroit + dd
                ),
            ]
            coins = [
                ContourPastilles.coin(
                    x: avant.cadre.maxX,
                    y: avant.cadre.maxY,
                    rayon: coinGauche,
                    gauche: false,
                    haut: false
                ),
                ContourPastilles.coin(
                    x: apres.cadre.minX,
                    y: apres.cadre.maxY,
                    rayon: coinDroit,
                    gauche: true,
                    haut: false
                ),
            ]
        }

        /// Sous le pont, le coin de la marche d'une pastille (côté `gauche` ou droit) a le rayon `coin`, plus petit
        /// que le sien si la marche est basse : un disque de ce rayon dans le coin, puis la bande du bas jusqu'où
        /// son propre arrondi s'arrête, remplissent le fond jusqu'au trait. Réduits à rien sans marche.
        private static func coinDeMarche(_ forme: Forme, coin: CGFloat, gauche: Bool) -> [Forme] {
            let cadre = forme.cadre
            let bas = cadre.maxY
            let disque = gauche
                ? ContourPastilles.rect(cadre.minX, cadre.minX + 2 * coin, bas - 2 * coin, bas)
                : ContourPastilles.rect(cadre.maxX - 2 * coin, cadre.maxX, bas - 2 * coin, bas)
            let bande = gauche
                ? ContourPastilles.rect(cadre.minX + coin, cadre.minX + forme.rayon, bas - coin, bas)
                : ContourPastilles.rect(cadre.maxX - forme.rayon, cadre.maxX - coin, bas - coin, bas)
            return [Forme(cadre: disque, rayon: coin), Forme(cadre: bande, rayon: 0)]
        }
    }

    /// Rectangle de `x0` à `x1` et de `y0` à `y1`, réduit à rien s'il est retourné.
    static func rect(_ x0: CGFloat, _ x1: CGFloat, _ y0: CGFloat, _ y1: CGFloat) -> CGRect {
        CGRect(x: x0, y: y0, width: max(0, x1 - x0), height: max(0, y1 - y0))
    }

    /// Coin de rayon `rayon` dont le sommet est en (`x`, `y`).
    static func coin(x: CGFloat, y: CGFloat, rayon: CGFloat, gauche: Bool, haut: Bool) -> Coin {
        Coin(
            boite: CGRect(x: gauche ? x : x - rayon, y: haut ? y : y - rayon, width: rayon, height: rayon),
            gauche: gauche,
            haut: haut
        )
    }
}
