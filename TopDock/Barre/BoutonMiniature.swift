import AppKit

/// Miniature vue par VoiceOver : un bouton « titre » (« , capture ancienne »), qui met la fenêtre au
/// premier plan.
final class BoutonMiniature: NSAccessibilityElement {
    var appui: (() -> Void)?
    /// Cadre en coordonnées de l'écran, lu à chaque demande.
    var cadreLu: (() -> CGRect)?
    let titre: String
    var ancienne: Bool {
        didSet { setAccessibilityLabel(libelle) }
    }

    init(titre: String, ancienne: Bool) {
        self.titre = titre
        self.ancienne = ancienne
        super.init()
        setAccessibilityRole(.button)
        setAccessibilityLabel(libelle)
        setAccessibilityHelp(String(localized: "Met cette fenêtre au premier plan", comment: "VoiceOver help"))
    }

    private var libelle: String {
        ancienne
            ? String(
                localized: "\(titre), capture ancienne",
                comment: "VoiceOver: window title, then a note that the preview is outdated"
            )
            : titre
    }

    override func accessibilityPerformPress() -> Bool {
        guard let appui else { return false }
        appui()
        return true
    }

    override func accessibilityFrame() -> NSRect {
        cadreLu?() ?? super.accessibilityFrame()
    }
}

/// Textes de VoiceOver des aperçus.
enum TextesApercus {
    static let aideGroupe = String(localized: "Met le groupe au premier plan", comment: "VoiceOver help")

    static func fenetresDe(_ nomApp: String) -> String {
        String(localized: "Fenêtres de \(nomApp)", comment: "Previews of an app's windows; app name")
    }

    static func autresFenetres(_ reste: Int) -> String {
        String(
            localized: "\(reste) autres fenêtres non montrées",
            comment: "VoiceOver help: count of previews not shown"
        )
    }
}
