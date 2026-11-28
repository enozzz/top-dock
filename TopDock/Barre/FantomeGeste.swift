import AppKit

/// Calque fantôme d'un logo glissé dans la barre : il suit la souris (centré dessous, borné à sa
/// pastille) dans une petite fenêtre transparente aux clics, au-dessus des barres. Au-dessus d'une cible,
/// il annonce ce que ferait le dépôt (« Fermer », « Grouper »…) ; sur la poubelle, il s'estompe, et
/// lâché là, il part en fumée (un petit nuage, ou un simple fondu avec « Réduire les animations »).
@MainActor
final class FantomeGeste {
    /// Marge autour de l'objet, pour l'étiquette et le nuage.
    nonisolated static let marge: CGFloat = 36
    static let opacite: Float = 0.85
    static let opacitePoubelle: Float = 0.5

    let panel: NSPanel
    private let objet: CALayer
    private let etiquette = CATextLayer()
    /// Nombre de fenêtres emportées (⌥), en haut à droite de l'objet.
    private let nombre = CATextLayer()
    /// Point de l'objet tenu par la souris (coordonnées de l'objet, y vers le bas).
    private let prise: CGPoint
    /// Haut de l'écran principal dans le repère d'AppKit (conversion des coordonnées du haut).
    private let hautPrincipal: CGFloat
    /// Estompé, au-dessus de la poubelle.
    private(set) var surLaPoubelle = false
    private(set) var texteEtiquette: String?
    /// Densité de l'étiquette et du nombre (tests).
    var echelleTextes: [CGFloat] {
        [etiquette.contentsScale, nombre.contentsScale]
    }

    private(set) var nombreMontre: Int?

    private(set) var position: CGPoint

    /// `objet` est dessiné à sa taille, `prise` est l'endroit de l'objet sous la souris, `point` la souris
    /// (coordonnées du haut).
    /// Densité de l'écran de la barre d'où vient l'objet (étiquette et nombre).
    private let echelle: CGFloat

    init(objet: CALayer, prise: CGPoint, point: CGPoint, hautPrincipal: CGFloat, echelle: CGFloat = 2) {
        self.echelle = echelle
        self.objet = objet
        self.prise = prise
        self.hautPrincipal = hautPrincipal
        position = point
        let taille = CGSize(
            width: objet.bounds.width + 2 * Self.marge,
            height: objet.bounds.height + 2 * Self.marge
        )
        panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: taille),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        // Au-dessus des barres (`BarrePanel` est à statusBar + 1).
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        panel.collectionBehavior = BarrePanel.comportement
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        let vue = VueRetournee(frame: NSRect(origin: .zero, size: taille))
        vue.wantsLayer = true
        panel.contentView = vue
        objet.frame.origin = CGPoint(x: Self.marge, y: Self.marge)
        objet.opacity = Self.opacite
        objet.shadowOpacity = 0.3
        objet.shadowRadius = 4
        objet.shadowOffset = CGSize(width: 0, height: -2)
        vue.layer?.addSublayer(objet)

        preparerEtiquette(largeur: taille.width)
        vue.layer?.addSublayer(etiquette)
        preparerNombre()
        vue.layer?.addSublayer(nombre)
        placer(en: point)
        panel.orderFrontRegardless()
    }

    private func preparerEtiquette(largeur: CGFloat) {
        etiquette.string = String(localized: "Fermer", comment: "Drag ghost caption: close (the window)")
        etiquette.fontSize = 11
        etiquette.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        etiquette.alignmentMode = .center
        etiquette.contentsScale = echelle
        etiquette.foregroundColor = .white
        etiquette.backgroundColor = CGColor(gray: 0.1, alpha: 0.75)
        etiquette.cornerRadius = 5
        etiquette.frame = CGRect(
            x: (largeur - 56) / 2,
            y: Self.marge + objet.bounds.height + 4,
            width: 56,
            height: 16
        )
        etiquette.opacity = 0
    }

    private func preparerNombre() {
        nombre.fontSize = 10
        nombre.font = NSFont.systemFont(ofSize: 10, weight: .bold)
        nombre.alignmentMode = .center
        nombre.contentsScale = echelle
        nombre.foregroundColor = .white
        nombre.backgroundColor = NSColor.systemRed.cgColor
        nombre.cornerRadius = 7
        nombre.frame = CGRect(x: Self.marge + objet.bounds.width - 9, y: Self.marge - 6, width: 18, height: 14)
        nombre.opacity = 0
        nombre.actions = ["opacity": NSNull(), "contents": NSNull()]
    }

    /// Nombre de fenêtres emportées (⌥) sur le fantôme, ou rien.
    func montrerNombre(_ valeur: Int?) {
        nombreMontre = valeur
        nombre.string = valeur.map { String(localized: "×\($0)", comment: "Badge: number of windows carried") }
        nombre.opacity = valeur == nil ? 0 : 1
    }

    /// Étiquette (« Fermer », « Fermer 3 fenêtres », « Grouper »…) et estompé ou non.
    func montrerEtiquette(_ texte: String?, estompe: Bool) {
        guard texte != texteEtiquette || estompe != surLaPoubelle else { return }
        texteEtiquette = texte
        surLaPoubelle = estompe
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.15)
        if let texte {
            let police = NSFont.systemFont(ofSize: 11, weight: .medium)
            let largeur = (texte as NSString).size(withAttributes: [.font: police]).width + 12
            etiquette.string = texte
            etiquette.frame.size.width = largeur
            etiquette.frame.origin.x = (panel.frame.width - largeur) / 2
        }
        objet.opacity = estompe ? Self.opacitePoubelle : Self.opacite
        etiquette.opacity = texte == nil ? 0 : 1
        CATransaction.commit()
    }

    /// Cadre de la fenêtre du fantôme pour une souris en `point` (coordonnées d'AppKit). Pur.
    nonisolated static func cadre(
        pour point: CGPoint,
        prise: CGPoint,
        taille: CGSize,
        hautPrincipal: CGFloat
    ) -> NSRect {
        let gauche = point.x - prise.x - marge
        let haut = point.y - prise.y - marge
        return NSRect(x: gauche, y: hautPrincipal - haut - taille.height, width: taille.width, height: taille.height)
    }

    /// Suit la souris (coordonnées du haut) : un seul déplacement de fenêtre, sans animation.
    func placer(en point: CGPoint) {
        position = point
        let cadre = Self.cadre(pour: point, prise: prise, taille: panel.frame.size, hautPrincipal: hautPrincipal)
        panel.setFrameOrigin(cadre.origin)
    }

    /// Glisse jusqu'à `cible` (coordonnées du haut, la place de l'objet) en rapetissant ou non, puis se
    /// ferme ; avec « Réduire les animations », un fondu sur place.
    func rejoindre(_ cible: CGRect, reduites: Bool, fondu: Bool, fin: @escaping @MainActor () -> Void = {}) {
        etiquette.opacity = 0
        let taille = panel.frame.size
        // Le coin de l'objet va au coin de la cible.
        let arrivee = Self.cadre(
            pour: CGPoint(x: cible.minX + prise.x, y: cible.minY + prise.y),
            prise: prise,
            taille: taille,
            hautPrincipal: hautPrincipal
        )
        NSAnimationContext.runAnimationGroup { contexte in
            contexte.duration = reduites ? 0.15 : 0.25
            contexte.timingFunction = CAMediaTimingFunction(name: .easeOut)
            if !reduites {
                panel.animator().setFrameOrigin(arrivee.origin)
            }
            if fondu || reduites {
                panel.animator().alphaValue = 0
            }
        } completionHandler: {
            // Capture forte : le fantôme vit jusqu'à la fin de son animation.
            MainActor.assumeIsolated {
                self.fermer()
                fin()
            }
        }
    }

    /// Part en fumée (lâché sur la poubelle).
    func poof(reduites: Bool, fin: @escaping @MainActor () -> Void = {}) {
        etiquette.opacity = 0
        guard !reduites, let fond = panel.contentView?.layer else {
            rejoindre(cible(), reduites: true, fondu: true, fin: fin)
            return
        }
        let centre = CGPoint(x: objet.frame.midX, y: objet.frame.midY)
        // Fermé quand le nuage s'est dissipé (fin des animations de cette transaction).
        CATransaction.begin()
        CATransaction.setCompletionBlock {
            MainActor.assumeIsolated {
                self.fermer()
                fin()
            }
        }
        CATransaction.setAnimationDuration(0.3)
        objet.opacity = 0
        objet.transform = CATransform3DMakeScale(0.4, 0.4, 1)
        for (rang, decalage) in Self.bouffees.enumerated() {
            let bouffee = CALayer()
            let rayon: CGFloat = 9 + CGFloat(rang % 3) * 3
            bouffee.frame = CGRect(
                x: centre.x + decalage.x - rayon,
                y: centre.y + decalage.y - rayon,
                width: 2 * rayon,
                height: 2 * rayon
            )
            bouffee.cornerRadius = rayon
            bouffee.backgroundColor = CGColor(gray: 0.92, alpha: 0.9)
            bouffee.opacity = 0
            fond.addSublayer(bouffee)
            let groupe = CAAnimationGroup()
            let echelle = CABasicAnimation(keyPath: "transform.scale")
            echelle.fromValue = 0.3
            echelle.toValue = 1.4
            let opacite = CAKeyframeAnimation(keyPath: "opacity")
            opacite.values = [0, 0.9, 0]
            opacite.keyTimes = [0, 0.3, 1]
            groupe.animations = [echelle, opacite]
            groupe.duration = 0.4
            groupe.beginTime = CACurrentMediaTime() + Double(rang) * 0.03
            groupe.timingFunction = CAMediaTimingFunction(name: .easeOut)
            bouffee.add(groupe, forKey: "poof")
        }
        CATransaction.commit()
    }

    /// Bouffées du nuage autour du centre.
    private static let bouffees: [CGPoint] = [
        CGPoint(x: 0, y: 0), CGPoint(x: -12, y: -6), CGPoint(x: 12, y: -5), CGPoint(x: -8, y: 9), CGPoint(x: 9, y: 10),
    ]

    /// Cadre actuel de l'objet (coordonnées du haut).
    private func cible() -> CGRect {
        CGRect(
            x: position.x - prise.x,
            y: position.y - prise.y,
            width: objet.bounds.width,
            height: objet.bounds.height
        )
    }

    func fermer() {
        panel.orderOut(nil)
    }
}
