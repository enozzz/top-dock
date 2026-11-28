import CoreGraphics
import Foundation
import SkyLightPrive

/// État de la barre de menus de macOS, quand elle se masque toute seule.
protocol BarreMenusSysteme: Sendable {
    /// macOS masque la barre de menus hors plein écran (« Masquer automatiquement la barre des menus »).
    var masquageAuto: Bool { get }
    /// Cadres des barres de menus à l'écran, en coordonnées du haut : une barre cachée n'en a pas, une barre
    /// qui glisse a le sien décalé vers le haut.
    func cadresAffiches() -> [CGRect]
}

extension BarreMenusSysteme {
    /// De combien la barre de menus de cet écran est remontée : 0 descendue, sa hauteur presque cachée ; `nil`
    /// cachée. Seule la barre de ce même écran compte, d'après le milieu de son cadre (écrans empilés compris).
    func decalage(sur ecran: Ecran, cadres: [CGRect]) -> CGFloat? {
        let haut = ecran.cadreHaut.minY
        return cadres.first { cadre in
            cadre.midX >= ecran.cadreHaut.minX && cadre.midX < ecran.cadreHaut.maxX
                && cadre.maxY >= haut && cadre.minY < ecran.cadreHaut.maxY
        }.map { max(0, haut - $0.minY) }
    }
}

/// Lue dans le serveur de fenêtres. Constaté sur macOS 27 : réglage sur « Toujours », la fenêtre de la
/// barre de menus (propriétaire « Window Server », couche 24) quitte la liste des fenêtres à l'écran une
/// fois cachée, écran par écran, et glisse en 0,2 s environ, son ordonnée lisible à chaque image. Le nom de la fenêtre
/// n'est pas utilisé : il demande l'Enregistrement de l'écran.
struct BarreMenusServeur: BarreMenusSysteme {
    private static let coucheBarreMenus = Int(CGWindowLevelForKey(.mainMenuWindow))

    var masquageAuto: Bool {
        guard SLSBarreMenusLisible() else { return false }
        // Seul l'octet de poids faible est écrit : un booléen.
        var valeur: Int32 = 0
        guard SLSGetMenuBarAutohideEnabled(SLSMainConnectionID(), &valeur) == 0 else { return false }
        return valeur & 0xFF != 0
    }

    func cadresAffiches() -> [CGRect] {
        Self.cadresDesFenetres([.optionOnScreenOnly])
    }

    /// Cadres des fenêtres de barre de menus, en coordonnées du haut.
    static func cadresDesFenetres(_ options: CGWindowListOption) -> [CGRect] {
        let fenetres = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        return fenetres.compactMap { fenetre in
            guard fenetre[kCGWindowLayer as String] as? Int == coucheBarreMenus,
                  fenetre[kCGWindowOwnerName as String] as? String == "Window Server",
                  let bornes = fenetre[kCGWindowBounds as String] as? NSDictionary
            else {
                return nil
            }
            return CGRect(dictionaryRepresentation: bornes)
        }
    }
}
