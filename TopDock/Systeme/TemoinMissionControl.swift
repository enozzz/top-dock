import AppKit

/// Témoin de Mission Control : une fenêtre transparente de quelques points, sur tous les bureaux et au-dessus de
/// tout, que macOS cache pendant Mission Control, App Exposé et le bureau dégagé (comportement `.transient`).
/// Son occultation dit l'ouverture et la fermeture sans rien relire au repos : ni le Dock ni SkyLight ne les
/// signalent plus depuis que WindowManager porte Mission Control (relevé sur macOS 27). Elle est cachée vers la
/// fin de l'animation d'ouverture et montrée dès le début de la fermeture. Limite : passer de l'un de ces états à
/// un autre sans revenir aux fenêtres (bureau dégagé, puis Mission Control) ne change pas son état, et n'est pas vu.
@MainActor
final class TemoinMissionControl: SignauxMissionControl {
    /// Côté de la fenêtre, en points.
    static let cote: CGFloat = 4

    private let centre: NotificationCenter
    private let ecranPrincipal: () -> NSScreen?
    private var fenetre: NSPanel?
    private var observateurs: [NSObjectProtocol] = []
    private var signal: (@MainActor (SignalMC) -> Void)?
    /// Dernier état vu ; `nil` avant le premier (la fenêtre naît occultée, le temps que macOS la place).
    private var visible: Bool?

    init(
        centre: NotificationCenter = .default,
        ecranPrincipal: @escaping () -> NSScreen? = { NSScreen.screens.first }
    ) {
        self.centre = centre
        self.ecranPrincipal = ecranPrincipal
    }

    /// La fenêtre existe et le serveur de fenêtres la connaît (sinon `demarrer` la refait).
    var enPlace: Bool {
        fenetre.map { $0.windowNumber > 0 } ?? false
    }

    func demarrer(_ signal: @escaping @MainActor (SignalMC) -> Void) {
        guard !enPlace else {
            self.signal = signal
            return
        }
        arreter()
        self.signal = signal
        let panneau = Self.creerFenetre(cadre: cadre())
        fenetre = panneau
        visible = nil
        observateurs = [
            centre.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: panneau, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.occultationChangee() }
            },
            centre.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.replacer() }
            },
        ]
        panneau.orderFrontRegardless()
    }

    func arreter() {
        signal = nil
        observateurs.forEach(centre.removeObserver)
        observateurs = []
        fenetre?.orderOut(nil)
        fenetre?.close()
        fenetre = nil
        visible = nil
    }

    private func occultationChangee() {
        guard let fenetre else { return }
        let maintenant = fenetre.occlusionState.contains(.visible)
        let dit = Self.signal(avant: visible, maintenant: maintenant)
        visible = maintenant
        if let dit {
            signal?(dit)
        }
    }

    /// Occultée : Mission Control s'ouvre ; de nouveau visible : il se ferme. Le premier état n'est dit que s'il
    /// est occulté (Mission Control déjà affiché, ou écran verrouillé : une lecture pour rien).
    nonisolated static func signal(avant: Bool?, maintenant visible: Bool) -> SignalMC? {
        guard visible != avant else { return nil }
        if avant == nil, visible {
            return nil
        }
        return visible ? .fermeture : .ouverture
    }

    /// Coin bas gauche de l'écran principal : loin de la barre, sous aucune autre fenêtre.
    private func cadre() -> NSRect {
        let ecran = ecranPrincipal()?.frame ?? .zero
        return NSRect(x: ecran.minX, y: ecran.minY, width: Self.cote, height: Self.cote)
    }

    private func replacer() {
        guard let fenetre else { return }
        let voulu = cadre()
        guard fenetre.frame != voulu else { return }
        fenetre.setFrame(voulu, display: false)
    }

    private static func creerFenetre(cadre: NSRect) -> NSPanel {
        let panneau = NSPanel(
            contentRect: cadre, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        panneau.isOpaque = false
        panneau.backgroundColor = .clear
        panneau.hasShadow = false
        panneau.ignoresMouseEvents = true
        panneau.isReleasedWhenClosed = false
        panneau.hidesOnDeactivate = false
        panneau.level = .screenSaver
        panneau.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary]
        panneau.setAccessibilityElement(false)
        return panneau
    }
}
