import AppKit

/// Fenêtre d'une barre de pastilles : non activante, sans bordure, sur tous les bureaux,
/// au-dessus de la barre de menus. Elle reçoit les clics sans prendre le focus.
///
/// Créée directement à son cadre, sur son écran : le serveur de fenêtres la rattache alors à tous
/// les bureaux de cet écran. Créée ailleurs puis déplacée, elle peut ne rester que sur un bureau
/// (voir `BarresController.verifierRattachements`).
final class BarrePanel: NSPanel {
    /// Comportement « sur tous les bureaux » ; réappliqué par `RattachementBureaux`.
    static let comportement: NSWindow.CollectionBehavior = [
        .canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary,
    ]

    let vue: BarreVue
    /// Logo sous la souris, signalé aux aperçus (`SuiviLogos`).
    let suiviLogos = SuiviLogos()
    /// Panneau des aperçus ouvert sous cette barre : la bulle de la loupe ne s'affiche plus.
    var bulleMasquee = false

    init(ressorts: Ressorts, cadre: NSRect) {
        vue = BarreVue(ressorts: ressorts)
        super.init(
            contentRect: cadre,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        // Au-dessus du texte des menus et des icônes de droite en cas de chevauchement.
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        collectionBehavior = Self.comportement
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        contentView = vue
    }

    /// Les mouvements de la souris passent d'abord par la vue (loupe, pastilles), puis par le suivi des logos.
    override func sendEvent(_ evenement: NSEvent) {
        // Lue avant : la vue peut agrandir la fenêtre en recevant l'événement (loupe qui s'ouvre).
        let ecran = convertPoint(toScreen: evenement.locationInWindow)
        super.sendEvent(evenement)
        suiviLogos.recevoir(evenement, ecran: ecran, vue: vue)
    }

    override var canBecomeKey: Bool {
        false
    }

    override var canBecomeMain: Bool {
        false
    }
}
