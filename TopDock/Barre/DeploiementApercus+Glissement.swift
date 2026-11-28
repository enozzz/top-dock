import CoreGraphics

// MARK: - Glissement et croissance

extension RangementEcart {
    /// Pas d'un glissement vers la place réelle, en points.
    static let pasGlissement: CGFloat = 2
    /// Passes au plus du glissement et de la croissance.
    static let passes = 150

    /// Chaque bloc glisse vers sa place réelle (règle 3) tant que la place est libre, à petits pas, droit
    /// vers elle ou le long d'un axe, sans s'approcher d'un autre bloc à moins de `espace` ni sortir de la
    /// zone ; le bloc `fixe` (fenêtre gardée) ne bouge pas.
    func glisser(_ poses: inout [PoseEcart], _ blocs: [BlocEcart], fixe: Int?) {
        var cadres = zip(blocs, poses).map { rectangle($0, $1) }
        for _ in 0 ..< Self.passes {
            var bouge = false
            for numero in blocs.indices where numero != fixe {
                let centre = poses[numero].centre
                let cible = blocs[numero].voulu
                let (dx, dy) = (cible.x - centre.x, cible.y - centre.y)
                let distance = hypot(dx, dy)
                guard distance > 0.5 else { continue }
                let pas = min(Self.pasGlissement, distance)
                let essais = [
                    CGPoint(x: dx / distance * pas, y: dy / distance * pas),
                    CGPoint(x: Self.borner(dx, -pas, pas), y: 0),
                    CGPoint(x: 0, y: Self.borner(dy, -pas, pas)),
                ]
                for decalage in essais where decalage != .zero {
                    let cadre = cadres[numero].offsetBy(dx: decalage.x, dy: decalage.y)
                    guard libre(cadre, numero: numero, parmi: cadres) else { continue }
                    cadres[numero] = cadre
                    poses[numero].centre = CGPoint(x: centre.x + decalage.x, y: centre.y + decalage.y)
                    bouge = true
                    break
                }
            }
            if !bouge {
                break
            }
        }
    }

    /// Chaque bloc grandit dans la place libre autour de lui (règle 4), tous à tour de rôle, jusqu'à toucher
    /// ses voisins ou le bord, sans dépasser sa taille d'origine ni `croissanceMax` fois l'échelle commune ;
    /// il peut grandir d'un côté seulement (vers sa place réelle avec la règle 3). Le bloc de la fenêtre
    /// gardée grandit autour d'elle.
    func grandir(_ poses: inout [PoseEcart], _ blocs: [BlocEcart], ancre: AncreEcart?) {
        var cadres = zip(blocs, poses).map { rectangle($0, $1) }
        let plafonds = poses.map { min(1, $0.echelle * DeploiementApercus.croissanceMax) }
        var actifs = Set(blocs.indices)
        var passe = 0
        while passe < Self.passes, !actifs.isEmpty {
            passe += 1
            for numero in blocs.indices where actifs.contains(numero) {
                let pose = if let ancre, ancre.bloc == numero {
                    agrandi(ancre, blocs[numero], actuelle: poses[numero], cadres: cadres, plafond: plafonds[numero])
                } else {
                    agrandi(numero, blocs[numero], actuelle: poses[numero], cadres: cadres, plafond: plafonds[numero])
                }
                guard let pose else {
                    actifs.remove(numero)
                    continue
                }
                poses[numero] = pose
                cadres[numero] = rectangle(blocs[numero], pose)
            }
        }
    }

    /// Facteurs essayés pour grandir d'un pas : un grand, puis un petit s'il ne passe pas.
    private static let facteursCroissance: [CGFloat] = [1.03, 1.01]

    /// Le bloc `numero` un peu plus grand, à la place libre la plus proche de sa place réelle (règle 3), ou
    /// `nil`.
    private func agrandi(
        _ numero: Int,
        _ bloc: BlocEcart,
        actuelle: PoseEcart,
        cadres: [CGRect],
        plafond: CGFloat
    ) -> PoseEcart? {
        for facteur in Self.facteursCroissance {
            let echelle = min(plafond, actuelle.echelle * facteur)
            guard echelle > actuelle.echelle + 0.0001 else { return nil }
            let avant = bloc.taille(actuelle.echelle)
            let apres = bloc.taille(echelle)
            let (dx, dy) = ((apres.width - avant.width) / 2, (apres.height - avant.height) / 2)
            let reference = regles.resterPres ? bloc.voulu : actuelle.centre
            // Grandir sur place, ou d'un côté (neuf places) : la plus proche de la référence, sans tableau.
            var retenu: (pose: PoseEcart, distance: CGFloat)?
            for ox in [0, -dx, dx] {
                for oy in [0, -dy, dy] {
                    let centre = CGPoint(x: actuelle.centre.x + ox, y: actuelle.centre.y + oy)
                    let distance = hypot(centre.x - reference.x, centre.y - reference.y)
                    guard distance < retenu?.distance ?? .infinity else { continue }
                    let pose = PoseEcart(centre: centre, echelle: echelle)
                    if libre(rectangle(bloc, pose), numero: numero, parmi: cadres) {
                        retenu = (pose, distance)
                    }
                }
            }
            if let retenu {
                return retenu.pose
            }
        }
        return nil
    }

    /// Le bloc de la fenêtre gardée un peu plus grand, autour d'elle (son centre ne bouge pas), ou `nil`. Elle
    /// seule peut déborder de la zone, comme à sa place d'origine.
    private func agrandi(
        _ ancre: AncreEcart,
        _ bloc: BlocEcart,
        actuelle: PoseEcart,
        cadres: [CGRect],
        plafond: CGFloat
    ) -> PoseEcart? {
        for facteur in Self.facteursCroissance {
            let echelle = min(plafond, actuelle.echelle * facteur)
            guard echelle > actuelle.echelle + 0.0001 else { return nil }
            let pose = bloc.pose(centrant: ancre.rang, sur: ancre.centre, echelle: echelle)
            if libre(rectangle(bloc, pose), numero: ancre.bloc, parmi: cadres, dansZone: false),
               sesMembresDansLaZone(ancre, bloc, echelle: echelle)
            {
                return pose
            }
        }
        return nil
    }

    // MARK: Sur une droite

    /// Positions sur une droite, dans l'ordre, au plus près des `voulues` (moindres carrés pondérés : le plus
    /// grand nombre près de sa place), chacune à au moins `separations[i]` de la suivante, la première au
    /// moins à `bas`, la dernière au plus à `haut`. Régression isotone (fusion des voisines qui se gênent),
    /// puis bornes : solution exacte.
    static func aligner(
        _ voulues: [CGFloat],
        poids: [CGFloat],
        separations: [CGFloat],
        bas: CGFloat,
        haut: CGFloat
    ) -> [CGFloat] {
        guard !voulues.isEmpty else { return [] }
        var cumuls: [CGFloat] = [0]
        for separation in separations.prefix(voulues.count - 1) {
            cumuls.append((cumuls.last ?? 0) + separation)
        }
        // Chaque position moins la place prise par celles d'avant : il suffit qu'elles ne décroissent pas.
        var paquets: [PaquetIsotone] = []
        for (rang, voulue) in voulues.enumerated() {
            var paquet = PaquetIsotone(valeur: voulue - cumuls[rang], poids: max(0.0001, poids[safe: rang] ?? 1))
            while let dernier = paquets.last, dernier.valeur > paquet.valeur {
                paquets.removeLast()
                let total = paquet.poids + dernier.poids
                paquet = PaquetIsotone(
                    valeur: (paquet.valeur * paquet.poids + dernier.valeur * dernier.poids) / total,
                    poids: total,
                    nombre: paquet.nombre + dernier.nombre
                )
            }
            paquets.append(paquet)
        }
        let plafond = haut - (cumuls.last ?? 0)
        let valeurs = paquets.flatMap { Array(repeating: $0.valeur, count: $0.nombre) }
        return zip(valeurs, cumuls).map { valeur, cumul in borner(valeur, bas, plafond) + cumul }
    }

    /// Positions sur une droite autour de la position `fixe` (rang, valeur) : celles d'avant ne dépassent pas
    /// sa gauche, celles d'après sa droite.
    static func autour(
        _ voulues: [CGFloat],
        poids: [CGFloat],
        separations: [CGFloat],
        fixe: (rang: Int, valeur: CGFloat),
        bornes: (bas: CGFloat, haut: CGFloat)
    ) -> [CGFloat] {
        let rang = fixe.rang
        let avant = rang > 0 ? aligner(
            Array(voulues[..<rang]),
            poids: Array(poids[..<rang]),
            separations: Array(separations[..<(rang - 1)]),
            bas: bornes.bas,
            haut: fixe.valeur - separations[rang - 1]
        ) : []
        let apres = rang < voulues.count - 1 ? aligner(
            Array(voulues[(rang + 1)...]),
            poids: Array(poids[(rang + 1)...]),
            separations: Array(separations[(rang + 1)...]),
            bas: fixe.valeur + separations[rang],
            haut: bornes.haut
        ) : []
        return avant + [fixe.valeur] + apres
    }

    /// Centres de longueurs mises bout à bout, séparées de `espace`, le tout centré en `centre`.
    static func serres(_ longueurs: [CGFloat], espace: CGFloat, centre: CGFloat) -> [CGFloat] {
        let total = longueurs.reduce(0, +) + espace * CGFloat(max(0, longueurs.count - 1))
        var debut = centre - total / 2
        return longueurs.map { longueur in
            defer { debut += longueur + espace }
            return debut + longueur / 2
        }
    }

    /// `valeur` ramenée entre `bas` et `haut` ; le milieu si l'intervalle est vide.
    static func borner(_ valeur: CGFloat, _ bas: CGFloat, _ haut: CGFloat) -> CGFloat {
        bas <= haut ? min(max(valeur, bas), haut) : (bas + haut) / 2
    }
}

/// Positions voisines fusionnées par la régression isotone : leur valeur commune (moyenne pondérée), leur
/// poids total et leur nombre.
private struct PaquetIsotone {
    var valeur: CGFloat
    var poids: CGFloat
    var nombre = 1
}
