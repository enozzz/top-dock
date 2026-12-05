import AppKit

/// Réordonner les icônes en les glissant, comme dans le Dock (ordre « Personnalisé » seulement) : pendant
/// le geste, les voisins de ce qui est pris (un logo, un groupe entier, la sélection) s'écartent pour lui
/// faire place là où il serait posé ; lâché là (sur aucune cible, aucun logo ni groupe armé), l'ordre change
/// aussitôt, à la place vue : ordre des apps pour tous les bureaux et les deux écrans (`DonneesApps.ordre`),
/// fenêtres posées pour cette pastille (`DonneesApps.ordreFenetres`). Un logo groupé pris seul (⌥) ou une
/// sélection dans un groupe se rangent dans ce groupe. Un arrêt de 0,4 s sur un logo groupe toujours, et
/// les cibles (poubelle, dupliquer, cisaille) restent.
struct ReordreGeste: Equatable {
    var ecran: String
    var bureau: UInt64
    /// Logos montrés de la pastille au début du geste.
    var logos: [CGWindowID]
    /// Logos emportés, dans l'ordre de la pastille.
    var bloc: [CGWindowID]
    /// Logo sous la souris.
    var pris: CGWindowID
    /// Places permises pour le bloc (voir `rangsPossibles`).
    var possibles: RangsPossibles
    /// Pastille, dans la barre de l'écran.
    var index: Int
    /// Rang de départ (logos restants à gauche du logo pris) et rang visé, parmi les autres logos (`nil` :
    /// nulle part, au-dessus d'une cible ou hors de son groupe).
    var depart: Int
    var insertion: Int?
    /// Bloc d'un seul tenant au départ. Sinon, même son rang de départ le rassemble : ce rang est un vrai
    /// changement (une sélection épars).
    var contigu = true
    /// Lâché à une nouvelle place : l'ordre à montrer (`poserOrdre`) ; les voisins y sont déjà.
    var garde: [Fenetre]?

    /// Ce rang ne change rien à la pastille.
    func neutre(_ rang: Int) -> Bool {
        contigu && rang == depart
    }

    /// Rangé dans son groupe (les bornes ne couvrent pas toute la pastille).
    var dansSonGroupe: Bool {
        possibles.bornes != 0 ... autres.count
    }

    var autres: [CGWindowID] {
        logos.filter { !bloc.contains($0) }
    }

    /// Où le bloc peut être posé parmi les autres logos.
    struct RangsPossibles: Equatable {
        var bornes: ClosedRange<Int>
        /// Rangs qui couperaient un groupe (ses logos restent côte à côte).
        var interdits: Set<Int> = []
    }

    /// Part de la demi-largeur d'un logo, autour de son centre, où le fantôme le vise pour grouper (comme
    /// les dossiers d'iOS) : rien ne s'y écarte. Sur ses bords et dans les espaces, une place s'ouvre.
    static let zoneGrouper: CGFloat = 0.6

    /// Rangs possibles : à l'intérieur de son groupe pour une partie de groupe prise seule (hors de lui,
    /// elle n'y resterait pas côte à côte) ; sinon partout, sauf entre deux logos d'un même groupe. Pur.
    static func rangsPossibles(
        autres: [CGWindowID],
        bloc: [CGWindowID],
        groupeDe: [CGWindowID: UUID]
    ) -> RangsPossibles {
        if let groupe = bloc.first.flatMap({ groupeDe[$0] }), bloc.allSatisfy({ groupeDe[$0] == groupe }),
           let premier = autres.firstIndex(where: { groupeDe[$0] == groupe }),
           let dernier = autres.lastIndex(where: { groupeDe[$0] == groupe })
        {
            return RangsPossibles(bornes: premier ... dernier + 1)
        }
        let interdits = autres.indices.dropFirst().filter { rang in
            groupeDe[autres[rang]] != nil && groupeDe[autres[rang]] == groupeDe[autres[rang - 1]]
        }
        return RangsPossibles(bornes: 0 ... autres.count, interdits: Set(interdits))
    }

    /// Rang où un bloc de `taille` logos serait posé quand le centre du fantôme est en `x` : `actuelle`
    /// (place déjà ouverte) tant qu'il est sur elle ou au milieu d'un autre logo ; sinon avant ou après le
    /// logo le plus proche, d'après le côté de son centre. Ramené dans les bornes ; sur un rang interdit,
    /// `actuelle`. `centres` : les places au repos, de gauche à droite ; les autres logos y sont rangés
    /// dans l'ordre, sauf aux places ouvertes. Pur.
    static func insertion(
        pour x: CGFloat,
        centres: [CGFloat],
        actuelle: Int,
        demiLogo: CGFloat,
        taille: Int = 1,
        possibles: RangsPossibles? = nil
    ) -> Int {
        guard centres.count > taille, centres.count > 1, centres.indices.contains(actuelle),
              centres.indices.contains(actuelle + taille - 1)
        else {
            return actuelle
        }
        let pas = abs(centres[1] - centres[0])
        let milieu = (centres[actuelle] + centres[actuelle + taille - 1]) / 2
        if abs(x - milieu) <= pas * CGFloat(taille) / 2 {
            return actuelle
        }
        // Les autres logos, par rang parmi eux, et leur place affichée.
        let places = (0 ..< centres.count - taille).map { rang in centres[rang < actuelle ? rang : rang + taille] }
        guard let proche = places.indices.min(by: { abs(places[$0] - x) < abs(places[$1] - x) }) else {
            return actuelle
        }
        if abs(x - places[proche]) <= demiLogo * zoneGrouper {
            return actuelle
        }
        let visee = x < places[proche] ? proche : proche + 1
        guard let possibles else { return visee }
        var bornee = min(max(visee, possibles.bornes.lowerBound), possibles.bornes.upperBound)
        // Rang interdit : au bord du groupe traversé, du côté d'où l'on vient (même résultat vite ou lentement).
        while possibles.interdits.contains(bornee), bornee != actuelle {
            bornee += bornee < actuelle ? 1 : -1
        }
        return bornee
    }

    /// Part d'un pas, autour des places de son groupe, où un logo qui s'y range le reste ; au-delà il n'y
    /// est plus (il vise la sortie ou un autre logo) et revient s'il est lâché.
    static let margeGroupe: CGFloat = 0.6

    /// Le centre `x` du fantôme est-il encore sur les places du groupe où ce bloc se range ? Pur.
    static func surSonGroupe(_ x: CGFloat, centres: [CGFloat], bornes: ClosedRange<Int>, taille: Int) -> Bool {
        guard centres.count > 1, centres.indices.contains(bornes.lowerBound),
              centres.indices.contains(bornes.upperBound + taille - 1)
        else {
            return true
        }
        let marge = abs(centres[1] - centres[0]) * margeGroupe
        return x >= centres[bornes.lowerBound] - marge && x <= centres[bornes.upperBound + taille - 1] + marge
    }
}

extension BarresController {
    /// Logos de la sélection si elle peut se réordonner : tous montrés dans cette pastille.
    func selectionReordonnable(contenu: ContenuPastille) -> [CGWindowID]? {
        guard reglages.ordreLogos == .personnalise, dependances.apps != nil else { return nil }
        let choisies = Set(selection.contenu.fenetres.map(\.id))
        let montrees = contenu.fenetres.map(\.id).filter { choisies.contains($0) }
        return montrees.count == choisies.count ? montrees : nil
    }

    /// Ce que le logo pris emporte dans l'ordre : la sélection, son groupe, ou lui seul.
    private func blocReordre(_ prise: PriseGeste, contenu: ContenuPastille, fenetre: Fenetre) -> [CGWindowID]? {
        if priseDansSelection(prise) {
            return selectionReordonnable(contenu: contenu)
        }
        guard let groupe = groupeEmporte(prise) else { return [fenetre.id] }
        return contenu.fenetres.map(\.id).filter { groupe.contient($0) }
    }

    /// Ce qui est pris peut réordonner sa pastille : ordre personnalisé, au moins un autre logo montré.
    private func debuterReordre(_ prise: PriseGeste) -> ReordreGeste? {
        guard reglages.ordreLogos == .personnalise, dependances.apps != nil,
              case let .logo(ecran, index, bureau, fenetre) = prise, let barre = barres[ecran],
              let contenu = barre.contenus[safe: index], let calques = barre.panel.vue.calques(du: bureau),
              let bloc = blocReordre(prise, contenu: contenu, fenetre: fenetre), !gardeSaPlace(bloc, contenu: contenu)
        else {
            return nil
        }
        let logos = calques.montrees.map(\.fenetre.id)
        let autres = logos.filter { !bloc.contains($0) }
        guard !autres.isEmpty, autres.count + bloc.count == logos.count, bloc.contains(fenetre.id),
              let place = logos.firstIndex(of: fenetre.id),
              let debut = logos.firstIndex(where: bloc.contains), let fin = logos.lastIndex(where: bloc.contains)
        else {
            return nil
        }
        return ReordreGeste(
            ecran: ecran,
            bureau: bureau,
            logos: logos,
            bloc: bloc,
            pris: fenetre.id,
            possibles: ReordreGeste.rangsPossibles(autres: autres, bloc: bloc, groupeDe: groupesMontres(contenu)),
            index: index,
            depart: logos[..<place].count { !bloc.contains($0) },
            contigu: fin - debut + 1 == bloc.count
        )
    }

    /// Une app gardée à sa place (« Garder leur place même ouvertes ») y retournerait aussitôt.
    private func gardeSaPlace(_ bloc: [CGWindowID], contenu: ContenuPastille) -> Bool {
        guard reglages.gardeesRestent != .jamais else { return false }
        let gardees = Set(contenu.placees.values.map(\.bundle))
        return contenu.fenetres.contains { bloc.contains($0.id) && gardees.contains($0.bundle) }
    }

    /// Groupe de chaque logo tel que la pastille le montre.
    private func groupesMontres(_ contenu: ContenuPastille) -> [CGWindowID: UUID] {
        var groupeDe = etatGroupes.groupeDe.filter { !contenu.horsGroupes.contains($0.key) }
        for (id, icone) in contenu.placees {
            if case let .groupe(groupe) = icone.lieu {
                groupeDe[id] = groupe
            }
        }
        return groupeDe
    }

    /// Centre au repos de chaque place (coordonnées du haut), relu à chaque fois : les cibles qui s'ouvrent
    /// décalent les logos ; l'écart du réordonnancement, lui, ne touche pas ces cadres.
    private func centres(_ etat: ReordreGeste) -> [CGFloat]? {
        guard let barre = barres[etat.ecran] else { return nil }
        let origine = origineHaut(barre)
        let centres = etat.logos.compactMap { barre.panel.vue.cadreReposLogo($0, bureau: etat.bureau)?.midX }
        return centres.count == etat.logos.count ? centres.map { $0 + origine.x } : nil
    }

    /// À chaque glissement : le rang visé, et les voisins qui s'écartent (au-dessus d'une cible, rien).
    func suivreReordre(_ prise: PriseGeste, centre: CGPoint, cible: CibleDepot) {
        if reordre == nil, reordreTente != geste.generation, geste.geometrie != nil {
            reordreTente = geste.generation
            reordre = debuterReordre(prise)
        }
        guard var etat = reordre, let centres = centres(etat) else { return }
        let horsGroupe = etat.dansSonGroupe && !ReordreGeste.surSonGroupe(
            centre.x,
            centres: centres,
            bornes: etat.possibles.bornes,
            taille: etat.bloc.count
        )
        let rang: Int? = if case .cible = cible {
            nil
        } else if case .bureau = cible {
            // Parti vers un autre bureau : les voisins reprennent leur place.
            nil
        } else if horsGroupe {
            nil
        } else {
            ReordreGeste.insertion(
                pour: centre.x,
                centres: centres,
                actuelle: etat.insertion ?? etat.depart,
                demiLogo: demiLogoVise(etat),
                taille: etat.bloc.count,
                possibles: etat.possibles
            )
        }
        guard rang != etat.insertion else { return }
        etat.insertion = rang
        reordre = etat
        let place = rang.flatMap { etat.neutre($0) ? nil : $0 }
        let calques = barres[etat.ecran]?.panel.vue.calques(du: etat.bureau)
        calques?.decalerPourInsertion(etat.bloc, rang: place, anime: !animationsReduites)
        // Les logos visés pour grouper sont ceux que l'on voit à leur nouvelle place.
        actualiserGeometrieGeste(ecran: etat.ecran)
    }

    /// Demi-largeur du logo où le fantôme vise pour grouper (ou entrer dans un groupe, pour une sélection) ;
    /// aucune pour ce qui se range dans son groupe : chaque point d'un logo y ouvre une place.
    private func demiLogoVise(_ etat: ReordreGeste) -> CGFloat {
        guard !etat.dansSonGroupe else { return 0 }
        return parametresMiseEnPage(de: etat.ecran).tailleLogo / 2
    }

    /// Au relâchement sur aucune cible : le nouvel ordre est gardé (vrai) si ce qui est pris a changé de
    /// place. La pastille le montre aussitôt (`defaireGeste`), même sous un survol, sans attendre l'index.
    func reordonnerAuRelachement(_ prise: PriseGeste, cible: CibleDepot) -> Bool {
        guard cible == .aucune, let etat = reordre, let rang = etat.insertion, !etat.neutre(rang),
              case let .logo(ecran, index, _, _) = prise, let apps = dependances.apps,
              let contenu = barres[ecran]?.contenus[safe: index], contenu.bureau == etat.bureau,
              rang <= etat.autres.count
        else {
            return false
        }
        let ids = Array(etat.autres[..<rang] + etat.bloc + etat.autres[rang...])
        let parId = Dictionary(contenu.fenetres.map { ($0.id, $0) }) { premier, _ in premier }
        let nouveaux = ids.compactMap { parId[$0] } + contenu.fenetres.filter { !ids.contains($0.id) }
        let depliees = nouveaux.flatMap(contenu.representees(par:))
        apps.rangerFenetres(depliees.map(\.id))
        reordre?.garde = nouveaux
        apps.ranger(OrdreApps.fusionner(local: depliees.map(\.bundle), dans: apps.ordre))
        geste.annoncer(String(localized: "Placé en position \(rang + 1)", comment: "VoiceOver: icon reordered"))
        return true
    }

    /// Fin du geste : les voisins reprennent leur place, sauf si un nouvel ordre est gardé (ils y sont
    /// déjà) : rendu alors, à poser une fois les cibles fermées (`poserOrdre`).
    func finirReordre() -> ReordreGeste? {
        guard let etat = reordre else { return nil }
        reordre = nil
        if etat.garde != nil {
            return etat
        }
        barres[etat.ecran]?.panel.vue.calques(du: etat.bureau)?
            .decalerPourInsertion(etat.bloc, rang: nil, anime: !animationsReduites)
        return nil
    }

    /// Nouvel ordre montré tout de suite, même sous un survol (où la disposition reste figée) : le fantôme
    /// rejoint la nouvelle place de son logo. Sans ancrage : aucun logo n'a à rester sous la souris, et la
    /// barre ne doit pas bouger.
    func poserOrdre(_ etat: ReordreGeste) {
        guard let fenetres = etat.garde, barres[etat.ecran]?.contenus.indices.contains(etat.index) == true,
              barres[etat.ecran]?.contenus[etat.index].bureau == etat.bureau,
              let disposition = barres[etat.ecran]?.disposition
        else {
            return
        }
        barres[etat.ecran]?.contenus[etat.index].fenetres = fenetres
        appliquerExtension(disposition, identifiant: etat.ecran, ancrer: false)
    }

    /// Ligne de `--diagnostic` pendant un geste : `Ordre (geste) : logo <id> du rang <a> vers le rang <b>`.
    func ligneReordre() -> String? {
        guard let etat = reordre else { return nil }
        let vers = etat.insertion.map { "vers le rang \($0)" } ?? "au-dessus d'une cible"
        let autres = etat.bloc.count > 1 ? " (et \(etat.bloc.count - 1) autres)" : ""
        return "Ordre (geste) : logo \(etat.pris)\(autres) du rang \(etat.depart) \(vers)"
    }
}
