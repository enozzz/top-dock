import AppKit

/// Icône de Top Dock dans la barre de menus : la section « Bureaux » (chemin au clavier et pour
/// VoiceOver), puis Réglages, Rechercher les mises à jour (si Sparkle est configuré), Autorisations,
/// Pause, Enregistrer un rapport, et Quitter.
@MainActor
final class MenuBarreController: NSObject, NSMenuDelegate {
    private let ouvrirPreferences: () -> Void
    private let basculerPause: () -> Void
    private let rechercherMisesAJour: (() -> Void)?
    /// Ouvre la fenêtre des autorisations.
    var ouvrirAutorisations: (() -> Void)?
    /// Enregistre un rapport (activité des 30 dernières secondes, état des barres) dans
    /// `~/Library/Logs/Top Dock`.
    var enregistrerRapport: (() -> Void)?
    /// Éléments de la section « Bureaux », demandés à chaque ouverture du menu.
    var elementsBureaux: (() -> [NSMenuItem])?
    var basculerModePerformance: (() -> Void)?
    /// Version d'une mise à jour trouvée en arrière-plan et pas encore vue, relue à chaque ouverture.
    var miseAJourEnAttente: (() -> String?)?
    /// « Rechercher les mises à jour… », ou « Installer Top Dock X.Y.Z… » quand une version attend.
    private var elementMisesAJour: NSMenuItem?
    /// Menu de l'icône.
    private(set) lazy var menu: NSMenu = construireMenu()
    /// Éléments de la section « Bureaux » en tête du menu, remplacés à chaque ouverture.
    private var section: [NSMenuItem] = []

    private var statusItem: NSStatusItem?
    private let elementPerformance = NSMenuItem(
        title: String(localized: "Mode performance", comment: "Settings switch and menu item"),
        action: #selector(performance),
        keyEquivalent: ""
    )
    private let elementPause = NSMenuItem(
        title: String(localized: "Pause", comment: "Menu item: pause Top Dock"),
        action: #selector(pause),
        keyEquivalent: ""
    )

    init(
        ouvrirPreferences: @escaping () -> Void,
        basculerPause: @escaping () -> Void,
        rechercherMisesAJour: (() -> Void)? = nil
    ) {
        self.ouvrirPreferences = ouvrirPreferences
        self.basculerPause = basculerPause
        self.rechercherMisesAJour = rechercherMisesAJour
    }

    func installer() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(
            systemSymbolName: "menubar.dock.rectangle",
            accessibilityDescription: "Top Dock"
        )
        item.menu = menu
        statusItem = item
    }

    /// Fenêtre de l'icône dans la barre de menus : macOS la déplace quand une icône à sa droite change
    /// de largeur, ou quand la barre de menus active passe sur un autre écran.
    var fenetreIcone: NSWindow? {
        statusItem?.button?.window
    }

    /// Cadre de l'icône (repère d'AppKit), si elle est affichée (macOS peut la cacher faute de place).
    var cadreIcone: CGRect? {
        guard let fenetre = fenetreIcone, fenetre.isVisible, fenetre.occlusionState.contains(.visible),
              fenetre.frame.width > 0
        else {
            return nil
        }
        return fenetre.frame
    }

    func mettreAJour(modePerformance: Bool) {
        elementPerformance.state = modePerformance ? .on : .off
    }

    func mettreAJour(enPause: Bool) {
        elementPause.title = enPause
            ? String(localized: "Reprendre", comment: "Menu item: resume Top Dock after a pause")
            : String(localized: "Pause", comment: "Menu item: pause Top Dock")
        elementPause.state = enPause ? .on : .off
        statusItem?.button?.appearsDisabled = enPause
    }

    /// Menu ouvert (vrai) ou fermé (faux) : les barres cessent d'avaler les clics pendant qu'il est
    /// ouvert (un clic sur une pastille le ferme, comme ailleurs).
    var ouverture: ((Bool) -> Void)?

    func menuWillOpen(_ menu: NSMenu) {
        guard menu === self.menu else { return }
        ouverture?(true)
    }

    func menuDidClose(_ menu: NSMenu) {
        guard menu === self.menu else { return }
        ouverture?(false)
    }

    /// Reconstruit la section « Bureaux » à l'ouverture du menu (jamais en continu).
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === self.menu else { return }
        for element in section {
            menu.removeItem(element)
        }
        actualiserMisesAJour()
        section = elementsBureaux?() ?? []
        if !section.isEmpty {
            section.append(.separator())
        }
        for (rang, element) in section.enumerated() {
            menu.insertItem(element, at: rang)
        }
    }

    static let titreRechercher = String(localized: "Rechercher les mises à jour…")

    /// Rappel discret de Sparkle : le titre dit la version qui attend (pas de fenêtre au premier plan).
    private func actualiserMisesAJour() {
        guard let element = elementMisesAJour else { return }
        if let version = miseAJourEnAttente?() {
            element.title = String(
                localized: "Installer Top Dock \(version)…",
                comment: "Menu item; the argument is a version number"
            )
            element.image = NSImage(systemSymbolName: "arrow.down.circle.fill", accessibilityDescription: nil)
        } else {
            element.title = Self.titreRechercher
            element.image = nil
        }
    }

    private func construireMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self

        let elementPreferences = NSMenuItem(
            title: String(localized: "Préférences…", comment: "Menu item opening the settings window"),
            action: #selector(preferences),
            keyEquivalent: ","
        )
        elementPreferences.target = self
        menu.addItem(elementPreferences)

        if rechercherMisesAJour != nil {
            let element = NSMenuItem(title: Self.titreRechercher, action: #selector(misesAJour), keyEquivalent: "")
            element.target = self
            menu.addItem(element)
            elementMisesAJour = element
        }

        let elementAutorisations = NSMenuItem(
            title: String(localized: "Autorisations…", comment: "Menu item opening the permissions window"),
            action: #selector(autorisations),
            keyEquivalent: ""
        )
        elementAutorisations.target = self
        menu.addItem(elementAutorisations)

        elementPause.target = self
        menu.addItem(elementPause)

        elementPerformance.target = self
        menu.addItem(elementPerformance)

        menu.addItem(.separator())

        let elementRapport = NSMenuItem(
            title: String(
                localized: "Enregistrer un rapport",
                comment: "Menu item saving a report (last 30 seconds of activity) to ~/Library/Logs/Top Dock"
            ),
            action: #selector(rapport),
            keyEquivalent: ""
        )
        elementRapport.target = self
        elementRapport.image = NSImage(systemSymbolName: "ladybug", accessibilityDescription: nil)
        menu.addItem(elementRapport)

        menu.addItem(.separator())

        let elementQuitter = NSMenuItem(
            title: String(localized: "Quitter Top Dock"),
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        menu.addItem(elementQuitter)

        return menu
    }

    @objc private func preferences() {
        ouvrirPreferences()
    }

    @objc private func autorisations() {
        ouvrirAutorisations?()
    }

    @objc private func rapport() {
        enregistrerRapport?()
    }

    @objc private func misesAJour() {
        rechercherMisesAJour?()
    }

    @objc private func performance() {
        basculerModePerformance?()
    }

    @objc private func pause() {
        basculerPause()
    }
}
