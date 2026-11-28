import CoreGraphics

// MARK: - Rangement en rangées

/// La fenêtre visée gardée en place (règle 1) : son bloc, son rang dans le bloc, et le centre de son cadre
/// d'origine.
struct AncreEcart: Equatable {
    let bloc: Int
    let rang: Int
    let centre: CGPoint
}

/// Rangée de la fenêtre gardée : sa hauteur, celle de ses voisines (les autres blocs de la rangée, 0 sans
/// voisine), la place prise par les rangées au-dessus et au-dessous (écarts compris), et si elle est la
/// première ou la dernière.
struct BandeAncre {
    var dessus: CGFloat
    var hauteur: CGFloat
    var voisines: CGFloat = 0
    var dessous: CGFloat
    var premiere: Bool
    var derniere: Bool
}

/// Un rangement des blocs et sa note : plus elle est haute, plus les fenêtres sont grandes et proches de leur
/// place.
struct EssaiEcart {
    let blocs: [BlocEcart]
    var poses: [PoseEcart]
    var note: CGFloat
}

/// Rangement des blocs dans le cadre intérieur du bureau (`zone`, marge déjà retirée), séparés de `espace`.
struct RangementEcart {
    let zone: CGRect
    let espace: CGFloat
    let regles: ReglesEcart

    /// Poids de la distance des fenêtres à leur place face à leur taille (règle 3) : 15 % de la diagonale de
    /// plus valent des fenêtres réduites d'un quart.
    static let poidsProximite: CGFloat = 1.5
    /// Rangements finis (glissés, agrandis) parmi les mieux notés d'abord.
    static let finis = 3
    /// Au-delà de ce nombre de blocs, les rangements ne sont plus finis.
    static let finisJusqua = 30
    private static let tolerance: CGFloat = 0.01
    /// Essais de l'échelle commune par dichotomie : un dix-millième près, la croissance affine ensuite.
    private static let essaisEchelle = 14

    /// Le meilleur rangement des `blocs` (rangés de haut en bas par leur place réelle, de gauche à droite dans
    /// chaque rangée) ; `nil` si aucun ne tient, la fenêtre `rangAncre` gardée en place.
    func meilleurEssai(_ blocs: [BlocEcart], ancre rangAncre: Int?, cadres: [CGRect]) -> EssaiEcart? {
        let ancre = rangAncre.flatMap { rang in
            blocs.indices.lazy.compactMap { numero in
                blocs[numero].fenetres.firstIndex(of: rang).map {
                    AncreEcart(bloc: numero, rang: $0, centre: CGPoint(x: cadres[rang].midX, y: cadres[rang].midY))
                }
            }.first
        }
        let ordre = blocs.indices.sorted { (blocs[$0].voulu.y, blocs[$0].voulu.x, $0) < (
            blocs[$1].voulu.y,
            blocs[$1].voulu.x,
            $1
        ) }
        let longueurs = ordre.map { blocs[$0].taille(1).width }
        let decoupes = DecoupesRangees.essais(ordre.count, longueurs: longueurs).compactMap { decoupe in
            let rangees = decoupe.map { rangee in
                rangee.map { ordre[$0] }.sorted { (blocs[$0].voulu.x, $0) < (blocs[$1].voulu.x, $1) }
            }
            return echelleMax(blocs, rangees, ancre: ancre).map { (rangees: rangees, echelle: $0) }
        }
        // Des plus grandes échelles aux plus petites : une note ne dépasse jamais le logarithme de l'échelle,
        // donc, les `finis` meilleures trouvées, les découpes suivantes ne peuvent plus les battre.
        var essais: [EssaiEcart] = []
        for decoupe in decoupes.sorted(by: { $0.echelle > $1.echelle }) {
            if essais.count >= Self.finis, let derniere = essais.last, log(decoupe.echelle) <= derniere.note {
                break
            }
            let poses = placer(blocs, decoupe.rangees, echelle: decoupe.echelle, ancre: ancre)
            let essai = EssaiEcart(blocs: blocs, poses: poses, note: noter(blocs, poses, cadres: cadres))
            essais.insert(essai, at: essais.firstIndex { $0.note < essai.note } ?? essais.count)
            essais = Array(essais.prefix(Self.finis))
        }
        return essais.map { finir($0, ancre: ancre, cadres: cadres) }.max { $0.note < $1.note }
    }

    // MARK: Échelle commune

    /// Plus grande échelle (au plus 1) où les rangées tiennent dans la zone ; `nil` si même minuscules elles
    /// ne tiennent pas (fenêtre gardée trop près du bord pour ses voisines).
    func echelleMax(_ blocs: [BlocEcart], _ rangees: [[Int]], ancre: AncreEcart?) -> CGFloat? {
        if possible(1, blocs, rangees, ancre: ancre) {
            return 1
        }
        var bas: CGFloat = 0.02
        guard possible(bas, blocs, rangees, ancre: ancre) else { return nil }
        var haut: CGFloat = 1
        for _ in 0 ..< Self.essaisEchelle {
            let milieu = (bas + haut) / 2
            if possible(milieu, blocs, rangees, ancre: ancre) {
                bas = milieu
            } else {
                haut = milieu
            }
        }
        return bas
    }

    private func possible(_ echelle: CGFloat, _ blocs: [BlocEcart], _ rangees: [[Int]], ancre: AncreEcart?) -> Bool {
        guard let ancre else { return tiennent(echelle, blocs, rangees) }
        // Comme `tiennent`, la rangée de la fenêtre gardée partagée autour d'elle, les autres au-dessus et
        // au-dessous de sa bande.
        guard sesMembresDansLaZone(ancre, blocs[ancre.bloc], echelle: echelle) else { return false }
        let cadreAncre = cadre(de: ancre, blocs, echelle: echelle)
        var bande = BandeAncre(dessus: 0, hauteur: 0, dessous: 0, premiere: false, derniere: false)
        var vue = false
        for (numero, rangee) in rangees.enumerated() {
            var gauche: CGFloat = 0
            var droite: CGFloat = 0
            var avant = 0
            var apres = 0
            var plusHaute: CGFloat = 0
            var voisines: CGFloat = 0
            var contient = false
            for bloc in rangee {
                let taille = blocs[bloc].taille(echelle)
                plusHaute = max(plusHaute, taille.height)
                if bloc == ancre.bloc {
                    contient = true
                    continue
                }
                voisines = max(voisines, taille.height)
                if contient {
                    droite += taille.width + espace
                    apres += 1
                } else {
                    gauche += taille.width + espace
                    avant += 1
                }
            }
            if contient {
                guard avant == 0 || gauche <= cadreAncre.minX - zone.minX + Self.tolerance,
                      apres == 0 || droite <= zone.maxX - cadreAncre.maxX + Self.tolerance
                else { return false }
                vue = true
                bande.hauteur = plusHaute
                bande.voisines = voisines
                bande.premiere = numero == 0
                bande.derniere = numero == rangees.count - 1
            } else {
                guard gauche - espace <= zone.width + Self.tolerance else { return false }
                if vue {
                    bande.dessous += plusHaute + espace
                } else {
                    bande.dessus += plusHaute + espace
                }
            }
        }
        return vue && centresBande(bande, cadre: cadreAncre) != nil
    }

    /// Sans fenêtre gardée : chaque rangée tient dans la largeur de la zone, et toutes dans sa hauteur (sans
    /// tableau intermédiaire : appelé à chaque essai d'échelle de chaque découpe).
    private func tiennent(_ echelle: CGFloat, _ blocs: [BlocEcart], _ rangees: [[Int]]) -> Bool {
        var hauteur = espace * CGFloat(rangees.count - 1)
        for rangee in rangees {
            var largeur = espace * CGFloat(rangee.count - 1)
            var plusHaute: CGFloat = 0
            for bloc in rangee {
                let taille = blocs[bloc].taille(echelle)
                largeur += taille.width
                plusHaute = max(plusHaute, taille.height)
            }
            guard largeur <= zone.width + Self.tolerance else { return false }
            hauteur += plusHaute
        }
        return hauteur <= zone.height + Self.tolerance
    }

    /// Cadre du bloc de la fenêtre gardée, le centre de celle-ci à sa place d'origine.
    func cadre(de ancre: AncreEcart, _ blocs: [BlocEcart], echelle: CGFloat) -> CGRect {
        rectangle(blocs[ancre.bloc], blocs[ancre.bloc].pose(centrant: ancre.rang, sur: ancre.centre, echelle: echelle))
    }

    /// Les autres fenêtres du groupe de la fenêtre gardée, autour d'elle à `echelle`, sont dans la zone : seule
    /// la fenêtre gardée peut en déborder. Plus l'échelle est petite, plus elles s'en rapprochent.
    func sesMembresDansLaZone(_ ancre: AncreEcart, _ bloc: BlocEcart, echelle: CGFloat) -> Bool {
        guard bloc.fenetres.count > 1 else { return true }
        let dedans = zone.insetBy(dx: -Self.tolerance, dy: -Self.tolerance)
        let cadres = bloc.cadres(bloc.pose(centrant: ancre.rang, sur: ancre.centre, echelle: echelle))
        return cadres.indices.allSatisfy { $0 == ancre.rang || dedans.contains(cadres[$0]) }
    }

    /// Centres possibles de la bande de la rangée de la fenêtre gardée : la bande la contient, les rangées
    /// au-dessus et au-dessous tiennent dans la zone, et ses voisines dans la part de la bande qui est dans la
    /// zone (seule la fenêtre gardée peut déborder, à sa place d'origine).
    private func centresBande(_ bande: BandeAncre, cadre: CGRect) -> ClosedRange<CGFloat>? {
        let hauteur = bande.hauteur
        guard bande.voisines <= zone.height + Self.tolerance else { return nil }
        let plafond = bande.premiere ? min(zone.minY, cadre.minY) : zone.minY + bande.dessus
        let plancher = bande.derniere ? max(zone.maxY, cadre.maxY) : zone.maxY - bande.dessous
        var bas = max(cadre.maxY - hauteur / 2, plafond + hauteur / 2)
        var haut = min(cadre.minY + hauteur / 2, plancher - hauteur / 2)
        if bande.voisines > 0 {
            bas = max(bas, zone.minY + bande.voisines - hauteur / 2)
            haut = min(haut, zone.maxY - bande.voisines + hauteur / 2)
        }
        return bas <= haut + Self.tolerance ? bas ... max(bas, haut) : nil
    }

    // MARK: Placement

    /// Les blocs à `echelle` dans leurs rangées : les rangées de haut en bas, les blocs de gauche à droite,
    /// chacun au plus près de sa place réelle (règle 3) ou serrés au centre.
    func placer(_ blocs: [BlocEcart], _ rangees: [[Int]], echelle: CGFloat, ancre: AncreEcart?) -> [PoseEcart] {
        var poses = blocs.map { PoseEcart(centre: $0.voulu, echelle: echelle) }
        let cadreAncre = ancre.map { cadre(de: $0, blocs, echelle: echelle) }
        let hauteurs = rangees.map { rangee in rangee.map { blocs[$0].taille(echelle).height }.max() ?? 0 }
        let centres = centresRangees(blocs, rangees, hauteurs: hauteurs, ancre: ancre, echelle: echelle)
        for (numero, rangee) in rangees.enumerated() {
            let tailles = rangee.map { blocs[$0].taille(echelle) }
            let abscisses = abscisses(blocs, rangee, tailles: tailles, ancre: ancre, cadreAncre: cadreAncre)
            let haut = max(centres[numero] - hauteurs[numero] / 2, cadreAncre == nil ? zone.minY : -.infinity)
            let bas = min(centres[numero] + hauteurs[numero] / 2, cadreAncre == nil ? zone.maxY : .infinity)
            for (position, bloc) in rangee.enumerated() {
                if let ancre, bloc == ancre.bloc {
                    poses[bloc] = blocs[bloc].pose(centrant: ancre.rang, sur: ancre.centre, echelle: echelle)
                    continue
                }
                // Dans sa rangée et dans la zone, même à côté d'une fenêtre gardée qui en déborde.
                let demi = tailles[position].height / 2
                let y = Self.borner(
                    regles.resterPres ? blocs[bloc].voulu.y : centres[numero],
                    max(haut, zone.minY) + demi,
                    min(bas, zone.maxY) - demi
                )
                poses[bloc] = PoseEcart(centre: CGPoint(x: abscisses[position], y: y), echelle: echelle)
            }
        }
        return poses
    }

    /// Centre de chaque rangée, au plus près de la place moyenne de ses blocs (règle 3), ou serrées au centre.
    private func centresRangees(
        _ blocs: [BlocEcart],
        _ rangees: [[Int]],
        hauteurs: [CGFloat],
        ancre: AncreEcart?,
        echelle: CGFloat
    ) -> [CGFloat] {
        let cadreAncre = ancre.map { cadre(de: $0, blocs, echelle: echelle) }
        let poids = rangees.map { rangee in rangee.map { blocs[$0].poids }.reduce(0, +) }
        let voulus = regles.resterPres
            ? zip(rangees, poids).map { rangee, total in
                rangee.map { blocs[$0].voulu.y * blocs[$0].poids }.reduce(0, +) / max(1, total)
            }
            : Self.serres(hauteurs, espace: espace, centre: zone.midY)
        let separations = zip(hauteurs, hauteurs.dropFirst()).map { ($0 + $1) / 2 + espace }
        let rangeeAncre = ancre.flatMap { ancre in rangees.firstIndex { $0.contains(ancre.bloc) } }
        guard let ancre, let rangeeAncre, let cadreAncre,
              let possibles = centresBande(
                  BandeAncre(
                      dessus: hauteurs[..<rangeeAncre].reduce(0) { $0 + $1 + espace },
                      hauteur: hauteurs[rangeeAncre],
                      voisines: rangees[rangeeAncre].reduce(0) { plusHaute, bloc in
                          bloc == ancre.bloc ? plusHaute : max(plusHaute, blocs[bloc].taille(echelle).height)
                      },
                      dessous: hauteurs[(rangeeAncre + 1)...].reduce(0) { $0 + $1 + espace },
                      premiere: rangeeAncre == 0,
                      derniere: rangeeAncre == hauteurs.count - 1
                  ),
                  cadre: cadreAncre
              )
        else {
            return Self.aligner(
                voulus,
                poids: poids,
                separations: separations,
                bas: zone.minY + (hauteurs.first ?? 0) / 2,
                haut: zone.maxY - (hauteurs.last ?? 0) / 2
            )
        }
        let centre = Self.borner(voulus[rangeeAncre], possibles.lowerBound, possibles.upperBound)
        return Self.autour(
            voulus,
            poids: poids,
            separations: separations,
            fixe: (rangeeAncre, centre),
            bornes: (zone.minY + (hauteurs.first ?? 0) / 2, zone.maxY - (hauteurs.last ?? 0) / 2)
        )
    }

    /// Centre de chaque bloc d'une rangée, de gauche à droite.
    private func abscisses(
        _ blocs: [BlocEcart],
        _ rangee: [Int],
        tailles: [CGSize],
        ancre: AncreEcart?,
        cadreAncre: CGRect?
    ) -> [CGFloat] {
        let largeurs = tailles.map(\.width)
        let voulus = regles.resterPres ? rangee.map { blocs[$0].voulu.x }
            : Self.serres(largeurs, espace: espace, centre: zone.midX)
        let poids = rangee.map { blocs[$0].poids }
        let separations = zip(largeurs, largeurs.dropFirst()).map { ($0 + $1) / 2 + espace }
        let bornes = (zone.minX + (largeurs.first ?? 0) / 2, zone.maxX - (largeurs.last ?? 0) / 2)
        guard let ancre, let cadreAncre, let position = rangee.firstIndex(of: ancre.bloc) else {
            return Self.aligner(voulus, poids: poids, separations: separations, bas: bornes.0, haut: bornes.1)
        }
        return Self.autour(
            voulus,
            poids: poids,
            separations: separations,
            fixe: (position, cadreAncre.midX),
            bornes: bornes
        )
    }

    // MARK: Fin : glissement et croissance

    /// Un rangement fini : les blocs glissent vers leur place réelle dans la place libre (règle 3), puis
    /// grandissent dans les vides (règle 4), et glissent encore.
    private func finir(_ essai: EssaiEcart, ancre: AncreEcart?, cadres: [CGRect]) -> EssaiEcart {
        var poses = essai.poses
        // Trop de blocs : chacun ne fait plus que quelques points, le glissement et la croissance (au carré du
        // nombre de blocs) ne se verraient pas.
        guard essai.blocs.count <= Self.finisJusqua else { return essai }
        if regles.resterPres {
            glisser(&poses, essai.blocs, fixe: ancre?.bloc)
        }
        if regles.occuperLaPlace {
            grandir(&poses, essai.blocs, ancre: ancre)
            if regles.resterPres {
                glisser(&poses, essai.blocs, fixe: ancre?.bloc)
            }
        }
        return EssaiEcart(blocs: essai.blocs, poses: poses, note: noter(essai.blocs, poses, cadres: cadres))
    }

    /// Note d'un rangement : la taille des fenêtres (par leur surface), moins leur distance à leur place
    /// (moyenne quadratique, rapportée à la diagonale) si la règle 3 compte.
    func noter(_ blocs: [BlocEcart], _ poses: [PoseEcart], cadres: [CGRect]) -> CGFloat {
        var surfaces: CGFloat = 0
        var origines: CGFloat = 0
        var carres: CGFloat = 0
        var nombre: CGFloat = 0
        for (bloc, pose) in zip(blocs, poses) {
            for (rang, cadre) in zip(bloc.fenetres, bloc.cadres(pose)) {
                let origine = cadres[rang]
                surfaces += cadre.width * cadre.height
                origines += origine.width * origine.height
                carres += pow(cadre.midX - origine.midX, 2) + pow(cadre.midY - origine.midY, 2)
                nombre += 1
            }
        }
        let echelle = (surfaces / max(1, origines)).squareRoot()
        let ecart = (carres / max(1, nombre)).squareRoot() / max(1, hypot(zone.width, zone.height))
        return log(max(0.001, echelle)) - (regles.resterPres ? Self.poidsProximite : 0) * ecart
    }

    func rectangle(_ bloc: BlocEcart, _ pose: PoseEcart) -> CGRect {
        bloc.rectangle(pose)
    }

    /// `cadre` (le bloc `numero`) est à au moins `espace` de chacun des autres `cadres`, et dans la zone (sauf
    /// le bloc de la fenêtre gardée, à sa place d'origine).
    func libre(_ cadre: CGRect, numero: Int, parmi cadres: [CGRect], dansZone: Bool = true) -> Bool {
        let tolerance = Self.tolerance
        if dansZone, cadre.minX < zone.minX - tolerance || cadre.maxX > zone.maxX + tolerance
            || cadre.minY < zone.minY - tolerance || cadre.maxY > zone.maxY + tolerance
        {
            return false
        }
        return cadres.indices.allSatisfy { autre in
            autre == numero || cadre.maxX + espace <= cadres[autre].minX + tolerance
                || cadres[autre].maxX + espace <= cadre.minX + tolerance
                || cadre.maxY + espace <= cadres[autre].minY + tolerance
                || cadres[autre].maxY + espace <= cadre.minY + tolerance
        }
    }
}
