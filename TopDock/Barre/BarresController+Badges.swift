import CoreGraphics
import Foundation

// MARK: - Badges des apps

/// Option « Badges des apps » : le badge rouge que le Dock montre sur une app (non lus de Mail…) se pose
/// sur son icône dans la barre. Lu dans le Dock à chaque lecture des fenêtres (`BadgesDockAX`), seulement
/// quand l'option est active ; un changement redispose la barre (les images des logos), rien d'autre.
extension BarresController {
    func actualiserBadges() {
        guard reglages.badgesApps != .non, let source = dependances.badges else {
            if !badgesApps.isEmpty {
                badgesApps = [:]
                rafraichir()
            }
            return
        }
        guard lectureBadges == nil else { return }
        lectureBadges = Task { [weak self] in
            let lus = await Task.detached(priority: .utility) { source.lire() }.value
            guard let self else { return }
            lectureBadges = nil
            guard lus != badgesApps else { return }
            badgesApps = lus
            rafraichir(deFond: true)
        }
    }

    /// Ligne de `--diagnostic` (option active) : `Badges : <bundle> « <badge> », … ; posés <écran> logo <id>, …`.
    func lignesBadges() -> [String] {
        guard reglages.badgesApps != .non else { return [] }
        let lus = badgesApps.keys.sorted().map { "\($0) « \(badgesApps[$0] ?? "") »" }
        let poses = barres.keys.sorted().flatMap { identifiant in
            (barres[identifiant]?.contenus ?? [])
                .flatMap { $0.badges.keys.sorted().map { "\(identifiant) logo \($0)" } }
        }
        return ["Badges : " + (lus.isEmpty ? "aucun" : lus.joined(separator: ", ")) + " ; posés "
            + (poses.isEmpty ? "aucun" : poses.joined(separator: ", "))]
    }

    /// Les pastilles avec le badge de chaque app posé sur ses icônes, selon les réglages.
    func avecBadges(_ contenus: [ContenuPastille], affiche: UInt64?) -> [ContenuPastille] {
        guard reglages.badgesApps != .non, !badgesApps.isEmpty else { return contenus }
        return Self.marquerBadges(
            contenus,
            badges: badgesApps,
            gardees: Set(dependances.apps?.gardees ?? []),
            affiche: affiche,
            choix: (reglages.badgesApps, reglages.badgesSur)
        )
    }

    /// Pose les badges : pour chaque app badgée, ses icônes gardées (icône placée, ou dans l'étagère si
    /// elle y est gardée) et ses fenêtres (la plus récente : la première de la pastille du bureau affiché,
    /// puis des autres dans l'ordre ; ou toutes), choisies selon `choix`. Pur.
    nonisolated static func marquerBadges(
        _ contenus: [ContenuPastille],
        badges: [String: String],
        gardees: Set<String>,
        affiche: UInt64?,
        choix: (place: Reglages.PlaceBadges, cible: Reglages.CibleBadges)
    ) -> [ContenuPastille] {
        guard choix.place != .non else { return contenus }
        var marques = contenus
        let ordre = contenus.indices.sorted { gauche, droite in
            (contenus[gauche].bureau == affiche ? 0 : 1, gauche) < (contenus[droite].bureau == affiche ? 0 : 1, droite)
        }
        for (bundle, badge) in badges {
            var gardeesIci: [(Int, CGWindowID)] = []
            var fenetres: [(Int, CGWindowID)] = []
            for rang in ordre {
                let contenu = contenus[rang]
                for fenetre in contenu.fenetres where fenetre.bundle == bundle {
                    let gardee = contenu.placees[fenetre.id] != nil || contenu.etagere && gardees.contains(bundle)
                    if gardee {
                        gardeesIci.append((rang, fenetre.id))
                    } else if !contenu.etagere {
                        fenetres.append((rang, fenetre.id))
                    }
                }
            }
            let surFenetres = choix.place == .plusRecente ? Array(fenetres.prefix(1)) : fenetres
            let cibles: [(Int, CGWindowID)] = switch choix.cible {
            case .toutes: surFenetres.isEmpty ? gardeesIci : surFenetres
            case .gardeesSeules: gardeesIci
            case .gardeesEnPriorite: gardeesIci.isEmpty ? surFenetres : gardeesIci
            }
            for (rang, id) in cibles {
                marques[rang].badges[id] = badge
            }
        }
        return marques
    }
}
