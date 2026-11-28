import AppKit

// MARK: - Logo mis en valeur sur son écran

/// Miniature d'un autre écran sous la souris : le logo de sa fenêtre n'en bouge pas, il grossit sur place
/// dans sa barre, comme sous la loupe, pour dire « cette miniature, c'est cette icône ». Une copie posée
/// devant la barre (qui ne se redispose donc pas), avec l'ombre des icônes posées ; elle grossit vers le bas,
/// comme la loupe. Transparent à la souris et aux clics, jamais au premier plan. Rien ne tourne au repos.
@MainActor
final class RepereLogoPanel: NSPanel {
    private let ressorts: Ressorts
    private let vue = VueRetournee()
    private var image: CALayer?
    /// Fenêtre de la miniature repérée, `nil` au repos (lu par le diagnostic et les tests).
    private(set) var fenetre: CGWindowID?
    /// Une nouvelle mise en valeur annule la fin d'un fondu en cours.
    private var generation = 0

    /// Taille minimale du logo (× le repos) : assez pour se voir, loupe petite ou coupée.
    static let agrandissementMin: CGFloat = 1.5
    /// Place gardée autour du logo pour son ombre.
    private static let marge: CGFloat = 8
    private static let duree: CFTimeInterval = 0.2

    init(ressorts: Ressorts) {
        self.ressorts = ressorts
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        ApercusPanel.configurer(self)
        ignoresMouseEvents = true
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        vue.wantsLayer = true
        vue.setAccessibilityElement(false)
        contentView = vue
    }

    /// Met en valeur `logo` pour la miniature de `fenetre` : il grossit de sa place jusqu'à `agrandissement`
    /// fois sa taille.
    func montrer(_ logo: LogoAligne, fenetre id: CGWindowID, agrandissement: CGFloat, icone: NSImage?) {
        retirer()
        generation += 1
        fenetre = id
        let cote = (logo.cadre.width * max(1, agrandissement)).rounded()
        let cadre = CGRect(x: logo.cadre.midX - cote / 2, y: logo.cadre.maxY - cote, width: cote, height: cote)
        let couvert = cadre.union(logo.cadre).insetBy(dx: -Self.marge, dy: -Self.marge).integral
        setFrame(couvert, display: false)
        orderFrontRegardless()
        let local = { (rect: CGRect) in
            CGRect(x: rect.minX - couvert.minX, y: couvert.maxY - rect.maxY, width: rect.width, height: rect.height)
        }
        let image = CALayer.barre(ressorts)
        image.preparerCommeLogo()
        image.contents = icone ?? logo.image.contents
        image.contentsScale = logo.image.contentsScale
        image.shadowColor = .black
        image.shadowOpacity = 0.35
        image.shadowRadius = 3
        image.shadowOffset = CGSize(width: 0, height: 1)
        changerCalques(anime: false) {
            image.frame = local(cadre)
            vue.layer?.addSublayer(image)
        }
        self.image = image
        if ressorts.animationsReduites {
            fondu(image, de: 0, vers: 1)
        } else {
            grandir(image, depuis: local(logo.cadre))
        }
    }

    /// Le logo reprend sa place : la copie s'efface, puis la fenêtre s'en va.
    func cacher() {
        guard fenetre != nil else { return }
        fenetre = nil
        generation += 1
        let numero = generation
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.generation == numero else { return }
                self.retirer()
                self.orderOut(nil)
            }
        }
        if let image {
            fondu(image, de: image.opacity, vers: 0)
        }
        CATransaction.commit()
    }

    private func retirer() {
        changerCalques(anime: false) {
            image?.removeFromSuperlayer()
        }
        image = nil
    }

    /// Le calque part du cadre `depart` et grandit jusqu'au sien.
    private func grandir(_ calque: CALayer, depuis depart: CGRect) {
        let position = CABasicAnimation(keyPath: "position")
        position.fromValue = NSValue(point: CGPoint(x: depart.midX, y: depart.midY))
        let taille = CABasicAnimation(keyPath: "bounds.size")
        taille.fromValue = NSValue(size: depart.size)
        let groupe = CAAnimationGroup()
        groupe.animations = [position, taille]
        groupe.duration = Self.duree
        groupe.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
        calque.add(groupe, forKey: "grandir")
    }

    private func fondu(_ calque: CALayer, de depart: Float, vers fin: Float) {
        calque.opacity = fin
        let fondu = CABasicAnimation(keyPath: "opacity")
        fondu.fromValue = depart
        fondu.toValue = fin
        fondu.duration = 0.15
        calque.add(fondu, forKey: "fondu")
    }

    override var canBecomeKey: Bool {
        false
    }

    override var canBecomeMain: Bool {
        false
    }
}
