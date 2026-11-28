import CoreGraphics
import Foundation

/// « Regrouper les fenêtres d'une même app » : une seule icône par app et par pastille, à la place de sa
/// fenêtre la plus récente, qui la représente (clic, aperçus, titre). Avec les groupes de fenêtres,
/// l'ordre d'importance décide :
/// - groupes d'abord (défaut) : une fenêtre groupée reste dans son groupe, les autres fenêtres de son
///   app sont réunies dehors ; avec `dansLesGroupes`, les fenêtres d'une même app d'un même groupe y sont
///   aussi réunies (une icône par app dans le groupe) ;
/// - regrouper d'abord : toutes les fenêtres de l'app sont réunies hors des groupes ; un groupe qui ne
///   garde qu'une fenêtre dans la pastille ne s'y montre plus comme groupe (sans être dissous).
///
/// Logique pure.
enum ReunionApps {
    struct Resultat: Equatable {
        /// Logos de la pastille, dans leur ordre : une fenêtre par app réunie.
        var fenetres: [Fenetre]
        /// Fenêtres de chaque icône réunie (deux ou plus), la plus récente d'abord, par fenêtre qui la
        /// représente.
        var reunies: [CGWindowID: [Fenetre]] = [:]
        /// Groupe de chaque logo tel que la pastille le montre (regrouper d'abord : sans les fenêtres
        /// réunies, ni les groupes réduits à une fenêtre).
        var groupeDe: [CGWindowID: UUID] = [:]
        /// Fenêtres groupées que la pastille ne montre pas dans leur groupe (réunies dehors, ou seules
        /// restantes de leur groupe).
        var horsGroupes: Set<CGWindowID> = []
    }

    /// Une app, et son groupe quand les fenêtres sont réunies à l'intérieur des groupes.
    private struct Cle: Hashable {
        let pid: pid_t
        let groupe: UUID?
    }

    /// `fenetres` : celles de la pastille, dans l'ordre des logos ; `recence` : rang d'usage récent de
    /// chaque fenêtre (0 : la plus récente ; absente : après les autres, dans l'ordre des logos).
    static func reunir(
        _ fenetres: [Fenetre],
        recence: [CGWindowID: Int],
        groupeDe: [CGWindowID: UUID],
        groupesDabord: Bool,
        dansLesGroupes: Bool = false
    ) -> Resultat {
        let parGroupe = groupesDabord && dansLesGroupes
        let cle = { (fenetre: Fenetre) in Cle(pid: fenetre.pid, groupe: parGroupe ? groupeDe[fenetre.id] : nil) }
        let eligibles = fenetres.filter { !groupesDabord || parGroupe || groupeDe[$0.id] == nil }
        var parApp: [Cle: [Fenetre]] = [:]
        for fenetre in eligibles {
            parApp[cle(fenetre), default: []].append(fenetre)
        }
        let ordre = Dictionary(fenetres.enumerated().map { ($0.element.id, $0.offset) }) { premier, _ in premier }
        var reunies: [CGWindowID: [Fenetre]] = [:]
        var representant: [Cle: CGWindowID] = [:]
        for (app, membres) in parApp where membres.count > 1 {
            let tries = membres.sorted { gauche, droite in
                let rangGauche = recence[gauche.id] ?? Int.max
                let rangDroite = recence[droite.id] ?? Int.max
                return rangGauche != rangDroite ? rangGauche < rangDroite : (ordre[gauche.id] ?? 0) <
                    (ordre[droite.id] ?? 0)
            }
            guard let premiere = tries.first else { continue }
            reunies[premiere.id] = tries
            representant[app] = premiere.id
        }
        let reunieDe = Set(reunies.values.flatMap { $0.map(\.id) })
        let montrees = fenetres.filter { !reunieDe.contains($0.id) || representant[cle($0)] == $0.id }
        guard !groupesDabord else {
            return Resultat(fenetres: montrees, reunies: reunies, groupeDe: groupeDe)
        }
        // Regrouper d'abord : les fenêtres réunies sortent de leur groupe ; un groupe réduit à une
        // fenêtre dans la pastille ne s'y montre plus comme groupe.
        var horsGroupes = Set(reunieDe.filter { groupeDe[$0] != nil })
        var restants: [UUID: [CGWindowID]] = [:]
        for fenetre in montrees where !horsGroupes.contains(fenetre.id) {
            if let groupe = groupeDe[fenetre.id] {
                restants[groupe, default: []].append(fenetre.id)
            }
        }
        for ids in restants.values where ids.count < EtatGroupes.minimumMembres {
            horsGroupes.formUnion(ids)
        }
        let affiches = groupeDe.filter { !horsGroupes.contains($0.key) }
        return Resultat(fenetres: montrees, reunies: reunies, groupeDe: affiches, horsGroupes: horsGroupes)
    }
}

extension EtatGroupes {
    /// Les groupes tels que la barre les montre : sans les fenêtres `horsGroupes`, et sans ceux qui n'y
    /// gardent plus qu'une fenêtre (l'état enregistré, lui, ne change pas).
    func sans(_ horsGroupes: Set<CGWindowID>) -> EtatGroupes {
        guard !horsGroupes.isEmpty else { return self }
        let restants = groupes.compactMap { groupe -> GroupeFenetres? in
            guard groupe.membres.contains(where: { horsGroupes.contains($0.id) }) else { return groupe }
            var reduit = groupe
            reduit.membres.removeAll { horsGroupes.contains($0.id) }
            return reduit.membres.count >= Self.minimumMembres ? reduit : nil
        }
        return EtatGroupes(groupes: restants)
    }
}
