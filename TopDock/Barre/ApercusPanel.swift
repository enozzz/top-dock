import AppKit

/// Ce qu'une miniature montre : la fenêtre, son titre, l'icône de son app et sa dernière capture.
struct ElementApercu {
    let fenetre: Fenetre
    var titre: String
    let icone: NSImage?
    var capture: CaptureFenetre?
}

/// Ce que le panneau montre : les miniatures, leur place, les fenêtres non montrées et l'app.
struct ContenuApercus {
    let elements: [ElementApercu]
    let disposition: DispositionApercus
    /// Fenêtres non montrées (« +N »).
    let reste: Int
    let nomApp: String
    /// Nom du groupe en tête du panneau (aperçu groupé).
    var entete: String?
    /// Légende sous le cadre commun d'un groupe, quand aucune fenêtre n'est survolée.
    var legende: String?
    /// Bureau en miniature : réglages de l'écart des fenêtres, et maintien de la fenêtre visée.
    var superposition = OptionsSuperposition()
    /// Groupe de chaque fenêtre (cadre commun, écart d'un bloc), teinte de chaque groupe ; fenêtres de la
    /// même app mises en valeur avec celle survolée (réglage).
    var groupes: [Int?] = []
    var couleursGroupes: [Int: CouleurGroupe] = [:]
    var memeApp = false
    /// Bureau réduit : le fond d'écran sous les fenêtres ; et le bouton « Modifier le groupe ».
    var fond: CGImage?
    var edition = true
    /// Un seul bureau montré, le panneau est son fond (`nil` : autre chose, ou des bureaux côte à côte).
    var bureauSeul: UInt64?
    /// Bureau de la pastille survolée : côte à côte, sa case s'écarte dès la pastille (réglage).
    var bureauPastille: UInt64?
    /// Bureaux en miniature : loupe de la fenêtre visée et assombrissement de ce qui ne l'est pas (réglages).
    var visee = OptionsVisee()
}

/// Panneau des miniatures, sous la barre : non activant, sans bordure, sur tous les bureaux, juste
/// au-dessus des barres. Il ne prend jamais le focus ; ses clics sont interceptés comme ceux des
/// pastilles (`InterceptionClics`), et il ne couvre que ses miniatures. Il s'ouvre à une hauteur fixe sous
/// la barre, sous la pastille étendue de son bureau (`BarreVue.tenir`), qui le relie à la barre.
final class ApercusPanel: NSPanel {
    let vue: ApercusVue
    private let racine = VueRetournee()

    /// Miniatures côte à côte : la fenêtre garde cette étendue de l'écran toute l'ouverture, et le panneau
    /// glisse dedans (`corps`) sans redimensionner de fenêtre ; `nil` (aperçu superposé) : la fenêtre a la
    /// largeur du panneau.
    var etendue: ClosedRange<CGFloat>?
    /// Corps voulu, à l'écran.
    private var corpsVoulu = CGRect.zero

    init(ressorts: Ressorts) {
        vue = ApercusVue(ressorts: ressorts)
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        Self.configurer(self)
        // Même niveau que les barres, rangé juste derrière la sienne à chaque ouverture : la pastille
        // étendue et la loupe passent devant lui.
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        racine.wantsLayer = true
        contentView = racine
        vue.frame = racine.bounds
        vue.autoresizingMask = [.width, .height]
        racine.addSubview(vue)
    }

    /// Le panneau à sa place dans la fenêtre : dans une étendue, à l'abscisse du corps voulu ; sinon toute
    /// la largeur (sa vue suit ensuite la fenêtre).
    func ajusterVue() {
        let taille = racine.bounds.size
        let gauche = etendue.map { corpsVoulu.minX - $0.lowerBound } ?? 0
        vue.frame = CGRect(
            x: gauche,
            y: 0,
            width: etendue == nil ? taille.width : corpsVoulu.width,
            height: taille.height
        )
    }

    /// Corps du panneau (les miniatures), à l'écran : la fenêtre, et dans une étendue la place du panneau.
    var corps: CGRect {
        CGRect(x: frame.minX + vue.frame.minX, y: frame.minY, width: vue.frame.width, height: frame.height)
    }

    /// Cadre de la fenêtre pour ce corps.
    func fenetre(pour corps: CGRect) -> CGRect {
        CGRect(
            x: etendue?.lowerBound ?? corps.minX,
            y: corps.minY,
            width: etendue.map { $0.upperBound - $0.lowerBound } ?? corps.width,
            height: corps.height
        )
    }

    /// Prépare le corps `corps` (cadre d'arrivée), avant que la fenêtre le prenne.
    func poser(corps: CGRect) {
        corpsVoulu = corps
        ajusterVue()
    }

    /// Réglages communs aux panneaux des aperçus.
    static func configurer(_ panel: NSPanel) {
        panel.isFloatingPanel = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
    }

    override var canBecomeKey: Bool {
        false
    }

    override var canBecomeMain: Bool {
        false
    }
}

/// Aperçu taille réelle : l'image de la fenêtre à sa place et à sa taille, sous les barres et le
/// panneau des miniatures. Transparent aux clics et à la souris.
final class ApercuReelPanel: NSPanel {
    private let calque = CALayer()
    /// Petite horloge dans le coin : image peut-être ancienne.
    let indice: CALayer
    private let ressorts: Ressorts

    init(ressorts: Ressorts) {
        self.ressorts = ressorts
        indice = .indiceAncienne(ressorts, echelle: 2)
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        ApercusPanel.configurer(self)
        level = .statusBar
        ignoresMouseEvents = true
        let vue = NSView()
        vue.wantsLayer = true
        contentView = vue
        calque.delegate = ressorts
        calque.contentsGravity = .resize
        calque.cornerRadius = 10
        calque.masksToBounds = true
        calque.borderWidth = 1
        calque.borderColor = CGColor(gray: 0.5, alpha: 0.35)
        vue.layer?.addSublayer(calque)
        vue.layer?.addSublayer(indice)
    }

    override var canBecomeKey: Bool {
        false
    }

    override var canBecomeMain: Bool {
        false
    }

    /// Image affichée.
    private(set) var image: CGImage?
    /// Fenêtre montrée.
    private(set) var fenetre: CGWindowID?

    /// Montre `image` (une capture en taille réelle) dans `cadre` (coordonnées d'AppKit), à opacité
    /// pleine. Une nouvelle image de la même fenêtre remplace la précédente en fondu.
    func montrer(_ image: CGImage, fenetre: CGWindowID, cadre: CGRect, ancienne: Bool, anime: Bool) {
        let dejaVisible = isVisible && self.fenetre == fenetre
        self.image = image
        self.fenetre = fenetre
        if frame != cadre {
            setFrame(cadre, display: false)
        }
        changerCalques(anime: dejaVisible && anime) {
            calque.frame = CGRect(origin: .zero, size: cadre.size)
            calque.contents = image
            indice.frame = CGRect(x: cadre.width - 30, y: cadre.height - 30, width: 18, height: 18)
            indice.opacity = ancienne ? 1 : 0
        }
        guard !isVisible else { return }
        alphaValue = 0
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { contexte in
            contexte.duration = ressorts.animationsReduites ? 0.1 : 0.18
            animator().alphaValue = 1
        }
    }

    /// S'efface en `duree`, sur place, et laisse passer les clics ; `cacher` ensuite libère l'image.
    func effacer(_ duree: Duration) {
        ignoresMouseEvents = true
        NSAnimationContext.runAnimationGroup { contexte in
            contexte.duration = duree / .seconds(1)
            animator().alphaValue = 0
        }
    }

    /// Retire l'aperçu, et ramène la fenêtre à un cadre minuscule : sa mémoire est libérée.
    func cacher() {
        calque.contents = nil
        image = nil
        fenetre = nil
        ignoresMouseEvents = true
        guard isVisible || frame.width > 1 else { return }
        orderOut(nil)
        alphaValue = 0
        setFrame(CGRect(x: frame.minX, y: frame.minY, width: 1, height: 1), display: false)
        changerCalques(anime: false) { calque.frame = CGRect(x: 0, y: 0, width: 1, height: 1) }
    }
}
