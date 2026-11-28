import CoreGraphics

// MARK: - Règles et contexte

/// Règles de l'écartement des fenêtres d'un bureau en miniature, de la plus forte à la plus faible ; chacune
/// peut être coupée dans les Préférences.
struct ReglesEcart: Equatable, Sendable {
    /// 1. La fenêtre visée depuis son icône garde sa place (son centre) quand les autres s'écartent : la souris
    /// qui descend de l'icône vers elle arrive dessus.
    var garderLaVisee = true
    /// 2. Les fenêtres d'une même app se rangent ensemble, côte à côte, un peu plus serrées qu'avec les autres.
    var grouperParApp = true
    /// 3. Chaque fenêtre reste au plus près de sa place réelle, pour le plus grand nombre plutôt que pour
    /// quelques-unes.
    var resterPres = true
    /// 4. Les fenêtres prennent le plus de place possible : moins de fond visible, moins de réduction.
    var occuperLaPlace = true
}

/// Ce que l'écart sait des fenêtres, en plus de leurs cadres (un élément par fenêtre).
struct ContexteDeploiement: Equatable, Sendable {
    /// App de chaque fenêtre (identifiant), pour les ranger ensemble.
    var apps: [String] = []
    /// Groupe de chaque fenêtre (`nil` : seule) : les fenêtres d'un même groupe forment un seul bloc, à leur
    /// place relative.
    var groupes: [Int?] = []
    /// Fenêtre qui garde sa place (règle 1) : la fenêtre visée en entrant sur l'aperçu.
    var ancre: Int?
}

// MARK: - Écartement façon Mission Control

/// Fenêtres d'un bureau en miniature écartées dans son cadre, comme Mission Control : plus aucune ne recouvre
/// une autre, toutes réduites à une même échelle (jamais agrandies), puis chacune grandit dans la place
/// libre autour d'elle (règle 4). Un groupe est un seul bloc : ses fenêtres gardent leur place relative et
/// s'écartent ensemble ; avec la règle 2, les fenêtres d'une même app forment une grappe, rangée à part
/// puis placée comme un bloc. Les blocs vont en rangées, dans l'ordre de leur place réelle de haut en bas
/// puis de gauche à droite, chacun aussi près de sa place réelle que la rangée le permet (règle 3, moindres
/// carrés : le plus grand nombre d'abord), puis glissent encore vers elle dans la place laissée libre. Parmi
/// les rangements possibles, celui qui garde les fenêtres les plus grandes et les plus proches de leur place
/// l'emporte. Des fenêtres qui ne se recouvrent pas restent où elles sont.
///
/// Les cadres vont de la plus en arrière à la plus en avant, en coordonnées du panneau (y vers le bas) ; une
/// fenêtre sans étendue (repère d'un bureau vide) ne bouge pas et ne compte pas. Logique pure.
enum DeploiementApercus {
    /// Écart entre deux blocs, et marge avec le bord du cadre, selon sa largeur (points).
    static func espace(pour zone: CGRect) -> CGFloat {
        min(12, max(5, (zone.width * 0.014).rounded()))
    }

    /// Écart entre deux fenêtres d'une même app, `espace` étant celui entre deux blocs : un peu plus serrées.
    static func espaceApp(_ espace: CGFloat) -> CGFloat {
        max(3, (espace * 0.55).rounded())
    }

    /// Une fenêtre grandit au plus de ce facteur au-delà de l'échelle commune (règle 4) : les tailles relatives
    /// restent lisibles.
    static let croissanceMax: CGFloat = 1.5

    /// Cadres écartés dans `zone` (le cadre du bureau).
    static func ecarter(
        _ cadres: [CGRect],
        dans zone: CGRect,
        contexte: ContexteDeploiement = ContexteDeploiement(),
        regles: ReglesEcart = ReglesEcart()
    ) -> [CGRect] {
        let actives = cadres.indices.filter { cadres[$0].width >= 1 && cadres[$0].height >= 1 }
        let espace = espace(pour: zone)
        let interieur = zone.insetBy(dx: espace, dy: espace)
        guard actives.count > 1, interieur.width > 20, interieur.height > 20 else { return cadres }
        let rigides = blocsRigides(actives, cadres: cadres, groupes: contexte.groupes)
        // Rien ne se recouvre (un groupe compte comme un bloc) : le bureau reste tel quel.
        guard seRecouvrent(rigides.map(\.union)) else { return cadres }
        let ancre = contexte.ancre.flatMap { rang in regles.garderLaVisee && actives.contains(rang) ? rang : nil }
        let probleme = ProblemeEcart(
            actives: actives,
            cadres: cadres,
            interieur: interieur,
            espace: espace,
            contexte: contexte,
            regles: regles
        )
        // Filet : si la fenêtre gardée ne laisse aucun rangement sûr (elle déborde du bureau et ses voisines
        // n'ont plus de place), elle s'écarte comme les autres.
        let sur = ancre.flatMap { ancre in
            probleme.meilleur(ancre: ancre).flatMap { probleme.sur($0, ancre: ancre) ? $0 : nil }
        }
        guard let meilleur = sur ?? probleme.meilleur(ancre: nil) else { return cadres }
        var resultat = cadres
        for (bloc, pose) in zip(meilleur.essai.blocs, meilleur.essai.poses) {
            for (rang, cadre) in zip(bloc.fenetres, bloc.cadres(pose)) {
                resultat[rang] = arrondi(meilleur.transpose ? transposer(cadre) : cadre)
            }
        }
        return resultat
    }

    /// Les blocs de `cadres` (fenêtres `actives`) rangés dans `interieur`, en rangées puis en colonnes.
    private struct ProblemeEcart {
        let actives: [Int]
        let cadres: [CGRect]
        let interieur: CGRect
        let espace: CGFloat
        let contexte: ContexteDeploiement
        let regles: ReglesEcart

        /// Le rangement le mieux noté, en rangées ou en colonnes (le même rangement, axes échangés), la
        /// fenêtre `ancre` gardée à sa place.
        func meilleur(ancre: Int?) -> (essai: EssaiEcart, transpose: Bool)? {
            var meilleur: (essai: EssaiEcart, transpose: Bool)?
            for transpose in [false, true] {
                let source = transpose ? cadres.map(transposer) : cadres
                let probleme = RangementEcart(
                    zone: transpose ? transposer(interieur) : interieur,
                    espace: espace,
                    regles: regles
                )
                let groupes = blocsRigides(actives, cadres: source, groupes: contexte.groupes)
                for blocs in variantes(groupes, cadres: source, contexte: contexte, probleme: probleme, ancre: ancre) {
                    guard let essai = probleme.meilleurEssai(blocs, ancre: ancre, cadres: source) else { continue }
                    if essai.note > meilleur?.essai.note ?? -.infinity {
                        meilleur = (essai, transpose)
                    }
                }
            }
            return meilleur
        }

        /// Aucun bloc n'en recouvre un autre, et toutes les fenêtres sont dans le bureau, sauf la fenêtre
        /// gardée, à sa place d'origine.
        func sur(_ choix: (essai: EssaiEcart, transpose: Bool), ancre: Int) -> Bool {
            let zone = choix.transpose ? transposer(interieur) : interieur
            let dedans = zone.insetBy(dx: -0.5, dy: -0.5)
            let poses = zip(choix.essai.blocs, choix.essai.poses)
            guard !seRecouvrent(poses.map { $0.rectangle($1) }) else { return false }
            return poses.allSatisfy { bloc, pose in
                guard bloc.fenetres.contains(ancre) else { return dedans.contains(bloc.rectangle(pose)) }
                return zip(bloc.fenetres, bloc.cadres(pose)).allSatisfy { $0 == ancre || dedans.contains($1) }
            }
        }
    }

    /// Le cadre symétrique par rapport à la diagonale : x et y échangés, largeur et hauteur aussi.
    static func transposer(_ cadre: CGRect) -> CGRect {
        CGRect(x: cadre.minY, y: cadre.minX, width: cadre.height, height: cadre.width)
    }

    /// Deux surfaces au moins se recouvrent (deux bords qui se touchent ne comptent pas).
    static func seRecouvrent(_ cadres: [CGRect]) -> Bool {
        cadres.indices.contains { rang in
            cadres[(rang + 1)...].contains { recouvre($0, cadres[rang]) }
        }
    }

    static func recouvre(_ un: CGRect, _ autre: CGRect) -> Bool {
        let commun = un.intersection(autre)
        return !commun.isNull && commun.width > 0.5 && commun.height > 0.5
    }

    private static func arrondi(_ cadre: CGRect) -> CGRect {
        CGRect(
            x: cadre.minX.rounded(),
            y: cadre.minY.rounded(),
            width: max(1, cadre.width.rounded()),
            height: max(1, cadre.height.rounded())
        )
    }

    // MARK: Blocs

    /// Une fenêtre seule, ou un groupe : ses fenêtres à leur place relative.
    private static func blocsRigides(_ actives: [Int], cadres: [CGRect], groupes: [Int?]) -> [BlocEcart] {
        var blocDuGroupe: [Int: Int] = [:]
        var membres: [[Int]] = []
        for rang in actives {
            if let groupe = groupes[safe: rang].flatMap(\.self) {
                if let bloc = blocDuGroupe[groupe] {
                    membres[bloc].append(rang)
                    continue
                }
                blocDuGroupe[groupe] = membres.count
            }
            membres.append([rang])
        }
        return membres.map { fenetres in
            BlocEcart(fenetres: fenetres, origines: fenetres.map { cadres[$0] }, groupe: fenetres.count > 1)
        }
    }

    /// Les blocs à ranger : tels quels, ou, avec la règle 2, les fenêtres seules d'une même app (sauf la
    /// fenêtre gardée) réunies en grappes (rangées au mieux, toutes sur une ligne ou toutes en colonne : trois
    /// variantes essayées). Une
    /// app seule sur le bureau ne forme pas de grappe : elle n'a rien dont se distinguer.
    private static func variantes(
        _ blocs: [BlocEcart],
        cadres: [CGRect],
        contexte: ContexteDeploiement,
        probleme: RangementEcart,
        ancre: Int?
    ) -> [[BlocEcart]] {
        guard probleme.regles.grouperParApp else { return [blocs] }
        var parApp: [String: [Int]] = [:]
        var ordre: [String] = []
        // La fenêtre gardée reste seule (la règle 1 passe avant la règle 2) : rangée dans la grappe de son app,
        // ses sœurs se placeraient autour de sa place d'origine, hors du bureau si elle est près du bord.
        for (rang, bloc) in blocs.enumerated() where !bloc.groupe && ancre.map(bloc.fenetres.contains) != true {
            let app = contexte.apps[safe: bloc.fenetres[0]] ?? ""
            if parApp[app] == nil {
                ordre.append(app)
            }
            parApp[app, default: []].append(rang)
        }
        let grappes = ordre.compactMap { parApp[$0] }.filter { $0.count > 1 }
        guard !grappes.isEmpty, grappes.count > 1 || grappes[0].count < blocs.count else { return [blocs] }
        let reunis = Set(grappes.flatMap(\.self))
        let seuls = blocs.indices.filter { !reunis.contains($0) }.map { blocs[$0] }
        let fenetres = grappes.map { grappe in grappe.map { blocs[$0].fenetres[0] } }
        let espace = espaceApp(probleme.espace)
        let auMieux = fenetres.map { BlocEcart.grappe($0, cadres: cadres, espace: espace, zone: probleme.zone) }
        let enLigne = fenetres.map { BlocEcart.grappe($0, cadres: cadres, espace: espace, rangees: 1) }
        let enColonne = fenetres.map { BlocEcart.grappe($0, cadres: cadres, espace: espace, rangees: $0.count) }
        var resultat: [[BlocEcart]] = []
        for grappes in [auMieux, enLigne, enColonne] where !resultat.contains(seuls + grappes) {
            resultat.append(seuls + grappes)
        }
        return resultat
    }
}

// MARK: - BlocEcart

/// Ce qui s'écarte d'un seul tenant : une fenêtre, un groupe (ses fenêtres à leur place relative), ou les
/// fenêtres d'une app rangées ensemble (une grappe, en rangées, séparées de `espace`).
struct BlocEcart: Equatable {
    /// Fenêtres du bloc (rangs dans l'aperçu) et leur cadre d'origine, dans le même ordre.
    let fenetres: [Int]
    let origines: [CGRect]
    /// Un groupe de l'utilisateur (jamais réuni en grappe).
    let groupe: Bool
    /// Grappe : ses rangées, chacune des rangs dans `fenetres`, de gauche à droite ; `nil` : à leur place
    /// relative.
    let rangees: [[Int]]?
    let espace: CGFloat
    /// Rectangle qui englobe les fenêtres à leur place.
    let union: CGRect
    /// Place réelle du bloc : le centre de son rectangle, ou, pour une grappe, la moyenne des centres de ses
    /// fenêtres.
    let voulu: CGPoint
    /// Largeur de chaque rangée et hauteur du bloc selon l'échelle (pente, constante) : calculées une fois,
    /// lues à chaque essai d'échelle.
    private let largeurs: [Affine]
    private let hauteur: Affine

    init(fenetres: [Int], origines: [CGRect], groupe: Bool = false, rangees: [[Int]]? = nil, espace: CGFloat = 0) {
        self.fenetres = fenetres
        self.origines = origines
        self.groupe = groupe
        self.rangees = rangees
        self.espace = espace
        let union = origines.dropFirst().reduce(origines.first ?? .null) { $0.union($1) }
        self.union = union
        guard let rangees, !origines.isEmpty else {
            voulu = CGPoint(x: union.midX, y: union.midY)
            largeurs = [Affine(pente: union.width, constante: 0)]
            hauteur = Affine(pente: union.height, constante: 0)
            return
        }
        let somme = origines.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.midX, y: $0.y + $1.midY) }
        voulu = CGPoint(x: somme.x / CGFloat(origines.count), y: somme.y / CGFloat(origines.count))
        largeurs = rangees.map { rangee in
            Affine(
                pente: rangee.reduce(0) { $0 + origines[$1].width },
                constante: espace * CGFloat(max(0, rangee.count - 1))
            )
        }
        hauteur = Affine(
            pente: rangees.reduce(0) { somme, rangee in somme + rangee.reduce(0) { max($0, origines[$1].height) } },
            constante: espace * CGFloat(max(0, rangees.count - 1))
        )
    }

    var poids: CGFloat {
        CGFloat(fenetres.count)
    }

    /// Taille du bloc, ses fenêtres à `echelle`.
    func taille(_ echelle: CGFloat) -> CGSize {
        var largeur: CGFloat = 0
        for forme in largeurs {
            largeur = max(largeur, forme.pente * echelle + forme.constante)
        }
        return CGSize(width: largeur, height: hauteur.pente * echelle + hauteur.constante)
    }

    /// Largeur et hauteur d'une rangée de la grappe (sans tableau intermédiaire).
    private func mesure(_ rangee: [Int], _ echelle: CGFloat) -> CGSize {
        var largeur = espace * CGFloat(rangee.count - 1)
        var hauteur: CGFloat = 0
        for rang in rangee {
            largeur += origines[rang].width * echelle
            hauteur = max(hauteur, origines[rang].height * echelle)
        }
        return CGSize(width: largeur, height: hauteur)
    }

    /// Rectangle du bloc posé à `pose`.
    func rectangle(_ pose: PoseEcart) -> CGRect {
        let taille = taille(pose.echelle)
        return CGRect(
            x: pose.centre.x - taille.width / 2,
            y: pose.centre.y - taille.height / 2,
            width: taille.width,
            height: taille.height
        )
    }

    /// Cadre de chaque fenêtre, le bloc posé à `pose` (dans l'ordre de `fenetres`).
    func cadres(_ pose: PoseEcart) -> [CGRect] {
        let taille = taille(pose.echelle)
        let coin = CGPoint(x: pose.centre.x - taille.width / 2, y: pose.centre.y - taille.height / 2)
        return cadres(echelle: pose.echelle, coin: coin, largeur: taille.width)
    }

    private func cadres(echelle: CGFloat, coin: CGPoint, largeur: CGFloat) -> [CGRect] {
        guard let rangees else {
            let origine = union.origin
            return origines.map { cadre in
                CGRect(
                    x: coin.x + (cadre.minX - origine.x) * echelle,
                    y: coin.y + (cadre.minY - origine.y) * echelle,
                    width: cadre.width * echelle,
                    height: cadre.height * echelle
                )
            }
        }
        var resultat = origines
        var y = coin.y
        for rangee in rangees {
            let mesure = mesure(rangee, echelle)
            var x = coin.x + (largeur - mesure.width) / 2
            for rang in rangee {
                let taille = CGSize(width: origines[rang].width * echelle, height: origines[rang].height * echelle)
                resultat[rang] = CGRect(
                    x: x,
                    y: y + (mesure.height - taille.height) / 2,
                    width: taille.width,
                    height: taille.height
                )
                x += taille.width + espace
            }
            y += mesure.height + espace
        }
        return resultat
    }

    /// PoseEcart qui met le centre de la fenêtre `rang` (dans `fenetres`) en `centre`, le bloc à `echelle`.
    func pose(centrant rang: Int, sur centre: CGPoint, echelle: CGFloat) -> PoseEcart {
        guard fenetres.count > 1 else { return PoseEcart(centre: centre, echelle: echelle) }
        let taille = taille(echelle)
        let milieu = milieu(de: rang, echelle: echelle, largeur: taille.width)
        return PoseEcart(
            centre: CGPoint(
                x: centre.x - milieu.x + taille.width / 2,
                y: centre.y - milieu.y + taille.height / 2
            ),
            echelle: echelle
        )
    }

    /// Centre de la fenêtre `rang` (dans `fenetres`), le coin du bloc en (0, 0), comme `cadres`, mais sans
    /// tableau : appelé à chaque essai d'échelle de chaque découpe quand une fenêtre est gardée.
    private func milieu(de rang: Int, echelle: CGFloat, largeur: CGFloat) -> CGPoint {
        guard let rangees else {
            let cadre = origines[rang]
            return CGPoint(x: (cadre.midX - union.minX) * echelle, y: (cadre.midY - union.minY) * echelle)
        }
        var y: CGFloat = 0
        for rangee in rangees {
            let mesure = mesure(rangee, echelle)
            if let position = rangee.firstIndex(of: rang) {
                var x = (largeur - mesure.width) / 2
                for precedent in rangee[..<position] {
                    x += origines[precedent].width * echelle + espace
                }
                return CGPoint(x: x + origines[rang].width * echelle / 2, y: y + mesure.height / 2)
            }
            y += mesure.height + espace
        }
        return .zero
    }

    /// Les fenêtres d'une app en grappe : en `rangees` rangées (ordre de haut en bas, puis de gauche à
    /// droite), ou, sans nombre, au mieux pour tenir dans `zone`, au plus près de leur place à égalité.
    static func grappe(
        _ fenetres: [Int],
        cadres: [CGRect],
        espace: CGFloat,
        rangees nombre: Int? = nil,
        zone: CGRect = .null
    ) -> BlocEcart {
        let origines = fenetres.map { cadres[$0] }
        let ordre = origines.indices.sorted { (origines[$0].midY, origines[$0].midX, $0) < (
            origines[$1].midY,
            origines[$1].midX,
            $1
        ) }
        let rangees = DecoupesRangees.essais(ordre.count, nombre: nombre).map { coupes in
            coupes.map { rangee in rangee.map { ordre[$0] }.sorted { origines[$0].midX < origines[$1].midX } }
        }
        let candidats = rangees.map { BlocEcart(fenetres: fenetres, origines: origines, rangees: $0, espace: espace) }
        guard nombre == nil, !zone.isNull, candidats.count > 1 else {
            return candidats.first
                ?? BlocEcart(fenetres: fenetres, origines: origines, rangees: [ordre], espace: espace)
        }
        return candidats.max { $0.noteGrappe(zone) < $1.noteGrappe(zone) } ?? candidats[0]
    }

    /// Qualité d'une grappe : la place qu'elle laisse à ses fenêtres dans un cadre de la forme de `zone`, puis
    /// la distance de ses fenêtres à leur place relative.
    private func noteGrappe(_ zone: CGRect) -> CGFloat {
        let taille = taille(1)
        let echelle = min(1, zone.width / max(1, taille.width), zone.height / max(1, taille.height))
        let pose = PoseEcart(centre: voulu, echelle: echelle)
        let ecarts = zip(cadres(pose), origines).map { hypot($0.midX - $1.midX, $0.midY - $1.midY) }
        let moyenne = (ecarts.map { $0 * $0 }.reduce(0, +) / CGFloat(max(1, ecarts.count))).squareRoot()
        return log(echelle) - 0.5 * moyenne / max(1, hypot(zone.width, zone.height))
    }
}

/// Longueur qui dépend de l'échelle : `pente × échelle + constante`.
private struct Affine: Equatable {
    let pente: CGFloat
    let constante: CGFloat
}

/// Place d'un bloc : son centre et l'échelle de ses fenêtres.
struct PoseEcart: Equatable {
    var centre: CGPoint
    var echelle: CGFloat
}
