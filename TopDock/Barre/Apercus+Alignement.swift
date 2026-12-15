import AppKit

// MARK: - Icônes en face des aperçus

/// Souris sur les miniatures : les logos de la pastille sortent et se posent chacun sur sa miniature
/// (`IconesAligneesPanel`), une copie par fenêtre (une icône réunie se dépile), pour voir d'un coup d'œil
/// quelle miniature est à quelle app ; ils reviennent quand la souris quitte le panneau ou qu'il se ferme.
/// Côte à côte, sur plusieurs rangées ou superposées (groupe, bureau en miniature : sur les fenêtres
/// écartées). Seuls les logos d'un bureau sont posés : celui sous la souris, sur une de ses fenêtres ou sur
/// son fond, depuis sa pastille dans cette barre. Passer sur un autre bureau fait revenir les uns et sortir
/// les autres ; d'un autre écran, ses logos viennent de sa pastille ici et son logo reste mis en valeur sur
/// son écran (`reperer`).
extension Apercus {
    /// Logo de la pastille d'`aligne` qui représente chaque miniature (une icône réunie en représente
    /// plusieurs), `nil` pour celles d'un autre bureau.
    func logosDesMiniatures(_ aligne: LogoSurvole) -> [CGWindowID?] {
        var representant: [CGWindowID: CGWindowID] = [:]
        for logo in aligne.contenu.fenetres where aligne.contenu.placees[logo.id] == nil {
            for fenetre in aligne.contenu.representees(par: logo) {
                representant[fenetre.id] = logo.id
            }
        }
        return elements.map { element in
            let id = element.fenetre.id
            // Sans fenêtre d'ailleurs, le bureau du logo survolé (`aligne` à l'ouverture, avant `ouverts`).
            let loin = ailleurs[id]
            let bureau = loin?.bureau ?? ouverts?.contenu.bureau ?? aligne.contenu.bureau
            return bureau == aligne.contenu.bureau ? representant[id] : nil
        }
    }

    /// L'aperçu ouvert vu depuis la pastille de ce bureau dans cette barre, `nil` s'il n'y en a pas (autre
    /// écran dont la barre ne montre pas les bureaux).
    private func logoDuBureau(_ bureau: UInt64, ouverts: LogoSurvole) -> LogoSurvole? {
        guard bureau != ouverts.contenu.bureau else { return ouverts }
        guard let contenu = contenuBureau?(ouverts.ecran.identifiant, bureau) else { return nil }
        var logo = ouverts
        logo.contenu = contenu
        return logo
    }

    /// Bureau sous la souris : celui de la miniature qu'elle désigne, sinon celui dont elle survole le fond.
    private func bureauSousLaSouris(ouverts: LogoSurvole) -> UInt64? {
        guard let rang = panel.vue.rangVise else { return panel.vue.bureauVise }
        guard let element = elements[safe: rang] else { return nil }
        return ailleurs[element.fenetre.id]?.bureau ?? ouverts.contenu.bureau
    }

    /// Retient le bureau sous la souris ; entre deux bureaux, le dernier reste désigné. Vrai s'il change.
    private func designerBureau() -> Bool {
        // La case du bureau désigné grossit (réglage), même s'il ne change pas : la souris vient d'arriver.
        defer { viserCase() }
        guard let ouverts, let bureau = bureauSousLaSouris(ouverts: ouverts), bureau != bureauDesigne else {
            return false
        }
        bureauDesigne = bureau
        return true
    }

    /// La souris a quitté les aperçus : plus aucun bureau désigné, sa pastille reprend sa teinte.
    func oublierBureauDesigne() {
        guard bureauDesigne != nil else { return }
        bureauDesigne = nil
        bureauSuivi?(nil)
    }

    /// Ce dont les logos doivent sortir : le bureau désigné, ou `nil` s'il n'a pas de pastille ici.
    private func logoVise(ouverts: LogoSurvole, posee: LogoSurvole?) -> LogoSurvole? {
        guard let bureauDesigne else { return posee ?? ouverts }
        return logoDuBureau(bureauDesigne, ouverts: ouverts)
    }

    /// Les logos de ce bureau peuvent se poser sur ses miniatures : montré en miniature, ses fenêtres doivent
    /// s'écarter (sans écart, le bureau est montré tel quel et ses icônes restent dans la barre).
    private func iconesSurMiniatures(de bureau: UInt64) -> Bool {
        superposition.decaler || caseMontree(bureau) == nil
    }

    /// La souris est sur le panneau : les logos du bureau qu'elle désigne (par défaut celui du logo
    /// survolé) se placent en face de leurs miniatures, à la place de ceux d'un autre bureau. Un bureau sans
    /// logo à poser (vide, sans pastille ici) ne garde pas ceux d'un autre : ils reviennent dans la barre.
    func aligner() {
        let designe = designerBureau()
        // À la fin : la pastille recolorée relit les aperçus (`colorer`), logos déjà à leur nouvelle place.
        defer {
            if designe, let bureau = bureauDesigne, let ecran = ouverts?.ecran.identifiant {
                bureauSuivi?(BarresController.PastilleSurvolee(ecran: ecran, bureau: bureau))
            }
        }
        guard alignerIcones, let ouverts else { return }
        let posee = iconesAlignees.alignement == nil ? nil : logosAlignes?.logo
        guard let vise = logoVise(ouverts: ouverts, posee: posee), iconesSurMiniatures(de: vise.contenu.bureau) else {
            desaligner()
            return
        }
        guard vise.contenu.bureau != posee?.contenu.bureau else { return }
        if panel.vue.sourisDedans, faireDeLaPlace?(vise) == true {
            recoller()
            // La rangée reposée a pu les aligner déjà, la souris y étant retrouvée.
            guard iconesAlignees.alignement == nil || logosAlignes?.logo.contenu.bureau != vise.contenu.bureau else {
                return
            }
        }
        guard let disposition = panel.vue.disposition,
              let barre = logosBarre?(vise), let taille = barre.logos.first?.cadre.width
        else {
            desaligner()
            journal?("aperçus : icônes non alignées (pastille sans logo au repos)")
            return
        }
        guard let alignement = alignement(vise, disposition: disposition, tailleLogo: taille) else {
            desaligner()
            journal?("aperçus : icônes non alignées (aucune miniature n'a de logo dans la pastille)")
            return
        }
        let visibles = disposition.bande == nil ? nil : fenetresVisibles(disposition)
        iconesAlignees.loupe = loupeIcones
        iconesAlignees.survolee = panel.vue.rangVise.flatMap { elements[safe: $0]?.fenetre.id }
        poserIcones(alignement, de: vise, apres: posee, barre: barre, visibles: visibles)
    }

    /// Les copies des logos de `vise` partent vers leurs miniatures, à la place de celles de `posee` s'il y en a ; la
    /// souris est relue à leur arrivée.
    private func poserIcones(
        _ alignement: AlignementIcones,
        de vise: LogoSurvole,
        apres posee: LogoSurvole?,
        barre: LogosBarre,
        visibles: Set<CGWindowID>?
    ) {
        if posee != nil, let precedents = logosAlignes {
            // Avant la bascule : sans animation, sa fin arrive aussitôt et lit le bureau posé.
            logosAlignes = (logo: vise, logos: alignement.logos)
            basculerIcones(alignement, depuis: precedents, barre: barre, visibles: visibles)
        } else {
            // Un retour encore en cours est terminé d'abord : ses logos reparaissent avant d'être recachés.
            if let precedents = logosAlignes {
                cacherLogos?(precedents.logo, precedents.logos, false, false)
            }
            iconesAlignees.montrer(
                alignement,
                barre: barre,
                zone: zoneIcones,
                visibles: visibles
            ) { [weak self] bundle in self?.icone(bundle) }
            logosAlignes = (logo: vise, logos: alignement.logos)
        }
        cacherLogos?(vise, alignement.logos, true, false)
        if !iconesAlignees.arrivees.isEmpty {
            panel.vue.relireALArriveeDesIcones()
        }
    }

    /// Où se posent les logos de `vise`. Images des miniatures à l'écran, à leur place d'arrivée : fenêtres
    /// écartées d'un aperçu superposé comprises, et panneau au bout de son déplacement (il peut encore
    /// glisser sous la barre, sa fenêtre est alors en chemin).
    private func alignement(
        _ vise: LogoSurvole,
        disposition: DispositionApercus,
        tailleLogo: CGFloat
    ) -> AlignementIcones? {
        let arrivee = cadrePanneau.map { panel.fenetre(pour: $0) } ?? panel.frame
        let dx = arrivee.minX - panel.frame.minX
        let dy = arrivee.maxY - panel.frame.maxY
        // Où la loupe met chaque fenêtre : les icônes restent sur elles.
        let images = panel.vue.imagesAffichees
        guard images.count == disposition.images.count else { return nil }
        return AlignementIcones.calculer(
            images: images.map { panel.vue.cadreEcran($0).offsetBy(dx: dx, dy: dy) },
            fenetres: elements.map(\.fenetre.id),
            logos: logosDesMiniatures(vise),
            tailleLogo: tailleLogo
        )
    }

    /// Le panneau a bougé sous les logos posés : ils le suivent, chacun vers sa miniature, même en route (en
    /// `duree` si elle est donnée, sinon avec le ressort).
    func recalerIcones(duree: CFTimeInterval? = nil) {
        guard iconesAlignees.alignement != nil, let vise = logosAlignes?.logo, let disposition = panel.vue.disposition,
              let taille = logosBarre?(vise)?.logos.first?.cadre.width,
              let alignement = alignement(vise, disposition: disposition, tailleLogo: taille)
        else {
            return
        }
        iconesAlignees.recaler(alignement, duree: duree)
    }

    /// La loupe a grossi une fenêtre et resserré les autres : les logos posés sur elles les suivent, au même
    /// pas.
    func suivreLoupe(_ duree: CFTimeInterval?) {
        guard panel.vue.sourisDedans else { return }
        recalerIcones(duree: duree ?? 0)
    }

    /// Les fenêtres ont bougé sous les logos posés : un bureau s'écarte alors que ses logos sont déjà là
    /// (la fenêtre visée depuis un logo reste choisie ailleurs que sous la souris, la rangée glisse sous elle),
    /// ou se referme. Ils les suivent. La souris partie, ils reviennent dans la barre : rien à viser.
    func suivreImages() {
        guard panel.vue.sourisDedans else { return }
        recalerIcones()
    }

    /// Les logos ont bougé dans la barre (loupe, glissement) : les copies en route vers eux les visent là.
    func suivreLogos() {
        // Suivis à chaque image par l'horloge du retour : rien à relire ici.
        guard iconesAlignees.enRetour, iconesAlignees.horlogeRetour == nil, let alignes = logosAlignes else { return }
        iconesAlignees.suivreRepos(reposLogos(alignes.logo))
    }

    /// Les logos posés repartent vers leur pastille pendant que ceux d'`alignement` sortent de `barre`.
    private func basculerIcones(
        _ alignement: AlignementIcones,
        depuis precedents: (logo: LogoSurvole, logos: Set<CGWindowID>),
        barre: LogosBarre,
        visibles: Set<CGWindowID>?
    ) {
        iconesAlignees.basculer(
            vers: alignement,
            barre: barre,
            repos: reposLogos(precedents.logo),
            zone: zoneIcones,
            visibles: visibles,
            icone: { [weak self] bundle in self?.icone(bundle) },
            fin: { [weak self] in
                guard let self else { return }
                // Revenus sur ce bureau entre-temps : ses logos reposés restent cachés.
                let reposes = logosAlignes?.logo.contenu.bureau == precedents.logo.contenu.bureau
                    ? logosAlignes?.logos ?? [] : []
                cacherLogos?(precedents.logo, precedents.logos.subtracting(reposes), false, false)
            }
        )
    }

    /// Cadres à l'écran où vont les logos de la pastille de cet aperçu, loupe comprise ; `affiches` : tels qu'ils
    /// sont affichés à l'instant, sinon à l'arrivée de ce qui les déplace.
    private func reposLogos(_ logo: LogoSurvole, affiches: Bool = false) -> [CGWindowID: ArriveeLogo] {
        Dictionary((logosBarre?(logo)?.logos ?? []).map { logo in
            let cadre = (affiches ? logo.affiche : nil) ?? logo.vise ?? logo.cadre
            let arrivee = ArriveeLogo(cadre: cadre, opacite: logo.opacite, plan: logo.image.zPosition)
            return (logo.fenetre, arrivee)
        }) { premier, _ in premier }
    }

    /// Souris sur la miniature `rang` : si sa fenêtre est sur un autre écran, son logo y est mis en valeur
    /// (les logos ne changent pas d'écran). Entre deux miniatures, rien ne change.
    func reperer(_ rang: Int?) {
        guard let rang else { return }
        guard alignerIcones, let ouverts, let element = elements[safe: rang],
              let ecran = ailleurs[element.fenetre.id]?.ecran ?? ouverts.contenu.ecranAutre,
              ecran != ouverts.ecran.identifiant,
              let bureau = ailleurs[element.fenetre.id]?.bureau ?? Optional(ouverts.contenu.bureau),
              let logo = logoFenetre?(ecran, bureau, element.fenetre.id)
        else {
            repere.cacher()
            return
        }
        guard repere.fenetre != element.fenetre.id else { return }
        let agrandissement = max(loupeIcones?.agrandissement ?? 0, RepereLogoPanel.agrandissementMin)
        repere.montrer(logo, fenetre: element.fenetre.id, agrandissement: agrandissement, icone: icone(logo.bundle))
        journal?("aperçus : logo \(logo.fenetre) mis en valeur (\(ecran))")
    }

    /// Toute la bande de l'écran où la rangée glisse : les copies la suivent sans sortir de leur fenêtre.
    private var zoneIcones: CGRect? {
        guard rangee != nil, let etendue = panel.etendue else { return nil }
        let corps = panel.corps
        // Jusqu'au haut de l'écran avec d'autres bureaux : toutes les pastilles sont dans la fenêtre, et
        // une bascule de bureau n'a pas à la déplacer sous les copies en route.
        let haut = ailleurs.isEmpty ? corps.maxY : ouverts?.ecran.cadre.maxY ?? corps.maxY
        return CGRect(
            x: etendue.lowerBound,
            y: corps.minY,
            width: etendue.upperBound - etendue.lowerBound,
            height: haut - corps.minY
        )
    }

    /// Les logos reviennent dans la barre (en glissant avec `anime`), puis y reparaissent.
    func desaligner(anime: Bool = true) {
        // Rangée qui s'allonge (`elargir`) : les logos posés y restent.
        guard origineGardee == nil, let alignes = logosAlignes, iconesAlignees.alignement != nil else { return }
        // Vers les logos tels qu'ils sont affichés, puis sur eux à chaque image jusqu'à la fin du fondu : la loupe
        // de la barre les déplace encore pendant le retour.
        let logo = alignes.logo
        iconesAlignees.logosAffiches = { [weak self] in self?.reposLogos(logo, affiches: true) ?? [:] }
        iconesAlignees.ramener(vers: reposLogos(logo, affiches: true), anime: anime) { [weak self] in
            guard let self else { return }
            // Fin d'un vrai retour : le fond du groupe peut glisser ; sinon ces logos sont recachés aussitôt.
            cacherLogos?(alignes.logo, alignes.logos, false, anime)
            logosAlignes = nil
        }
    }

    /// Le journal de la loupe des fenêtres (`IntentionLoupe`) est celui des aperçus.
    func brancherVisees(_ vue: ApercusVue) {
        vue.visees.journal = { [weak self] texte in self?.journal?(texte) }
        vue.visees.attendre = { [weak self] duree, action in self?.apres(duree, action) ?? Task {} }
    }

    /// Miniature dont la copie d'icône est sous `point` (coordonnées de la vue du panneau), à sa place
    /// affichée ; la dernière posée l'emporte. Survol d'une icône sur un aperçu superposé : sa fenêtre
    /// passe devant les autres, comme au survol de sa miniature. Une copie encore en route depuis sa pastille
    /// ne compte que pour un clic (`memeEnRoute`), geste voulu : en descendant de la barre, elle passe sous la
    /// souris, et sa fenêtre grossissait puis revenait aussitôt.
    func rangSousIcone(_ point: NSPoint, memeEnRoute: Bool = false) -> Int? {
        guard iconesAlignees.alignement != nil, let fenetre = panel.vue.window else { return nil }
        let ecran = fenetre.convertPoint(toScreen: panel.vue.convert(point, to: nil))
        return elements.indices.last { rang in
            let id = elements[rang].fenetre.id
            return iconesAlignees.iconeVisible(id) && (memeEnRoute || !iconesAlignees.enRoute(id))
                && iconesAlignees.cadreIcone(id)?.contains(ecran) == true
        }
    }

    /// La barre de cet écran se cache ou s'en va : le logo qui y était mis en valeur aussi.
    func oublierRepere(sur ecran: String) {
        guard let fenetre = repere.fenetre, ailleurs[fenetre]?.ecran == ecran else { return }
        repere.cacher()
    }

    /// Logos alignés à l'instant (tests et diagnostic) : centre de chacun à l'écran.
    var centresAlignes: [CGWindowID: CGPoint] {
        iconesAlignees.alignement?.centres ?? [:]
    }
}
