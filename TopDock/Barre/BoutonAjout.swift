import AppKit

/// Bouton « + » à droite des bureaux de l'écran survolé, pendant un survol : un clic crée un bureau sur
/// cet écran. Petite pastille de la même famille (fond arrondi, couleur des pastilles) ; il glisse avec
/// les ressorts de la barre, mais son opacité a son propre fondu, court et qui démarre fort. Il sort
/// de derrière la pastille qu'il suit, découpé par `decoupe` : rien de lui ne se voit à travers elle.
/// Sa place vient de `ParametresMiseEnPage.etendre`, à droite de cette pastille (ce qui la suit glisse) :
/// la pastille sous la souris ne bouge pas, et hors survol il n'existe pas (aucune place réservée, aucune
/// zone sensible).
@MainActor
final class BoutonAjout {
    /// Clic sur le bouton (reçu par la fenêtre de la barre ou intercepté avant elle).
    var clic: (() -> Void)?
    /// Fond arrondi, sous-calque de `decoupe` (il suit la rangée à chaque image).
    let fond: CALayer
    /// Découpe du « + », sous-calque de la rangée : elle commence au bord droit de la pastille qu'il suit
    /// (`place.x - ecartPastilles`). À l'apparition, le « + » part de derrière cette pastille et glisse
    /// vers sa place : la partie encore sous la pastille est coupée, et son fondu peut démarrer fort sans
    /// que la croix se voie à travers le fond translucide de la pastille.
    let decoupe: CALayer
    /// Les deux traits du « + » (plus nets qu'un texte).
    private let traits: [CALayer]
    private weak var rangee: CALayer?
    let ressorts: Ressorts
    /// Place dans la barre ; `nil` hors survol.
    private(set) var place: PlaceBoutonAjout?
    /// Bureau de la pastille qu'il suit : il en change quand la souris passe aux bureaux d'un autre écran.
    private(set) var suivie: UInt64?
    /// Il suit la dernière pastille de la rangée : sa zone va jusqu'au bord droit de la rangée.
    private(set) var dernier = true
    /// Dernières couleurs reçues de la barre.
    private(set) var etat: EtatCouleurs?
    /// Vue de la barre, pour l'infobulle « Nouveau bureau ».
    weak var vue: NSView?
    private var infobulle: NSView.ToolTipTag?
    /// Zone et texte de l'infobulle posée : reposée seulement s'ils changent (pas à chaque image de la loupe).
    /// AppKit ne retient pas le texte qu'on lui donne : gardé ici, il vit aussi longtemps qu'elle.
    private(set) var infobullePosee: (zone: CGRect, texte: NSString)?
    /// Rang de la pastille que la souris vient de quitter pour le « + » et qui reste survolée
    /// (`BarreVue.pastilleGardeeSurLePlus`) ; `nil` ailleurs. Changé par `garder`.
    private(set) var gardee: Int?
    var gardeeChangee: ((Int?) -> Void)?
    /// La souris bouge sur la pastille de ce rang, qu'elle survolait déjà (`BarreVue.noterSurvol`) : un « + » qui
    /// attendait qu'elle y soit au repos peut la suivre (`BarresController.reprendreAjoutDiffere`).
    var mouvementSurPastille: ((Int) -> Void)?

    /// Change la pastille gardée, et le signale (`gardeeChangee`) ; pas quand seul son rang change au milieu d'une
    /// disposition (`BarreVue.suivreRangs`) : c'est la même pastille, et le contrôleur n'a pas fini de l'appliquer.
    func garder(_ rang: Int?, signaler: Bool = true) {
        guard rang != gardee else { return }
        gardee = rang
        if signaler {
            gardeeChangee?(rang)
        }
    }

    /// La souris est sur lui (`survoler`) : son fond s'éclaircit comme celui d'une pastille survolée,
    /// sans descendre.
    private(set) var survole = false

    /// La souris arrive sur lui ou le quitte : même fondu que la teinte d'une pastille survolée.
    func survoler(_ dessus: Bool) {
        guard dessus != survole else { return }
        survole = dessus
        guard visible, let etat else { return }
        // Seuls le fond et le signe changent : pas de ressort pour rien sur la bordure.
        changerCalques(anime: true) { teinter(etat) }
    }

    /// Grisé (16 bureaux sur l'écran : macOS n'en crée pas davantage) ; le clic montre la limite.
    var grise = false {
        didSet {
            guard grise != oldValue else { return }
            changerCalques(anime: false) { traits.forEach { $0.opacity = grise ? 0.35 : 1 } }
        }
    }

    /// Effacé avant la fin du survol (souris sortie de la barre affichée mais encore dans la fenêtre, qui
    /// couvre l'union d'un glissement) : seule l'opacité tombe. Sa place, sa zone et son élément
    /// d'accessibilité restent, car l'état est bref : au plus 100 ms jusqu'à la vérification suivante de
    /// `sortir`, qui finit le survol (la disposition suit alors, sans saut) ou le ramène. Effacé, il
    /// ignore les clics (`cliquer`) : on ne clique pas sur ce qu'on ne voit plus.
    var estompe = false {
        didSet {
            guard estompe != oldValue, place != nil else { return }
            fondre(vers: estompe ? 0 : 1, anime: true)
        }
    }

    static let texteInfobulle = String(
        localized: "Nouveau bureau",
        comment: "Tooltip of the + button: create a desktop (Space)"
    )

    /// Numéro de l'écran des bureaux qu'il suit quand ce n'est pas celui de la barre (bureaux unifiés) : il y crée
    /// le bureau, et son infobulle et VoiceOver le disent.
    var numeroEcran: Int?

    /// Infobulle et nom pour VoiceOver.
    var texte: String {
        numeroEcran.map {
            String(
                localized: "Nouveau bureau sur l'écran \($0)",
                comment: "Tooltip of the + button following another display's desktops; %lld: display number"
            )
        } ?? Self.texteInfobulle
    }

    /// Fondu d'apparition : court, et la courbe monte vite (38 % dès la première image).
    static let dureeApparition: CFTimeInterval = 0.15
    /// Fondu de disparition : plus court encore (la moitié effacée dès la première image).
    static let dureeDisparition: CFTimeInterval = 0.1
    /// Courbe des deux fondus : forte pente au départ, arrivée douce.
    static var courbeFondu: CAMediaTimingFunction {
        CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.4, 1)
    }

    /// Fin du glissement en cours (comme les zones des pastilles de `BarreVue`).
    private var finGlissement: Date = .distantPast
    /// Décalage du bord gauche du « + » donné par la vague de la loupe (`BarreVue.etendreRangee`) : celui du bord
    /// droit de la pastille qu'il suit, à qui il reste collé.
    private(set) var decalageVague: CGFloat = 0
    /// Largeur ajoutée à son fond par la vague : entre deux pastilles, la place que la
    /// rangée étirée fait entre elles, pour rester collé aux deux ; le signe garde sa taille, au milieu du fond.
    private(set) var elargissementVague: CGFloat = 0

    /// Épaisseur et longueur des traits du « + ».
    static let epaisseurTrait: CGFloat = 1.5
    static let longueurTrait: CGFloat = 10

    /// `sous` : le « + » sous lequel il se place dans la rangée (ceux des autres bureaux, `PlusGardes`, au même
    /// niveau que celui de la barre, sous les pastilles).
    init(ressorts: Ressorts, rangee: CALayer, sous: CALayer? = nil) {
        self.ressorts = ressorts
        let fond = CALayer.barre(ressorts)
        // Sans animation : un fondu lancé à la création serait encore lu comme l'opacité affichée par la
        // première apparition s'il venait tout de suite (tests).
        changerCalques(anime: false) {
            fond.cornerRadius = 6
            fond.opacity = 0
        }
        self.fond = fond
        decoupe = .barre(ressorts)
        decoupe.masksToBounds = true
        traits = [CALayer.barre(ressorts), CALayer.barre(ressorts)]
        for trait in traits {
            trait.cornerRadius = Self.epaisseurTrait / 2
            fond.addSublayer(trait)
        }
        self.rangee = rangee
        decoupe.addSublayer(fond)
        if let sous {
            rangee.insertSublayer(decoupe, below: sous)
        } else {
            rangee.addSublayer(decoupe)
        }
    }

    var visible: Bool {
        place != nil
    }

    /// Place le bouton d'après la disposition de la barre : il apparaît (en sortant de derrière la
    /// pastille qu'il suit, `suivie`, collé à son bord tel qu'il est affiché, dont `bordSuivi` donne les glissements
    /// en cours, `BarreVue.glissementsBord` ; sans `bordSuivi`, à sa place, en fondu) ou disparaît en fondu. Passé aux
    /// bureaux d'un autre écran, il réapparaît derrière leur dernière pastille, et son texte nomme cet écran.
    ///
    /// Un « + » prend la place d'un autre (`PlusGardes`) : `depuis`, ce que montrait celui qu'il remplace à sa
    /// nouvelle place, d'où il part sans apparition (et glisse avec sa pastille si elle glisse) ; `cede`, un autre
    /// le remplace à la sienne, il s'efface d'un coup. Rien ne se voit.
    func placer(
        _ disposition: DispositionBarre,
        suivie pastille: ContenuPastille?,
        parametres: ParametresMiseEnPage,
        bordSuivi: (() -> [CABasicAnimation])? = nil,
        anime: Bool,
        depuis relais: RelaisPlus? = nil,
        cede: Bool = false
    ) {
        let suivie = pastille?.bureau
        numeroEcran = pastille?.ecranAutre == nil ? nil : pastille?.numeroEcran
        let ailleurs = disposition.boutonAjout != nil && self.suivie != suivie
        let ancienne = ailleurs ? nil : place
        let repris = ailleurs ? relais : nil
        place = disposition.boutonAjout
        self.suivie = place == nil ? nil : suivie
        dernier = place?.dernier(disposition.pastilles.count) ?? true
        // « Réduire les animations » : pas de glissement, les zones sont celles de l'arrivée.
        finGlissement = anime && !ressorts.animationsReduites ? Date().addingTimeInterval(0.35) : .distantPast
        guard let place else {
            estompe = false
            survole = false
            // Caché, il ne suit plus la vague de la loupe : il repartira de sa place au repos.
            decalageVague = 0
            elargissementVague = 0
            if ancienne != nil {
                fondre(vers: 0, anime: anime && !cede)
            }
            return
        }
        if let repris {
            // Collé à la même pastille que celui qu'il remplace : la même vague.
            decalageVague = repris.decalage
            elargissementVague = repris.elargissement
        }
        let hauteur = parametres.hauteurPastille
        let bord = ParametresMiseEnPage.bordInterieur
        let ecart = parametres.ecartPastilles
        // Découpe du bord droit de la dernière pastille jusqu'au bord droit de la rangée ; le « + » y est à
        // `ecart` de son bord gauche. Elle suit la rangée (glissements additifs, comme les pastilles).
        let largeur = place.largeur + elargissementVague
        let cadreDecoupe = CGRect(
            x: place.x - ecart + decalageVague,
            y: 0,
            width: ecart + largeur + bord,
            height: hauteur + 2 * bord
        )
        let cadre = CGRect(x: ecart, y: bord, width: largeur, height: hauteur)
        if let repris {
            reprendre(repris, decoupe: cadreDecoupe, cadre: cadre, anime: anime)
            return
        }
        if ancienne == nil {
            apparaitre(bordSuivi: bordSuivi?(), decoupe: cadreDecoupe, cadre: cadre)
        }
        changerCalques(anime: anime) {
            decoupe.frame = cadreDecoupe
            fond.frame = cadre
            placerTraits(largeur: largeur, hauteur: hauteur)
        }
        // Une apparition part de zéro : l'opacité posée plus haut n'est pas encore dans la couche de présentation
        // (même transaction), qui dirait encore celle de l'ancienne place.
        fondre(vers: estompe ? 0 : 1, anime: anime, depuis: ancienne == nil ? 0 : nil)
    }

    /// Départ derrière la pastille qu'il suit : il en sort au lieu d'apparaître au loin. Sa découpe est posée au bord
    /// de cette pastille à l'arrivée et reprend ses glissements en cours (`glissements`) : elle reste sur son bord
    /// affiché pendant tout le chemin, que la pastille glisse en même temps (barre étendue au début du survol, autres
    /// écrans révélés, extension des logos) ou déjà avant. Le « + » y part caché sous la pastille et glisse jusqu'à sa
    /// place à mesure que la rangée lui fait de la place. Sans `glissements` (un « + » gardé, `PlusGardes`, qui ne
    /// passe pas `bordSuivi`), il est posé à sa place et n'apparaît qu'en fondu. Venu d'ailleurs, il repart de zéro.
    private func apparaitre(bordSuivi glissements: [CABasicAnimation]?, decoupe cadreDecoupe: CGRect, cadre: CGRect) {
        let depart = glissements == nil ? cadre.minX : -cadre.width
        oublierGlissements()
        survole = false
        oublierTeinte()
        changerCalques(anime: false) {
            fond.opacity = 0
            decoupe.frame = cadreDecoupe
            fond.frame = cadre.offsetBy(dx: depart - cadre.minX, dy: 0)
            placerTraits(largeur: cadre.width, hauteur: cadre.height)
        }
        // Sans animation (« Réduire les animations », mode performance), la pastille ne glisse pas : rien à reprendre.
        for glissement in glissements ?? [] {
            decoupe.add(glissement, forKey: "glissement.position.\(UUID().uuidString)")
        }
        colorer(anime: false)
    }

    /// Posé d'un coup, entier et sans teinte de survol, là où était le « + » qu'il remplace (`relais`), puis à sa
    /// place : si la pastille qu'il suit glisse, il glisse avec elle (même écart, même ressort), sinon rien ne bouge.
    private func reprendre(_ relais: RelaisPlus, decoupe cadreDecoupe: CGRect, cadre: CGRect, anime: Bool) {
        oublierGlissements()
        survole = false
        oublierTeinte()
        changerCalques(anime: false) {
            decoupe.frame = relais.decoupe
            fond.frame = relais.fond
            placerTraits(largeur: relais.fond.width, hauteur: relais.fond.height)
        }
        changerCalques(anime: anime) {
            decoupe.frame = cadreDecoupe
            fond.frame = cadre
            placerTraits(largeur: cadre.width, hauteur: cadre.height)
        }
        colorer(anime: false)
        fondre(vers: estompe ? 0 : 1, anime: false)
    }

    /// Ce qu'il montre, pour qu'un autre « + » prenne sa place sans que rien ne se voie ; `nil` s'il est caché.
    var relais: RelaisPlus? {
        guard visible else { return nil }
        return RelaisPlus(
            decoupe: decoupe.frame,
            fond: fond.frame,
            decalage: decalageVague,
            elargissement: elargissementVague
        )
    }

    /// Retiré de la rangée pour de bon (`PlusGardes` : son bureau n'est plus dans la barre).
    func retirer() {
        if let infobulle {
            vue?.removeToolTip(infobulle)
        }
        infobulle = nil
        infobullePosee = nil
        decoupe.removeFromSuperlayer()
    }

    /// Les glissements de son ancienne place s'ajouteraient au départ d'une apparition (animations additives) :
    /// il se verrait quelques images à travers la pastille qu'il suit.
    private func oublierGlissements() {
        for calque in [decoupe, fond] + traits {
            for cle in calque.animationKeys() ?? [] where cle.hasPrefix("glissement.") {
                calque.removeAnimation(forKey: cle)
            }
        }
    }

    /// Le fondu d'un survol quitté juste avant (`survoler`) le montrerait encore éclairé à sa nouvelle place, puis
    /// s'éteignant : la teinte arrive d'un coup, sans survol.
    private func oublierTeinte() {
        for calque in [fond] + traits {
            calque.removeAnimation(forKey: "backgroundColor")
        }
    }

    /// Le « + » déplacé de `decalage` par la vague de la loupe, avec la pastille qu'il suit, et son fond élargi de
    /// `elargissement` (avec le ressort de la barre au retour, `anime`) : le signe reste au milieu du fond.
    func suivreVague(_ decalage: CGFloat, elargissement: CGFloat = 0, anime: Bool) {
        let ecart = decalage - decalageVague
        let etirement = elargissement - elargissementVague
        guard ecart != 0 || etirement != 0 else { return }
        decalageVague = decalage
        elargissementVague = elargissement
        guard place != nil else { return }
        changerCalques(anime: anime) {
            decoupe.position.x += ecart + etirement / 2
            guard etirement != 0 else { return }
            decoupe.bounds.size.width += etirement
            fond.frame.size.width += etirement
            placerTraits(largeur: fond.frame.width, hauteur: fond.frame.height)
        }
    }

    /// Opacité du « + » vers `opacite`, en fondu depuis `depuis`, sinon depuis l'opacité affichée (une apparition
    /// interrompue repart d'où elle en est). Pas de ressort : il partirait à vitesse nulle. « Réduire les
    /// animations » garde ce fondu, déjà court (0,15 s au plus, comme les fondus de `Ressorts`).
    private func fondre(vers opacite: Float, anime: Bool, depuis: Float? = nil) {
        let affichee = depuis ?? (fond.presentation() ?? fond).opacity
        changerCalques(anime: false) { fond.opacity = opacite }
        guard anime, !ressorts.modePerformance, affichee != opacite else {
            fond.removeAnimation(forKey: Self.cleFondu)
            return
        }
        let fondu = CABasicAnimation(keyPath: "opacity")
        fondu.fromValue = affichee
        fondu.toValue = opacite
        fondu.duration = opacite > affichee ? Self.dureeApparition : Self.dureeDisparition
        fondu.timingFunction = Self.courbeFondu
        fond.add(fondu, forKey: Self.cleFondu)
    }

    /// Clé du fondu de l'opacité (celle que les ressorts auraient prise : un seul fondu à la fois).
    static let cleFondu = "opacity"

    private func placerTraits(largeur: CGFloat, hauteur: CGFloat) {
        Self.placer(traits, largeur: largeur, hauteur: hauteur)
    }

    /// Les deux traits d'un « + » au milieu de `largeur` × `hauteur`.
    static func placer(_ traits: [CALayer], largeur: CGFloat, hauteur: CGFloat) {
        guard traits.count == 2 else { return }
        let (epaisseur, longueur) = (epaisseurTrait, longueurTrait)
        traits[0].frame = CGRect(
            x: (largeur - longueur) / 2,
            y: (hauteur - epaisseur) / 2,
            width: longueur,
            height: epaisseur
        )
        traits[1].frame = CGRect(
            x: (largeur - epaisseur) / 2,
            y: (hauteur - longueur) / 2,
            width: epaisseur,
            height: longueur
        )
    }

    /// Couleurs de la barre : fond des pastilles non retenues (celui d'une pastille survolée sous la souris), signe de
    /// la couleur des numéros.
    /// Appliquées seulement quand le bouton est visible, sans animation (il est petit et bref).
    func colorer(_ etat: EtatCouleurs) {
        self.etat = etat
        if visible {
            colorer(anime: false)
        }
    }

    private func colorer(anime: Bool) {
        guard let etat else { return }
        let couleurs = etat.couleurs
        changerCalques(anime: anime) {
            fond.borderWidth = couleurs.bordure > 0 ? 1 : 0
            fond.borderColor = couleurs.couleur(couleurs.bordure, attenuation: etat.attenuation)
            teinter(etat)
        }
    }

    /// Fond et signe, survolés ou non : comme une pastille, le fond s'éclaircit et le signe passe à la couleur du
    /// texte d'une pastille survolée.
    private func teinter(_ etat: EtatCouleurs) {
        let couleurs = etat.couleurs
        let opacite = survole ? couleurs.survol : couleurs.fond
        fond.backgroundColor = couleurs.couleur(opacite, attenuation: etat.attenuation)
        let signe = couleurs.couleur(survole ? couleurs.texteActif : couleurs.texte, attenuation: etat.attenuation)
        for trait in traits {
            trait.backgroundColor = signe
        }
    }
}

// MARK: - Zone, infobulle et clics

extension BoutonAjout {
    /// Zone sensible en coordonnées de la vue (sur toute la hauteur de la barre de menus, jusqu'au
    /// milieu de l'écart avec la pastille suivante, ou jusqu'au bord droit de la barre), ou `nil` hors
    /// survol. Lue sur la rangée telle qu'elle est affichée : pendant un glissement, le clic vise le bouton
    /// vu sous la souris.
    func zone(hauteur: CGFloat) -> CGRect? {
        guard let place, let rangee else { return nil }
        let glisse = Date() < finGlissement
        let affichee = (glisse ? rangee.presentation() ?? rangee : rangee).frame
        let debut = affichee.minX + debutZone(affiche: glisse)
        // Au milieu de la rangée, la zone a la largeur du « + » (son fond, élargi par la loupe) et d'un écart (une
        // moitié de chaque côté). Le dernier va jusqu'au bord droit de la rangée, et au moins jusqu'au sien : la loupe
        // peut le pousser au-delà.
        let milieu = debut + place.largeur + elargissementVague + 2 * (place.x - place.debutZone)
        let fin = dernier ? max(affichee.maxX, milieu) : milieu
        return CGRect(x: debut, y: 0, width: max(0, fin - debut), height: hauteur)
    }

    /// Fin de la zone de la dernière pastille dans la rangée affichée (de largeur `largeur`) : le début
    /// de la zone du bouton tel qu'il est affiché s'il la suit, sinon le bord droit de la rangée.
    func finZonesPastilles(rangeeAffichee largeur: CGFloat) -> CGFloat {
        guard place != nil, dernier else { return largeur }
        return debutZone(affiche: Date() < finGlissement)
    }

    /// Début de la zone du bouton dans la rangée : jamais dans la partie coupée sous la pastille qu'il suit (le
    /// « + » qui en sort), au plus tôt à mi-écart après elle, d'après la découpe affichée.
    private func debutZone(affiche: Bool) -> CGFloat {
        guard let place else { return 0 }
        let decoupeLue = affiche ? decoupe.presentation() ?? decoupe : decoupe
        // `fond.frame.minX` (modèle) : place d'arrivée du « + » dans la découpe, l'écart après la pastille.
        let debut = max(cadreDansRangee(affiche: affiche).minX, decoupeLue.frame.minX + fond.frame.minX)
        return debut - (place.x - place.debutZone)
    }

    /// Cadre du « + » dans la rangée : affiché (présentation, pendant un glissement) ou d'arrivée.
    func cadreDansRangee(affiche: Bool) -> CGRect {
        let (fondLu, decoupeLue) = affiche
            ? (fond.presentation() ?? fond, decoupe.presentation() ?? decoupe)
            : (fond, decoupe)
        return fondLu.frame.offsetBy(dx: decoupeLue.frame.minX, dy: decoupeLue.frame.minY)
    }

    /// Infobulle « Nouveau bureau » (`texte`) sur la zone du bouton (après chaque changement des zones).
    func placerInfobulle(hauteur: CGFloat) {
        let voulue = vue == nil ? nil : zone(hauteur: hauteur).map { (zone: $0, texte: texte as NSString) }
        if let voulue, let posee = infobullePosee, infobulle != nil, posee.zone == voulue.zone,
           posee.texte == voulue.texte
        {
            return
        }
        if let infobulle {
            vue?.removeToolTip(infobulle)
            self.infobulle = nil
        }
        infobullePosee = voulue
        guard let vue, let voulue else { return }
        infobulle = vue.addToolTip(voulue.zone, owner: voulue.texte, userData: nil)
    }

    /// Vrai si `point` (coordonnées de la vue) est sur le bouton, bord haut compris.
    func contient(_ point: NSPoint, hauteur: CGFloat) -> Bool {
        guard point.y >= 0, point.y <= hauteur, let zone = zone(hauteur: hauteur) else { return false }
        return point.x >= zone.minX && point.x < zone.maxX
    }

    /// Souris à `point` (coordonnées de la vue) : effacé, le « + » revient dès ce mouvement si elle est sur
    /// lui (sans attendre la vérification de la sortie, 100 ms au plus). Sur une pastille, `entrer` s'en
    /// charge.
    func ramener(sous point: NSPoint, hauteur: CGFloat, surUnePastille: Bool) {
        if estompe, !surUnePastille, contient(point, hauteur: hauteur) {
            estompe = false
        }
    }

    /// Clic à `point` : vrai s'il était pour le bouton (le clic est alors traité).
    func cliquer(a point: NSPoint, hauteur: CGFloat) -> Bool {
        guard !estompe, contient(point, hauteur: hauteur) else { return false }
        clic?()
        return true
    }
}
