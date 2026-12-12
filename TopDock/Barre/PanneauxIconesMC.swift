import AppKit

/// Les grandes icônes posées sur Mission Control : une petite fenêtre transparente aux clics par icône, au-dessus
/// de Mission Control et sur tous les bureaux (sans être emportée par lui). Une icône grandit ou rapetisse par
/// l'échelle de son calque, autour du bas de son dessin : sa fenêtre ne change jamais de cadre, car macOS anime
/// les changements de cadre des fenêtres pendant Mission Control. Pour la même raison, des vignettes qui bougent
/// reçoivent de nouvelles fenêtres plutôt que de déplacer les anciennes ; les icônes qui n'ont pas changé gardent
/// la leur.
@MainActor
final class PanneauxIconesMC {
    struct Dependances {
        /// Icône d'une app (gardée ensuite pour toute la vie de l'app).
        var icone: (String) -> NSImage?
        /// « Réduire les animations » de macOS : les icônes paraissent et partent d'un coup.
        var animationsReduites: () -> Bool
        /// Écrans, pour la conversion depuis les coordonnées du haut et la densité de chaque icône.
        var ecrans: () -> [NSScreen] = { NSScreen.screens }
    }

    /// Durée de la croissance des icônes à l'ouverture, et de leur départ.
    static let dureeApparition: CFTimeInterval = 0.13
    static let dureeDisparition: CFTimeInterval = 0.1
    /// Courbe qui ralentit à l'arrivée (« ease-out » cubique).
    static let courbe = CAMediaTimingFunction(controlPoints: 0.215, 0.61, 0.355, 1)
    /// Côté de l'image d'une icône : assez pour la plus grande taille réglable, nette sur un écran Retina.
    static let coteImage: CGFloat = 256

    private let dependances: Dependances
    /// Fenêtres des icônes affichées.
    private(set) var montres: [PanneauIconeMC] = []
    /// Fenêtres des icônes qui rapetissent avant de partir.
    private var partants: [PanneauIconeMC] = []
    private var images: [String: NSImage] = [:]
    /// Un nouvel affichage rend sans effet la fin d'un départ en cours.
    private var generation = 0

    init(_ dependances: Dependances) {
        self.dependances = dependances
    }

    /// Pose `icones` : celles déjà affichées gardent leur fenêtre, les nouvelles paraissent (en grandissant si
    /// `anime`), puis les autres partent, pour qu'aucune icône restée ne clignote.
    func afficher(_ icones: [IconeMC], anime: Bool) {
        generation += 1
        let ecrans = dependances.ecrans()
        guard let principal = ecrans.first else {
            fermer(montres + partants)
            montres = []
            partants = []
            return
        }
        let animer = anime && !dependances.animationsReduites()
        var restantes = montres
        var poses: [PanneauIconeMC] = []
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for icone in icones {
            if let rang = restantes.firstIndex(where: { $0.icone == icone }) {
                poses.append(restantes.remove(at: rang))
                continue
            }
            let cadre = Self.cadreAppKit(icone.cadre, hautPrincipal: principal.frame.maxY)
            let centre = CGPoint(x: cadre.midX, y: cadre.midY)
            let densite = (ecrans.first { $0.frame.contains(centre) } ?? principal).backingScaleFactor
            let panneau = PanneauIconeMC(icone: icone, cadre: cadre, image: image(icone.bundle), densite: densite)
            if animer {
                panneau.animer(de: Self.echellePetite(cadre.width), vers: 1, duree: Self.dureeApparition)
            }
            panneau.orderFrontRegardless()
            poses.append(panneau)
        }
        CATransaction.commit()
        fermer(restantes + partants)
        montres = poses
        partants = []
    }

    func effacer(anime: Bool) {
        generation += 1
        let fin = montres
        montres = []
        guard anime, !dependances.animationsReduites() else {
            fermer(fin + partants)
            partants = []
            return
        }
        partants += fin
        let numero = generation
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                // Rouvert entre-temps : `afficher` a déjà fermé ces fenêtres.
                guard let self, self.generation == numero else { return }
                self.fermer(self.partants)
                self.partants = []
            }
        }
        for panneau in fin {
            panneau.animer(vers: Self.echellePetite(panneau.frame.width), duree: Self.dureeDisparition)
            // Effacée en rapetissant : une fenêtre fermée en retard (fil principal pris) ne laisse rien à l'écran.
            panneau.estomper(duree: Self.dureeDisparition)
        }
        CATransaction.commit()
    }

    /// Échelle de la petite icône de macOS pour une icône de côté `cote` (jamais plus grande que l'icône).
    nonisolated static func echellePetite(_ cote: CGFloat) -> CGFloat {
        cote > 0 ? min(1, IconesMissionControl.taillePetite / cote) : 1
    }

    /// Cadre en coordonnées du haut → coordonnées d'AppKit (`hautPrincipal` : haut de l'écran principal).
    nonisolated static func cadreAppKit(_ cadre: CGRect, hautPrincipal: CGFloat) -> CGRect {
        CGRect(x: cadre.minX, y: hautPrincipal - cadre.maxY, width: cadre.width, height: cadre.height)
    }

    /// Les fenêtres sont fermées et oubliées (une par icône et par affichage : rien ne s'accumule).
    private func fermer(_ panneaux: [PanneauIconeMC]) {
        panneaux.forEach { $0.close() }
    }

    private func image(_ bundle: String) -> NSImage? {
        if let image = images[bundle] {
            return image
        }
        guard let icone = dependances.icone(bundle) else { return nil }
        let copie = icone.copy() as? NSImage ?? icone
        copie.size = NSSize(width: Self.coteImage, height: Self.coteImage)
        images[bundle] = copie
        return copie
    }
}

/// Fenêtre d'une grande icône : transparente aux clics, au-dessus de Mission Control.
final class PanneauIconeMC: NSPanel {
    /// L'icône posée (coordonnées du haut), pour la garder telle quelle à la lecture suivante.
    let icone: IconeMC
    private let calque = CALayer()

    /// Fenêtre au cadre de l'icône (`cadre` : coordonnées d'AppKit), icône à sa taille. À créer dans une
    /// transaction sans actions implicites.
    init(icone: IconeMC, cadre: CGRect, image: NSImage?, densite: CGFloat) {
        self.icone = icone
        super.init(contentRect: cadre, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        ApercusPanel.configurer(self)
        ignoresMouseEvents = true
        // Ni la fenêtre ni son contenu dans l'arbre d'accessibilité : VoiceOver lit les vignettes elles-mêmes.
        setAccessibilityElement(false)
        // Au-dessus de Mission Control (comme les aides techniques), qui laisse les fenêtres « stationary » en place.
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.assistiveTechHighWindow)))
        let vue = NSView(frame: CGRect(origin: .zero, size: cadre.size))
        vue.wantsLayer = true
        vue.setAccessibilityElement(false)
        contentView = vue
        calque.preparerCommeLogo()
        // Le bas du dessin (au-dessus de la marge transparente) reste en place quand l'icône change d'échelle.
        calque.anchorPoint = CGPoint(x: 0.5, y: IconesMissionControl.margeIcone)
        calque.bounds = CGRect(origin: .zero, size: cadre.size)
        calque.position = CGPoint(x: cadre.width / 2, y: cadre.height * IconesMissionControl.margeIcone)
        calque.contentsScale = densite
        calque.contents = image
        vue.layer?.addSublayer(calque)
    }

    /// L'icône passe de `depart` (sa taille affichée par défaut : une icône qui part en grandissant rapetisse
    /// d'où elle en est) à `fin` fois sa taille. À appeler dans une transaction sans actions implicites.
    func animer(de depart: CGFloat? = nil, vers fin: CGFloat, duree: CFTimeInterval) {
        let affichee = (calque.presentation() ?? calque).value(forKeyPath: "transform.scale") as? CGFloat
        let animation = CABasicAnimation(keyPath: "transform.scale")
        animation.fromValue = depart ?? affichee ?? 1
        animation.toValue = fin
        animation.duration = duree
        animation.timingFunction = PanneauxIconesMC.courbe
        calque.transform = CATransform3DMakeScale(fin, fin, 1)
        calque.add(animation, forKey: "echelle")
    }

    /// L'icône s'efface en `duree`. À appeler dans une transaction sans actions implicites.
    func estomper(duree: CFTimeInterval) {
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = calque.presentation()?.opacity ?? calque.opacity
        animation.toValue = 0
        animation.duration = duree
        animation.timingFunction = CAMediaTimingFunction(name: .easeIn)
        calque.opacity = 0
        calque.add(animation, forKey: "opacite")
    }

    override var canBecomeKey: Bool {
        false
    }

    override var canBecomeMain: Bool {
        false
    }
}
