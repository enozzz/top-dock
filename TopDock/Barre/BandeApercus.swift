import CoreGraphics
import Foundation

// MARK: - Bande des miniatures

/// Rangée de miniatures plus large que le panneau, parce qu'elles sont nombreuses (`ChoixApercus.maximum`)
/// ou que le bord de l'écran la coupe : ce qui dépasse est découpé, et le défilement (molette ou trackpad)
/// ou le suivi du curseur la font glisser. Logique pure, dans le repère du panneau (y vers le bas).
struct BandeApercus: Equatable, Sendable {
    /// Largeur du fondu des bords du cadre, du côté où des miniatures restent hors de lui.
    static let fondu: CGFloat = 28

    /// Abscisses du panneau où les miniatures sont visibles (entre ses marges).
    var visible: ClosedRange<CGFloat>
    /// Largeur de toute la bande (de la première miniature à la dernière).
    var largeur: CGFloat
    /// Ce qui dépasse à gauche : de 0 (la première à gauche) à `decalageMax` (la dernière à droite).
    var decalage: CGFloat = 0

    var decalageMax: CGFloat {
        max(0, largeur - (visible.upperBound - visible.lowerBound))
    }

    /// Des miniatures restent hors du cadre à gauche, à droite.
    var resteAGauche: Bool {
        decalage > 0.5
    }

    var resteADroite: Bool {
        decalage < decalageMax - 0.5
    }
}

extension DispositionApercus {
    /// Toutes les miniatures sur une rangée entière, à leur taille (`parametres.facteur` compris), plus
    /// large que l'écran s'il le faut : `decoupee` la pose et la découpe. `tailles` : l'image d'une entrée
    /// quand elle n'est pas celle d'une miniature (un bureau) ; tout le monde reste aligné en haut.
    static func disposerBande(
        proportions: [CGFloat],
        haut: CGFloat,
        parametres: Parametres = .standard,
        tailles: [CGSize?] = []
    ) -> DispositionApercus {
        let parametres = parametres.agrandis
        let proportions = proportions.map { $0.isFinite && $0 > 0 ? $0 : 1.6 }
        let largeurs = proportions.enumerated().map { rang, proportion in
            tailles[safe: rang].flatMap(\.self)?.width
                ?? min(parametres.largeurMax, max(parametres.largeurMin, parametres.hauteurImage * proportion))
                .rounded()
        }
        let hauteursImages = proportions.indices
            .map { tailles[safe: $0].flatMap(\.self)?.height ?? parametres.hauteurImage }
        let pied = parametres.ecartTitre + parametres.hauteurTitre
        let hauteurCellule = (hauteursImages.max() ?? parametres.hauteurImage) + pied
        var x = parametres.marge
        var cellules: [CGRect] = []
        for (rang, largeur) in largeurs.enumerated() {
            cellules.append(CGRect(x: x, y: parametres.marge, width: largeur, height: hauteursImages[rang] + pied))
            x += largeur + parametres.ecart
        }
        let largeurBande = max(0, x - parametres.ecart - parametres.marge)
        let largeurRangee = largeurBande + 2 * parametres.marge
        let hauteurPanneau = hauteurCellule + 2 * parametres.marge
        let images = cellules.indices.map { rang in
            let boite = CGRect(
                x: cellules[rang].minX,
                y: cellules[rang].minY,
                width: cellules[rang].width,
                height: hauteursImages[rang]
            )
            return tailles[safe: rang].flatMap(\.self) == nil ? Self.ajuster(
                proportion: proportions[rang],
                dans: boite
            ) : boite
        }
        return DispositionApercus(
            panneau: CGRect(x: 0, y: haut - hauteurPanneau, width: largeurRangee, height: hauteurPanneau),
            cellules: cellules,
            images: images,
            plus: nil
        )
    }

    /// Taille d'un bureau montré seul, pour cet écran (`bureau`, coordonnées du haut) : la même, qu'il soit
    /// seul ou côte à côte avec d'autres. Le panneau tient sous `haut`, dans le cadre visible `ecran`.
    static func tailleBureauSeul(
        _ bureau: CGRect,
        haut: CGFloat,
        ecran: CGRect,
        parametres: Parametres = .standard
    ) -> CGSize {
        let groupe = disposerGroupe(
            cadres: [],
            ancre: 0,
            haut: haut,
            ecran: ecran,
            bureau: bureau,
            parametres: parametres
        )
        return groupe.cadreCommun?.size ?? bureau.size
    }

    /// Abscisses du bord gauche de la rangée entière (cette disposition) où le curseur reste sur ses
    /// miniatures : le milieu de la première d'un côté, de la dernière de l'autre, écran ou non. Curseur près d'un
    /// bord de `bornes`, cette limite laisserait la dernière coupée : la rangée va alors jusqu'à entrer entière.
    func originesPermises(curseur: CGFloat, bornes: ClosedRange<CGFloat>? = nil) -> ClosedRange<CGFloat> {
        guard let premiere = cellules.map(\.midX).min(), let derniere = cellules.map(\.midX).max() else {
            return curseur ... curseur
        }
        let bas = curseur - derniere
        let haut = curseur - premiere
        guard let bornes else { return bas ... haut }
        return min(bas, bornes.upperBound - panneau.width) ... max(haut, bornes.lowerBound)
    }

    /// Les aperçus de la rangée entière, de gauche à droite : un cadre par bureau ou groupe superposé, sinon
    /// une cellule.
    var casesRangee: [CGRect] {
        let cadres = groupesInclus.filter(\.superpose)
        let dedans = Set(cadres.flatMap(\.rangs))
        let seules = cellules.indices.filter { !dedans.contains($0) }.map { cellules[$0] }
        return (cadres.map(\.cadre) + seules).sorted { $0.minX < $1.minX }
    }

    /// Côté où le bord de l'écran coupe `visee`, un aperçu de la rangée posée à `origine` ; `nil` s'il est
    /// entier. Le cadre visible s'arrête à `marge` du bord du panneau, au fondu s'il reste à voir de ce côté.
    func coteCoupe(
        _ visee: CGRect,
        origine: CGFloat,
        bornes: ClosedRange<CGFloat>,
        marge: CGFloat
    ) -> CoteBord? {
        let parGauche = origine < bornes.lowerBound ? BandeApercus.fondu : marge
        if origine + visee.minX < bornes.lowerBound + parGauche - 0.5 {
            return .gauche
        }
        let parDroite = origine + panneau.width > bornes.upperBound ? BandeApercus.fondu : marge
        return origine + visee.maxX > bornes.upperBound - parDroite + 0.5 ? .droite : nil
    }

    /// L'origine la plus proche de `origine` où `visee` est entière, hors du fondu des bords ; le premier et
    /// le dernier aperçu amènent le panneau jusqu'au bord, sans interstice où la souris le quitterait. Trop large pour
    /// l'écran, il est centré.
    func origineEntiere(
        _ visee: CGRect,
        origine: CGFloat,
        bornes: ClosedRange<CGFloat>,
        marge: CGFloat
    ) -> CGFloat {
        guard let cote = coteCoupe(visee, origine: origine, bornes: bornes, marge: marge) else { return origine }
        let cases = casesRangee
        let parGauche = visee == cases.first ? bornes.lowerBound : bornes.lowerBound + BandeApercus.fondu - visee.minX
        let parDroite = visee == cases.last ? bornes.upperBound - panneau.width
            : bornes.upperBound - BandeApercus.fondu - visee.maxX
        guard parGauche <= parDroite else { return (parGauche + parDroite) / 2 }
        return cote == .gauche ? parGauche : parDroite
    }

    /// Les aperçus coupés ou cachés de ce côté, du plus proche du cadre au plus loin.
    func casesCoupees(
        _ cote: CoteBord,
        origine: CGFloat,
        bornes: ClosedRange<CGFloat>,
        marge: CGFloat
    ) -> [CGRect] {
        let coupees = casesRangee.filter {
            coteCoupe($0, origine: origine, bornes: bornes, marge: marge) == cote
        }
        return cote == .gauche ? coupees.reversed() : coupees
    }

    /// Miniatures au moins en partie dans le cadre (toutes sans bande).
    var visibles: [Int] {
        guard let bande else { return Array(cellules.indices) }
        return cellules.indices.filter {
            cellules[$0].maxX > bande.visible.lowerBound && cellules[$0].minX < bande.visible.upperBound
        }
    }
}

// MARK: - Rangée posée à l'écran

extension DispositionApercus {
    /// La rangée entière (cette disposition : panneau de sa largeur, cellules depuis son bord gauche) posée
    /// avec son bord gauche à l'abscisse d'écran `origine`, et découpée par `bornes` : le panneau est ce qui
    /// en reste à l'écran, les cellules sont dans son repère, et ce qui dépasse fait une bande.
    func decoupee(origine: CGFloat, bornes: ClosedRange<CGFloat>, marge: CGFloat) -> DispositionApercus {
        let largeur = panneau.width
        let gauche = max(origine, bornes.lowerBound)
        let droite = max(gauche + 1, min(origine + largeur, bornes.upperBound))
        let dx = origine - gauche
        var disposition = self
        disposition.panneau.origin.x = gauche
        disposition.panneau.size.width = droite - gauche
        disposition.cellules = cellules.map { $0.offsetBy(dx: dx, dy: 0) }
        disposition.images = images.map { $0.offsetBy(dx: dx, dy: 0) }
        disposition.plus = plus?.offsetBy(dx: dx, dy: 0)
        disposition.groupesInclus = groupesInclus.map { groupe in
            var groupe = groupe
            groupe.cadre = groupe.cadre.offsetBy(dx: dx, dy: 0)
            groupe.place = groupe.place.offsetBy(dx: dx, dy: 0)
            return groupe
        }
        disposition.separateursEcrans = separateursEcrans.map { $0.offsetBy(dx: dx, dy: 0) }
        let visibleLargeur = droite - gauche
        disposition.bande = visibleLargeur < largeur - 0.5
            ? BandeApercus(
                visible: marge ... max(marge, visibleLargeur - marge),
                largeur: largeur - 2 * marge,
                decalage: -dx
            )
            : nil
        return disposition
    }
}

// MARK: - Suivi du curseur

/// Position de la rangée selon l'abscisse du curseur dans la barre : au centre de chaque logo, sa miniature
/// est juste dessous ; entre deux logos, la rangée interpole, sans jamais reculer quand on glisse dans un
/// sens. Un groupe en un cadre compte pour un seul bloc : le centre de sa case sous le centre de ses logos,
/// et la rangée ne bouge pas tant que le curseur reste sur eux. Un bureau en case s'étale sous sa pastille : d'un
/// bord à l'autre de la pastille, le curseur reste au-dessus de sa case, quelles que soient les largeurs des
/// pastilles voisines (une pastille plus large que sa case la déborde). Logique pure.
struct SuiviRangee: Equatable {
    /// Abscisse d'un logo à l'écran et abscisse dans la rangée qui doit se trouver sous lui, triés.
    struct Point: Equatable {
        var logo: CGFloat
        var rangee: CGFloat
    }

    /// Un bureau côte à côte : étendue de sa pastille à l'écran et de sa case dans la rangée.
    struct CaseBureau: Equatable {
        var pastille: ClosedRange<CGFloat>
        var cadre: ClosedRange<CGFloat>

        /// Largeur reprise de chaque côté de la case sans que la rangée glisse moins vite que le curseur.
        fileprivate var jeu: CGFloat {
            let (pastille, cadre) = (pastille.largeur, cadre.largeur)
            return (cadre - min(pastille, cadre)) / 2
        }
    }

    var points: [Point]

    /// `logos` : le centre à l'écran de chaque logo et les rangs de ses miniatures ; `cellules` : les
    /// cellules de la rangée entière ; `blocs` : les rangs de chaque groupe en un cadre et le centre de sa
    /// case ; `cases` : les bureaux côte à côte. Les abscisses sont rendues croissantes d'au moins l'écart des
    /// logos : la rangée ne recule pas.
    init(
        logos: [(centre: CGFloat, rangs: [Int])],
        cellules: [CGRect],
        blocs: [(rangs: Set<Int>, centre: CGFloat)],
        cases: [CaseBureau] = []
    ) {
        var bruts = Self.points(cases)
        var restants = logos.filter { !$0.rangs.isEmpty }
        for bloc in blocs {
            let membres = restants.filter { !bloc.rangs.isDisjoint(with: $0.rangs) }
            guard !membres.isEmpty else { continue }
            let milieu = membres.map(\.centre).reduce(0, +) / CGFloat(membres.count)
            bruts += membres.map { Point(logo: $0.centre, rangee: bloc.centre + $0.centre - milieu) }
            restants.removeAll { !bloc.rangs.isDisjoint(with: $0.rangs) }
        }
        for logo in restants {
            let centres = logo.rangs.compactMap { cellules[safe: $0]?.midX }
            guard !centres.isEmpty else { continue }
            bruts.append(Point(logo: logo.centre, rangee: centres.reduce(0, +) / CGFloat(centres.count)))
        }
        bruts.sort { $0.logo < $1.logo }
        var croissants: [Point] = []
        for point in bruts {
            var point = point
            if let dernier = croissants.last {
                point.rangee = max(point.rangee, dernier.rangee + point.logo - dernier.logo)
            }
            croissants.append(point)
        }
        points = croissants
    }

    /// Deux points par case : les bords de la pastille (centrés et limités à la largeur de la case) sur ceux de
    /// la case. Deux pastilles plus écartées que leurs cases : chacune reprend la moitié de l'écart en trop à
    /// l'intérieur de sa case, des deux côtés pour que son centre reste sous celui de la pastille, sinon il se
    /// reporterait sur toutes les suivantes pour que la rangée ne recule pas.
    private static func points(_ cases: [CaseBureau]) -> [Point] {
        let triees = cases.sorted { $0.pastille.lowerBound < $1.pastille.lowerBound }
        var retraits = Array(repeating: CGFloat(0), count: triees.count)
        for rang in triees.indices.dropLast() {
            let (gauche, droite) = (triees[rang], triees[rang + 1])
            // Cases dans un autre ordre que les pastilles (autre écran) : pas d'écart à reprendre entre elles.
            guard droite.cadre.lowerBound >= gauche.cadre.upperBound else { continue }
            let ecartPastilles = droite.pastille.lowerBound - gauche.pastille.upperBound
            let enTrop = max(0, ecartPastilles - (droite.cadre.lowerBound - gauche.cadre.upperBound))
            retraits[rang] = max(retraits[rang], min(enTrop / 2, gauche.jeu))
            retraits[rang + 1] = max(retraits[rang + 1], min(enTrop / 2, droite.jeu))
        }
        return zip(triees, retraits).flatMap { bureau, retrait -> [Point] in
            let milieu = (bureau.pastille.lowerBound + bureau.pastille.upperBound) / 2
            let demi = min(bureau.pastille.largeur, bureau.cadre.largeur) / 2
            return [
                Point(logo: milieu - demi, rangee: bureau.cadre.lowerBound + retrait),
                Point(logo: milieu + demi, rangee: bureau.cadre.upperBound - retrait),
            ]
        }
    }

    /// Abscisse à l'écran du bord gauche de la rangée pour le curseur en `curseur` ; `nil` sans logo.
    /// Avant le premier logo et après le dernier, elle ne bouge plus.
    func origine(curseur: CGFloat) -> CGFloat? {
        guard let premier = points.first, let dernier = points.last else { return nil }
        if curseur <= premier.logo {
            return premier.logo - premier.rangee
        }
        if curseur >= dernier.logo {
            return dernier.logo - dernier.rangee
        }
        guard let suivant = points.firstIndex(where: { $0.logo >= curseur }), suivant > 0 else { return nil }
        let (avant, apres) = (points[suivant - 1], points[suivant])
        let part = (curseur - avant.logo) / max(0.001, apres.logo - avant.logo)
        return curseur - (avant.rangee + (apres.rangee - avant.rangee) * part)
    }

    /// Constante de temps du suivi amorti : ce qui suit la rangée (la loupe des bureaux) prend la même, pour
    /// arriver avec elle.
    static let constante: CFTimeInterval = 0.07

    /// Une étape du suivi amorti : de `position` vers `cible` après `duree` secondes ; arrivée à moins d'un
    /// demi-point, elle y est.
    static func amorti(
        de position: CGFloat,
        vers cible: CGFloat,
        duree: CFTimeInterval,
        constante: CFTimeInterval = SuiviRangee.constante
    ) -> CGFloat {
        let prochaine = position + (cible - position) * CGFloat(1 - exp(-max(0, duree) / constante))
        return abs(cible - prochaine) < 0.5 ? cible : prochaine
    }
}

private extension ClosedRange<CGFloat> {
    var largeur: CGFloat {
        upperBound - lowerBound
    }
}
