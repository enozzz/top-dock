import AppKit

/// Bulle d'un message sous la barre d'un écran (échec de création ou de fermeture d'un bureau) :
/// panneau non activant en Liquid Glass, réglé comme celui des aperçus (`ApercusPanel.configurer`).
/// Elle ne prend jamais le focus, disparaît après `duree` ou au clic, et le message est annoncé à
/// VoiceOver.
@MainActor
final class BulleMessage {
    private let panel: NSPanel
    private let vue: VueBulle
    private let ressorts: Ressorts
    private var fermeture: Task<Void, Never>?
    /// Écran dont la barre porte la bulle.
    private(set) var ecran: String?
    /// Durée d'affichage.
    var duree: Duration = .seconds(5)
    /// Durée d'affichage d'une bulle qui a un bouton.
    var dureeAvecBouton: Duration = .seconds(15)
    /// Durée d'affichage d'une bulle brève (une fenêtre sortie de son groupe par un dépôt sur une pastille).
    var dureeBreve: Duration = .seconds(2)
    /// Ouvre la page Accessibilité des Réglages Système (remplacé dans les tests).
    var ouvrirReglages: () -> Void = {
        let adresse = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        if let url = URL(string: adresse) {
            NSWorkspace.shared.open(url)
        }
    }

    /// Ouvre Mission Control (bouton « Ouvrir Mission Control »).
    var ouvrirMissionControl: () -> Void = {}
    /// La bulle de cet écran s'en va (le masquage automatique laisse alors la barre se cacher).
    var retiree: ((String) -> Void)?
    /// Ce qu'ouvre le bouton affiché.
    private var cibleBouton = CibleBouton.reglagesSysteme

    private enum CibleBouton {
        case reglagesSysteme, missionControl
    }

    /// Annonce VoiceOver (remplacée dans les tests).
    var annoncer: @MainActor (String) -> Void = OperationsBureaux.annonceVoiceOver
    /// « Réduire la transparence » et « Augmenter le contraste » : fond opaque, comme les barres et
    /// les aperçus (lus par les barres à chaque message).
    var accessibilite: AccessibiliteAffichage {
        get { vue.fond.accessibilite }
        set {
            vue.fond.accessibilite = newValue
            // « Augmenter le contraste » : une bordure de 1 pt, comme les pastilles.
            vue.layer?.borderWidth = newValue.contrasteAugmente ? 1 : 0
            // Couleur résolue dans l'apparence de la bulle (claire ou sombre), pas dans celle du moment.
            var bordure = CGColor(gray: 0, alpha: 0.6)
            vue.effectiveAppearance.performAsCurrentDrawingAppearance {
                bordure = NSColor.labelColor.withAlphaComponent(0.6).cgColor
            }
            vue.layer?.borderColor = bordure
            vue.layer?.cornerRadius = 12
        }
    }

    /// Bordure affichée, et sa couleur (tests).
    var bordure: CGFloat {
        vue.layer?.borderWidth ?? 0
    }

    var couleurBordure: CGColor? {
        vue.layer?.borderColor
    }

    /// Apparence de la bulle (tests).
    func choisirApparence(_ apparence: NSAppearance?) {
        vue.appearance = apparence
    }

    static let hauteur: CGFloat = 36
    static let ecartSousBarre: CGFloat = 6
    /// Marge gardée de chaque côté de l'écran.
    static let margeEcran: CGFloat = 8

    init(ressorts: Ressorts) {
        self.ressorts = ressorts
        vue = VueBulle(ressorts: ressorts)
        panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        ApercusPanel.configurer(panel)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.contentView = vue
        vue.clic = { [weak self] in self?.retirer() }
        vue.reglages = { [weak self] in
            guard let self else { return }
            switch cibleBouton {
            case .reglagesSysteme: ouvrirReglages()
            case .missionControl: ouvrirMissionControl()
            }
            retirer()
        }
    }

    var visible: Bool {
        ecran != nil
    }

    /// Texte affiché (tests).
    var texte: String {
        vue.texte.stringValue
    }

    /// Le texte est coupé par manque de place (tests).
    var texteCoupe: Bool {
        vue.texte.cell?.expansionFrame(withFrame: vue.texte.bounds, in: vue.texte) != .zero
    }

    /// Largeur de la bulle (tests).
    var largeur: CGFloat {
        vue.frame.width
    }

    /// Bouton « Ouvrir Réglages Système » affiché (tests).
    var boutonReglages: Bool {
        !vue.bouton.isHidden
    }

    /// Titre du bouton affiché (tests).
    var titreBouton: String? {
        vue.bouton.isHidden ? nil : vue.bouton.title
    }

    /// Clic sur le bouton (tests).
    func cliquerBouton() {
        vue.ouvrirReglages()
    }

    /// Cadre où la dernière bulle s'est posée, à la fin de son animation (tests).
    private(set) var cadreVise = NSRect.zero

    /// Montre le message centré sous `barre` (cadre de la barre, coordonnées d'AppKit), gardé dans
    /// `limites` (cadre de l'écran).
    func montrer(_ signalement: Signalement, sous barre: NSRect, dans limites: NSRect) {
        // Passée d'un écran à un autre : la barre du premier n'est plus retenue par elle.
        if let ancien = ecran, ancien != signalement.ecran {
            retiree?(ancien)
        }
        ecran = signalement.ecran
        let titre: String?
        if signalement.missionControl {
            let ouvrir = String(localized: "Ouvrir Mission Control", comment: "Button or menu item")
            (cibleBouton, titre) = (.missionControl, ouvrir)
        } else {
            let reglages = String(localized: "Ouvrir Réglages Système", comment: "Button that opens System Settings")
            (cibleBouton, titre) = (.reglagesSysteme, signalement.reglages ? reglages : nil)
        }
        // La bulle s'adapte à son texte, quelle que soit la langue : seul l'écran la limite.
        let largeur = min(limites.width - 2 * Self.margeEcran, vue.preparer(signalement.texte, bouton: titre))
        let x = min(
            max(limites.minX + Self.margeEcran, barre.midX - largeur / 2),
            limites.maxX - largeur - Self.margeEcran
        )
        let cadre = NSRect(
            x: x,
            y: barre.minY - Self.ecartSousBarre - Self.hauteur,
            width: largeur,
            height: Self.hauteur
        )
        cadreVise = cadre
        let dejaVisible = panel.isVisible
        // « Réduire les animations » : un simple fondu ; sinon la bulle descend un peu en apparaissant.
        let depart = dejaVisible || ressorts.animationsReduites ? cadre : cadre.offsetBy(dx: 0, dy: 6)
        panel.setFrame(depart, display: false)
        vue.placer(NSRect(origin: .zero, size: cadre.size))
        if !dejaVisible {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
        }
        NSAnimationContext.runAnimationGroup { contexte in
            contexte.duration = ressorts.animationsReduites ? 0.15 : 0.25
            panel.animator().alphaValue = 1
            panel.animator().setFrame(cadre, display: true)
        }
        annoncer(signalement.texte)
        fermeture?.cancel()
        fermeture = nil
        // Avec un bouton : le temps d'aller jusqu'au bouton.
        let delai = signalement.bouton ? dureeAvecBouton : signalement.breve ? dureeBreve : duree
        fermeture = Task { [weak self, delai] in
            do {
                try await Task.sleep(for: delai)
            } catch {
                return
            }
            self?.retirer()
        }
    }

    /// Retire la bulle en fondu (de cet écran seulement si `ecran` est donné).
    func retirer(ecran cible: String? = nil) {
        guard let ecran, cible == nil || cible == ecran else { return }
        self.ecran = nil
        fermeture?.cancel()
        fermeture = nil
        retiree?(ecran)
        let panel = panel
        NSAnimationContext.runAnimationGroup { contexte in
            contexte.duration = ressorts.animationsReduites ? 0.15 : 0.2
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard self?.ecran == nil else { return }
                panel.orderOut(nil)
            }
        }
    }
}

/// Contenu de la bulle : fond en verre, texte, et le bouton des Réglages Système s'il le faut. Un clic
/// ailleurs que sur le bouton ferme la bulle.
private final class VueBulle: NSView {
    let fond: FondFlou
    let texte = NSTextField(labelWithString: "")
    let bouton = NSButton(
        title: String(localized: "Ouvrir Réglages Système", comment: "Button that opens System Settings"),
        target: nil,
        action: nil
    )
    var clic: (() -> Void)?
    var reglages: (() -> Void)?

    init(ressorts: Ressorts) {
        fond = FondFlou(masque: .masqueFond(ressorts), rayon: 12)
        super.init(frame: .zero)
        wantsLayer = true
        fond.autoresizingMask = [.width, .height]
        addSubview(fond)
        texte.font = NSFont.systemFont(ofSize: 13)
        texte.lineBreakMode = .byTruncatingTail
        addSubview(texte)
        bouton.bezelStyle = .rounded
        bouton.controlSize = .small
        bouton.target = self
        bouton.action = #selector(ouvrirReglages)
        addSubview(bouton)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) n'est pas pris en charge")
    }

    override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
        true
    }

    /// Remplit la bulle ; renvoie la largeur voulue.
    func preparer(_ message: String, bouton titre: String?) -> CGFloat {
        texte.stringValue = message
        texte.setAccessibilityLabel(message)
        bouton.isHidden = titre == nil
        if let titre {
            bouton.title = titre
        }
        // La cellule, pas `intrinsicContentSize` : celle-ci oublie les 4 pt de marge du texte, qui serait coupé.
        let largeurTexte = ceil(texte.cell?.cellSize.width ?? texte.intrinsicContentSize.width)
        let largeurBouton = titre != nil ? ceil(bouton.intrinsicContentSize.width) + 10 : 0
        return 16 + largeurTexte + largeurBouton + 16
    }

    func placer(_ cadre: NSRect) {
        frame = cadre
        fond.frame = bounds
        fond.placer(bounds, anime: false)
        let largeurBouton = bouton.isHidden ? 0 : ceil(bouton.intrinsicContentSize.width)
        let hauteurTexte = ceil(texte.intrinsicContentSize.height)
        let finTexte = bounds.width - 16 - (bouton.isHidden ? 0 : largeurBouton + 10)
        texte.frame = NSRect(
            x: 16,
            y: (bounds.height - hauteurTexte) / 2,
            width: max(0, finTexte - 16),
            height: hauteurTexte
        )
        if !bouton.isHidden {
            let hauteurBouton = ceil(bouton.intrinsicContentSize.height)
            bouton.frame = NSRect(
                x: bounds.width - 16 - largeurBouton,
                y: (bounds.height - hauteurBouton) / 2,
                width: largeurBouton,
                height: hauteurBouton
            )
        }
    }

    override func mouseDown(with _: NSEvent) {
        clic?()
    }

    @objc func ouvrirReglages() {
        reglages?()
    }
}
