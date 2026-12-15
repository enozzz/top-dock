import CoreGraphics

// MARK: - Fenêtres rapprochées les unes des autres

/// Loupe d'un bureau aux fenêtres disjointes (écarté) : la place laissée par les fenêtres qui reculent va vers les
/// bords du bureau, pas entre elles. Les fenêtres collées les unes aux autres le restent, à l'écart qu'elles avaient ;
/// celles qui ne touchent pas la visée se resserrent vers leur milieu, et celles qui la bordent restent collées à
/// elle. La marge du bureau reste.
extension LoupeFenetres {
    /// Découpe d'un bureau aux fenêtres disjointes, comme une page en colonnes : des parties les unes sous les autres
    /// ou côte à côte (`horizontale`), chacune une fenêtre ou une autre découpe. `nil` si des fenêtres se recouvrent
    /// ou s'enchevêtrent.
    struct Decoupe: Equatable {
        let rangs: [Int]
        let enfants: [Decoupe]
        let horizontale: Bool
        let repos: CGRect

        static func de(_ fenetres: [CGRect]) -> Decoupe? {
            fenetres.isEmpty ? nil : decouper(Array(fenetres.indices), fenetres)
        }

        private static func decouper(_ rangs: [Int], _ fenetres: [CGRect]) -> Decoupe? {
            let repos = rangs.reduce(CGRect.null) { $0.union(fenetres[$1]) }
            guard rangs.count > 1 else {
                return Decoupe(rangs: rangs, enfants: [], horizontale: false, repos: repos)
            }
            for horizontale in [false, true] {
                let parties = couper(rangs, fenetres, horizontale: horizontale)
                guard parties.count > 1 else { continue }
                let enfants = parties.compactMap { decouper($0, fenetres) }
                return enfants.count == parties.count
                    ? Decoupe(rangs: rangs, enfants: enfants, horizontale: horizontale, repos: repos) : nil
            }
            return nil
        }

        /// Les fenêtres en parties séparées par une ligne qui ne traverse aucune, dans l'ordre de l'axe.
        private static func couper(_ rangs: [Int], _ fenetres: [CGRect], horizontale: Bool) -> [[Int]] {
            let tries = rangs.sorted {
                (debutAxe(fenetres[$0], horizontale), $0) < (debutAxe(fenetres[$1], horizontale), $1)
            }
            var parties: [[Int]] = []
            var fin = -CGFloat.infinity
            for rang in tries {
                if parties.isEmpty || debutAxe(fenetres[rang], horizontale) >= fin - 0.5 {
                    parties.append([rang])
                } else {
                    parties[parties.count - 1].append(rang)
                }
                fin = max(fin, finAxe(fenetres[rang], horizontale))
            }
            return parties
        }
    }

    /// Un bureau découpé, dans son cadre : ses fenêtres pour une visée, un gain et un cran.
    struct Rapprochement {
        let fenetres: [CGRect]
        let cadre: Cadre
        let decoupe: Decoupe

        /// Cadres pour la visée `cible` grossie de `gain` au plus (moins si la place manque), les autres reculées
        /// du cran commun à tout le bureau.
        func cadres(cible: Int, gain: CGFloat) -> [CGRect]? {
            let cran = cran(gain: gain)
            if let cadres = essai(cible: cible, gain: gain, cran: cran) {
                return cadres
            }
            var (possible, impossible) = (CGFloat(0), gain)
            for _ in 0 ..< 14 {
                let milieu = (possible + impossible) / 2
                if essai(cible: cible, gain: milieu, cran: cran) != nil {
                    possible = milieu
                } else {
                    impossible = milieu
                }
            }
            return essai(cible: cible, gain: possible, cran: cran)
        }

        /// Rapport commun des fenêtres non visées : le plus grand qui laisse chaque fenêtre grossir de `gain` dans
        /// le cadre, au moins `cranMin`.
        func cran(gain: CGFloat) -> CGFloat {
            var cran: CGFloat = 1
            for cible in fenetres.indices where essai(cible: cible, gain: gain, cran: cran) == nil {
                guard essai(cible: cible, gain: gain, cran: cranMin) != nil else { return cranMin }
                var (possible, impossible) = (cranMin, cran)
                for _ in 0 ..< 14 {
                    let milieu = (possible + impossible) / 2
                    if essai(cible: cible, gain: gain, cran: milieu) != nil {
                        possible = milieu
                    } else {
                        impossible = milieu
                    }
                }
                cran = possible
            }
            return cran
        }

        /// Les fenêtres rapprochées, ramenées dans le cadre ; `nil` si elles n'y tiennent pas.
        func essai(cible: Int, gain: CGFloat, cran: CGFloat) -> [CGRect]? {
            let visee = grossie(fenetres[cible], gain: gain, dans: cadre.interieur)
            var cadres = fenetres
            let ensemble = Pose(cible: cible, visee: visee, cran: cran, marge: cadre.marge).poser(decoupe, &cadres)
            let interieur = cadre.interieur
            guard ensemble.width <= interieur.width + 0.01, ensemble.height <= interieur.height + 0.01 else {
                return nil
            }
            let dx = max(0, interieur.minX - ensemble.minX) + min(0, interieur.maxX - ensemble.maxX)
            let dy = max(0, interieur.minY - ensemble.minY) + min(0, interieur.maxY - ensemble.maxY)
            return dx == 0 && dy == 0 ? cadres : cadres.map { $0.offsetBy(dx: dx, dy: dy) }
        }
    }

    /// Pose d'une découpe : la visée à sa place grossie, les autres reculées autour de leur milieu, puis, dans
    /// chaque suite de parties, les parties collées resserrées les unes contre les autres.
    private struct Pose {
        let cible: Int
        let visee: CGRect
        let cran: CGFloat
        let marge: CGFloat

        /// Pose les fenêtres de `noeud` dans `cadres` et rend leur étendue.
        func poser(_ noeud: Decoupe, _ cadres: inout [CGRect]) -> CGRect {
            guard !noeud.enfants.isEmpty else {
                guard let rang = noeud.rangs.first else { return .null }
                let fenetre = cadres[rang]
                cadres[rang] = rang == cible ? visee : fenetre.insetBy(
                    dx: fenetre.width * (1 - cran) / 2,
                    dy: fenetre.height * (1 - cran) / 2
                )
                return cadres[rang]
            }
            let axe = noeud.horizontale
            let etendues = noeud.enfants.map { poser($0, &cadres) }
            let debuts = Suite(noeud: noeud, etendues: etendues, cible: cible, marge: marge).poser()
            var ensemble = CGRect.null
            for (numero, enfant) in noeud.enfants.enumerated() {
                let decalage = debuts[numero] - debutAxe(etendues[numero], axe)
                for rang in enfant.rangs {
                    cadres[rang] = decalee(cadres[rang], decalage, axe)
                }
                ensemble = ensemble.union(decalee(etendues[numero], decalage, axe))
            }
            return ensemble
        }
    }

    /// Les parties d'une suite le long de son axe : collées (écart au plus la marge), elles restent collées, à
    /// l'écart qu'elles avaient, en grappes ; la grappe de la visée reste où la visée la met, les autres se
    /// resserrent vers leur milieu ; entre deux grappes, au moins la marge, la visée poussant les autres.
    private struct Suite {
        let ecarts: [CGFloat]
        let longueurs: [CGFloat]
        let grappes: [Range<Int>]
        var debuts: [CGFloat]
        let milieux: [CGFloat]
        /// La partie qui contient la visée, et sa grappe.
        let enfantVise: Int?
        let ancre: Int?
        let marge: CGFloat

        init(noeud: Decoupe, etendues: [CGRect], cible: Int, marge: CGFloat) {
            let axe = noeud.horizontale
            let repos = noeud.enfants.map(\.repos)
            ecarts = zip(repos, repos.dropFirst()).map { max(0, debutAxe($1, axe) - finAxe($0, axe)) }
            longueurs = etendues.map { finAxe($0, axe) - debutAxe($0, axe) }
            debuts = etendues.map { debutAxe($0, axe) }
            var grappes: [Range<Int>] = []
            var debut = 0
            for (numero, ecart) in ecarts.enumerated() where ecart > marge + 0.5 {
                grappes.append(debut ..< numero + 1)
                debut = numero + 1
            }
            grappes.append(debut ..< repos.count)
            self.grappes = grappes
            milieux = grappes.map { (debutAxe(repos[$0.lowerBound], axe) + finAxe(repos[$0.upperBound - 1], axe)) / 2 }
            let enfantVise = noeud.enfants.firstIndex { $0.rangs.contains(cible) }
            self.enfantVise = enfantVise
            ancre = enfantVise.flatMap { enfant in grappes.firstIndex { $0.contains(enfant) } }
            self.marge = marge
        }

        /// Début de chaque partie le long de l'axe.
        func poser() -> [CGFloat] {
            var debuts = debuts
            for (numero, grappe) in grappes.enumerated() {
                serrer(grappe, ancree: numero == ancre, milieu: milieux[numero], &debuts)
            }
            // Entre deux grappes, au moins la marge : la grappe de la visée pousse les autres.
            let depart = ancre ?? 0
            for numero in grappes.indices where numero > depart {
                let avant = grappes[numero - 1].upperBound - 1
                let manque = debuts[avant] + longueurs[avant] + marge - debuts[grappes[numero].lowerBound]
                decaler(grappes[numero], de: max(0, manque), &debuts)
            }
            for numero in grappes.indices.reversed() where numero < depart {
                let apres = grappes[numero + 1].lowerBound
                let fin = grappes[numero].upperBound - 1
                let surplus = debuts[fin] + longueurs[fin] + marge - debuts[apres]
                decaler(grappes[numero], de: -max(0, surplus), &debuts)
            }
            return debuts
        }

        /// Les parties de `grappe` l'une contre l'autre : autour de la partie de la visée si elle y est, sinon
        /// centrées sur le milieu de la grappe au repos.
        private func serrer(_ grappe: Range<Int>, ancree: Bool, milieu: CGFloat, _ debuts: inout [CGFloat]) {
            if ancree, let fixe = enfantVise {
                for numero in grappe where numero > fixe {
                    debuts[numero] = debuts[numero - 1] + longueurs[numero - 1] + ecarts[numero - 1]
                }
                for numero in grappe.reversed() where numero < fixe {
                    debuts[numero] = debuts[numero + 1] - ecarts[numero] - longueurs[numero]
                }
                return
            }
            let total = grappe.reduce(0) { $0 + longueurs[$1] } + grappe.dropLast().reduce(0) { $0 + ecarts[$1] }
            debuts[grappe.lowerBound] = milieu - total / 2
            for numero in grappe.dropFirst() {
                debuts[numero] = debuts[numero - 1] + longueurs[numero - 1] + ecarts[numero - 1]
            }
        }

        private func decaler(_ grappe: Range<Int>, de decalage: CGFloat, _ debuts: inout [CGFloat]) {
            guard decalage != 0 else { return }
            for numero in grappe {
                debuts[numero] += decalage
            }
        }
    }

    static func debutAxe(_ cadre: CGRect, _ horizontal: Bool) -> CGFloat {
        horizontal ? cadre.minX : cadre.minY
    }

    static func finAxe(_ cadre: CGRect, _ horizontal: Bool) -> CGFloat {
        horizontal ? cadre.maxX : cadre.maxY
    }

    static func decalee(_ cadre: CGRect, _ decalage: CGFloat, _ horizontal: Bool) -> CGRect {
        horizontal ? cadre.offsetBy(dx: decalage, dy: 0) : cadre.offsetBy(dx: 0, dy: decalage)
    }
}
