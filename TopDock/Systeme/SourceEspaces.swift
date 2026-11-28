import CoreGraphics
import Foundation
import SkyLightPrive

/// Lecture des bureaux et des fenêtres de chaque bureau.
protocol SourceEspaces: Sendable {
    /// Bureaux de chaque écran.
    func lire() -> [BureauxEcran]
    /// Numéros des fenêtres d'un bureau, même s'il n'est pas affiché.
    func fenetres(du bureau: UInt64) -> [CGWindowID]
    /// Bureaux sur lesquels se trouve une fenêtre.
    func bureaux(deLaFenetre fenetre: CGWindowID) -> [UInt64]
}

/// Bureaux lus par les API privées de SkyLight (le serveur de fenêtres).
///
/// Liées en faible : si macOS les retire, `disponible` est faux et rien n'est lu (aucun bureau, aucune
/// fenêtre par bureau). L'app se lance quand même, en mode réduit, et `--diagnostic` le dit.
struct EspacesSkyLight: SourceEspaces {
    /// Les quatre fonctions de SkyLight existent sur ce macOS (lu une fois).
    static let apiDisponibles = SkyLightPriveDisponible()

    /// Faux : repli sans SkyLight (injecté par les tests ; sinon `apiDisponibles`).
    let disponible: Bool

    init(disponible: Bool = EspacesSkyLight.apiDisponibles) {
        self.disponible = disponible
    }

    private var connexion: SLSConnectionID {
        SLSMainConnectionID()
    }

    func lire() -> [BureauxEcran] {
        guard disponible,
              let ecrans = SLSCopyManagedDisplaySpaces(connexion, nil)?.takeRetainedValue() as? [[String: Any]]
        else {
            return []
        }
        return ecrans.compactMap(DecodeurEspaces.decoder)
    }

    func fenetres(du bureau: UInt64) -> [CGWindowID] {
        var poser: UInt64 = 0
        var effacer: UInt64 = 0
        guard disponible else { return [] }
        let bureaux = [NSNumber(value: bureau)] as CFArray
        guard let ids = SLSCopyWindowsWithOptionsAndTags(connexion, 0, bureaux, 0x2, &poser, &effacer)?
            .takeRetainedValue() as? [NSNumber]
        else {
            return []
        }
        return ids.map(\.uint32Value)
    }

    func bureaux(deLaFenetre fenetre: CGWindowID) -> [UInt64] {
        guard disponible else { return [] }
        let fenetres = [NSNumber(value: fenetre)] as CFArray
        guard let ids = SLSCopySpacesForWindows(connexion, 0x7, fenetres)?.takeRetainedValue() as? [NSNumber] else {
            return []
        }
        return ids.map(\.uint64Value)
    }
}

/// Décodage des dictionnaires de `SLSCopyManagedDisplaySpaces`.
enum DecodeurEspaces {
    static func decoder(_ ecran: [String: Any]) -> BureauxEcran? {
        guard let identifiant = ecran["Display Identifier"] as? String,
              let bureaux = ecran["Spaces"] as? [[String: Any]]
        else {
            return nil
        }
        let tous = bureaux.compactMap { dict -> Bureau? in
            guard let id = identifiantBureau(dict) else { return nil }
            let genre: Bureau.Genre = switch (dict["type"] as? NSNumber)?.intValue {
            case 0: .utilisateur
            case 4: .pleinEcran
            default: .autre
            }
            return Bureau(id: id, genre: genre)
        }
        let actif = (ecran["Current Space"] as? [String: Any]).flatMap(identifiantBureau) ?? 0
        return BureauxEcran(identifiant: identifiant, tous: tous, actif: actif)
    }

    /// Seul `id64` compte, comme dans ISS : un bureau sans `id64` décalerait les index entre les deux.
    private static func identifiantBureau(_ dict: [String: Any]) -> UInt64? {
        (dict["id64"] as? NSNumber)?.uint64Value
    }
}
