import AppKit

// MARK: - Aperçus coupés par le bord de l'écran

/// Une rangée reste posée sous sa pastille, quitte à être coupée par le bord de l'écran. Deux gestes font
/// entrer un aperçu coupé : la souris qui passe sur lui, et la languette du bord, qui amène l'aperçu suivant
/// après un petit temps, puis les autres, tant que la souris y reste (ou un par clic, selon le réglage). La
/// souris poussée contre le bord y reste retenue, même si un autre écran le prolonge (`buterSouris`).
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
        guard let sous, let cible = cibleEntiere(sous, rangee: rangee, bornes: bornes) else { return }
        departDecalage = curseur
        journal?("aperçus : aperçu coupé sous la souris, origine \(Int(origineVisee)) → \(Int(cible))")
        viser(cible, cause: .apercuCoupe)
    }

    /// L'aperçu de la rangée sous la souris, sur la place d'arrivée de la rangée.
    private func caseSousLaSouris() -> CGRect? {
        let souris = dependances.ecrans.souris
        // Les cases comptent y vers le bas depuis le haut du panneau.
        let point = CGPoint(x: souris.x - origineVisee, y: panel.corps.maxY - souris.y)
        return rangee?.casesRangee.first { $0.contains(point) }
    }

    /// Écoute des mouvements de la souris, seulement tant qu'une languette est affichée ou la retient.
    func ajusterButee() {
        let languettes = panel.vue.languettes
        let voulue = ouverts != nil && (!languettes.visibles.isEmpty || languettes.retenue != nil)
        guard voulue != buteeActive else { return }
        buteeActive = voulue
        if voulue {
            dependances.mouvementsSouris.demarrer { [weak self] _ in self?.buterSouris() }
        } else {
            dependances.mouvementsSouris.arreter()
        }
    }

    /// La souris, partie du panneau, a dépassé une languette (autre écran, bande d'un Dock masqué) : elle
    /// revient dessus, et le panneau ne se ferme pas. Au-dessus et en dessous du panneau, elle passe.
    func buterSouris() {
        let vue = panel.vue
        let corps = panel.corps
        guard vue.sourisDedans, let ouverts, let fenetre = vue.window,
              let cote = vue.languettes.depassee(par: dependances.ecrans.souris, corps: corps)
        else {
            return
        }
        let arrivee = CGPoint(x: cote == .gauche ? corps.minX + 1 : corps.maxX - 2, y: dependances.ecrans.souris.y)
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

    /// Origine qui fait entrer entier le prochain aperçu coupé ou caché de ce côté.
    private func prochaineCible(_ cote: CoteBord) -> CGFloat? {
        guard let rangee, let bornes = panel.etendue else { return nil }
        let coupees = rangee.casesCoupees(cote, origine: origineVisee, bornes: bornes, marge: margeRangee)
        // Un aperçu qui ne peut pas entrer mieux (trop large) ne bloque pas les suivants.
        return coupees.lazy.compactMap { self.cibleEntiere($0, rangee: rangee, bornes: bornes) }.first
    }

    /// La fin de la rangée de ce côté est à l'écran : plus rien n'y reste à amener.
    func auBout(_ cote: CoteBord) -> Bool {
        guard let rangee, let bornes = panel.etendue else { return true }
        return cote == .gauche ? origineVisee >= bornes.lowerBound - 0.5
            : origineVisee + rangee.panneau.width <= bornes.upperBound + 0.5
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

    /// Origine qui fait entrer `visee` entière ; `nil` si elle y est, ou si elle ne peut pas y être mieux.
    private func cibleEntiere(
        _ visee: CGRect,
        rangee: DispositionApercus,
        bornes: ClosedRange<CGFloat>
    ) -> CGFloat? {
        let cible = rangee.origineEntiere(visee, origine: origineVisee, bornes: bornes, marge: margeRangee)
        return abs(cible - origineVisee) > 0.5 ? cible : nil
    }

    private var margeRangee: CGFloat {
        DispositionApercus.Parametres.standard.marge
    }
}
