import AppKit

// MARK: - Défilement de la bande

/// La rangée des miniatures côte à côte glisse sous la barre : elle suit le curseur (`SuiviRangee`) quand la
/// souris est sur la barre, et la molette ou le trackpad (inertie comprise, macOS envoie la suite du geste)
/// quand elle est sur le panneau, jusqu'à sa première ou sa dernière miniature sous le curseur. Les captures
/// de celles qui entrent dans le cadre sont demandées à leur arrivée, et les icônes posées suivent. Rien ne
/// tourne au repos : l'horloge du suivi s'arrête dès que la rangée est arrivée.
extension Apercus {
    /// Étendue de l'écran où la rangée peut se poser : jusqu'au bord même, où la souris bute et trouve la
    /// languette.
    func bornesRangee(_ ecran: Ecran) -> ClosedRange<CGFloat> {
        let visible = dependances.cadreVisible(ecran)
        return visible.minX ... max(visible.minX + 1, visible.maxX)
    }

    /// Suivi du curseur : chaque logo de la pastille et ses miniatures, les groupes en un cadre en un bloc.
    func suivi(_ logo: LogoSurvole, rangee: DispositionApercus) -> SuiviRangee? {
        // Des bureaux côte à côte : chacun s'étale sous sa pastille.
        let bureaux = casesDesPastilles(logo, rangee: rangee)
        let rangsCases = Set(bureaux.flatMap(\.rangs))
        let logosMiniatures = logosDesMiniatures(logo)
        let logos = (logosBarre?(logo)?.logos ?? []).map { aligne in
            (
                centre: aligne.cadre.midX,
                rangs: logosMiniatures.indices
                    .filter { logosMiniatures[$0] == aligne.fenetre && !rangsCases.contains($0) }
            )
        }
        guard !bureaux.isEmpty || logosBarre?(logo) != nil else { return nil }
        let blocs = rangee.groupesInclus.filter { $0.superpose && $0.bureau == nil }
            .map { (rangs: Set($0.rangs), centre: $0.cadre.midX) }
        return SuiviRangee(logos: logos, cellules: rangee.cellules, blocs: blocs, cases: bureaux.map(\.suivi))
    }

    /// Fenêtres dans l'ordre de leurs logos dans la pastille ; celles qui n'y sont pas, à la fin.
    static func dansLOrdreDesLogos(_ fenetres: [Fenetre], contenu: ContenuPastille) -> [Fenetre] {
        let rangs = Dictionary(contenu.toutesLesFenetres.enumerated().map { ($1.id, $0) }) { premier, _ in premier }
        return fenetres.enumerated().sorted {
            (rangs[$0.element.id] ?? Int.max, $0.offset) < (rangs[$1.element.id] ?? Int.max, $1.offset)
        }.map(\.element)
    }

    /// Chaque bureau en case et sa pastille dans la barre.
    private func casesDesPastilles(_ logo: LogoSurvole, rangee: DispositionApercus) -> [(
        suivi: SuiviRangee.CaseBureau,
        rangs: [Int]
    )] {
        rangee.groupesInclus.filter { $0.bureau != nil }.compactMap { inclus in
            guard let bureau = inclus.bureau, let contenu = contenuBureau?(logo.ecran.identifiant, bureau) else {
                return nil
            }
            var ici = logo
            ici.contenu = contenu
            return pastilleBarre?(ici).map { pastille in
                let bornes = SuiviRangee.CaseBureau(
                    pastille: pastille.minX ... pastille.maxX,
                    cadre: inclus.cadre.minX ... inclus.cadre.maxX
                )
                return (suivi: bornes, rangs: inclus.rangs)
            }
        }
    }

    /// Mêmes bureaux côte à côte, autre pastille : la rangée glisse, et l'aperçu est désormais celui de
    /// cette pastille (pastille étendue au-dessus, clics).
    func suivrePastille(_ logo: LogoSurvole, ouverts: LogoSurvole) {
        guard logo.contenu.bureau != ouverts.contenu.bureau, !logo.groupesInclus.isEmpty else { return }
        var suivi = logo
        suivi.haut = ouverts.haut
        self.ouverts = suivi
        let bureaux = bureauDe
        let loin = ailleurs
        retenirAilleurs(suivi)
        // Le bureau quitté garde ses miniatures, sans logo comprises : elles sont maintenant « ailleurs ».
        for fenetre in elements.map(\.fenetre) where bureauDe[fenetre.id] == nil {
            let bureau = bureaux[fenetre.id] ?? ouverts.contenu.bureau
            bureauDe[fenetre.id] = bureau
            guard bureau != suivi.contenu.bureau else { continue }
            ailleurs[fenetre.id] = loin[fenetre.id] ?? FenetreAilleurs(
                fenetre: fenetre,
                bureau: bureau,
                ecran: ouverts.contenu.ecranAutre ?? ouverts.ecran.identifiant,
                libelle: ""
            )
        }
        // Pastilles plus écartées que leurs cases : la rangée reste où elle est, sous l'ancienne pastille.
        noterMouvement(.pastille(logo.contenu.bureau), vers: origineRangee)
        poserRangee(origineRangee)
        panel.vue.suivrePastille(bureau: logo.contenu.bureau, options: superposition)
        // La barre tient étendue la pastille de ce bureau.
        changement?()
    }

    /// La souris bouge sur la barre : la rangée vise la position qui met sous elle l'aperçu de son logo, en
    /// suivi amorti (directement avec « Réduire les animations »). Sur les aperçus, rien ne bouge.
    func suivreCurseur(_ abscisse: CGFloat) {
        // Revenue sur la barre depuis les aperçus : les bureaux écartés redeviennent ceux de la pastille.
        panel.vue.retrouverPastille()
        guard rangee != nil, !panel.vue.sourisDedans,
              let cible = suiviRangee?.origine(curseur: abscisse), cible != origineVisee
        else {
            return
        }
        // Un saut d'un seul mouvement : rare en suivant la barre, il se lit dans le rapport.
        if abs(cible - origineVisee) > Self.sautSuivi {
            journal?("aperçus : suivi du curseur x \(Int(abscisse)), origine \(Int(origineVisee)) → \(Int(cible))")
        }
        viser(cible, cause: .suivi(curseur: abscisse))
    }

    /// Déplacement d'un seul mouvement de souris sur la barre au-delà duquel le suivi est noté au journal.
    static let sautSuivi: CGFloat = 200

    /// Note un déplacement demandé à la rangée et sa cause.
    func noterMouvement(_ cause: MouvementsRangee.Cause, vers cible: CGFloat) {
        mouvementsRangee.noter(cause, de: origineVisee, vers: cible, quand: dependances.maintenant())
    }

    /// La rangée part vers `cible`, en suivi amorti (directement avec « Réduire les animations »).
    func viser(_ cible: CGFloat, cause: MouvementsRangee.Cause) {
        noterMouvement(cause, vers: cible)
        origineVisee = cible
        guard !dependances.ressorts.animationsReduites, panel.isVisible else {
            poserRangee(cible)
            changement?()
            return
        }
        demarrerHorloge()
    }

    /// L'horloge d'images de la rangée, si elle ne tourne pas déjà : une seule pour son suivi et le grossissement
    /// de ses cases.
    func demarrerHorloge() {
        if horlogeSuivi == nil {
            horlogeSuivi = HorlogeSuivi(vue: panel.vue) { [weak self] duree in self?.avancerSuivi(duree) }
        }
    }

    /// Une image : la rangée se rapproche de sa cible et ses cases de leur grossissement, posées une seule fois ;
    /// tout arrivé, l'horloge s'arrête.
    func avancerSuivi(_ duree: CFTimeInterval) {
        let position = SuiviRangee.amorti(de: origineRangee, vers: origineVisee, duree: duree)
        let cases = avancerCases(duree)
        // Plus de rangée à poser (un autre aperçu l'a remplacée) : l'horloge ne tourne pas pour rien.
        guard poserRangee(position) else {
            origineVisee = origineRangee
            arreterHorloge()
            return
        }
        if cases {
            suivreCases()
        }
        if position == origineVisee, casesArrivees {
            arreterHorloge()
            changement?()
        }
    }

    /// Plus de suivi en cours : la rangée reste où elle est ; des cases qui grossissent encore continuent.
    func arreterSuivi() {
        origineVisee = origineRangee
        if casesArrivees {
            arreterHorloge()
        }
    }

    func arreterHorloge() {
        horlogeSuivi?.arreter()
        horlogeSuivi = nil
    }

    /// Défile la rangée de `delta` points (vers sa fin si positif), même si elle tient à l'écran : seule
    /// limite, le curseur reste sur ses miniatures, ou le dernier aperçu entre entier (`originesPermises`). C'est un
    /// geste, sans amorti.
    func defiler(_ delta: CGFloat) {
        // Un trackpad envoie aussi des événements sans déplacement : doigts posés, fin de geste ou d'inertie.
        guard delta != 0, !dependances.molette.ignore(a: dependances.maintenant()) else { return }
        let cote: CoteBord = delta > 0 ? .droite : .gauche
        guard let rangee, let bornes = panel.etendue else {
            faireEntrerApercus(cote)
            return
        }
        arreterSuivi()
        if auBout(cote), faireEntrerApercus(cote) {
            return
        }
        // La rangée telle que la loupe des bureaux la pose : ses premières et dernières cases entrent entières.
        let montree = rangeeGrossie(rangee, vers: caseVisee)
        let grossies = montree.rangee.originesPermises(curseur: dependances.ecrans.souris.x, bornes: bornes)
        let permises = (grossies.lowerBound - montree.decalage) ... (grossies.upperBound - montree.decalage)
        // Déjà au-delà d'une limite (rangée posée par le suivi) : elle n'y saute pas.
        let bas = min(origineRangee, permises.lowerBound)
        let haut = max(origineRangee, permises.upperBound)
        let bornee = min(max(bas, origineRangee - delta), haut)
        // Bloquée avant son bout (curseur près du bord) : ce qui attend de ce côté entre quand même. Jugé avant
        // l'arrondi : un delta de moins d'un demi-point, en fin d'inertie, n'est pas un blocage.
        guard bornee != origineRangee else {
            faireEntrerApercus(cote)
            return
        }
        let origine = bornee.rounded()
        guard origine != origineRangee else { return }
        // Une seule ligne au journal par geste.
        let maintenant = dependances.maintenant()
        if !mouvementsRangee.enCours(.defilement, quand: maintenant) {
            journal?("aperçus : défilement de la rangée depuis \(Int(origineRangee))")
        }
        noterMouvement(.defilement, vers: origine)
        origineVisee = origine
        poserRangee(origine)
        retenirCaseSousLaSouris()
        changement?()
    }

    /// La rangée à l'abscisse `origine` : panneau, miniatures, icônes posées, captures de celles qui entrent
    /// dans le cadre.
    @discardableResult
    func poserRangee(_ origine: CGFloat) -> Bool {
        guard let rangee, let bornes = panel.etendue, ouverts != nil, let avant = panel.vue.disposition else {
            return false
        }
        let vue = panel.vue
        let (frise, encoches) = (vue.hauteurFrise, vue.encoches)
        let nouvelle = decouper(rangee, origine: origine, bornes: bornes)
        let dx = origine - origineRangee
        origineRangee = origine
        let entrees = Set(nouvelle.visibles).subtracting(avant.visibles)
        cadrePanneau = nouvelle.panneau
        panneauDeBase = nouvelle.panneau
        let taille = vue.bounds.size
        panel.poser(corps: nouvelle.panneau)
        // Une vue qui change de taille recale son verre (`resizeSubviews`) ; sinon, seulement pour d'autres encoches.
        if vue.bounds.size == taille, frise != vue.hauteurFrise || encoches != vue.encoches {
            vue.calerFond()
        }
        // Avant la bande : la miniature sous la souris y change, et des logos posés sur les nouvelles images
        // ne sont plus à décaler.
        iconesAlignees.decaler(dx, visibles: fenetresVisibles(nouvelle))
        vue.poserBande(nouvelle)
        if !entrees.isEmpty {
            demanderMiniatures(dAbord: entrees)
        }
        return true
    }

    /// Les pastilles ont bougé dans la barre, souris sur les aperçus : le suivi les rejoint, les miniatures
    /// restent où elles sont.
    func recoller() {
        guard let ouverts, let rangee else { return }
        suiviRangee = suivi(ouverts, rangee: rangee)
        poserRangee(origineRangee)
    }

    /// Fenêtres dont la miniature est dans le cadre.
    func fenetresVisibles(_ disposition: DispositionApercus) -> Set<CGWindowID> {
        Set(disposition.visibles.compactMap { elements[safe: $0]?.fenetre.id })
    }
}

/// Horloge d'images du suivi amorti, rattachée à l'écran de la vue : elle ne vit que pendant le mouvement.
@MainActor
final class HorlogeSuivi: NSObject {
    private var lien: CADisplayLink?
    private var dernier: CFTimeInterval?
    private let image: (CFTimeInterval) -> Void

    init(vue: NSView, image: @escaping (CFTimeInterval) -> Void) {
        self.image = image
        super.init()
        let lien = vue.displayLink(target: self, selector: #selector(tic(_:)))
        lien.add(to: .main, forMode: .common)
        self.lien = lien
    }

    @objc private func tic(_ lien: CADisplayLink) {
        let maintenant = lien.targetTimestamp
        let duree = maintenant - (dernier ?? (maintenant - 1.0 / 60))
        dernier = maintenant
        image(duree)
    }

    func arreter() {
        lien?.invalidate()
        lien = nil
    }
}

extension ApercusVue {
    /// Molette ou trackpad : l'axe le plus marqué fait défiler la rangée.
    override func scrollWheel(with evenement: NSEvent) {
        // Un aperçu superposé défile seulement si d'autres attendent d'entrer : il devient alors une rangée.
        guard let disposition, disposition.cadreCommun == nil || !languettes.attente.isEmpty else {
            super.scrollWheel(with: evenement)
            return
        }
        // La molette compte en lignes : environ 10 points chacune.
        let facteur: CGFloat = evenement.hasPreciseScrollingDeltas ? 1 : 10
        let dx = evenement.scrollingDeltaX * facteur
        let dy = evenement.scrollingDeltaY * facteur
        defilement?(abs(dx) >= abs(dy) ? -dx : -dy)
    }

    /// Les miniatures à leur place défilée, sans animation (le geste les porte), et les bords estompés
    /// du côté où il en reste ; la miniature sous la souris suit.
    func poserBande(_ arrivee: DispositionApercus) {
        let nouvelle = avecCasesEcartees(arrivee)
        disposition = nouvelle
        changerCalques(anime: false) {
            for (rang, miniature) in calquesMiniatures.enumerated() {
                guard let cellule = nouvelle.cellules[safe: rang],
                      let image = nouvelle.images[safe: rang] else { continue }
                miniature.poser(cellule: cellule, image: image, superposee: nouvelle.groupeSuperpose(de: rang) != nil)
            }
            // Le fond de la couleur de chaque groupe suit ses miniatures.
            miseEnValeur.placer(nouvelle.images)
        }
        blocs.placer(nouvelle.groupesInclus, anime: false)
        separateurs.placer(nouvelle.separateursEcrans)
        placerAnneauBureau()
        estomperBords()
        guard sourisDedans else { return }
        // La vue a pu glisser avec la rangée : la souris, immobile à l'écran, y a changé de place.
        if let window, let souris = positionSouris?(), window.isVisible {
            etatEcart.dernierPoint = convert(window.convertPoint(fromScreen: souris), from: nil)
        }
        if let point = etatEcart.dernierPoint {
            suivre(point: point)
        }
    }

    /// Bande de miniatures : languettes, et les bords s'estompent du côté où des miniatures restent hors du
    /// cadre (sur la largeur de la marge et un peu plus), sinon le contenu est net jusqu'au bord. Sans bande,
    /// pas de masque.
    func estomperBords() {
        let rangee = disposition?.cadreCommun == nil
        if languettes.placer(disposition?.bande, avecAttente: rangee, dans: cadreFrise, sombre: fond.sombre) {
            poster(self, .layoutChanged)
            languettes.changement?()
        }
        guard let bande = disposition?.bande, let calque = calqueContenu else {
            calqueContenu?.mask = nil
            return
        }
        let masque = calque.mask as? CAGradientLayer ?? CAGradientLayer()
        let largeur = max(1, calque.bounds.width)
        let fondu = min(0.25, BandeApercus.fondu / largeur)
        changerCalques(anime: false) {
            masque.frame = calque.bounds
            masque.startPoint = CGPoint(x: 0, y: 0.5)
            masque.endPoint = CGPoint(x: 1, y: 0.5)
            let net = CGColor(gray: 0, alpha: 1)
            let efface = CGColor(gray: 0, alpha: 0)
            masque.colors = [bande.resteAGauche ? efface : net, net, net, bande.resteADroite ? efface : net]
            masque.locations = [0, NSNumber(value: Double(fondu)), NSNumber(value: Double(1 - fondu)), 1]
        }
        if calque.mask !== masque {
            calque.mask = masque
        }
    }
}
