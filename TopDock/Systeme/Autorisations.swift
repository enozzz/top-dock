import AppKit
import ApplicationServices

/// Une autorisation macOS dont Top Dock a besoin.
enum Autorisation: CaseIterable, Sendable {
    case accessibilite
    case enregistrementEcran

    var titre: String {
        switch self {
        case .accessibilite: String(localized: "Accessibilité", comment: "macOS privacy permission name")
        case .enregistrementEcran:
            String(localized: "Enregistrement de l'écran", comment: "macOS privacy permission name")
        }
    }

    /// Pourquoi Top Dock en a besoin, et ce qui manque sans elle.
    var raison: String {
        switch self {
        case .accessibilite:
            String(localized: """
            Pour changer de bureau au survol et au clic, lire la place prise par les menus et les icônes, \
            et donner le focus à la bonne fenêtre. Sans elle, les pastilles montrent les bureaux \
            mais ne permettent pas d'en changer, et la barre réserve une place fixe de chaque côté.
            """)
        case .enregistrementEcran:
            String(localized: """
            Pour les aperçus des fenêtres au survol d'une icône, et le titre des fenêtres des autres bureaux \
            dans les menus et la bulle de la loupe. Sans elle, pas d'aperçus, et Top Dock affiche le nom \
            de l'app à la place des titres. macOS redemande régulièrement l'accord pour les captures.
            """)
        }
    }

    fileprivate var volet: String {
        switch self {
        case .accessibilite: "Privacy_Accessibility"
        case .enregistrementEcran: "Privacy_ScreenCapture"
        }
    }
}

/// État et demandes des autorisations.
@MainActor
protocol GestionAutorisations {
    func accordee(_ autorisation: Autorisation) -> Bool
    /// Affiche la demande de macOS et ouvre le bon volet des Réglages Système.
    func demander(_ autorisation: Autorisation)
}

extension GestionAutorisations {
    var manquantes: [Autorisation] {
        Autorisation.allCases.filter { !accordee($0) }
    }
}

struct AutorisationsSysteme: GestionAutorisations {
    func accordee(_ autorisation: Autorisation) -> Bool {
        switch autorisation {
        case .accessibilite: AXIsProcessTrusted()
        case .enregistrementEcran: CGPreflightScreenCaptureAccess()
        }
    }

    func demander(_ autorisation: Autorisation) {
        switch autorisation {
        case .accessibilite:
            // Valeur de kAXTrustedCheckOptionPrompt (variable C globale, inaccessible en Swift 6 strict).
            // La demande de macOS a son propre bouton vers les Réglages : on n'ouvre pas une seconde fenêtre.
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            return
        case .enregistrementEcran:
            // La demande ne s'affiche qu'une fois par app : ensuite, seul le volet des Réglages permet d'accorder.
            if CGRequestScreenCaptureAccess() {
                return
            }
        }
        let adresse = "x-apple.systempreferences:com.apple.preference.security?\(autorisation.volet)"
        if let url = URL(string: adresse) {
            NSWorkspace.shared.open(url)
        }
    }
}
