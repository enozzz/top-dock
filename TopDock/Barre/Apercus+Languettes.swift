import AppKit

// MARK: - Aperçus coupés par le bord de l'écran

/// Une rangée reste posée sous sa pastille, quitte à être coupée par le bord de l'écran. Deux gestes font
/// entrer un aperçu coupé : la souris qui passe sur lui, et la languette du bord, qui amène l'aperçu suivant
/// après un petit temps, puis les autres, tant que la souris y reste (ou un par clic, selon le réglage). La
/// souris poussée contre le bord y reste retenue, même si un autre écran le prolonge (réglage, `poserMur`).
extension Apercus {
    /// Mouvement de la souris à ignorer après un décalage, pour que l'aperçu voisin qui arrive sous elle
    /// ne se décale pas à son tour, sans geste de plus.
    static let seuilDecalage: CGFloat = 12

    /// La souris a bougé sur le panneau : un aperçu coupé sous elle glisse pour entrer entier.
    func revelerSousLaSouris() {
        guard let rangee, let bornes = panel.etendue, panel.vue.languettes.survolee == nil else { return }
        let curseur = dependances.ecrans.souris.x
        if let depart = departDecalage {
            guard abs(curseur - depart) >= Self.seuilDecalage else { return }
            departDecalage = nil
        }
        // Seulement à l'arrivée sur un aperçu : un défilement qui en coupe un sous la souris reste acquis.
        let sous = caseSousLaSouris()
        guard sous != caseSurvolee else { return }
        caseSurvolee = sous
        guard let sous else { return }
        // La case sous la souris devient celle que la loupe des bureaux grossit : elle doit entrer grossie.
        let grossie = rangee.groupesInclus.first { $0.superpose && $0.cadre == sous }?.bureau ?? caseVisee
        guard let cible = cibleEntiere(sous, grossissant: grossie, rangee: rangee, bornes: bornes) else { return }
        departDecalage = curseur
        journal?("aperçus : aperçu coupé sous la souris, origine \(Int(origineVisee)) → \(Int(cible))")
        viser(cible, cause: .apercuCoupe)
    }

    /// L'aperçu de la rangée sous la souris, sur la place d'arrivée de la rangée, cases grossies comme elles sont
    /// montrées ; rendu tel qu'il est sans loupe, qui ne change pas pendant que le grossissement passe.
    private func caseSousLaSouris() -> CGRect? {
        guard let rangee else { return nil }
        let souris = dependances.ecrans.souris
        let montree = casesGrossies.appliquer(rangee)
        // Les cases comptent y vers le bas depuis le haut du panneau.
        let point = CGPoint(x: souris.x - origineVisee - montree.decalage, y: panel.corps.maxY - souris.y)
        let index = montree.rangee.casesRangee.firstIndex { $0.contains(point) }
        return index.flatMap { rangee.casesRangee[safe: $0] }
    }

    /// Écoute des mouvements de la souris et mur au bord, seulement tant qu'une languette est affichée ou la retient,
    /// et que le réglage pose un mur.
    func ajusterButee() {
        let languettes = panel.vue.languettes
        let voulue = forceMur > 0 && ouverts != nil && (!languettes.visibles.isEmpty || languettes.retenue != nil)
        if voulue != buteeActive {
            buteeActive = voulue
            if voulue {
                dependances.mouvementsSouris.demarrer { [weak self] _ in self?.buterSouris() }
            } else {
                dependances.mouvementsSouris.arreter()
            }
        }
        poserMur()
    }

    /// Le mur suit les languettes et le panneau, qui peut glisser : posé dans le flux des événements, il arrête la
    /// souris avant qu'elle passe sur un autre écran.
    /// `depuis` : où la souris va être ramenée (coordonnées d'AppKit) ; là où elle est, sinon.
    func poserMur(depuis depart: CGPoint? = nil) {
        let mur = buteeActive ? murVoulu() : nil
        guard mur != murPose else { return }
        let avant = murPose
        murPose = mur
        let bilan = dependances.murSouris?.bilan ?? BilanMur()
        if let mur, mur.cotes != avant?.cotes {
            if avant == nil {
                bilanAvantMur = bilan
            }
            journal?("aperçus : mur posé à \(mur.cotes)")
        } else if mur == nil, avant != nil {
            journal?("aperçus : mur retiré, \(bilan.texte(depuis: bilanAvantMur))")
        }
        let souris = depart ?? dependances.ecrans.souris
        let haut = ouverts.map { Self.hautPrincipal($0.ecran) } ?? 0
        let tenu = dependances.murSouris?.poser(mur, souris: CGPoint(x: souris.x, y: haut - souris.y)) ?? false
        if mur != nil, avant == nil, !tenu, dependances.murSouris != nil {
            journal?("aperçus : mur refusé par macOS, souris ramenée après coup")
        }
        murTenu = tenu
    }

    /// Mur des côtés qui retiennent la souris, en coordonnées du haut ; `nil` s'il n'y en a aucun. Languette
    /// disparue au dernier aperçu, la souris encore dans sa zone : le mur faiblit.
    private func murVoulu() -> MurSouris? {
        guard let ouverts else { return nil }
        let corps = panel.corps
        let languettes = panel.vue.languettes
        let cotes = languettes.cotesRetenus(corps: corps)
        guard !cotes.isEmpty else { return nil }
        func seuil(_ cote: CoteBord, _ vue: VueLanguette) -> CGFloat? {
            cotes.contains(cote) ? MurSouris.seuil(force: forceMur, fin: !vue.montree) : nil
        }
        let haut = Self.hautPrincipal(ouverts.ecran)
        return MurSouris(
            corps: CGRect(x: corps.minX, y: haut - corps.maxY, width: corps.width, height: corps.height),
            gauche: seuil(.gauche, languettes.gauche),
            droite: seuil(.droite, languettes.droite)
        )
    }

    /// La souris vue au-delà d'une languette va y être ramenée : par le mur, contre lequel elle pousse, ou d'ici s'il
    /// n'est pas dans le flux des événements (refusé ou perdu par macOS). Sinon, il l'a laissée passer, en force :
    /// elle a quitté les aperçus.
    var rameneeApresCoup: Bool {
        !murTenu || dependances.murSouris?.tient == false || dependances.murSouris?.pousse == true
    }

    /// La souris pousse contre le mur : lue au-delà, entre son mouvement et le retour de son curseur, elle est
    /// toujours sur les aperçus.
    func retenueParLeMur(_ point: CGPoint) -> Bool {
        guard murTenu, dependances.murSouris?.pousse == true else { return false }
        return panel.vue.languettes.depassee(par: point, corps: panel.corps) != nil
    }

    /// La souris, partie du panneau, a dépassé une languette (autre écran, bande d'un Dock masqué) : elle
    /// revient dessus, et le panneau ne se ferme pas. Au-dessus et en dessous du panneau, elle passe. Le mur posé
    /// dans le flux des événements l'arrête avant, ou la laisse passer en force : ramenée ici, après coup, seulement
    /// si macOS refuse son tap ou l'a perdu (il est alors redemandé ; rien ne passe en force entre-temps).
    func buterSouris() {
        poserMur()
        let vue = panel.vue
        // Sous la frise, hors des encoches, la souris est déjà sortie.
        let corps = vue.cadreEcran(vue.cadreFrise)
        guard vue.sourisDedans, let ouverts, let fenetre = vue.window,
              let cote = vue.languettes.depassee(par: dependances.ecrans.souris, corps: corps)
        else {
            return
        }
        let arrivee = CGPoint(x: cote == .gauche ? corps.minX + 1 : corps.maxX - 2, y: dependances.ecrans.souris.y)
        if murTenu {
            // Vue au-delà entre son passage et son retour par le tap : rien à faire, sauf s'il a été perdu.
            guard dependances.murSouris?.tient == false else { return }
            journal?("aperçus : mur perdu, tap redemandé")
            murTenu = dependances.murSouris?.poser(nil, souris: .zero) ?? false
            murPose = nil
            // Posé d'où elle revient : d'au-delà, elle n'en partirait pas, et la poussée en cours passerait.
            poserMur(depuis: arrivee)
        }
        dependances.remettreSouris(CGPoint(x: arrivee.x, y: Self.hautPrincipal(ouverts.ecran) - arrivee.y))
        vue.suivre(point: vue.convert(fenetre.convertPoint(fromScreen: arrivee), from: nil))
    }

    /// Défilement : l'aperçu qui arrive ainsi sous la souris n'a pas à se décaler.
    func retenirCaseSousLaSouris() {
        caseSurvolee = caseSousLaSouris()
    }

    /// Panneau fermé ou remplacé : plus de languette en attente, plus d'aperçu retenu.
    func oublierLanguette() {
        panel.vue.languettes.survoler(nil)
        tacheLanguette?.cancel()
        tacheLanguette = nil
        departDecalage = nil
        caseSurvolee = nil
    }

    /// La souris arrive sur une languette, ou la quitte : avec le réglage « au survol », l'aperçu suivant
    /// vient après `delais.languette`.
    func survolerLanguette(_ cote: CoteBord?) {
        tacheLanguette?.cancel()
        tacheLanguette = nil
        guard let cote, languette == .survol else { return }
        armerLanguette(cote, apres: delais.languette)
    }

    private func armerLanguette(_ cote: CoteBord, apres delai: Duration) {
        tacheLanguette?.cancel()
        tacheLanguette = apres(delai) { [weak self] in
            guard let self else { return }
            tacheLanguette = nil
            guard panel.vue.languettes.survolee == cote, montrerSuivant(cote) else { return }
            armerLanguette(cote, apres: delais.repetitionLanguette)
        }
    }

    /// Fait entrer entier le prochain aperçu coupé ou caché de ce côté, au besoin après avoir fait entrer dans la
    /// barre les pastilles qui attendent ; faux s'il n'y en a plus.
    @discardableResult
    func montrerSuivant(_ cote: CoteBord) -> Bool {
        let entres = prochaineCible(cote) == nil && faireEntrerApercus(cote)
        guard let cible = prochaineCible(cote) else { return entres }
        journal?("aperçus : languette \(cote.rawValue), origine \(Int(origineVisee)) → \(Int(cible))")
        viser(cible, cause: .languette)
        changement?()
        return true
    }

    /// Origine qui fait entrer entier le prochain aperçu coupé ou caché de ce côté, la case grossie gardée.
    private func prochaineCible(_ cote: CoteBord) -> CGFloat? {
        guard let rangee, let bornes = panel.etendue else { return nil }
        let montree = rangeeGrossie(rangee, vers: caseVisee)
        let coupees = montree.rangee.casesCoupees(
            cote,
            origine: origineVisee + montree.decalage,
            bornes: bornes,
            marge: margeRangee
        )
        let cases = montree.rangee.casesRangee
        // Un aperçu qui ne peut pas entrer mieux (trop large) ne bloque pas les suivants.
        return coupees.lazy.compactMap { coupee in
            cases.firstIndex(of: coupee).flatMap { rangee.casesRangee[safe: $0] }.flatMap {
                self.cibleEntiere($0, grossissant: self.caseVisee, rangee: rangee, bornes: bornes)
            }
        }.first
    }

    /// La fin de la rangée de ce côté est à l'écran : plus rien n'y reste à amener.
    func auBout(_ cote: CoteBord) -> Bool {
        guard let rangee, let bornes = panel.etendue else { return true }
        let montree = rangeeGrossie(rangee, vers: caseVisee)
        let origine = origineVisee + montree.decalage
        return cote == .gauche ? origine >= bornes.lowerBound - 0.5
            : origine + montree.rangee.panneau.width <= bornes.upperBound + 0.5
    }

    /// Des aperçus attendent de ce côté : leurs pastilles entrent dans la barre, et ils arrivent dans la rangée.
    @discardableResult
    func faireEntrerApercus(_ cote: CoteBord) -> Bool {
        guard panel.vue.languettes.attente.contains(cote), faireEntrer?() == true else { return false }
        journal?("aperçus : pastilles entrées dans la barre, côté \(cote.rawValue)")
        return true
    }

    /// Mêmes aperçus, plus ceux des pastilles entrées dans la barre : ceux déjà là ne bougent pas à l'écran, et la
    /// souris reste où elle était (sur la rangée, sa languette, sa miniature).
    func elargir(_ logo: LogoSurvole) {
        let avant = rangee
        let fenetres = elements.map(\.fenetre.id)
        let origine = origineVisee
        origineGardee = { neuve, neuves in
            guard let avant else { return nil }
            return fenetres.enumerated().lazy.compactMap { rang, id -> CGFloat? in
                guard let ancienne = avant.cellules[safe: rang],
                      let nouvelle = neuves.firstIndex(where: { $0.id == id }).flatMap({ neuve.cellules[safe: $0] })
                else {
                    return nil
                }
                return origine + ancienne.minX - nouvelle.minX
            }.first
        }
        ouvrir(logo)
        origineGardee = nil
        panel.vue.reprendreSouris()
        retenirCaseSousLaSouris()
        // Les logos posés sont restés (`desaligner`) : ils suivent, et la barre redessinée les garde cachés.
        recalerIcones()
        if let alignes = logosAlignes {
            cacherLogos?(alignes.logo, alignes.logos, true, false)
        }
    }

    /// Avant de rouvrir les aperçus : ce qui attend, et le bord de l'écran que les languettes connaissent.
    func preparerLanguettes(_ logo: LogoSurvole) {
        panel.vue.languettes.attente = cotesAttente?(logo) ?? []
        panel.vue.languettes.bornes = panel.etendue
    }

    /// Origine qui fait entrer `visee` (un aperçu de `rangee`, sans loupe) entière, à la taille que la loupe des
    /// bureaux lui donne une fois arrivée sur la case de `bureau` ; `nil` si elle y est, ou si elle ne peut pas y
    /// être mieux.
    private func cibleEntiere(
        _ visee: CGRect,
        grossissant bureau: UInt64?,
        rangee: DispositionApercus,
        bornes: ClosedRange<CGFloat>
    ) -> CGFloat? {
        let montree = rangeeGrossie(rangee, vers: bureau)
        guard let index = rangee.casesRangee.firstIndex(of: visee),
              let grossie = montree.rangee.casesRangee[safe: index]
        else {
            return nil
        }
        let origine = origineVisee + montree.decalage
        let cible = montree.rangee.origineEntiere(grossie, origine: origine, bornes: bornes, marge: margeRangee)
            - montree.decalage
        return abs(cible - origineVisee) > 0.5 ? cible : nil
    }

    /// La rangée comme la loupe des bureaux la pose une fois arrivée sur la case de `bureau` (seule grossie), et le
    /// décalage de son bord gauche ; sans loupe, elle-même.
    func rangeeGrossie(_ rangee: DispositionApercus, vers bureau: UInt64?) -> LoupeCases.Rangee {
        guard let loupeCases else { return LoupeCases.Rangee(rangee: rangee, decalage: 0) }
        return LoupeCases.aucune.avancee(vers: bureau, facteur: loupeCases, fraction: 1).appliquer(rangee)
    }

    private var margeRangee: CGFloat {
        DispositionApercus.Parametres.standard.marge
    }
}
