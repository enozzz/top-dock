import AppKit

// MARK: - Groupes dans l'aperçu de toutes les fenêtres

/// Un groupe montré au milieu des autres fenêtres de son bureau (« Fenêtres montrées : toutes ») : ses
/// miniatures (`rangs`), le cadre qui les réunit (fond commun) et la place de son nom. Superposé (« Aperçu
/// des groupes : un cadre ») : une seule case, ses fenêtres posées à leur place, le nom dessous ; côte à
/// côte : ses miniatures collées, le fond autour d'elles, le nom au-dessus. Repère du panneau (y vers le
/// bas).
struct GroupeInclus: Equatable, Sendable {
    var nom: String
    var rangs: [Int]
    var cadre: CGRect
    var place: CGRect
    var superpose: Bool
    /// Case d'un bureau : l'écran (sans la barre de menus) avec son fond, ses fenêtres à leur place.
    var bureau: UInt64?
}

/// Logique pure des groupes dans l'aperçu de toutes les fenêtres.
enum GroupesInclusApercus {
    /// Hauteur du nom d'un groupe au-dessus de ses miniatures côte à côte.
    static let hauteurNom: CGFloat = 18
    /// Marge du fond commun autour des miniatures d'un groupe côte à côte.
    static let marge: CGFloat = 4

    /// Fenêtres de chaque groupe réunies à la place de la première ; superposées (`superposes`), de la
    /// plus en arrière à la plus en avant.
    static func ordonner(_ fenetres: [Fenetre], groupes: [ApercuGroupe], superposes: Bool) -> [Fenetre] {
        var resultat = fenetres
        for groupe in groupes {
            let membres = Set(groupe.fenetres.map(\.fenetre.id))
            guard let debut = resultat.firstIndex(where: { membres.contains($0.id) }) else { continue }
            let presentes = resultat.filter { membres.contains($0.id) }
            guard presentes.count > 1 else { continue }
            resultat.removeAll { membres.contains($0.id) }
            let superpose = superposes || groupe.caseBureau != nil
            resultat.insert(contentsOf: superpose ? groupe.derriereDevant(presentes) : presentes, at: debut)
        }
        return resultat
    }

    /// Entrées de la disposition, chacune les rangs de ses fenêtres : une par fenêtre, une seule pour un
    /// groupe superposé.
    static func entrees(_ fenetres: [Fenetre], groupes: [ApercuGroupe], superposes: Bool) -> [[Int]] {
        var groupeDe: [CGWindowID: Int] = [:]
        let enCase = Set(groupes.indices.filter { superposes || groupes[$0].caseBureau != nil })
        for (numero, groupe) in groupes.enumerated() {
            for membre in groupe.fenetres {
                groupeDe[membre.fenetre.id] = numero
            }
        }
        var entrees: [[Int]] = []
        var derniere: Int?
        for (rang, fenetre) in fenetres.enumerated() {
            if let groupe = groupeDe[fenetre.id], enCase.contains(groupe), groupe == derniere, !entrees.isEmpty {
                entrees[entrees.count - 1].append(rang)
            } else {
                entrees.append([rang])
            }
            derniere = groupeDe[fenetre.id]
        }
        return entrees
    }

    /// Bureau d'une entrée, s'il est montré en case.
    static func caseDe(_ entree: [Int], fenetres: [Fenetre], groupes: [ApercuGroupe]) -> CaseBureau? {
        guard let id = entree.first.flatMap({ fenetres[safe: $0]?.id }) else { return nil }
        return groupes.first { $0.fenetres.contains { $0.fenetre.id == id } }?.caseBureau
    }

    /// Proportion de la case d'une entrée : celle de la fenêtre ; d'un groupe superposé, celle du cadre
    /// qui englobe ses fenêtres (1,6 si inconnue).
    static func proportion(_ entree: [Int], cadres: [CGRect?]) -> CGFloat {
        let connus = entree.compactMap { cadres[safe: $0].flatMap(\.self) }
        guard let premier = connus.first else { return 1.6 }
        let union = connus.dropFirst().reduce(premier) { $0.union($1) }
        return union.height > 0 ? union.width / union.height : 1.6
    }
}

extension DispositionApercus {
    /// La disposition faite sur les entrées (une case par groupe superposé), dépliée sur les fenêtres : les
    /// fenêtres d'un groupe superposé posées à leur place dans l'image de sa case, et le cadre et le nom de
    /// chaque groupe. `fenetres` : l'ordre des miniatures ; `cadres` : leur cadre à l'écran.
    func deplier(
        entrees: [[Int]],
        fenetres: [Fenetre],
        cadres: [CGRect?],
        groupes: [ApercuGroupe],
        parametres: Parametres = .standard,
        ecrans: [String: CGRect] = [:]
    ) -> DispositionApercus {
        var disposition = self
        var cellulesDepliees = Array(repeating: CGRect.zero, count: fenetres.count)
        var imagesDepliees = cellulesDepliees
        for (numero, entree) in entrees.enumerated() {
            guard let cellule = cellules[safe: numero], let image = images[safe: numero] else { continue }
            let bureau = GroupesInclusApercus.caseDe(entree, fenetres: fenetres, groupes: groupes)
            guard entree.count > 1 || bureau != nil else {
                if let rang = entree.first, cellulesDepliees.indices.contains(rang) {
                    cellulesDepliees[rang] = cellule
                    imagesDepliees[rang] = image
                }
                continue
            }
            let ecran = bureau.flatMap { ecrans[$0.ecran] }
            for (rang, place) in zip(entree, Self.places(entree, cadres: cadres, dans: image, ecran: ecran)) {
                cellulesDepliees[rang] = place
                imagesDepliees[rang] = place
            }
        }
        disposition.cellules = cellulesDepliees
        disposition.images = imagesDepliees
        disposition.groupesInclus = groupes.compactMap { groupe in
            let membres = Set(groupe.fenetres.map(\.fenetre.id))
            let rangs = fenetres.indices.filter { membres.contains(fenetres[$0].id) }
            return inclus(groupe, rangs: rangs, entrees: entrees, depliees: cellulesDepliees, parametres: parametres)
        }
        return disposition
    }

    /// Le repère d'un bureau vide au centre de sa place, sans étendue : le fond de son bureau reste libre.
    func sansBureauxVides(_ fenetres: [Fenetre]) -> DispositionApercus {
        guard fenetres.contains(where: \.estBureauVide) else { return self }
        var disposition = self
        for (rang, fenetre) in fenetres.enumerated() where fenetre.estBureauVide {
            guard let cellule = cellules[safe: rang] else { continue }
            let centre = CGRect(x: cellule.midX, y: cellule.midY, width: 0, height: 0)
            disposition.cellules[rang] = centre
            if disposition.images.indices.contains(rang) {
                disposition.images[rang] = centre
            }
        }
        return disposition
    }

    /// Cadre et place du nom d'un groupe : sa case s'il est superposé, sinon le fond autour de ses
    /// miniatures (`depliees`) et son nom au-dessus.
    private func inclus(
        _ groupe: ApercuGroupe,
        rangs: [Int],
        entrees: [[Int]],
        depliees: [CGRect],
        parametres: Parametres
    ) -> GroupeInclus? {
        let (nom, bureau) = (groupe.nom, groupe.caseBureau?.bureau)
        guard rangs.count > 1 || bureau != nil, !rangs.isEmpty else { return nil }
        if let numero = entrees.firstIndex(where: { ($0.count > 1 || bureau != nil) && Set($0) == Set(rangs) }),
           let cellule = cellules[safe: numero], let image = images[safe: numero]
        {
            let place = CGRect(
                x: cellule.minX,
                y: cellule.maxY - parametres.hauteurTitre,
                width: cellule.width,
                height: parametres.hauteurTitre
            )
            return GroupeInclus(nom: nom, rangs: rangs, cadre: image, place: place, superpose: true, bureau: bureau)
        }
        // Sur deux rangées, un fond commun recouvrirait des miniatures d'autres fenêtres.
        guard (rangs.map { depliees[$0].minY }.max() ?? 0) < (rangs.map { depliees[$0].maxY }.min() ?? 0) else {
            return nil
        }
        let union = rangs.dropFirst().reduce(depliees[rangs[0]]) { $0.union(depliees[$1]) }
        let cadre = union.insetBy(dx: -GroupesInclusApercus.marge, dy: -GroupesInclusApercus.marge)
        let place = CGRect(
            x: cadre.minX,
            y: cadre.minY - GroupesInclusApercus.hauteurNom,
            width: cadre.width,
            height: GroupesInclusApercus.hauteurNom - 2
        )
        return GroupeInclus(nom: nom, rangs: rangs, cadre: cadre, place: place, superpose: false)
    }

    /// Les fenêtres d'un groupe superposé à leur place relative dans `image` (le cadre qui les englobe,
    /// ou `ecran` pour un bureau, réduit à l'image) ; sans cadre connu, en léger décalé.
    private static func places(
        _ entree: [Int],
        cadres: [CGRect?],
        dans image: CGRect,
        ecran: CGRect? = nil
    ) -> [CGRect] {
        let connus = entree.map { cadres[safe: $0].flatMap(\.self) }
        let presents = connus.compactMap(\.self)
        guard let premier = presents.first else {
            return entree.indices.map { numero in
                image.insetBy(dx: image.width * 0.1, dy: image.height * 0.1)
                    .offsetBy(dx: CGFloat(numero) * 6 - 6, dy: CGFloat(numero) * 6 - 6)
            }
        }
        let union = ecran ?? presents.dropFirst().reduce(premier) { $0.union($1) }
        let echelle = min(image.width / max(1, union.width), image.height / max(1, union.height))
        return connus.map { cadre in
            let cadre = cadre ?? union
            return CGRect(
                x: (image.minX + (cadre.minX - union.minX) * echelle).rounded(),
                y: (image.minY + (cadre.minY - union.minY) * echelle).rounded(),
                width: (cadre.width * echelle).rounded(),
                height: (cadre.height * echelle).rounded()
            )
        }
    }

    /// Groupe superposé qui contient la miniature `rang`, s'il y en a un.
    func groupeSuperpose(de rang: Int) -> GroupeInclus? {
        groupesInclus.first { $0.superpose && $0.rangs.contains(rang) }
    }
}

// MARK: - Calques des groupes inclus

/// Le fond commun et le nom de chaque groupe montré au milieu des autres fenêtres, sous les miniatures.
@MainActor
final class BlocsGroupesApercu {
    private let ressorts: Ressorts
    private var parent: CALayer?
    /// Fond, nom et voile sombre d'un groupe.
    private struct Bloc {
        let fond: CALayer
        let nom: CATextLayer
        let voile: CALayer
    }

    private var blocs: [Bloc] = []
    private var groupes: [GroupeInclus] = []

    init(ressorts: Ressorts) {
        self.ressorts = ressorts
    }

    func installer(dans calque: CALayer) {
        parent = calque
    }

    /// Un fond et un nom par groupe (`echelle` : densité de l'écran) ; aucun s'il n'y en a pas.
    func afficher(_ groupes: [GroupeInclus], sombre: Bool, contraste: Bool, echelle: CGFloat) {
        self.groupes = groupes
        while blocs.count < groupes.count, let parent {
            let fond = CALayer.barre(ressorts)
            fond.cornerRadius = 8
            fond.zPosition = -1
            let nom = CATextLayer()
            nom.delegate = ressorts
            nom.fontSize = 11
            nom.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
            nom.alignmentMode = .center
            nom.truncationMode = .end
            // Voile sombre d'un bureau que la souris ne vise pas (`EffetsVisee`), sur son fond d'écran.
            let voile = CALayer.barre(ressorts)
            voile.backgroundColor = .black
            voile.opacity = 0
            fond.addSublayer(voile)
            parent.addSublayer(fond)
            parent.addSublayer(nom)
            blocs.append(Bloc(fond: fond, nom: nom, voile: voile))
        }
        changerCalques(anime: false) {
            for (numero, bloc) in blocs.enumerated() {
                bloc.voile.opacity = 0
                guard let groupe = groupes[safe: numero] else {
                    bloc.fond.opacity = 0
                    bloc.fond.contents = nil
                    bloc.nom.opacity = 0
                    continue
                }
                bloc.fond.backgroundColor = CGColor(gray: sombre ? 1 : 0, alpha: sombre ? 0.1 : 0.07)
                bloc.fond.contents = nil
                bloc.fond.borderWidth = 1
                bloc.fond.borderColor = CGColor(gray: sombre ? 1 : 0, alpha: contraste ? 0.6 : 0.18)
                bloc.nom.string = groupe.nom
                bloc.nom.contentsScale = echelle
                bloc.nom.foregroundColor = CGColor(gray: sombre ? 1 : 0, alpha: contraste ? 1 : 0.85)
                bloc.fond.opacity = 1
                bloc.nom.opacity = 1
            }
        }
        placer(groupes, anime: false)
    }

    /// Nouvelle densité de l'écran, pour les noms.
    func changerEchelle(_ echelle: CGFloat) {
        blocs.forEach { $0.nom.contentsScale = echelle }
    }

    /// Fonds et noms à la place des groupes (bande qui défile : avec elle).
    func placer(_ groupes: [GroupeInclus], anime: Bool) {
        changerCalques(anime: anime) {
            for (bloc, groupe) in zip(blocs, groupes) {
                bloc.fond.frame = groupe.superpose && groupe.bureau == nil
                    ? groupe.cadre.insetBy(dx: -3, dy: -3) : groupe.cadre
                bloc.voile.frame = bloc.fond.bounds
                bloc.voile.cornerRadius = bloc.fond.cornerRadius
                bloc.nom.frame = groupe.place
            }
        }
    }

    /// Fond d'écran de la case de ce bureau, s'il y en a une.
    func poserFond(_ image: CGImage?, bureau: UInt64) {
        guard let numero = groupes.firstIndex(where: { $0.bureau == bureau }), let bloc = blocs[safe: numero] else {
            return
        }
        changerCalques(anime: false) {
            bloc.fond.contents = image
            bloc.fond.contentsGravity = .resizeAspectFill
            bloc.fond.masksToBounds = image != nil
        }
    }

    /// Voile sombre du fond de chaque bureau (`voiles` : son opacité ; absent, aucun), en fondu de `duree`.
    func assombrir(_ voiles: [UInt64: CGFloat], duree: CFTimeInterval) {
        for (bloc, groupe) in zip(blocs, groupes) {
            let voulue = Float(groupe.bureau.flatMap { voiles[$0] } ?? 0)
            fondre(bloc.voile, vers: voulue, duree: duree)
        }
    }

    /// Case de chaque bureau qui va se fermer (`bureaux`), estompée avec son nom ; les autres, pleines.
    func estomper(_ bureaux: Set<UInt64>, anime: Bool) {
        for (bloc, groupe) in zip(blocs, groupes) {
            let voulue = groupe.bureau.map(bureaux.contains) == true ? FermeturesEnAttente.opacite : 1
            guard bloc.fond.opacity != voulue else { continue }
            changerCalques(anime: anime) {
                bloc.fond.opacity = voulue
                bloc.nom.opacity = voulue
            }
        }
    }

    /// Bureaux dont la case est estompée (tests).
    var bureauxEstompes: [UInt64] {
        zip(blocs, groupes).compactMap { $0.fond.opacity < 1 ? $1.bureau : nil }
    }

    /// Opacité du voile de chaque bureau assombri (tests).
    var voilesBureaux: [UInt64: Float] {
        Dictionary(zip(blocs, groupes).compactMap { bloc, groupe in
            groupe.bureau.flatMap { bloc.voile.opacity > 0 ? ($0, bloc.voile.opacity) : nil }
        }) { premier, _ in premier }
    }

    /// Fonds posés (tests).
    var bureauxAvecFond: [UInt64] {
        zip(blocs, groupes).compactMap { $0.fond.contents == nil ? nil : $1.bureau }
    }

    /// Fond posé dans la case d'un bureau (tests).
    func fond(de bureau: UInt64) -> Any? {
        groupes.firstIndex { $0.bureau == bureau }.flatMap { blocs[safe: $0]?.fond.contents }
    }

    /// Noms affichés (tests).
    var noms: [String] {
        blocs.filter { $0.nom.opacity > 0 }.compactMap { $0.nom.string as? String }
    }
}
