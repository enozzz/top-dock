import AppKit

/// Vue d'une barre de pastilles : fond flou, pastilles, numéros et logos.
/// Les numéros, logos et « +n » sont des sous-calques de leur pastille : ils la suivent à chaque image.
final class BarreVue: NSView {
    var entree: ((Int) -> Void)?
    var sortie: (() -> Void)?
    /// Défilement sur la barre, en points entiers : positif, le contenu est poussé vers la droite.
    var defilement: ((CGFloat) -> Void)?
    /// Fraction de point pas encore transmise.
    var defilementEnAttente: CGFloat = 0
    /// Souris entrée dans la fenêtre de la barre, n'importe où (écart, « + ») : pas seulement une pastille.
    var presence: (() -> Void)?
    /// Un survol ou des aperçus sont en cours, sur cette barre ou une autre : la marge du bas ne retient pas.
    var survolEnCours: (() -> Bool)?
    /// Couleurs de la bulle de la loupe appliquées (compté par les tests des chemins fréquents).
    var coloriagesBulle = 0
    var clic: ((Int) -> Void)?
    /// Clic sur un logo : (pastille, fenêtre).
    var clicLogo: ((Int, CGWindowID) -> Void)?
    /// Clic traité avant tout autre : (pastille, logo, tout en haut de la barre). Sur ce qui va se fermer, il l'annule
    /// ;
    /// tout en haut (`bandeBureauHaut`), il vise le bureau. Faux : clic ordinaire.
    var clicPrioritaire: ((Int, CGWindowID?, Bool) -> Bool)?
    /// Clic droit : (pastille, fenêtre sous la souris s'il y en a une, événement).
    var clicDroit: ((Int, CGWindowID?, NSEvent) -> Void)?
    /// Les zones des clics ont changé (disposition, décalage, loupe).
    var zonesChangees: (() -> Void)?
    /// Clic gauche reçu par la fenêtre, avec ⌘ et ⇧ (sélection multiple) : vrai s'il est traité là.
    var clicModifie: ((NSPoint, ModificateursClic) -> Bool)?

    let ressorts: Ressorts
    /// Fond flou sous la rangée (Liquid Glass ou repli).
    let fond: FondFlou
    /// Verre de la barre et des pastilles étendues sous elle, fondus en une forme (`VerreVague`).
    let verre: VerreVague
    /// Vue au-dessus du fond flou qui porte les calques des pastilles.
    let contenu = VueRetournee()
    /// Bulle du titre de la fenêtre pointée, sous le logo agrandi (couleurs : `BarreVue+Bulle`).
    let bulle = CATextLayer()
    /// Pastille de la loupe (bureau actif, ou entrée par la bande de la barre avec la loupe sur toutes les
    /// pastilles), sinon `nil` : la loupe n'est pas permise. Elle étire toute la rangée, et la pastille sous la
    /// souris descend (`BarreVue+Vague`).
    var pastilleLoupe: Int?
    var loupe = Loupe()
    /// Pastille gardée étendue tant que les aperçus sont ouverts sous elle (`nil` : aucune).
    var pastilleTenue: Int?
    /// Des pastilles de l'écran sont emmenées avec ⌘ pour ranger leurs bureaux : aucune pastille de l'écran ne porte
    /// le trait qui la sépare des bureaux d'un autre écran, qu'elle emporterait en glissant (`marquerEtagere`).
    var rangementEnCours = false
    /// Bureaux sélectionnés emmenés ensemble avec ⌘, dans leur ordre (vide : aucun) : un seul cadre de sélection
    /// les entoure, serrés ou non, jusqu'à ce qu'ils aient fini de glisser (`marquerSelection`).
    var blocRange: [UInt64] = []
    /// Place à prévoir de chaque côté de la fenêtre pour la loupe, gardée pour la rangée qui l'a donnée
    /// (`debordementsLoupe`).
    var debordementsMemorises: DebordementsLoupe?
    /// Paramètres de la dernière disposition (taille et écart des logos, pour la vague).
    var parametresRangee: ParametresMiseEnPage?
    /// Cadre de la rangée telle que la vague l'étend (sans calque visible) : le verre le suit, glissements
    /// compris, comme il suivait la rangée.
    let etendueRangee: CALayer
    /// Pastille de la bulle du titre (celle du logo pointé), sinon `nil`.
    var pastilleBulle: Int?
    /// Place gagnée par la rangée poussée par la vague, de chaque côté (0 au repos).
    var elargissementVague = (gauche: CGFloat(0), droite: CGFloat(0))
    /// Demande d'agrandir la fenêtre vers le bas (place pour la loupe et la bulle), ou de revenir.
    var agrandissement: ((Bool) -> Void)?
    /// Titre d'une fenêtre pour la bulle.
    var titre: ((Fenetre) -> String)?
    /// Loupe ouverte (écrite seulement par `BarreVue+Vague`).
    var loupeActive = false
    /// Dernier point de la souris où la loupe a été appliquée (coordonnées de la vue) : elle y est
    /// réappliquée quand la disposition change sous une souris immobile (« + » qui apparaît).
    var pointLoupe: NSPoint?
    /// Sortie ignorée loupe ouverte (`sourisToujoursDessus`) : AppKit n'en enverra pas d'autre.
    var sortieIgnoree = false
    /// Menu contextuel ouvert : la barre garde son état (loupe, pastille survolée, « + ») tant qu'il est
    /// ouvert, quoi que fasse la souris ; le contrôleur la relit à sa fermeture. La bulle du titre, elle,
    /// s'efface à l'ouverture, comme l'étiquette du Dock : le menu dit déjà de quelle fenêtre il s'agit.
    var geleeParMenu = false {
        didSet { effacerBullePourMenu() }
    }

    /// Menu contextuel refermé la souris sur une pastille : où elle était (point de l'écran). La barre garde son
    /// état tant que la souris n'en a pas bougé (`retenueApresMenu`) ; `nil` : elle suit la souris.
    var pointApresMenu: NSPoint?
    /// Logo assombri le temps de son menu, comme une icône du Dock, et le calque qui l'assombrit (`assombrir`).
    var assombri: (id: CGWindowID, voile: CALayer)?

    var sortieIgnoreeSignalee: (() -> Void)?
    /// Coin haut gauche du menu contextuel qui s'ouvre (repère de la vue), posé par le contrôleur le temps de
    /// l'ouvrir (`BarresController.presenterMenu`) ; `nil` : au point du clic.
    var ancreMenu: NSPoint?
    /// Bord gauche de la fenêtre (écran) quand la rangée y a été placée pour la dernière fois (`placerFenetre`).
    var xFenetre: CGFloat?
    /// Bords de la barre dans la vue (posés par `placerFenetre`) : ceux de la fenêtre, sauf quand elle
    /// s'élargit sur les côtés pour la loupe (les poignées restent aux bords de la barre) ; `nil` : la vue
    /// entière.
    var bordsBarre: ClosedRange<CGFloat>?
    /// Mouvements de souris reportés à l'image suivante, et l'horloge qui les applique.
    var rythmeMouvements = RythmeMouvements()
    var horlogeMouvements: CADisplayLink?
    /// Mouvement de la loupe entre deux mouvements de la souris (`loupeLissee`).
    var lissageLoupe = LissageLoupe()
    /// Loupe adoucie (posé par le contrôleur) ; sinon elle suit la souris à la lettre.
    var loupeLissee = false
    /// Horloge de la loupe adoucie (les tests la font avancer image par image).
    var horlogeLoupe: () -> CFTimeInterval = { CACurrentMediaTime() }
    /// Images de la montée en cours de la loupe adoucie, et son bilan pour le journal (posé par le contrôleur).
    var imagesMontee: ImagesMontee?
    var monteeLoupe: ((String) -> Void)?
    /// Bords de la fenêtre (repère de la vue) retenus par la loupe au dernier mouvement.
    var bordsLoupe: ClosedRange<CGFloat>?
    /// Titres et largeurs de bulle déjà calculés pendant ce survol de la loupe (écrits seulement par
    /// `BarreVue` et `BarreVue+Bulle`).
    var titresLoupe: [CGWindowID: (texte: String, largeur: CGFloat)] = [:]
    let rangee: CALayer
    /// Bouton « + » au survol, à droite de la rangée (`BoutonAjout`).
    lazy var boutonAjout = BoutonAjout(ressorts: ressorts, rangee: rangee)
    /// Les « + » des bureaux que le « + » de la barre a quittés pendant ce survol (`PlusGardes`).
    lazy var plusGardes = PlusGardes(ressorts: ressorts, rangee: rangee, actif: boutonAjout)
    /// Ce que VoiceOver lit de la barre (`BarreVue+Accessibilite`).
    let accessibilite = AccessibiliteBarre()
    /// Cibles du glisser-déposer en cours dans une pastille (`CiblesGeste`).
    var demandeCibles: DemandeCibles?
    private(set) var pastilles: [UInt64: CalquesPastille] = [:]
    /// Cadres de la sélection, un par série de pastilles contiguës (clé : la première), voir `CadresSelection`.
    var cadresBureaux: [UInt64: (bureaux: [UInt64], contour: CalquesContour)] = [:]
    private(set) var ordre: [UInt64] = []
    var zones: [ClosedRange<CGFloat>] = []
    var survolee: Int?
    /// Souris arrivée de l'extérieur dans la marge du bas (`margeBasSurvol`), et pas encore montée au-dessus.
    var arriveeDansMargeBas = false
    /// Barre apparue sous la souris (masquage automatique) : rien n'y est survolé avant que la souris ait bougé
    /// (`attendreMouvement`), pour qu'apparaître ne change pas de bureau tout seul.
    var apparueSousLaSouris = false
    /// Où était la souris quand la barre est arrivée en place ; `nil` : la barre est encore en route.
    var pointApparition: NSPoint?
    /// Dégradé du mode « fondu » (`BarresController+Fondu`).
    let fondu = MasqueFondu()
    /// Fondu avancé des numéros et des séparateurs (`BarreVue+FonduDetails`) ; `nil` : ils sont entiers.
    var detailsFondu: DetailsFondu?
    /// Bords de la fenêtre coupés par le fondu : ce ne sont pas ceux de la barre, ils ne se tirent pas.
    var bordsCoupes = (gauche: false, droite: false)
    /// Endroits de resize de la barre affichée : ses bords et les traits entre ses parties (`BarreVue+Poignees`).
    var resize = EndroitsVue()
    /// Endroit de resize sous la souris (`BarreVue+Poignees`).
    var poignee: PoigneeBarre? {
        didSet {
            if poignee != oldValue {
                afficherPoignee()
            }
        }
    }

    private var icones: [String: NSImage] = [:]
    /// Icônes en gris des apps éteintes (`IconeEteinte`), gardées comme `icones`.
    private var iconesEteintes: [String: NSImage] = [:]
    /// Apps de la dernière étagère posée : leurs icônes restent en cache pendant qu'elle est cachée (au repos avec
    /// « seulement au survol », ou faute de place), pour ne pas relire le disque à chaque survol.
    private var bundlesEtagere: Set<String> = []
    /// Hauteur de la barre de menus : le bas de la bande des pastilles (la fenêtre peut s'agrandir
    /// vers le bas pour la loupe).
    var hauteurBarre: CGFloat = 0
    /// Fin du glissement en cours : jusque-là, les zones sensibles suivent les pastilles affichées.
    private(set) var finGlissement: Date = .distantPast
    private var ecartPastilles: CGFloat = 4
    /// Dernières couleurs appliquées (recalées sur le fond) : rien n'est relancé si elles n'ont pas changé.
    private(set) var dernierEtat: EtatCouleurs?
    /// Dernier état reçu, réappliqué quand l'apparence réelle du fond change.
    private var etatRecu: EtatCouleurs?
    /// Opacité des logos du bureau affiché ou visité, et des autres (réglages).
    var opacitesLogos = (actif: Couleurs.logoActif, autre: Couleurs.logoAutre)
    var teintesGroupes = TeintesGroupes() // fonds des groupes (`BarreVue+Groupes`)
    /// Couleurs réellement appliquées aux pastilles (palette recalée sur le fond de cette barre).
    var couleursAppliquees: Couleurs? {
        dernierEtat?.couleurs
    }

    /// Icône d'une app d'après son identifiant de bundle.
    var icone: ((String) -> NSImage?)?

    init(ressorts: Ressorts) {
        self.ressorts = ressorts
        fond = FondFlou(masque: .masqueFond(ressorts))
        rangee = .barre(ressorts)
        etendueRangee = .barre(ressorts)
        // Même repère : le verre suit son cadre affiché pendant un glissement.
        fond.calqueSuivi = etendueRangee
        verre = VerreVague(fond: fond, ressorts: ressorts)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false

        // Le fond reste en haut quand la fenêtre s'agrandit vers le bas pour la loupe.
        // Sa largeur suit la vue (`setFrameSize`), sa hauteur celle de la barre de menus (`appliquer`).
        fond.autoresizingMask = []
        fond.frame = bounds
        addSubview(verre.vue)
        verre.formes = { [weak self] in self?.formesAffichees() ?? FormesVague() }
        fond.apparenceChangee = { [weak self] in
            guard let self, let etatRecu else { return }
            colorer(etatRecu, anime: true)
        }

        contenu.wantsLayer = true
        contenu.autoresizingMask = [.width, .height]
        contenu.frame = bounds
        addSubview(contenu)
        contenu.layer?.addSublayer(rangee)
        rangee.anchorPoint = .zero
        etendueRangee.isHidden = true
        contenu.layer?.addSublayer(etendueRangee)

        bulle.delegate = ressorts
        bulle.fontSize = 12
        bulle.font = NSFont.systemFont(ofSize: 12)
        bulle.alignmentMode = .center
        bulle.cornerRadius = 6
        bulle.opacity = 0
        bulle.zPosition = 100
        contenu.layer?.addSublayer(bulle)
        updateTrackingAreas()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) n'est pas pris en charge")
    }

    override var isFlipped: Bool {
        true
    }

    override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
        true
    }

    // MARK: - Disposition

    /// Place la rangée à `decalage` dans la vue (fenêtre plus large pendant une animation), centrée dans la
    /// barre de menus de hauteur `hauteurBarre` (fenêtre plus haute pour la loupe, pas la rangée).
    func appliquer(
        _ disposition: DispositionBarre,
        contenus: [ContenuPastille],
        parametres: ParametresMiseEnPage,
        decalage: CGFloat,
        anime: Bool
    ) {
        let hauteurRangee = parametres.hauteurPastille + 2 * ParametresMiseEnPage.bordInterieur
        let echelle = window?.backingScaleFactor ?? 2
        let verticale = parametres.verticale(hauteurBarre: hauteurBarre, echelle: echelle)
        let y = verticale.hautPastilles - ParametresMiseEnPage.bordInterieur
        // Disposition dégénérée (pastilles qui ne répondent pas aux contenus, cadres vides) : la dernière reste.
        guard disposition.valide(pour: contenus.count) else { return }
        fond.frame = NSRect(x: 0, y: 0, width: bounds.width, height: hauteurBarre)
        poserVerticale(verticale, parametres: parametres, echelle: echelle)

        parametresRangee = parametres
        changerCalques(anime: anime) {
            rangee.frame = CGRect(x: decalage, y: y, width: disposition.largeur, height: hauteurRangee)
            etendueRangee.frame = cadreEtendu(rangee.frame)
        }
        // `decalage` est compté depuis la fenêtre telle qu'elle est (`decalageRangee`).
        xFenetre = window?.frame.minX
        // Même repère que la rangée ; pas de glissement avec « Réduire les animations ».
        fond.placer(etendueRangee.frame, anime: anime && !ressorts.animationsReduites)

        placerPastilles(disposition, contenus: contenus, parametres: parametres, anime: anime)
        // Après les pastilles : le « + » qui apparaît reprend les glissements de celle qu'il suit, ceux-ci compris.
        placerBoutonsAjout(disposition, contenus: contenus, parametres: parametres, anime: anime)

        let ecart = parametres.ecartPastilles
        zones = Self.zones(
            disposition.pastilles.map { ($0.x, $0.largeur) },
            decalage: decalage,
            largeur: parametres.finZonesPastilles(disposition),
            ecart: ecart
        )
        ecartPastilles = ecart
        resize.poser(disposition, contenus: contenus)
        finGlissement = anime && !ressorts.animationsReduites ? Date().addingTimeInterval(0.35) : .distantPast
        // Loupe ouverte : les logos agrandis restent sous la souris (pas de glissement vers le repos).
        reappliquerLoupe(apresAnimation: anime)
        if !loupeActive {
            // La pastille tenue a suivi son nouveau cadre (`placerFond`) : sa bosse aussi.
            verre.actualiser(anime: anime)
        }
        zonesChangees?()
        contenusAccessibles(contenus)
    }

    private func placerPastilles(
        _ disposition: DispositionBarre,
        contenus: [ContenuPastille],
        parametres: ParametresMiseEnPage,
        anime: Bool
    ) {
        let echelle = window?.backingScaleFactor ?? 2
        let (anciens, ancienOrdre) = (Set(pastilles.keys), ordre)
        ordre = contenus.map(\.bureau)
        if ordre != ancienOrdre {
            // Pastilles nouvelles ou déplacées : couleurs à réappliquer.
            dernierEtat = nil
            suivreRangs(depuis: ancienOrdre)
        }
        if let etagere = contenus.first(where: \.etagere) {
            bundlesEtagere = Set(etagere.fenetres.map(\.bundle))
        }
        let bundles = Set(contenus.flatMap { $0.fenetres.map(\.bundle) }).union(bundlesEtagere)
        icones = icones.filter { bundles.contains($0.key) }
        iconesEteintes = iconesEteintes.filter { bundles.contains($0.key) }
        // Loupe ouverte : la vague est réappliquée aussitôt après (`reappliquerLoupe`).
        let garderVague = loupeActive && pointLoupe != nil
        for (index, contenu) in contenus.enumerated() {
            let placement = disposition.pastilles[index]
            let cadre = CGRect(
                x: placement.x,
                y: ParametresMiseEnPage.bordInterieur,
                width: placement.largeur,
                height: parametres.hauteurPastille
            )
            let calques = pastilles[contenu.bureau] ?? creerCalques(contenu.bureau, cadre: cadre, echelle: echelle)
            let numero = contenu.libelle // Icônes seules : pas de numéro ; autre écran : « 2·1 ».
            changerCalques(anime: anime) {
                calques.placerFond(cadre, garderVague: garderVague)
                // Même texte : pas de nouveau rendu du numéro à chaque disposition.
                if calques.numero.string as? String != numero {
                    calques.numero.string = numero
                }
            }
            calques.placerLogos(
                contenu.fenetres,
                disposition: placement.logos,
                parametres: parametres,
                icone: iconeEnCache,
                anime: anime,
                garderLoupe: garderVague,
                marques: MarquesLogos(contenu)
            )
            let demande = demande(pour: contenu.bureau)
            calques.placerCibles(demande, placement: placement, parametres: parametres, anime: anime)
            // Repères de la sélection et traits des groupes, d'après les cadres d'arrivée.
            changerCalques(anime: anime) { calques.ajusterReperes() }
        }
        for parti in anciens.subtracting(ordre) {
            pastilles[parti]?.fond.removeFromSuperlayer()
            pastilles[parti] = nil
        }
        verre.oublier(sauf: Set(ordre))
        changerCalques(anime: anime) { ajusterCadresBureaux() }
        reposerDetails()
    }

    private func creerCalques(_ bureau: UInt64, cadre: CGRect, echelle: CGFloat) -> CalquesPastille {
        let nouveaux = CalquesPastille(echelle: echelle, ressorts: ressorts)
        // Comme les pastilles déjà là : atténuée aussi sur un écran sans focus.
        nouveaux.opaciteLogos = Float(opacitesLogos.autre * (etatRecu?.attenuation ?? 1))
        rangee.addSublayer(nouveaux.fond)
        changerCalques(anime: false) { nouveaux.placerFond(cadre, garderVague: false) }
        pastilles[bureau] = nouveaux
        return nouveaux
    }

    /// Zones sensibles des pastilles telles qu'elles sont affichées : pendant un glissement, un clic
    /// vise la pastille vue sous la souris, pas celle qui y sera à la fin.
    var zonesAffichees: [ClosedRange<CGFloat>] {
        guard Date() < finGlissement, let rangeeAffichee = rangee.presentation() else { return zones }
        let placees = ordre.compactMap { pastilles[$0] }.map { calques in
            let cadre = (calques.fond.presentation() ?? calques.fond).frame
            return (x: cadre.minX, largeur: cadre.width)
        }
        let largeur = rangeeAffichee.frame.width
        return Self.zones(
            placees,
            decalage: rangeeAffichee.frame.minX,
            largeur: plusGardes.finZonesPastilles(rangeeAffichee: largeur)
                ?? boutonAjout.finZonesPastilles(rangeeAffichee: largeur),
            ecart: ecartPastilles
        )
    }

    func colorer(_ etat: EtatCouleurs, anime: Bool) {
        etatRecu = etat
        afficheAccessible(etat.retenu)
        // Accessibilité d'abord (sans animation) : la variante, donc l'apparence du fond, a pu changer.
        if fond.accessibilite != etat.couleurs.accessibilite {
            fond.accessibilite = etat.couleurs.accessibilite
            colorerBulle()
        }
        let etat = etat.recale(sombre: fond.sombre)
        let couleurs = etat.couleurs
        // Rien n'a changé : aucune animation relancée (travail du serveur de rendu au repos).
        guard etat != dernierEtat else { return }
        dernierEtat = etat
        boutonAjout.colorer(etat)
        plusGardes.colorer(etat)
        changerCalques(anime: anime) {
            for bureau in ordre {
                guard let calques = pastilles[bureau] else { continue }
                let estRetenu = bureau == etat.retenu
                let estVu = bureau == etat.vu && !estRetenu
                calques.forme.backgroundColor = etat.teinteFond(bureau)
                // « Augmenter le contraste » : bordure de 1 pt.
                calques.forme.borderWidth = couleurs.bordure > 0 ? 1 : 0
                calques.forme.borderColor = couleurs.couleur(couleurs.bordure, attenuation: etat.attenuation)
                let opaciteTexte = estRetenu || estVu ? couleurs.texteActif : couleurs.texte
                calques.numero.foregroundColor = couleurs.couleur(opaciteTexte, attenuation: etat.attenuation)
                calques.couleurCibles = couleurs.couleur(couleurs.texteActif, attenuation: etat.attenuation)
                calques.contrasteCibles = couleurs.accessibilite.contrasteAugmente
                if calques.gras != estRetenu {
                    calques.gras = estRetenu
                    calques.numero.font = NSFont.systemFont(ofSize: 12, weight: estRetenu ? .bold : .regular)
                }
                calques.plus.foregroundColor = couleurs.couleur(couleurs.texte, attenuation: etat.attenuation)
                let opaciteLogos = (estRetenu || estVu ? opacitesLogos.actif : opacitesLogos.autre)
                    * etat.attenuation
                calques.opaciteLogos = Float(opaciteLogos)
            }
        }
    }

    /// Oublie les dernières couleurs : le prochain `colorer` les réapplique (réglage changé).
    func oublierCouleurs() {
        dernierEtat = nil
    }

    /// Calques d'une pastille (pour les tests).
    func calques(du bureau: UInt64) -> CalquesPastille? {
        pastilles[bureau]
    }

    /// Cadre de la rangée dans la vue (pour les tests).
    var cadreRangee: CGRect {
        rangee.frame
    }
}

// MARK: - Souris

extension BarreVue {
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self
        ))
    }

    /// Pastille sous `point` (coordonnées de la vue). Sur la bande de la barre de menus, ses zones telles que
    /// la loupe les montre (`zonesVisees`) ; dessous, voir `pastilleSousLaBande`.
    func pastille(a point: NSPoint) -> Int? {
        if point.y > hauteurBarre {
            return pastilleSousLaBande(point)
        }
        return Self.pastille(sous: point.x, zones: zonesVisees, retenue: retenueSurvol)
    }

    /// Pastille gardée quand les zones se chevauchent (glissement) : celle déjà survolée, ou celle de la loupe.
    var retenueSurvol: Int? {
        survolee ?? (loupeActive ? pastilleLoupe : nil)
    }
}

// MARK: - Icônes en cache

extension BarreVue {
    /// Icône d'une app, lue une fois tant qu'elle reste dans la barre (ou dans l'étagère cachée).
    func iconeEnCache(_ bundle: String) -> NSImage? {
        if let connue = icones[bundle] {
            return connue
        }
        // Une icône introuvable n'est pas retenue : elle sera redemandée au prochain changement.
        let image = icone?(bundle)
        icones[bundle] = image
        return image
    }

    /// Icône en gris d'une app éteinte, composée une fois par app.
    func iconeEteinte(_ bundle: String) -> NSImage? {
        if let connue = iconesEteintes[bundle] {
            return connue
        }
        let image = IconeEteinte.compose(iconeEnCache(bundle))
        iconesEteintes[bundle] = image
        return image
    }
}
