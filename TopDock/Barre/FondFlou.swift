import AppKit

/// Fond flou sous les pastilles : Liquid Glass (`NSGlassEffectView`) depuis macOS 26,
/// `NSVisualEffectView` avant, avec `--fond-repli` ou quand la transparence est réduite (voir
/// `VarianteFond`). Aucune teinte ni couleur de fond ajoutée.
///
/// Forme, selon la variante :
/// - **Verre, au repos** : le verre a la largeur de la rangée moins un pixel de chaque côté (`retraitCotes`), la
///   hauteur de la barre (`verticale`) et un rayon de 8 pt, sa vraie forme (liseré, réfraction, ombre). Pas de
///   masque sur ce fond (celui du conteneur de verre, `LisereAdouci`, ne fait qu'adoucir le liseré).
/// - **Verre, pendant un glissement** : la forme du verre ne change qu'à la mise en page de la vue
///   (ses calques internes, `CABackdropLayer` et `CASDFLayer`, sont posés à sa taille), elle ne suivrait
///   pas le ressort de la rangée. Le verre suit donc à chaque image le cadre affiché de la rangée
///   (`calqueSuivi`, horloge d'images de la vue, seulement pendant le glissement), sans masque. Avant,
///   un masque posé sur ce fond, ancêtre du verre, le faisait rendre hors écran (ombre et liseré coupés)
///   et le verre agrandi d'un coup à l'union du départ et de l'arrivée se recomposait en entier, puis
///   encore au retrait du masque : toute la barre avait un spasme quand le « + » apparaissait. À la fin,
///   le verre est recalé sur la rangée (`cadreVerre`).
/// - **Repli** : `NSVisualEffectView` couvre toute la barre, découpé en permanence par le masque
///   posé sur son calque, comme avant Liquid Glass.
///
/// Retournée comme la barre, l'effet du repli aussi (`EffetVisuelRetourne`) : le masque et le verre sont placés dans
/// le même repère que la rangée (sans écart d'un point quand la hauteur de la barre de menus est impaire).
@MainActor
final class FondFlou: NSView {
    nonisolated static let rayon: CGFloat = 8

    /// Rayon des coins de ce fond (celui de la barre par défaut ; plus grand pour le panneau des aperçus).
    let rayonCoins: CGFloat

    /// Vue qui floute : `NSGlassEffectView` ou `NSVisualEffectView`.
    private(set) var effet: NSView
    /// Vue dont l'apparence (clair ou sombre) est celle du fond : le contenu du verre, ou l'effet.
    private(set) var vueApparence: NSView
    /// Calque arrondi animé par les ressorts de la rangée.
    let masque: CALayer
    /// Cadre de la rangée, dans le repère de cette vue.
    private(set) var cadre: CGRect = .zero
    /// Vrai entre le début d'un glissement du verre et son recalage.
    private(set) var glissementEnCours = false
    /// Calque dont le verre suit le cadre affiché pendant un glissement (la rangée de la barre), dans le
    /// repère de cette vue. Sans lui, le verre ne glisse pas : il prend aussitôt son cadre d'arrivée.
    weak var calqueSuivi: CALayer?
    /// Horloge d'images du glissement du verre ; `nil` hors glissement (rien ne tourne au repos).
    private(set) var lienImages: CADisplayLink?
    /// Début du glissement du verre (borne de sécurité `dureeMaxSuivi`).
    private var debutSuivi: CFTimeInterval = 0
    /// Cadre affiché de la rangée à l'image précédente, pour viser celle qui vient.
    private var dernierAffiche: (temps: CFTimeInterval, cadre: CGRect)?
    /// Au-delà, le verre est recalé même si la rangée glisse encore (l'horloge s'arrête toujours).
    static let dureeMaxSuivi: CFTimeInterval = 1
    /// L'apparence réelle du fond a changé (les couleurs des pastilles doivent la suivre).
    var apparenceChangee: (() -> Void)?
    /// Le verre a bougé ou changé de variante (son liseré adouci le suit, `LisereAdouci`).
    var verreChange: (() -> Void)?
    /// Haut et bas du verre de la barre, dans le repère de cette vue (`ParametresMiseEnPage.verticale`) : ceux de la
    /// barre de menus, pas ceux de la rangée, qui peut en déborder. `nil` (bosses, bulle, aperçus) : ceux du cadre
    /// posé, le bas coupé d'un pixel (`sousLaBarre`).
    var verticale: ClosedRange<CGFloat>?
    /// En repli, seuls les coins du bas sont arrondis (verre d'une pastille étendue, qui sort du bas de la
    /// barre : arrondi en haut, il y laisserait deux encoches). Le verre se fond, lui, dans celui de la barre.
    var coinsDuBasSeuls = false {
        didSet { arrondirCoins() }
    }

    private let version: OperatingSystemVersion
    private let arguments: [String]
    private var observationApparence: NSKeyValueObservation?

    /// Réglages d'accessibilité de l'affichage ; appliqués sans animation, comme le flou.
    var accessibilite: AccessibiliteAffichage = .standard {
        didSet {
            guard accessibilite != oldValue else { return }
            let voulue = VarianteFond.choisir(version: version, arguments: arguments, accessibilite: accessibilite)
            if voulue != variante {
                remplacerEffet(voulue)
            }
        }
    }

    /// Variante réellement affichée (le verre demande macOS 26 à l'exécution).
    var variante: VarianteFond {
        effet is NSVisualEffectView ? .effetVisuel : .verreLiquide
    }

    /// Thème réel du fond.
    var sombre: Bool {
        vueApparence.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    init(
        masque: CALayer,
        rayon: CGFloat = FondFlou.rayon,
        version: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion,
        arguments: [String] = CommandLine.arguments
    ) {
        self.masque = masque
        rayonCoins = rayon
        masque.cornerRadius = rayon
        self.version = version
        self.arguments = arguments
        let variante = VarianteFond.choisir(version: version, arguments: arguments, accessibilite: .standard)
        (effet, vueApparence) = Self.creerEffet(variante, rayon: rayon)
        super.init(frame: .zero)
        wantsLayer = true
        installerEffet()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) n'est pas pris en charge")
    }

    override var isFlipped: Bool {
        true
    }

    // MARK: - Forme

    /// Cadre du fond tel qu'il s'affiche, dans le repère de cette vue : verre liquide, celui du verre (posé
    /// à chaque image pendant un glissement, coupé au bas de la barre) ; en repli, celui du masque coupé par la
    /// vue, sa présentation pendant un glissement seulement (hors glissement, elle n'a pas encore vu un
    /// changement fait dans la transaction en cours).
    var cadreAffiche: CGRect {
        guard variante == .effetVisuel else { return effet.frame }
        let glisse = masque.animationKeys()?.contains { $0.hasPrefix("glissement.") } == true
        let affiche = glisse ? masque.presentation() ?? masque : masque
        return affiche.frame.intersection(bounds)
    }

    /// Place le fond sous la rangée. `anime` : glissement avec le ressort de la rangée.
    func placer(_ nouveau: CGRect, anime: Bool) {
        // Au repos, le verre a le cadre précédent (pendant un glissement, ce départ ne sert pas).
        let depart = cadre
        cadre = nouveau
        switch variante {
        case .effetVisuel:
            changerCalques(anime: anime) { masque.frame = cadreVerre(nouveau) }
        case .verreLiquide:
            // Première mise en place : pas de glissement depuis un cadre vide.
            // Sans rangée à suivre, pas de glissement : le verre prend aussitôt son cadre.
            guard anime, !depart.isEmpty, depart != nouveau || glissementEnCours, calqueSuivi != nil else {
                reposer()
                return
            }
            suivre()
        }
    }

    /// Décale le fond avec la rangée (la fenêtre change de taille autour d'elle), sans saut.
    func decaler(_ dx: CGFloat) {
        cadre.origin.x += dx
        changerCalques(anime: false) { masque.position.x += dx }
        if variante == .verreLiquide {
            effet.frame.origin.x += dx
            dernierAffiche?.cadre.origin.x += dx
            verreChange?()
        }
    }

    /// Glissement du verre : il garde pour l'instant le cadre affiché (celui du départ), puis suit la
    /// rangée à chaque image. Un glissement qui en remplace un autre garde la même horloge.
    private func suivre() {
        glissementEnCours = true
        debutSuivi = CACurrentMediaTime()
        guard lienImages == nil else { return }
        dernierAffiche = nil
        let lien = displayLink(target: self, selector: #selector(imageSuivante(_:)))
        lien.add(to: .main, forMode: .common)
        lienImages = lien
    }

    @objc private func imageSuivante(_ lien: CADisplayLink) {
        suivreImage(maintenant: CACurrentMediaTime(), vise: lien.targetTimestamp)
    }

    /// Une image du glissement du verre (horloge d'images, ou tests) : le verre prend le cadre que la
    /// rangée aura à l'image `vise`, ou se recale si elle ne glisse plus.
    func suivreImage(maintenant: CFTimeInterval, vise: CFTimeInterval) {
        guard glissementEnCours, let calque = calqueSuivi,
              calque.animationKeys()?.contains(where: { $0.hasPrefix("glissement.") }) == true,
              maintenant - debutSuivi < Self.dureeMaxSuivi
        else {
            reposer()
            return
        }
        let affiche = (calque.presentation() ?? calque).frame
        let vu = Self.cadreVise(
            affiche: affiche,
            precedent: dernierAffiche,
            maintenant: maintenant,
            vise: vise,
            arrivee: calque.frame
        )
        dernierAffiche = (maintenant, affiche)
        // Bords sur les pixels de l'écran (pas de verre flou entre deux pixels), rien posé s'il n'a pas changé.
        let aligne = cadreVerre(window == nil ? vu : backingAlignedRect(vu, options: .alignAllEdgesNearest))
        if effet.frame != aligne {
            effet.frame = aligne
            verreChange?()
        }
    }

    /// Cadre de la rangée à l'image `vise` : son cadre affiché `maintenant`, prolongé de sa vitesse depuis
    /// l'image précédente (le verre posé maintenant ne s'affiche qu'à l'image suivante : il ne traîne pas
    /// derrière le « + »). Chaque bord reste entre son affichage et son arrivée : les ressorts de la barre
    /// n'ont pas de rebond, le verre ne dépasse jamais l'arrivée.
    nonisolated static func cadreVise(
        affiche: CGRect,
        precedent: (temps: CFTimeInterval, cadre: CGRect)?,
        maintenant: CFTimeInterval,
        vise: CFTimeInterval,
        arrivee: CGRect
    ) -> CGRect {
        guard let precedent, maintenant > precedent.temps, vise > maintenant else { return affiche }
        let facteur = CGFloat((vise - maintenant) / (maintenant - precedent.temps))
        func prolonger(_ bord: (CGRect) -> CGFloat) -> CGFloat {
            let ici = bord(affiche)
            let fin = bord(arrivee)
            let prolonge = ici + (ici - bord(precedent.cadre)) * facteur
            return min(max(prolonge, min(ici, fin)), max(ici, fin))
        }
        let gauche = prolonger(\.minX)
        let haut = prolonger(\.minY)
        return CGRect(
            x: gauche,
            y: haut,
            width: max(0, prolonger(\.maxX) - gauche),
            height: max(0, prolonger(\.maxY) - haut)
        )
    }

    /// Fin du glissement en cours, verre recalé aussitôt (barre retirée, masquée ou remplacée) :
    /// l'horloge d'images, qui retient cette vue, est arrêtée.
    func arreterGlissement() {
        guard glissementEnCours || lienImages != nil else { return }
        reposer()
    }

    /// Retirée de sa fenêtre (ou fenêtre fermée) : l'horloge ne recevrait plus d'images et retiendrait
    /// la vue pour toujours.
    override func viewWillMove(toWindow fenetre: NSWindow?) {
        super.viewWillMove(toWindow: fenetre)
        if fenetre == nil {
            arreterGlissement()
        }
    }

    /// Verre au repos : sa vraie forme, sur la rangée, sans masque ; plus d'horloge d'images.
    private func reposer() {
        lienImages?.invalidate()
        lienImages = nil
        dernierAffiche = nil
        glissementEnCours = false
        layer?.mask = nil
        // Rien de réécrit s'il n'a pas changé : la loupe recale le verre à chaque mouvement de la souris.
        let pose = cadreVerre(cadre)
        changerCalques(anime: false) { masque.frame = pose }
        if effet.frame != pose {
            effet.frame = pose
        }
        if #available(macOS 26, *), let verre = effet as? NSGlassEffectView, verre.cornerRadius != rayonCoins {
            verre.cornerRadius = rayonCoins
        }
        verreChange?()
    }

    /// Cadre du verre (du masque en repli) sous la rangée de cadre `cadre` : la hauteur de la barre (`verticale`), et
    /// la largeur de la rangée moins `retraitCotes` de chaque côté, ses bords sur les pixels de l'écran ; sans
    /// `verticale`, le cadre, coupé au bas de la vue (`sousLaBarre`).
    ///
    /// Bords sur les pixels : à cheval sur deux, le liseré des bouts s'épaississait et s'amincissait d'un pixel
    /// pendant que la loupe étirait la rangée.
    func cadreVerre(_ cadre: CGRect) -> CGRect {
        guard let verticale else { return sousLaBarre(cadre) }
        let cotes = (window == nil ? cadre : backingAlignedRect(cadre, options: .alignAllEdgesNearest))
            .insetBy(dx: retraitCotes, dy: 0)
        return CGRect(
            x: cotes.minX,
            y: verticale.lowerBound,
            width: max(0, cotes.width),
            height: verticale.upperBound - verticale.lowerBound
        )
    }

    /// Ce que le verre de la barre laisse de la rangée de chaque côté (`cadreVerre`) : un pixel en verre liquide, rien
    /// ailleurs. Son liseré, dessiné un pixel hors du verre, reste ainsi dans la fenêtre : au repos, elle a la largeur
    /// de la rangée, et coupait le liseré des deux bouts (sauf leurs coins arrondis, comme s'il manquait un morceau de
    /// chaque côté), qui revenait quand la loupe agrandit la fenêtre. Le repli n'a pas de liseré.
    var retraitCotes: CGFloat {
        guard verticale != nil, variante == .verreLiquide else { return 0 }
        return 1 / (window?.backingScaleFactor ?? 2)
    }

    /// Le verre dessine son liseré un pixel hors de son cadre. Au repos, le bas de la fenêtre le coupe ;
    /// fenêtre agrandie (loupe, bulle), il formait un trait gris sous la barre de menus, sur la fenêtre
    /// collée en haut de l'écran. Le bas du verre reste donc un pixel au-dessus du bas de la barre.
    func sousLaBarre(_ cadre: CGRect) -> CGRect {
        guard variante == .verreLiquide, bounds.height > 0 else { return cadre }
        let bas = bounds.maxY - 1 / (window?.backingScaleFactor ?? 2)
        guard cadre.maxY > bas else { return cadre }
        var coupe = cadre
        coupe.size.height = max(0, bas - cadre.minY)
        return coupe
    }

    // MARK: - Variante

    private static func creerEffet(_ variante: VarianteFond, rayon: CGFloat) -> (effet: NSView, apparence: NSView) {
        if variante == .verreLiquide, #available(macOS 26, *) {
            let verre = NSGlassEffectView()
            verre.style = .regular
            verre.tintColor = nil
            verre.cornerRadius = rayon
            // Vide : il ne sert qu'à lire l'apparence que le verre donne à son contenu.
            let contenu = NSView()
            verre.contentView = contenu
            return (verre, contenu)
        }
        let effet = EffetVisuelRetourne()
        effet.material = .menu
        effet.blendingMode = .behindWindow
        effet.state = .active
        return (effet, effet)
    }

    /// Coins arrondis du masque, dans le repère de l'effet qu'il découpe (celui de sa vue : retournée, le bas y est en
    /// `maxY`).
    private func arrondirCoins() {
        let bas: CACornerMask = effet.isFlipped
            ? [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            : [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        let haut: CACornerMask = effet.isFlipped
            ? [.layerMinXMinYCorner, .layerMaxXMinYCorner]
            : [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        let voulus = coinsDuBasSeuls ? bas : bas.union(haut)
        if masque.maskedCorners != voulus {
            masque.maskedCorners = voulus
        }
    }

    private func installerEffet() {
        effet.wantsLayer = true
        addSubview(effet)
        arrondirCoins()
        if variante == .effetVisuel {
            effet.frame = bounds
            effet.autoresizingMask = [.width, .height]
            changerCalques(anime: false) { masque.frame = cadreVerre(cadre) }
            effet.layer?.mask = masque
        } else {
            effet.autoresizingMask = []
            reposer()
        }
        observationApparence = vueApparence.observe(\.effectiveAppearance) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.apparenceChangee?() }
        }
    }

    private func remplacerEffet(_ voulue: VarianteFond) {
        observationApparence = nil
        effet.layer?.mask = nil
        layer?.mask = nil
        lienImages?.invalidate()
        lienImages = nil
        glissementEnCours = false
        effet.removeFromSuperview()
        (effet, vueApparence) = Self.creerEffet(voulue, rayon: rayonCoins)
        // Pas d'appel à `apparenceChangee` : le remplacement vient de `BarreVue.colorer`, qui relit
        // l'apparence du nouveau fond juste après.
        installerEffet()
        verreChange?()
    }
}

/// Effet du repli, retourné comme `FondFlou` : son masque (`FondFlou.masque`) est posé dans le repère de la rangée,
/// y vers le bas. Non retourné, il découpait l'effet le haut en bas : le pixel laissé sous le verre passait au-dessus,
/// et son bas sur celui de la barre de menus.
private final class EffetVisuelRetourne: NSVisualEffectView {
    override var isFlipped: Bool {
        true
    }
}

extension CALayer {
    /// Masque arrondi du fond, animé avec le même ressort que la rangée : il la suit à chaque image
    /// (`maskImage` serait étiré sur tout le fond et ne suivrait pas le glissement).
    static func masqueFond(_ ressorts: Ressorts) -> CALayer {
        let masque = CALayer.barre(ressorts)
        masque.backgroundColor = .black
        masque.cornerRadius = FondFlou.rayon
        return masque
    }
}

extension EtatCouleurs {
    /// Même état, avec la palette du thème réel du fond de la barre (pas seulement celui de l'app)
    /// et l'atténuation bornée par cette palette (« Augmenter le contraste »).
    func recale(sombre: Bool) -> EtatCouleurs {
        var etat = self
        etat.couleurs = couleurs.adaptees(sombre: sombre)
        etat.attenuation = etat.couleurs.attenuation(attenuation)
        return etat
    }
}
