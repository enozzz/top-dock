import Foundation

/// Ce que l'on sait de la création et de la fermeture des bureaux par Mission Control.
enum VoieBureaux: Equatable, Sendable {
    /// Pas encore essayée (rien ne permet de le savoir sans ouvrir Mission Control).
    case inconnue
    /// Une opération a abouti : un arbre vide plus tard est un échec passager, jamais un constat.
    case disponible
    /// Mission Control s'est affiché avec un arbre vide (`ErreurBureaux.indisponible`) : plus d'essai,
    /// les éléments sont grisés et le « + » n'est plus proposé. Gardé pour cette version de macOS.
    case indisponible
}

/// Constat d'indisponibilité gardé dans les réglages de l'app, avec pour valeur la version de macOS
/// (`operatingSystemVersionString`, build compris) : une mise à jour de macOS l'efface. La clé porte
/// le numéro de la règle du constat : une règle corrigée efface les constats de l'ancienne.
struct MemoireVoieBureaux {
    /// v2 : l'arbre est aussi cherché sous WindowManager (macOS 27). Les constats de la v1, tirés d'un
    /// groupe `mc` du Dock vide alors que WindowManager montrait tout, sont faux.
    static let cle = "bureauxIndisponiblesSurMacOS.v2"
    /// Clés des règles précédentes, effacées au lancement.
    static let anciennesCles = ["bureauxIndisponiblesSurMacOS"]
    /// Version de macOS où la voie a été constatée indisponible.
    var lire: () -> String?
    var ecrire: (String?) -> Void
    /// Version de macOS en cours.
    var version: String
    /// Efface les constats des règles précédentes.
    var effacerAnciens: () -> Void = {}

    static var reglages: MemoireVoieBureaux {
        MemoireVoieBureaux(
            lire: { UserDefaults.standard.string(forKey: cle) },
            ecrire: { UserDefaults.standard.set($0, forKey: cle) },
            version: ProcessInfo.processInfo.operatingSystemVersionString,
            effacerAnciens: {
                for ancienne in anciennesCles {
                    UserDefaults.standard.removeObject(forKey: ancienne)
                }
            }
        )
    }

    /// Ne garde rien (essai : chaque lancement repasse par Mission Control, sans toucher le
    /// constat de l'app).
    static var aucune: MemoireVoieBureaux {
        MemoireVoieBureaux(
            lire: { nil },
            ecrire: { _ in },
            version: ProcessInfo.processInfo.operatingSystemVersionString
        )
    }

    /// Indisponible déjà constatée sur cette version de macOS.
    var indisponible: Bool {
        lire() == version
    }
}
