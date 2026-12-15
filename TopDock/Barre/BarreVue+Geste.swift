import AppKit

// MARK: - Glisser-déposer dans la barre

/// Ce que le glisser-déposer demande à la vue : copie du logo pour le fantôme, cadres, le logo pris caché
/// à sa place pendant le geste, et les cibles de sa pastille (`CiblesGeste`).
extension BarreVue {
    /// Calque des pastilles (repère de la vue, y vers le bas).
    private var coucheContenu: CALayer? {
        ordre.lazy.compactMap { self.calques(du: $0)?.fond.superlayer?.superlayer }.first
    }

    /// Cadre d'une pastille dans la vue.
    func cadrePastille(bureau: UInt64) -> CGRect? {
        guard let calques = calques(du: bureau), let couche = coucheContenu else { return nil }
        return couche.convert(calques.fond.bounds, from: calques.fond)
    }

    /// Bas de la pastille de ce bureau dans la vue, telle qu'elle s'affiche (descendue par la loupe comprise).
    func basPastille(bureau: UInt64) -> CGFloat? {
        guard let calques = calques(du: bureau), let couche = coucheContenu else { return nil }
        return couche.convert(calques.cadreForme, from: calques.fond).maxY
    }

    /// Cadre d'un logo dans la vue.
    func cadreLogo(_ id: CGWindowID, bureau: UInt64) -> CGRect? {
        guard let calques = calques(du: bureau), let logo = calques.logos[id], let couche = coucheContenu else {
            return nil
        }
        return couche.convert(logo.bounds, from: logo)
    }

    /// Cadre d'un logo dans la vue tel qu'il est affiché à l'instant : ressort de la loupe en cours compris, et
    /// glissements de sa pastille ou de la rangée (redisposition animée), chaque calque au-dessus de lui compté à
    /// sa place affichée.
    func cadreAfficheLogo(_ id: CGWindowID, bureau: UInt64) -> CGRect? {
        guard let calques = calques(du: bureau), let logo = calques.logos[id], let couche = coucheContenu else {
            return nil
        }
        var cadre = Self.cadreAffiche(logo)
        var parent = logo.superlayer
        while let calque = parent, calque !== couche {
            let affiche = calque.presentation() ?? calque
            guard let dessus = affiche.superlayer else { break }
            cadre = affiche.convert(cadre, to: dessus)
            parent = calque.superlayer
        }
        assert(parent === couche, "le calque des pastilles contient leurs logos")
        return cadre
    }

    /// Cadre au repos d'un logo dans la vue (sans la loupe) : sous une souris posée en son centre, c'est
    /// lui que la loupe garde sous elle, le plus grand.
    func cadreReposLogo(_ id: CGWindowID, bureau: UInt64) -> CGRect? {
        guard let calques = calques(du: bureau), let couche = coucheContenu,
              let (_, cadre) = calques.montrees.first(where: { $0.fenetre.id == id })
        else {
            return nil
        }
        return couche.convert(cadre, from: calques.fond)
    }

    /// Copie d'un logo pour le fantôme, un peu plus grande (il est « soulevé »).
    func copieLogo(_ id: CGWindowID, bureau: UInt64) -> CALayer? {
        guard let logo = calques(du: bureau)?.logos[id] else { return nil }
        let taille = logo.bounds.width * 1.25
        let copie = Self.copieImage(logo, cadre: CGRect(x: 0, y: 0, width: taille, height: taille))
        copie.anchorPoint = .zero
        return copie
    }

    /// Cibles demandées pour la pastille de ce bureau, posées avec sa disposition.
    func demande(pour bureau: UInt64) -> DemandeCibles? {
        demandeCibles?.bureau == bureau ? demandeCibles : nil
    }

    /// Copie de plusieurs logos d'une pastille (un groupe emporté), côte à côte dans leur ordre, un peu
    /// plus grands, pour un seul fantôme.
    func copieLogos(_ ids: [CGWindowID], bureau: UInt64) -> CALayer? {
        guard let calques = calques(du: bureau) else { return nil }
        let logos = ids.compactMap { calques.logos[$0] }
        guard let premier = logos.first else { return nil }
        let taille = premier.bounds.width * 1.25
        let pas = taille + 2
        let copie = CALayer()
        copie.bounds = CGRect(x: 0, y: 0, width: taille + CGFloat(logos.count - 1) * pas, height: taille)
        copie.anchorPoint = .zero
        copie.actions = Self.sansAnimation
        for (rang, logo) in logos.enumerated() {
            let cadre = CGRect(x: CGFloat(rang) * pas, y: 0, width: taille, height: taille)
            copie.addSublayer(Self.copieImage(logo, cadre: cadre))
        }
        return copie
    }

    /// Cache (ou remontre) un logo, le temps qu'on le glisse : le fond de son groupe n'englobe plus que
    /// ses logos montrés (caché avec le dernier) ; rien ne reste sous la place vide.
    func cacherLogo(_ id: CGWindowID, bureau: UInt64, _ cache: Bool, anime: Bool = false) {
        changerCalques(anime: anime) {
            guard let calques = calques(du: bureau) else { return }
            calques.logos[id]?.isHidden = cache
            calques.ajusterReperes()
        }
    }

    /// Logo caché (tests).
    func logoCache(_ id: CGWindowID, bureau: UInt64) -> Bool {
        calques(du: bureau)?.logos[id]?.isHidden == true
    }

    /// Cadre d'une cible affichée dans la pastille d'un bureau, dans la vue.
    func cadreCible(_ genre: GenreCible, bureau: UInt64) -> CGRect? {
        guard let calques = calques(du: bureau), let cadre = calques.cibles?.cadre(genre),
              let couche = coucheContenu
        else {
            return nil
        }
        return couche.convert(cadre, from: calques.fond)
    }

    /// Allume la cible survolée de la pastille d'un bureau (ou aucune).
    func allumerCible(_ genre: GenreCible?, bureau: UInt64) {
        calques(du: bureau)?.cibles?.allumer(genre)
    }

    /// Anneau de chargement de la cible `genre` (ou plus d'anneau), plein à l'instant `fin` (dans
    /// `duree` secondes), voir `CiblesPastille.charger`.
    func chargerCible(_ genre: GenreCible?, bureau: UInt64, fin: Date, duree: TimeInterval) {
        calques(du: bureau)?.cibles?.charger(genre, fin: fin, duree: duree)
    }

    /// Cible dont l'anneau se remplit ou est plein (tests et diagnostic).
    func cibleChargee(bureau: UInt64) -> GenreCible? {
        calques(du: bureau)?.cibles?.chargee
    }

    /// Animations de l'anneau lancées dans la pastille `bureau` (tests).
    func animationsAnneau(bureau: UInt64) -> Int {
        calques(du: bureau)?.cibles?.animationsAnneau ?? 0
    }

    /// Halo sous le logo visé pour grouper (ou plus de halo).
    func mettreEnEvidence(logo id: CGWindowID?, bureau: UInt64) {
        guard let calques = calques(du: bureau) else { return }
        let logo = id.flatMap { id in calques.logos[id].map { (id: id, cadre: $0.frame) } }
        if logo == nil, calques.cibles == nil {
            return
        }
        let cibles = calques.cibles ?? {
            let nouvelles = CiblesPastille(ressorts: calques.ressorts, pastille: calques.fond, echelle: calques.echelle)
            nouvelles.couleur = calques.couleurCibles
            nouvelles.contraste = calques.contrasteCibles
            calques.cibles = nouvelles
            return nouvelles
        }()
        cibles.mettreEnEvidence(logo)
    }

    /// Fonds communs des groupes de la pastille d'un bureau, dans la vue, de gauche à droite : chacun
    /// vise son groupe pendant un glisser-déposer.
    func zonesGroupes(bureau: UInt64) -> [(groupe: UUID, cadre: CGRect)] {
        guard let calques = calques(du: bureau), let couche = coucheContenu else { return [] }
        return calques.zonesFonds.map { ($0.groupe, couche.convert($0.cadre, from: calques.fond)) }
    }

    /// Éclaire le fond commun du groupe visé dans la pastille d'un bureau (ou plus aucun).
    func eclairerGroupe(_ groupe: UUID?, bureau: UInt64) {
        calques(du: bureau)?.eclairerGroupe(groupe)
    }

    /// Fin d'un geste : plus aucun groupe éclairé ni halo, dans toutes les pastilles (rien n'est touché
    /// là où rien n'est allumé).
    func eteindreReperesGeste() {
        for bureau in ordre {
            guard let calques = calques(du: bureau) else { continue }
            calques.eclairerGroupe(nil)
            calques.cibles?.mettreEnEvidence(nil)
        }
    }

    /// Groupe éclairé dans la pastille d'un bureau (tests).
    func groupeEclaire(bureau: UInt64) -> UUID? {
        calques(du: bureau)?.groupeEclaire
    }

    /// Cibles affichées, cible allumée et logo en évidence dans la pastille d'un bureau (tests).
    func ciblesMontrees(bureau: UInt64) -> [GenreCible] {
        calques(du: bureau)?.cibles?.montrees ?? []
    }

    func cibleAllumee(bureau: UInt64) -> GenreCible? {
        calques(du: bureau)?.cibles?.allumee
    }

    func logoEnEvidence(bureau: UInt64) -> CGWindowID? {
        calques(du: bureau)?.cibles?.logoEnEvidence
    }

    private static let sansAnimation: [String: CAAction] = [
        "position": NSNull(), "bounds": NSNull(), "opacity": NSNull(), "transform": NSNull(),
    ]

    private static func copieImage(_ logo: CALayer, cadre: CGRect) -> CALayer {
        let copie = CALayer()
        copie.frame = cadre
        copie.contents = logo.contents
        copie.preparerCommeLogo()
        copie.contentsScale = logo.contentsScale
        copie.actions = sansAnimation
        return copie
    }
}
