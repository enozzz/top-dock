import CoreGraphics
import Foundation

// MARK: - Loupe et assombrissement des aperçus

extension ReglagesApercus {
    /// Quand les bureaux et les fenêtres que la souris ne vise pas s'assombrissent, dans les bureaux en miniature.
    enum Assombrir: String, Codable, CaseIterable, Sendable {
        /// Jamais (défaut).
        case jamais
        /// La souris sur la barre : le bureau de la pastille survolée et la fenêtre de l'icône survolée restent
        /// clairs.
        case barre
        /// La souris sur les aperçus : le bureau et la fenêtre sous elle restent clairs.
        case apercus
        /// Dans les deux cas.
        case toujours

        /// La souris sur la barre assombrit.
        var surLaBarre: Bool {
            self == .barre || self == .toujours
        }

        /// La souris sur les aperçus assombrit.
        var surLesApercus: Bool {
            self == .apercus || self == .toujours
        }
    }

    /// Ce qui s'assombrit autour de ce que la souris vise.
    enum PorteeAssombrissement: String, Codable, CaseIterable, Sendable {
        /// Les autres bureaux, et tout le bureau visé sauf sa fenêtre visée (défaut).
        case horsFenetre
        /// Seulement les autres bureaux : le bureau visé reste clair en entier.
        case autresBureaux
    }

    /// Loupe des fenêtres et des bureaux côte à côte, et assombrissement de ce que la souris ne vise pas.
    var visee: OptionsVisee {
        OptionsVisee(
            loupeFenetres: loupeFenetres ? grossissementFenetres : nil,
            loupeBureaux: loupeBureaux && bureauxCoteACote ? grossissementBureaux : nil,
            assombrir: assombrir,
            assombrissement: assombrissement,
            // Un bureau seul n'a pas d'autres bureaux à assombrir.
            portee: bureauxCoteACote ? porteeAssombrissement : .horsFenetre
        )
    }

    /// Loupe de l'icône posée sur la fenêtre survolée, `nil` si elle ne grossit pas.
    var loupeIconesPosees: LoupeIcones? {
        loupeIcones ? LoupeIcones(agrandissement: grossissementIcones) : nil
    }
}

/// Ce qui suit la souris dans les bureaux en miniature : la fenêtre visée grossit, ce qui n'est pas visé
/// s'assombrit.
struct OptionsVisee: Equatable, Sendable {
    /// Grossissement de la fenêtre visée, `nil` : aucun.
    var loupeFenetres: CGFloat?
    /// Bureaux côte à côte : grossissement de la case du bureau visé (`LoupeCases`), `nil` : aucun.
    var loupeBureaux: CGFloat?
    var assombrir: ReglagesApercus.Assombrir = .jamais
    /// Opacité du voile sombre posé sur ce qui n'est pas visé.
    var assombrissement: CGFloat = 0.4
    var portee: ReglagesApercus.PorteeAssombrissement = .horsFenetre
}

extension Reglages {
    /// Clés d'un profil d'aperçus qui disent si la loupe de ses icônes a déjà été réglée à part.
    private enum ClesLoupeIcones: String, CodingKey {
        case loupeIcones, grossissementIcones
    }

    /// Avant d'être réglée à part, la loupe des icônes posées sur les aperçus suivait celle de la barre : un profil
    /// qui ne la règle pas encore la reprend telle qu'elle était.
    mutating func reprendreLoupeIcones(_ decoder: Decoder) {
        guard let conteneur = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        let profils: [(CodingKeys, WritableKeyPath<Reglages, ReglagesApercus>)] = [
            (.apercusCourant, \.apercusCourant), (.apercusAutres, \.apercusAutres),
        ]
        for (cle, chemin) in profils {
            let profil = try? conteneur.nestedContainer(keyedBy: ClesLoupeIcones.self, forKey: cle)
            if profil?.contains(.loupeIcones) != true {
                self[keyPath: chemin].loupeIcones = loupe
            }
            if profil?.contains(.grossissementIcones) != true {
                self[keyPath: chemin].grossissementIcones = agrandissementLoupe
            }
        }
    }
}
