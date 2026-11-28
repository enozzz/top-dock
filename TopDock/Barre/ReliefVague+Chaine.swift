import CoreGraphics

extension ReliefVague {
    /// Logos qui se chevauchent au repos : entre deux centres voisins, la place s'étire d'un bloc, de ce que
    /// les deux logos grossissent, et de quoi les séparer dès que l'un des deux est au tiers de son
    /// agrandissement (`Loupe`) ; chaque demi-place extérieure (jusqu'à une demi-taille du centre du logo du
    /// bout, dans la pastille) s'étire de ce que grossit la moitié de ce logo : il ne couvre ni le numéro, ni
    /// le « +n », ni la voisine. Les logos voisins d'un groupe grossissent d'autant, à la moyenne de leurs
    /// proximités.
    struct Chaine {
        /// Le bord gauche du tronçon, les centres, puis son bord droit.
        let noeuds: [CGFloat]
        /// Pour chaque logo, les logos de son groupe (lui seul hors groupe).
        let groupes: [ClosedRange<Int>]
        let gain: CGFloat
        let taille: CGFloat
        /// Logos à moins d'un rayon de la souris visée, avec leurs groupes : ailleurs, rien ne s'étire. Seuls
        /// ceux-là sont recalculés quand elle bouge (les débordements l'essaient point par point).
        private(set) var proches: ClosedRange<Int>?
        /// Proximités des logos proches (valables dans `proches` seulement).
        private var lues: [CGFloat]

        var centres: ArraySlice<CGFloat> {
            noeuds.dropFirst().dropLast()
        }

        var premierCentre: CGFloat {
            noeuds.count > 2 ? noeuds[1] : 0
        }

        var dernierCentre: CGFloat {
            noeuds.count > 2 ? noeuds[noeuds.count - 2] : 0
        }

        /// Pour la souris visée, de chaque logo.
        var proximites: [CGFloat] {
            lues.indices.map(proximite)
        }

        init(noeuds: [CGFloat], blocs: [Int?], gain: CGFloat, taille: CGFloat) {
            self.noeuds = noeuds
            self.gain = gain
            self.taille = taille
            let nombre = max(0, noeuds.count - 2)
            var groupes = (0 ..< nombre).map { $0 ... $0 }
            if blocs.count == nombre {
                var debut = 0
                while debut < nombre {
                    var fin = debut
                    if let bloc = blocs[debut] {
                        while fin + 1 < nombre, blocs[fin + 1] == bloc {
                            fin += 1
                        }
                    }
                    for rang in debut ... fin {
                        groupes[rang] = debut ... fin
                    }
                    debut = fin + 1
                }
            }
            self.groupes = groupes
            lues = Array(repeating: 0, count: nombre)
        }

        mutating func viser(_ pointeur: CGFloat, rayon: CGFloat) {
            proches = nil
            let nombre = lues.count
            guard nombre > 0, pointeur > noeuds[1] - rayon, pointeur < noeuds[nombre] + rayon else { return }
            // Logos dont le centre (nœud `rang + 1`) est à moins d'un rayon de la souris.
            var (bas, haut) = (0, nombre)
            while bas < haut {
                let milieu = (bas + haut) / 2
                if noeuds[milieu + 1] > pointeur - rayon {
                    haut = milieu
                } else {
                    bas = milieu + 1
                }
            }
            let premier = bas
            haut = nombre
            while bas < haut {
                let milieu = (bas + haut) / 2
                if noeuds[milieu + 1] >= pointeur + rayon {
                    haut = milieu
                } else {
                    bas = milieu + 1
                }
            }
            let dernier = bas - 1
            guard premier < nombre, premier <= dernier else { return }
            let plage = groupes[premier].lowerBound ... groupes[dernier].upperBound
            for rang in plage {
                lues[rang] = VagueLoupe.proximite(abs(pointeur - noeuds[rang + 1]), rayon: rayon)
            }
            moyennerGroupes(plage)
            proches = plage
        }

        /// Les logos d'un groupe grossissent d'autant : à la moyenne de leurs proximités.
        private mutating func moyennerGroupes(_ plage: ClosedRange<Int>) {
            var rang = plage.lowerBound
            while rang <= plage.upperBound {
                let groupe = groupes[rang]
                if groupe.count > 1 {
                    var somme: CGFloat = 0
                    for membre in groupe {
                        somme += lues[membre]
                    }
                    for membre in groupe {
                        lues[membre] = somme / CGFloat(groupe.count)
                    }
                }
                rang = groupe.upperBound + 1
            }
        }

        private func proximite(_ rang: Int) -> CGFloat {
            guard let proches, proches.contains(rang) else { return 0 }
            return lues[rang]
        }

        /// Ce que gagne le morceau `debut ... fin` de la chaîne.
        func etirement(_ debut: CGFloat, _ fin: CGFloat) -> CGFloat {
            guard let proches else { return 0 }
            var gagne: CGFloat = 0
            for segment in proches.lowerBound ... proches.upperBound + 1 {
                let gauche = noeuds[segment]
                guard gauche < fin else { break }
                let droite = noeuds[segment + 1]
                let morceau = min(fin, droite) - max(debut, gauche)
                if morceau > 0, droite > gauche {
                    gagne += gagneSegment(segment, longueur: droite - gauche) * morceau / (droite - gauche)
                }
            }
            return gagne
        }

        /// Ce que gagne en tout le segment entre les nœuds `segment` et `segment + 1`.
        private func gagneSegment(_ segment: Int, longueur: CGFloat) -> CGFloat {
            // Demi-place extérieure : la moitié de ce que grossit le logo du bout.
            if segment == 0 {
                return gain * taille * proximite(0) / 2
            }
            if segment == lues.count {
                return gain * taille * proximite(lues.count - 1) / 2
            }
            let voisines = (proximite(segment - 1), proximite(segment))
            let separation = min(1, 3 * max(voisines.0, voisines.1))
            return gain * taille * (voisines.0 + voisines.1) / 2 + max(0, taille - longueur) * separation
        }
    }
}
