import AppKit

/// Calques d'une pastille : fond arrondi, numéro, logos (un par fenêtre) et « +n ».
///
/// `fond` garde le cadre de la pastille au repos (zones, alignement des aperçus, diagnostic) ; sa teinte
/// et sa bordure sont portées par `forme`, qui s'étend avec la vague de la loupe (`VagueLoupe`).
@MainActor
final class CalquesPastille {
    let fond: CALayer
    /// Forme affichée de la pastille : sa teinte et sa bordure, au cadre du fond au repos, étendue vers le
    /// bas et sur les côtés par la vague de la loupe (`etendre`). Sous les fonds des groupes.
    let forme: CALayer
    /// Ce que la vague fait de la pastille (`nil` : au repos ; écrit par `CalquesPastille+Vague`).
    var etendue: PastilleEtendue?
    let numero = CATextLayer()
    let plus = CATextLayer()
    let ressorts: Ressorts
    /// Cibles d'un glisser-déposer parti de cette pastille (voir `CiblesGeste`), créées à la demande.
    var cibles: CiblesPastille?
    /// Couleur des textes de la pastille, pour ses cibles (posée à chaque coloration).
    var couleurCibles: CGColor = .white {
        didSet { cibles?.couleur = couleurCibles }
    }

    /// « Augmenter le contraste » pour ses cibles.
    var contrasteCibles = false {
        didSet { cibles?.contraste = contrasteCibles }
    }

    /// Densité de l'écran de la barre (textes et logos).
    private(set) var echelle: CGFloat
    /// Numéro en gras (bureau retenu) : la police n'est changée que si cela change.
    var gras: Bool?
    /// Rectangle couvrant les logos agrandis pendant la loupe (coordonnées du fond), sinon `nil`.
    var cadresLoupe: CGRect?

    private(set) var logos: [CGWindowID: CALayer] = [:]
    /// Image composée de chaque logo marqué : réuni (`BadgeNombre`), réduit (`MarqueReduite`), et avec quel
    /// contraste ; redessinée seulement quand cela change.
    private var badges: [CGWindowID: MarquesLogos.Marque] = [:]
    /// Image de chaque logo sans ombre (icône, ou icône marquée), et taille au repos des logos ombrés
    /// (`nil` : logos côte à côte, sans ombre).
    private var images: [CGWindowID: NSImage] = [:]
    private var ombre: CGFloat?
    /// Taille au repos des logos s'ils se chevauchent, qu'ils portent l'ombre ou non.
    private var tailleChevauchee: CGFloat?
    /// Logos de fenêtres réduites : estompés de moitié.
    private(set) var reduites: Set<CGWindowID> = []
    /// Logos montrés, de gauche à droite, avec leur cadre au repos.
    private(set) var montrees: [(fenetre: Fenetre, cadre: CGRect)] = []
    private(set) var ecartLogos: CGFloat = 3
    /// Début des logos au repos (après le numéro, ou près du bord sans numéro), pour la loupe.
    var debutLogos = ParametresMiseEnPage.placeNumero
    /// Taille des logos au repos (la place fictive d'une pastille vide, pour la loupe).
    var tailleLogo: CGFloat = 26
    /// Cadres au repos du numéro et du « +n » (posés par la disposition) : la vague les décale.
    var cadreNumero = CGRect.zero
    var cadrePlus = CGRect.zero
    /// Fonds communs des groupes, un par suite de logos groupés (clé : son premier logo), sous-calques du
    /// fond (voir `CalquesPastille+Reperes`).
    var fondsGroupes: [CGWindowID: (suite: SuiteGroupe, calque: CALayer)] = [:]
    /// Cadres de la sélection, un par série de logos contigus (clé : son premier logo), sous-calques du
    /// fond (voir `CadresSelection`).
    var cadresSelection: [CGWindowID: (logos: [CGWindowID], calque: CALayer)] = [:]
    /// Teinte au repos de chaque fond commun (même clé), pour le rallumer et l'éteindre sans la relire.
    var teintesFonds: [CGWindowID: TeinteFondGroupe] = [:]
    /// Groupe visé par un glisser-déposer : tout son fond commun s'éclaire (`eclairerGroupe`).
    var groupeEclaire: UUID?

    var nombreLogos: Int {
        montrees.count
    }

    /// Fenêtre dont le logo est sous `point` (coordonnées du fond de la pastille) : d'abord le logo lui-même
    /// (le plus récent passe dessus) ; puis, avec `hauteurEntiere` (point sur la hauteur de la barre, bord
    /// haut de l'écran compris), la zone de prise du logo (`zonesPrise`), quelle que soit l'ordonnée. Le
    /// numéro, le « +n » et la fin de la pastille restent à la pastille.
    /// `cadre` : cadre lu pour chaque calque (celui du modèle par défaut ; pendant un glissement de la barre,
    /// celui affiché, `BarreVue+Prise`).
    func fenetre(
        a point: CGPoint,
        hauteurEntiere: Bool = false,
        cadre: (CALayer) -> CGRect = \.frame
    ) -> CGWindowID? {
        if let id = logos.filter({ cadre($0.value).insetBy(dx: -1, dy: -2).contains(point) })
            .max(by: { $0.value.zPosition < $1.value.zPosition })?.key
        {
            return id
        }
        guard hauteurEntiere else { return nil }
        return zonesPrise(cadre: cadre).first { $0.zone.contains(point.x) }?.id
    }

    /// Zone de prise de chaque logo montré, de gauche à droite (abscisses du fond) : son cadre actuel
    /// (loupe comprise), élargi jusqu'à la moitié de l'écart avec ses voisins ; le premier ne mord pas sur
    /// le numéro, le dernier ni sur le « +n » ni au-delà de la moitié d'un écart après lui.
    func zonesPrise(cadre: (CALayer) -> CGRect = \.frame) -> [(id: CGWindowID, zone: Range<CGFloat>)] {
        let cadres = montrees
            .compactMap { montree in logos[montree.fenetre.id].map { (montree.fenetre.id, cadre($0)) } }
            .sorted { $0.1.minX < $1.1.minX }
        let gauche = cadre(numero).maxX
        let droite = plus.opacity > 0 ? cadre(plus).minX : cadre(fond).width
        return cadres.indices.map { rang in
            let (id, cadre) = cadres[rang]
            let debut = rang == 0
                ? max(cadre.minX - ecartLogos / 2, gauche)
                : (cadres[rang - 1].1.maxX + cadre.minX) / 2
            let fin = rang == cadres.count - 1
                ? min(cadre.maxX + ecartLogos / 2, droite)
                : (cadre.maxX + cadres[rang + 1].1.minX) / 2
            return (id, min(debut, cadre.minX) ..< max(fin, cadre.maxX))
        }
    }

    /// Opacité des logos, posée sur le calque qui les porte tous : des logos qui se chevauchent restent
    /// opaques entre eux (aucun mélange par transparence), l'ensemble s'estompe d'un bloc. Avec des logos
    /// mis en avant (sélection), ceux-là restent pleins et les autres prennent l'opacité chacun.
    var opaciteLogos: Float = .init(Couleurs.logoAutre) {
        didSet { poserOpacites() }
    }

    /// Calque de tous les logos (cadre nul : mêmes coordonnées que le fond).
    let calqueLogos = CALayer()
    /// Logos mis en avant (sélection) : pleins, les autres estompés un par un.
    private(set) var enAvant: Set<CGWindowID> = []

    func mettreEnAvant(_ ids: Set<CGWindowID>) {
        let presents = ids.intersection(logos.keys)
        guard presents != enAvant else { return }
        enAvant = presents
        poserOpacites()
    }

    /// Opacité d'un logo telle qu'elle s'affiche (la sienne, et celle du calque des logos).
    func opaciteAffichee(de id: CGWindowID) -> Float {
        (logos[id]?.opacity ?? 0) * calqueLogos.opacity
    }

    /// Opacités propres à certains logos (étagère, icônes placées sans fenêtre), qui s'ajoutent à celle de la
    /// pastille : la sélection ne les met ni en avant ni en retrait.
    private var opacitesPropres: [CGWindowID: Float] = [:]

    /// Donne à un logo son opacité propre : elle tient quand les autres changent la leur.
    func poserOpacitePropre(_ opacite: Float, pour id: CGWindowID) {
        opacitesPropres[id] = opacite
        logos[id]?.opacity = self.opacite(de: id)
    }

    /// Logos de fenêtres qui vont se fermer (`FermeturesEnAttente`) : la part de leur opacité qu'ils gardent.
    var fermetures: [CGWindowID: Float] = [:] {
        didSet {
            if fermetures != oldValue {
                poserOpacites()
            }
        }
    }

    /// Opacité d'un logo dans le calque des logos.
    func opacite(de id: CGWindowID) -> Float {
        (fermetures[id] ?? 1) * opaciteOuverte(de: id)
    }

    private func opaciteOuverte(de id: CGWindowID) -> Float {
        if let propre = opacitesPropres[id] {
            // Pendant une sélection, le calque des logos est plein : chacun porte alors l'opacité de la pastille.
            return enAvant.isEmpty ? propre : propre * opaciteLogos
        }
        let base: Float = enAvant.isEmpty || enAvant.contains(id) ? 1 : opaciteLogos
        return reduites.contains(id) ? base * MarqueReduite.opacite : base
    }

    private func poserOpacites() {
        let ensemble: Float = enAvant.isEmpty ? opaciteLogos : 1
        if calqueLogos.opacity != ensemble {
            calqueLogos.opacity = ensemble
        }
        for (id, logo) in logos where logo.opacity > 0 && logo.opacity != opacite(de: id) {
            logo.opacity = opacite(de: id)
        }
    }

    init(echelle: CGFloat, ressorts: Ressorts) {
        self.ressorts = ressorts
        self.echelle = echelle
        fond = .barre(ressorts)
        forme = .barre(ressorts)
        // Le rayon grandit avec la forme sous la loupe : il glisse avec son cadre. Le premier est posé sans glisser
        // depuis 0 (une pastille qui naît ne doit pas compter comme une forme en mouvement).
        forme.marquerRayonGlissant()
        changerCalques(anime: false) { forme.cornerRadius = Self.rayon }
        forme.zPosition = -1
        fond.addSublayer(forme)
        for texte in [numero, plus] {
            texte.delegate = ressorts
            texte.contentsScale = echelle
            texte.alignmentMode = .center
            fond.addSublayer(texte)
        }
        calqueLogos.delegate = ressorts
        calqueLogos.opacity = opaciteLogos
        fond.addSublayer(calqueLogos)
        numero.fontSize = 12
        plus.fontSize = 10
        plus.font = NSFont.systemFont(ofSize: 10)
    }

    /// Nouvelle densité de l'écran pour les textes (numéro, « +N »).
    func changerEchelle(_ echelle: CGFloat) {
        self.echelle = echelle
        numero.contentsScale = echelle
        plus.contentsScale = echelle
        logos.values.forEach { $0.contentsScale = echelle }
    }

    /// Logo qui arrive : apparaît en fondu à sa place, à la densité de l'écran de la barre.
    private func ajouterLogo(_ fenetre: Fenetre, icone: NSImage?, cadre: CGRect, plan: Int, anime: Bool) {
        let calque = CALayer.barre(ressorts)
        calque.preparerCommeLogo()
        calque.contentsScale = echelle
        images[fenetre.id] = icone
        calque.contents = habiller(icone)
        calque.zPosition = CGFloat(plan)
        changerCalques(anime: false) {
            calque.frame = cadre
            calque.opacity = anime ? 0 : opacite(de: fenetre.id)
        }
        calqueLogos.addSublayer(calque)
        logos[fenetre.id] = calque
        changerCalques(anime: anime) { calque.opacity = opacite(de: fenetre.id) }
    }

    func placerLogos(
        _ fenetres: [Fenetre],
        disposition: DispositionLogos,
        parametres: ParametresMiseEnPage,
        icone: (String) -> NSImage?,
        anime: Bool,
        garderLoupe: Bool = false,
        marques: MarquesLogos = MarquesLogos()
    ) {
        if reduites != marques.reduites {
            reduites = marques.reduites
            poserOpacites()
        }
        let taille = parametres.tailleLogo
        let hauteur = parametres.hauteurPastille
        // Pastille étendue par la loupe : `BarreVue` y replace aussitôt la vague ; un glissement vers le
        // repos se battrait avec elle.
        let garderVague = garderLoupe && etendue != nil
        // Décalé quand une cible du glisser-déposer est ouverte à gauche.
        cadreNumero = CGRect(x: 4 + disposition.decalage, y: (hauteur - 16) / 2, width: 18, height: 16)
        if !garderVague {
            changerCalques(anime: anime) { numero.frame = cadreNumero }
        }
        let montrees = Array(fenetres.prefix(disposition.positions.count))
        ecartLogos = parametres.ecartLogos
        debutLogos = parametres.debutLogos
        tailleLogo = taille
        self.montrees = montrees.enumerated().map { rang, fenetre in
            let cadre = CGRect(x: disposition.positions[rang], y: (hauteur - taille) / 2, width: taille, height: taille)
            return (fenetre, cadre)
        }
        let ids = Set(montrees.map(\.id))
        for (id, calque) in logos where !ids.contains(id) {
            changerCalques(anime: anime) { calque.opacity = 0 }
            DispatchQueue.main.asyncAfter(deadline: .now() + (anime ? 0.35 : 0)) { calque.removeFromSuperlayer() }
            logos[id] = nil
            badges[id] = nil
            images[id] = nil
            opacitesPropres[id] = nil
        }
        // Ajoutés de droite à gauche : le plus récent (à gauche) passe dessus.
        for (rang, fenetre) in montrees.enumerated().reversed() {
            let cadre = CGRect(x: disposition.positions[rang], y: (hauteur - taille) / 2, width: taille, height: taille)
            if let calque = logos[fenetre.id] {
                // Loupe ouverte sur cette pastille : `BarreVue` y replace aussitôt les logos agrandis ; un
                // glissement vers le repos se battrait avec elle.
                if !garderVague {
                    changerCalques(anime: anime) { calque.frame = cadre }
                }
                calque.zPosition = CGFloat(montrees.count - rang)
            } else {
                ajouterLogo(
                    fenetre,
                    icone: icone(fenetre.bundle),
                    cadre: cadre,
                    plan: montrees.count - rang,
                    anime: anime
                )
            }
            marquer(fenetre, marques.marque(fenetre.id, contraste: contrasteCibles), icone: icone)
        }
        ombrerSiChevauches(disposition.positions, taille: taille)
        placerReste(disposition, hauteur: hauteur, anime: anime, garderVague: garderVague)
    }

    /// Cadre de la pastille au repos (dans la transaction de l'appelant) ; sa forme le suit, sauf pendant la
    /// vague (`garderVague`), que `BarreVue` réapplique aussitôt sur le nouveau cadre. Hors de la vague, une
    /// pastille encore étendue (tenue sous les aperçus) le reste, sur son nouveau cadre.
    func placerFond(_ cadre: CGRect, garderVague: Bool) {
        fond.frame = cadre
        if let etendue {
            if !garderVague {
                poserForme(etendue)
            }
        } else {
            forme.frame = CGRect(origin: .zero, size: cadre.size)
        }
    }

    /// Logos qui se chevauchent : une ombre légère détache chacun de celui qu'il recouvre (le plus récent,
    /// à gauche, passe dessus) ; rien quand ils sont côte à côte.
    private func ombrerSiChevauches(_ positions: [CGFloat], taille: CGFloat) {
        // Dessins qui se chevauchent (le vide transparent autour de chaque icône ne compte pas).
        let dessin = taille * (1 - 2 * Reglages.videIcones)
        let chevauches = zip(positions, positions.dropFirst()).contains { $1 - $0 < dessin - 0.5 }
        tailleChevauchee = chevauches ? taille : nil
        actualiserOmbre()
    }

    /// Pose ou retire l'ombre (logos qui se chevauchent, hors mode performance).
    func actualiserOmbre() {
        let ombre = ressorts.modePerformance ? nil : tailleChevauchee
        guard ombre != self.ombre else { return }
        self.ombre = ombre
        changerCalques(anime: false) {
            for (id, logo) in logos {
                logo.contents = habiller(images[id])
            }
        }
    }

    /// Nouvelle image d'un logo (icône éteinte de l'étagère) : gardée pour les bascules de l'ombre.
    func poserImage(_ image: NSImage?, pour id: CGWindowID) {
        images[id] = image
        logos[id]?.contents = habiller(image)
    }

    /// Image posée sur un logo : avec l'ombre quand les logos se chevauchent.
    private func habiller(_ image: NSImage?) -> NSImage? {
        ombre.map { OmbreLogo.compose(image, taille: $0) } ?? image
    }

    /// Image d'un logo marqué (réuni, réduit), redessinée seulement quand sa marque change.
    private func marquer(_ fenetre: Fenetre, _ marque: MarquesLogos.Marque?, icone: (String) -> NSImage?) {
        guard let calque = logos[fenetre.id], badges[fenetre.id] != marque else { return }
        badges[fenetre.id] = marque
        let image = marque.map { $0.composer(icone(fenetre.bundle)) } ?? icone(fenetre.bundle)
        images[fenetre.id] = image
        changerCalques(anime: false) {
            calque.contents = habiller(image)
        }
    }

    /// Réordonner au glisser : les logos hors de `bloc` laissent libres autant de places que `bloc` a de
    /// logos à partir de `rang` (`nil` : chacun reprend la sienne), en glissant, avec les fonds des groupes.
    func decalerPourInsertion(_ bloc: [CGWindowID], rang: Int?, anime: Bool) {
        let pris = Set(bloc)
        let autres = montrees.filter { !pris.contains($0.fenetre.id) }
        changerCalques(anime: anime) {
            for (indice, (fenetre, cadre)) in autres.enumerated() {
                let place = rang.map { indice < $0 ? indice : indice + bloc.count }
                logos[fenetre.id]?.frame = place.flatMap { montrees[safe: $0]?.cadre } ?? cadre
            }
            ajusterReperes()
        }
    }

    /// Le « +n » des logos cachés, ou rien.
    private func placerReste(_ disposition: DispositionLogos, hauteur: CGFloat, anime: Bool, garderVague: Bool) {
        changerCalques(anime: anime) {
            if disposition.reste > 0, let x = disposition.positionReste {
                plus.string = String(
                    localized: "+\(disposition.reste)",
                    comment: "Count of hidden items (window icons or previews)"
                )
                // Même largeur que celle réservée par la disposition : le « +n » reste dans sa pastille.
                cadrePlus = CGRect(
                    x: x,
                    y: (hauteur - 14) / 2,
                    width: ParametresMiseEnPage.largeurPlusN,
                    height: 14
                )
                if !garderVague {
                    plus.frame = cadrePlus
                }
                plus.opacity = 1
            } else {
                plus.opacity = 0
            }
        }
    }
}

/// Vue à coordonnées retournées (y vers le bas), comme la barre.
final class VueRetournee: NSView {
    override var isFlipped: Bool {
        true
    }
}
