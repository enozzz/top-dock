import AppKit

// MARK: - Languettes des aperçus

/// Côté de l'écran où une rangée de miniatures est coupée.
enum CoteBord: String, Sendable {
    case gauche, droite
}

/// Languette posée sur un bord de l'écran tant que des aperçus restent cachés de ce côté, avec son chevron.
/// Elle laisse passer la souris : `ApercusVue` la suit et lui transmet les clics, y compris interceptés.
final class VueLanguette: NSView {
    static let largeur: CGFloat = 20
    /// Durée de l'apparition et de la disparition.
    static let duree: CFTimeInterval = 0.15
    /// Rayon de ses coins intérieurs ; les extérieurs suivent ceux du panneau.
    static let rayonInterieur: CGFloat = 6

    let cote: CoteBord
    var appui: (() -> Void)?
    var survolee = false {
        didSet {
            needsDisplay = true
        }
    }

    /// À l'écran pour la souris et VoiceOver, même pendant son fondu (elle n'est jamais cachée pour AppKit).
    private(set) var montree = false

    init(cote: CoteBord) {
        self.cote = cote
        super.init(frame: CGRect(x: 0, y: 0, width: Self.largeur, height: 64))
        wantsLayer = true
        alphaValue = 0
    }

    /// Paraît ou disparaît par son bord, vite ; avec « Réduire les animations », un fondu seul.
    func montrer(_ voulue: Bool, reduit: Bool) {
        guard voulue != montree else { return }
        montree = voulue
        NSAnimationContext.runAnimationGroup { contexte in
            contexte.duration = Self.duree
            animator().alphaValue = voulue ? 1 : 0
        }
        layer?.removeAnimation(forKey: "glissement")
        guard !reduit else { return }
        let dehors = cote == .gauche ? -Self.largeur : Self.largeur
        let glissement = CABasicAnimation(keyPath: "transform.translation.x")
        glissement.fromValue = voulue ? dehors : 0
        glissement.toValue = voulue ? 0 : dehors
        glissement.duration = Self.duree
        glissement.timingFunction = CAMediaTimingFunction(name: voulue ? .easeOut : .easeIn)
        layer?.add(glissement, forKey: "glissement")
    }

    /// Du haut au bas du panneau, collée à son bord : coins extérieurs du panneau, coins intérieurs doux.
    private func forme() -> NSBezierPath {
        let exterieur = ApercusVue.rayon
        let interieur = Self.rayonInterieur
        let (bord, milieu) = cote == .gauche ? (bounds.minX, bounds.maxX) : (bounds.maxX, bounds.minX)
        let chemin = NSBezierPath()
        chemin.move(to: CGPoint(x: bord, y: bounds.midY))
        chemin.appendArc(
            from: CGPoint(x: bord, y: bounds.maxY),
            to: CGPoint(x: milieu, y: bounds.maxY),
            radius: exterieur
        )
        chemin.appendArc(
            from: CGPoint(x: milieu, y: bounds.maxY),
            to: CGPoint(x: milieu, y: bounds.midY),
            radius: interieur
        )
        chemin.appendArc(
            from: CGPoint(x: milieu, y: bounds.minY),
            to: CGPoint(x: bord, y: bounds.minY),
            radius: interieur
        )
        chemin.appendArc(
            from: CGPoint(x: bord, y: bounds.minY),
            to: CGPoint(x: bord, y: bounds.midY),
            radius: exterieur
        )
        chemin.close()
        return chemin
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    override func hitTest(_: NSPoint) -> NSView? {
        nil
    }

    override func draw(_: NSRect) {
        NSColor.labelColor.withAlphaComponent(survolee ? 0.45 : 0.25).setFill()
        forme().fill()
        let sens: CGFloat = cote == .gauche ? -1 : 1
        let chevron = NSBezierPath()
        chevron.move(to: CGPoint(x: bounds.midX - 2 * sens, y: bounds.midY + 7))
        chevron.line(to: CGPoint(x: bounds.midX + 2 * sens, y: bounds.midY))
        chevron.line(to: CGPoint(x: bounds.midX - 2 * sens, y: bounds.midY - 7))
        chevron.lineWidth = 2
        chevron.lineCapStyle = .round
        chevron.lineJoinStyle = .round
        NSColor.labelColor.setStroke()
        chevron.stroke()
    }

    override func isAccessibilityElement() -> Bool {
        montree
    }

    override func accessibilityRole() -> NSAccessibility.Role? {
        .button
    }

    override func accessibilityLabel() -> String? {
        cote == .gauche
            ? String(localized: "Aperçu précédent", comment: "VoiceOver: edge tab revealing the previous preview")
            : String(localized: "Aperçu suivant", comment: "VoiceOver: edge tab revealing the next preview")
    }

    override func accessibilityPerformPress() -> Bool {
        appui?()
        return true
    }
}

/// Les deux languettes du panneau, leur zone sensible et ce que la souris y fait.
@MainActor
final class LanguettesApercus {
    /// Largeur de la zone sensible, un peu plus grande que le dessin, sur toute la hauteur du panneau.
    static let largeurZone: CGFloat = 26

    let gauche = VueLanguette(cote: .gauche)
    let droite = VueLanguette(cote: .droite)
    /// Côtés où des aperçus attendent que leur pastille entre dans la barre : ils ont leur languette, même sans
    /// rien de coupé.
    var attente: Set<CoteBord> = []
    /// Étendue de l'écran : seul un panneau posé contre son bord retient la souris.
    var bornes: ClosedRange<CGFloat>?
    /// La souris poussée au-delà d'une languette y reste (réglage) ; sinon elle passe, sur un autre écran s'il y en a
    /// un, et quitte le panneau.
    var retient = true
    /// Languette sous la souris.
    private(set) var survolee: CoteBord?
    /// La souris arrive sur une languette, ou la quitte (`nil`).
    var survol: ((CoteBord?) -> Void)?
    var clic: ((CoteBord) -> Void)?
    /// La souris a vraiment bougé sur le panneau (pas une mise à jour due au glissement de la rangée).
    var mouvement: (() -> Void)?
    /// Côté où la souris est venue sur une languette, gardé tant qu'elle reste dans sa zone, même si la
    /// languette disparaît au dernier aperçu : elle y reste retenue.
    private(set) var retenue: CoteBord?
    /// « Réduire les animations ».
    var animationsReduites: () -> Bool = { false }
    /// Une languette a paru ou disparu, ou la souris n'y est plus retenue.
    var changement: (() -> Void)?
    /// La souris au-delà d'une languette y sera ramenée (mur hors du flux des événements) ; sinon, le mur l'a
    /// laissée passer en force.
    var rameneeApresCoup: () -> Bool = { true }

    private var vues: [VueLanguette] {
        [gauche, droite]
    }

    /// Languettes à montrer à VoiceOver.
    var visibles: [VueLanguette] {
        vues.filter(\.montree)
    }

    func installer(dans vue: NSView) {
        for languette in vues {
            vue.addSubview(languette)
            languette.setAccessibilityParent(vue)
            languette.appui = { [weak self, cote = languette.cote] in self?.clic?(cote) }
        }
    }

    /// Une languette de chaque côté où la bande cache encore des aperçus, ou, `avecAttente`, où d'autres
    /// attendent, aux couleurs du verre (`sombre`). Vrai si l'une a paru ou disparu.
    @discardableResult
    func placer(_ bande: BandeApercus?, avecAttente: Bool = true, dans bornes: CGRect, sombre: Bool) -> Bool {
        let largeur = VueLanguette.largeur
        let avant = (gauche.montree, droite.montree)
        let reduit = animationsReduites()
        let attendus = avecAttente ? attente : []
        gauche.montrer(bande?.resteAGauche == true || attendus.contains(.gauche), reduit: reduit)
        droite.montrer(bande?.resteADroite == true || attendus.contains(.droite), reduit: reduit)
        let apparence = NSAppearance(named: sombre ? .darkAqua : .aqua)
        gauche.appearance = apparence
        droite.appearance = apparence
        gauche.frame = CGRect(x: 0, y: bornes.minY, width: largeur, height: bornes.height)
        droite.frame = CGRect(x: bornes.maxX - largeur, y: bornes.minY, width: largeur, height: bornes.height)
        return avant != (gauche.montree, droite.montree)
    }

    /// Zone sensible d'une languette, affichée ou non : une bande sur toute la hauteur du panneau.
    private func zone(_ vue: VueLanguette) -> CGRect {
        CGRect(
            x: vue.cote == .gauche ? vue.frame.minX : vue.frame.maxX - Self.largeurZone,
            y: vue.frame.minY,
            width: Self.largeurZone,
            height: vue.frame.height
        )
    }

    /// Languette dont la zone sensible contient `point` (coordonnées de la vue du panneau).
    func cote(a point: NSPoint) -> CoteBord? {
        visibles.first { zone($0).contains(point) }?.cote
    }

    /// Côtés où la souris partie du panneau est retenue : une languette affichée, ou qui la retient encore, sur
    /// un panneau posé contre ce bord de l'écran (`corps` : le panneau à l'écran). Aucun sans `retient`.
    func cotesRetenus(corps: CGRect) -> Set<CoteBord> {
        guard retient else { return [] }
        var cotes = Set<CoteBord>()
        if gauche.montree || retenue == .gauche, bornes.map({ corps.minX <= $0.lowerBound + 0.5 }) ?? true {
            cotes.insert(.gauche)
        }
        if droite.montree || retenue == .droite, bornes.map({ corps.maxX >= $0.upperBound - 0.5 }) ?? true {
            cotes.insert(.droite)
        }
        return cotes
    }

    /// Languette que la souris a dépassée : `point` est à côté de `corps` (le panneau à l'écran), à sa
    /// hauteur, d'un côté qui la retient.
    func depassee(par point: CGPoint, corps: CGRect) -> CoteBord? {
        guard point.y >= corps.minY, point.y <= corps.maxY else { return nil }
        let cotes = cotesRetenus(corps: corps)
        if cotes.contains(.gauche), point.x < corps.minX {
            return .gauche
        }
        return cotes.contains(.droite) && point.x >= corps.maxX ? .droite : nil
    }

    /// Souris en `point`, ou sortie du panneau (`nil`).
    func survoler(_ point: NSPoint?) {
        let cote = point.flatMap(cote(a:))
        retenir(cote, souris: point)
        guard cote != survolee else { return }
        survolee = cote
        gauche.survolee = cote == .gauche
        droite.survolee = cote == .droite
        survol?(cote)
    }

    private func retenir(_ cote: CoteBord?, souris point: NSPoint?) {
        let dansSaZone = point
            .map { point in vues.contains { $0.cote == retenue && zone($0).contains(point) } } ?? false
        let nouvelle = cote ?? (dansSaZone ? retenue : nil)
        guard nouvelle != retenue else { return }
        retenue = nouvelle
        changement?()
    }

    /// Clic en `point` : vrai s'il était pour une languette.
    func cliquer(_ point: NSPoint) -> Bool {
        guard let cote = cote(a: point) else { return false }
        clic?(cote)
        return true
    }
}
