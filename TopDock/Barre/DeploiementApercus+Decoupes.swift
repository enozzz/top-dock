import CoreGraphics

// MARK: - DecoupesRangees

/// Découpes d'une suite ordonnée en rangées consécutives.
enum DecoupesRangees {
    /// Au-delà, les découpes ne sont plus toutes essayées : deux par nombre de rangées, équilibrées.
    static let toutesJusqua = 9

    /// Découpes de `0 ..< nombreElements` : toutes (en `nombre` rangées s'il est donné), ou, trop nombreuses,
    /// deux par nombre de rangées, jusqu'à 2√n rangées (plus, elles seraient plus hautes que larges ; les
    /// colonnes sont essayées à part) : aux rangées de même compte, et aux rangées de longueurs (`longueurs`,
    /// une par élément) les plus égales.
    static func essais(_ nombreElements: Int, nombre: Int? = nil, longueurs: [CGFloat] = []) -> [[[Int]]] {
        guard nombreElements > 0 else { return [] }
        let demande = nombre.map { min(max(1, $0), nombreElements) }
        // Une seule rangée, ou une par élément : une seule découpe, sans parcourir les autres.
        if demande == 1 {
            return [[Array(0 ..< nombreElements)]]
        }
        if demande == nombreElements {
            return [(0 ..< nombreElements).map { [$0] }]
        }
        guard nombreElements <= toutesJusqua else {
            let plafond = min(nombreElements, Int((2 * CGFloat(nombreElements).squareRoot()).rounded(.up)))
            let comptes = demande.map { [$0] } ?? Array(1 ... plafond)
            let parLongueur = longueurs.count == nombreElements
                ? parLongueurs(longueurs, jusqua: comptes.max() ?? 1)
                : []
            var resultat: [[[Int]]] = []
            for compte in comptes {
                resultat.append(equilibree(nombreElements, en: compte))
                if let decoupe = parLongueur[safe: compte - 1], decoupe != resultat.last {
                    resultat.append(decoupe)
                }
            }
            return resultat
        }
        var resultat: [[[Int]]] = []
        // Chaque bit dit si une rangée se termine après cet élément.
        for masque in 0 ..< (1 << (nombreElements - 1)) {
            if let demande, masque.nonzeroBitCount + 1 != demande {
                continue
            }
            var rangees: [[Int]] = [[]]
            for element in 0 ..< nombreElements {
                rangees[rangees.count - 1].append(element)
                if element < nombreElements - 1, masque & (1 << element) != 0 {
                    rangees.append([])
                }
            }
            resultat.append(rangees)
        }
        return resultat
    }

    /// Découpe en `rangees` rangées consécutives dont la plus longue est la plus courte possible (partition
    /// linéaire, programmation dynamique).
    static func parLongueur(_ longueurs: [CGFloat], en rangees: Int) -> [[Int]] {
        let rangees = min(max(1, rangees), longueurs.count)
        return parLongueurs(longueurs, jusqua: rangees)[safe: rangees - 1] ?? []
    }

    /// Pour chaque nombre de rangées de 1 à `jusqua`, la découpe dont la plus longue rangée est la plus courte
    /// possible : une seule programmation dynamique pour tous.
    static func parLongueurs(_ longueurs: [CGFloat], jusqua rangees: Int) -> [[[Int]]] {
        let nombre = longueurs.count
        let rangees = min(max(1, rangees), nombre)
        guard nombre > 0 else { return [] }
        var cumuls: [CGFloat] = [0]
        for longueur in longueurs {
            cumuls.append((cumuls.last ?? 0) + longueur)
        }
        // meilleure[k][i] : la plus longue rangée, au mieux, des i premiers éléments en k rangées ; debut[k][i] :
        // début de la dernière de ces rangées.
        var meilleure = Array(repeating: Array(repeating: CGFloat.infinity, count: nombre + 1), count: rangees + 1)
        var debut = Array(repeating: Array(repeating: 0, count: nombre + 1), count: rangees + 1)
        meilleure[0][0] = 0
        for compte in 1 ... rangees {
            for fin in compte ... nombre {
                for depart in (compte - 1) ..< fin {
                    let valeur = max(meilleure[compte - 1][depart], cumuls[fin] - cumuls[depart])
                    if valeur < meilleure[compte][fin] {
                        meilleure[compte][fin] = valeur
                        debut[compte][fin] = depart
                    }
                }
            }
        }
        return (1 ... rangees).map { total in
            var resultat: [[Int]] = []
            var fin = nombre
            for compte in stride(from: total, to: 0, by: -1) {
                let depart = debut[compte][fin]
                resultat.append(Array(depart ..< fin))
                fin = depart
            }
            return resultat.reversed()
        }
    }

    static func equilibree(_ nombreElements: Int, en rangees: Int) -> [[Int]] {
        let rangees = min(max(1, rangees), nombreElements)
        return (0 ..< rangees).map { numero in
            Array(numero * nombreElements / rangees ..< (numero + 1) * nombreElements / rangees)
        }
    }
}
