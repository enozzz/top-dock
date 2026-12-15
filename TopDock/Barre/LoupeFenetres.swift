import CoreGraphics

// MARK: - Loupe des fenêtres d'un bureau en miniature

/// Loupe des fenêtres d'un bureau en miniature, dans le cadre que les fenêtres occupent (`Cadre` : le bureau moins
/// sa marge, celle de l'écartement).
///
/// - La fenêtre visée gagne le même nombre de points quelle que soit sa taille (`gain`, une part du bureau) : une
///   petite grossit nettement, une grande un peu. Elle grossit autour de son milieu sans sortir du cadre (la marge
///   du bureau reste) et garde avec les autres l'écart qu'elles avaient, au plus la marge.
/// - Toutes les autres reculent d'un même cran : le même rapport pour toutes, et le même quelle que soit la fenêtre
///   visée du bureau, juste assez pour que chacune puisse grossir.
/// - Fenêtres disjointes (bureau écarté) : la place qu'elles laissent va vers les bords du bureau, pas entre elles ;
///   collées, elles le restent (`Rapprochement`). Sinon, chacune rapetisse sans quitter les bords du cadre qu'elle
///   touchait (`reculee`), et une fenêtre qui recouvrait déjà la visée ne la gêne pas.
///
/// Logique pure, dans le repère du panneau.
enum LoupeFenetres {
    /// Le cran ne descend pas plus bas (les autres fenêtres perdent au plus un quart de leur taille) : au-delà, la
    /// visée qui manque de place grossit moins.
    static let cranMin: CGFloat = 0.75
    /// Part du petit côté du bureau que gagne la visée par point de réglage au-delà de 1 (`facteur` 1,3 : 15 %).
    static let partDuBureau: CGFloat = 0.5

    /// Où vivent les fenêtres d'un bureau : `interieur`, le bureau moins sa marge, agrandi des fenêtres qui en
    /// sortent (bureau non écarté) sans quitter le bureau ; `marge`, l'écart de l'écartement.
    struct Cadre: Equatable {
        let interieur: CGRect
        let marge: CGFloat

        init(_ fenetres: [CGRect], zone: CGRect) {
            marge = DeploiementApercus.espace(pour: zone)
            let reduit = zone.insetBy(dx: marge, dy: marge)
            let base = reduit.isNull || reduit.width <= 0 || reduit.height <= 0 ? zone : reduit
            let occupe = fenetres.reduce(base) { $0.union($1) }.intersection(zone)
            interieur = occupe.isNull ? zone : occupe
        }
    }

    /// Cadres des fenêtres `fenetres` (leurs places posées) dans le bureau `zone`, la fenêtre `cible` visée, avec le
    /// réglage `facteur`.
    static func cadres(_ fenetres: [CGRect], cible: Int, zone: CGRect, facteur: CGFloat) -> [CGRect] {
        guard fenetres.indices.contains(cible), let voulu = gain(zone: zone, facteur: facteur) else { return fenetres }
        let cadre = Cadre(fenetres, zone: zone)
        if let decoupe = Decoupe.de(fenetres),
           let cadres = Rapprochement(fenetres: fenetres, cadre: cadre, decoupe: decoupe).cadres(
               cible: cible,
               gain: voulu
           )
        {
            return cadres
        }
        let cran = cran(fenetres, cadre: cadre, gain: voulu)
        var cadres = fenetres.map { reculee($0, cran: cran, dans: cadre.interieur) }
        cadres[cible] = grossie(fenetres, cible: cible, cadre: cadre, gain: voulu, cran: cran)
        return cadres
    }

    /// Points gagnés par le grand côté de la visée ; `nil` sans loupe.
    static func gain(zone: CGRect, facteur: CGFloat) -> CGFloat? {
        guard facteur > 1, !zone.isNull, zone.width > 0, zone.height > 0 else { return nil }
        return (facteur - 1) * partDuBureau * min(zone.width, zone.height)
    }

    /// Rapport commun des fenêtres non visées : le plus grand qui laisse chaque fenêtre du bureau grossir de `gain`
    /// sans s'approcher des autres, au moins `cranMin`.
    static func cran(_ fenetres: [CGRect], cadre: Cadre, gain: CGFloat) -> CGFloat {
        var cran: CGFloat = 1
        for cible in fenetres.indices {
            let visee = grossie(fenetres[cible], gain: gain, dans: cadre.interieur)
            guard !libre(visee, cible: cible, parmi: fenetres, cadre: cadre, cran: cran) else { continue }
            guard libre(visee, cible: cible, parmi: fenetres, cadre: cadre, cran: cranMin) else { return cranMin }
            // Le plus grand cran qui lui laisse sa place, entre le plancher et le cran déjà trouvé.
            var (possible, impossible) = (cranMin, cran)
            for _ in 0 ..< 14 {
                let essai = (possible + impossible) / 2
                if libre(visee, cible: cible, parmi: fenetres, cadre: cadre, cran: essai) {
                    possible = essai
                } else {
                    impossible = essai
                }
            }
            cran = possible
        }
        return cran
    }

    /// `fenetre` rétrécie de `cran` dans sa place, sans quitter les bords de `interieur` qu'elle touchait : sur
    /// chaque axe, elle garde sa part du chemin d'un bord à l'autre (collée à gauche, elle y reste ; au milieu, elle
    /// rapetisse autour de son milieu).
    static func reculee(_ fenetre: CGRect, cran: CGFloat, dans interieur: CGRect) -> CGRect {
        guard cran < 1 else { return fenetre }
        let taille = CGSize(width: fenetre.width * cran, height: fenetre.height * cran)
        let x = debut(fenetre.minX, fenetre.width, taille.width, entre: interieur.minX, et: interieur.maxX)
        let y = debut(fenetre.minY, fenetre.height, taille.height, entre: interieur.minY, et: interieur.maxY)
        return CGRect(origin: CGPoint(x: x, y: y), size: taille)
    }

    /// Début d'un côté de longueur `longueur` réduit à `reduite`, à la même part du chemin entre `bas` et `haut`.
    private static func debut(
        _ debut: CGFloat,
        _ longueur: CGFloat,
        _ reduite: CGFloat,
        entre bas: CGFloat,
        et haut: CGFloat
    ) -> CGFloat {
        let course = haut - bas - longueur
        let part = course > 0.5 ? min(1, max(0, (debut - bas) / course)) : 0.5
        return debut + part * (longueur - reduite)
    }

    /// `visee` grossie de `gain` points sur son grand côté autour de son milieu, sans dépasser `interieur` et
    /// ramenée dedans.
    static func grossie(_ visee: CGRect, gain: CGFloat, dans interieur: CGRect) -> CGRect {
        let cote = max(visee.width, visee.height)
        guard cote > 0, gain > 0 else { return visee }
        let echelle = max(
            1,
            min((cote + gain) / cote, interieur.width / visee.width, interieur.height / visee.height)
        )
        let taille = CGSize(width: visee.width * echelle, height: visee.height * echelle)
        let x = min(max(visee.midX - taille.width / 2, interieur.minX), interieur.maxX - taille.width)
        let y = min(max(visee.midY - taille.height / 2, interieur.minY), interieur.maxY - taille.height)
        return CGRect(origin: CGPoint(x: x, y: y), size: taille)
    }

    /// La visée grossie du plus grand gain, jusqu'à `gain`, qui garde son écart avec les autres reculées de `cran`.
    private static func grossie(
        _ fenetres: [CGRect],
        cible: Int,
        cadre: Cadre,
        gain: CGFloat,
        cran: CGFloat
    ) -> CGRect {
        let visee = fenetres[cible]
        let entiere = grossie(visee, gain: gain, dans: cadre.interieur)
        guard !libre(entiere, cible: cible, parmi: fenetres, cadre: cadre, cran: cran) else { return entiere }
        var (possible, impossible) = (CGFloat(0), gain)
        for _ in 0 ..< 14 {
            let essai = (possible + impossible) / 2
            let grossie = grossie(visee, gain: essai, dans: cadre.interieur)
            if libre(grossie, cible: cible, parmi: fenetres, cadre: cadre, cran: cran) {
                possible = essai
            } else {
                impossible = essai
            }
        }
        return grossie(visee, gain: possible, dans: cadre.interieur)
    }

    /// `visee` (la fenêtre `cible` grossie) garde avec chaque autre fenêtre reculée de `cran` l'écart qu'elles
    /// avaient, au plus la marge, sauf avec celles qui la recouvraient déjà.
    private static func libre(
        _ visee: CGRect,
        cible: Int,
        parmi fenetres: [CGRect],
        cadre: Cadre,
        cran: CGFloat
    ) -> Bool {
        let posee = fenetres[cible]
        for (rang, fenetre) in fenetres.enumerated() where rang != cible && !chevauchent(fenetre, posee) {
            let separation = max(
                posee.minX - fenetre.maxX,
                fenetre.minX - posee.maxX,
                posee.minY - fenetre.maxY,
                fenetre.minY - posee.maxY
            )
            let ecart = min(cadre.marge, max(0, separation)) - 0.01
            let reculee = reculee(fenetre, cran: cran, dans: cadre.interieur)
            if chevauchent(reculee, visee.insetBy(dx: -ecart, dy: -ecart)) {
                return false
            }
        }
        return true
    }

    /// Les deux cadres se recouvrent (des bords qui se touchent ne comptent pas).
    static func chevauchent(_ un: CGRect, _ autre: CGRect) -> Bool {
        un.minX < autre.maxX && autre.minX < un.maxX && un.minY < autre.maxY && autre.minY < un.maxY
    }
}
