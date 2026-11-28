import AppKit

// MARK: - Séparateurs entre écrans

extension DispositionApercus {
    /// Place ajoutée à l'écart normal entre les aperçus de deux écrans, pour le trait qui les sépare.
    static let ecartEntreEcrans: CGFloat = 16
    static let largeurSeparateurEcrans: CGFloat = 2

    /// Un aperçu de la rangée : une miniature, ou la case entière d'un bureau ou d'un groupe superposé.
    private struct Bloc {
        var rangs: [Int]
        var cadre: CGRect
        var ecran: String?
        var rangee: Int
    }

    /// La rangée écartée là où deux aperçus voisins sont d'écrans différents, avec un trait au milieu de
    /// chaque écart, sur la hauteur de sa rangée. `ecrans` : l'écran de chaque miniature (`nil` : inconnu,
    /// jamais séparé). Un écart ne s'ouvre qu'au sein d'une rangée, jamais d'une rangée à la suivante. Logique
    /// pure, à appliquer à la rangée entière, avant `decoupee`.
    func avecSeparateursEcrans(ecrans: [String?]) -> DispositionApercus {
        guard cadreCommun == nil, Set(ecrans.compactMap(\.self)).count > 1 else { return self }
        let blocs = blocs(ecrans: ecrans)
        var decalages = Array(repeating: CGFloat(0), count: blocs.count)
        var coupures: [Int] = []
        var cumul: CGFloat = 0
        for numero in blocs.indices {
            guard numero > 0, blocs[numero].rangee == blocs[numero - 1].rangee else {
                cumul = 0
                continue
            }
            if let ici = blocs[numero].ecran, let avant = blocs[numero - 1].ecran, ici != avant {
                cumul += Self.ecartEntreEcrans
                coupures.append(numero)
            }
            decalages[numero] = cumul
        }
        guard !coupures.isEmpty else { return self }
        // Chaque rangée reste centrée dans le panneau élargi pour la plus large.
        let parRangee = Dictionary(zip(blocs, decalages).map { ($0.rangee, $1) }, uniquingKeysWith: max)
        let plusLarge = parRangee.values.max() ?? 0
        for numero in blocs.indices {
            decalages[numero] += (plusLarge - (parRangee[blocs[numero].rangee] ?? 0)) / 2
        }
        return decalee(blocs: blocs, decalages: decalages, coupures: coupures, ajout: plusLarge)
    }

    /// Les aperçus de gauche à droite, rangée par rangée (une rangée recommence quand on revient à gauche).
    private func blocs(ecrans: [String?]) -> [Bloc] {
        var blocs: [Bloc] = []
        var vus = Set<Int>()
        var rangee = 0
        for rang in cellules.indices where !vus.contains(rang) {
            let groupe = groupeSuperpose(de: rang)
            let rangs = groupe?.rangs ?? [rang]
            vus.formUnion(rangs)
            let cadre = groupe?.cadre ?? cellules[rang]
            if let dernier = blocs.last, cadre.minX <= dernier.cadre.minX {
                rangee += 1
            }
            blocs.append(Bloc(rangs: rangs, cadre: cadre, ecran: ecrans[safe: rang].flatMap(\.self), rangee: rangee))
        }
        return blocs
    }

    private func decalee(blocs: [Bloc], decalages: [CGFloat], coupures: [Int], ajout: CGFloat) -> DispositionApercus {
        var disposition = self
        var parRang = Array(repeating: CGFloat(0), count: cellules.count)
        for (bloc, decalage) in zip(blocs, decalages) {
            bloc.rangs.filter(parRang.indices.contains).forEach { parRang[$0] = decalage }
        }
        disposition.cellules = zip(cellules, parRang).map { $0.offsetBy(dx: $1, dy: 0) }
        disposition.images = zip(images, parRang).map { $0.offsetBy(dx: $1, dy: 0) }
        disposition.plus = plus?.offsetBy(dx: decalages.last ?? 0, dy: 0)
        disposition.groupesInclus = groupesInclus.map { groupe in
            var groupe = groupe
            let decalage = groupe.rangs.first.flatMap { parRang[safe: $0] } ?? 0
            groupe.cadre = groupe.cadre.offsetBy(dx: decalage, dy: 0)
            groupe.place = groupe.place.offsetBy(dx: decalage, dy: 0)
            return groupe
        }
        disposition.panneau.size.width += ajout
        disposition.separateursEcrans = coupures.map { numero in
            let (avant, apres) = (blocs[numero - 1], blocs[numero])
            let milieu = (avant.cadre.maxX + decalages[numero - 1] + apres.cadre.minX + decalages[numero]) / 2
            let memeRangee = blocs.filter { $0.rangee == apres.rangee }.map(\.cadre)
            let haut = memeRangee.map(\.minY).min() ?? apres.cadre.minY
            let bas = memeRangee.map(\.maxY).max() ?? apres.cadre.maxY
            return CGRect(
                x: (milieu - Self.largeurSeparateurEcrans / 2).rounded(),
                y: haut,
                width: Self.largeurSeparateurEcrans,
                height: bas - haut
            )
        }
        return disposition
    }
}

// MARK: - Calques

/// Les traits entre les aperçus de deux écrans, sous les miniatures.
@MainActor
final class SeparateursEcransApercu {
    private let ressorts: Ressorts
    private var parent: CALayer?
    private var traits: [CALayer] = []

    init(ressorts: Ressorts) {
        self.ressorts = ressorts
    }

    func installer(dans calque: CALayer) {
        parent = calque
    }

    /// Un trait par cadre, contrasté sur le fond du panneau ; aucun s'il n'y en a pas.
    func afficher(_ cadres: [CGRect], sombre: Bool, contraste: Bool) {
        while traits.count < cadres.count, let parent {
            let trait = CALayer.barre(ressorts)
            trait.cornerRadius = DispositionApercus.largeurSeparateurEcrans / 2
            trait.zPosition = -1
            parent.addSublayer(trait)
            traits.append(trait)
        }
        changerCalques(anime: false) {
            for (numero, trait) in traits.enumerated() {
                trait.opacity = numero < cadres.count ? 1 : 0
                trait.backgroundColor = CGColor(gray: sombre ? 1 : 0, alpha: contraste ? 0.9 : 0.5)
            }
        }
        placer(cadres)
    }

    /// Les traits suivent la rangée qui défile, sans animation.
    func placer(_ cadres: [CGRect]) {
        changerCalques(anime: false) {
            for (trait, cadre) in zip(traits, cadres) {
                trait.frame = cadre
            }
        }
    }

    /// Traits affichés (tests).
    var visibles: Int {
        traits.count { $0.opacity > 0 }
    }
}
