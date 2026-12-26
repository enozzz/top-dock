import CoreGraphics
import Foundation

/// Fenêtres qu'on vient de demander depuis la barre (app de l'étagère, icône placée, « Nouvelle fenêtre ») : à leur
/// arrivée, leur icône entre aussitôt dans sa pastille, souris sur la barre ou les aperçus comprise. Tout autre
/// changement attend, lui, que la souris en sorte. Pur.
struct OuverturesAttendues {
    /// Une app peut être longue à lancer, ou rouvrir plusieurs fenêtres l'une après l'autre.
    static let duree: TimeInterval = 30
    /// Lectures des fenêtres après la demande, en plus de celles de l'index : la fenêtre arrive souvent entre deux
    /// lectures. Chaque attente suit la précédente.
    static let lectures: [Duration] = [
        .milliseconds(400), .milliseconds(400), .milliseconds(700), .milliseconds(1500), .seconds(3),
    ]

    private struct Attente {
        /// Fenêtres que l'app avait avant la demande.
        let connues: Set<CGWindowID>
        let echeance: Date
    }

    private var attentes: [String: Attente] = [:]

    /// Une fenêtre de l'app `bundle` est demandée ; `fenetres` : toutes celles d'à présent.
    mutating func attendre(_ bundle: String, fenetres: [Fenetre], maintenant: Date) {
        // Une seconde demande avant l'arrivée de la première garde ce qui était connu avant elle.
        let connues = attentes[bundle].flatMap { maintenant < $0.echeance ? $0.connues : nil }
            ?? Set(fenetres.filter { $0.bundle == bundle }.map(\.id))
        attentes[bundle] = Attente(connues: connues, echeance: maintenant.addingTimeInterval(Self.duree))
    }

    /// Apps dont une fenêtre est attendue.
    func apps(maintenant: Date) -> Set<String> {
        attentes.isEmpty ? [] : Set(attentes.filter { maintenant < $0.value.echeance }.keys)
    }

    /// Fenêtres demandées déjà arrivées, parmi `fenetres`.
    func arrivees(_ fenetres: [Fenetre], maintenant: Date) -> Set<CGWindowID> {
        guard !attentes.isEmpty else { return [] }
        return Set(fenetres.filter { fenetre in
            guard let attente = attentes[fenetre.bundle], maintenant < attente.echeance else { return false }
            return !attente.connues.contains(fenetre.id)
        }.map(\.id))
    }
}

extension ContenuPastille {
    /// Cette pastille, telle qu'on la voit, avec les seules fenêtres `arrivees` prises dans `neuve`, la même
    /// recalculée à l'instant : rien d'autre ne change de place. Une fenêtre d'une app déjà réunie sous une icône y
    /// entre, celle d'une app placée prend la place de son icône, une autre vient après l'icône qu'elle suit dans
    /// `neuve`. `nil` si elle n'en reçoit aucune.
    func recevant(
        _ arrivees: Set<CGWindowID>,
        de neuve: ContenuPastille,
        groupeDe: [CGWindowID: UUID] = [:]
    ) -> ContenuPastille? {
        let montrees = Set(toutesLesFenetres.map(\.id))
        var complete = self
        var suivante = 0
        var change = false
        for logo in neuve.fenetres where neuve.placees[logo.id] == nil {
            let membres = neuve.representees(par: logo)
            let place = complete.rang(de: logo, membres: membres, neuve: neuve)
            let nouvelle = membres.contains { arrivees.contains($0.id) && !montrees.contains($0.id) }
            if let place {
                if nouvelle {
                    complete.remplacer(place, par: logo, membres: membres)
                }
                suivante = place + 1
            } else if nouvelle {
                suivante = min(suivante, complete.fenetres.count)
                complete.fenetres.insert(logo, at: suivante)
                complete.reunies[logo.id] = membres.count > 1 ? membres : nil
                suivante += 1
            }
            // Ni montrée ni demandée : elle attend la fin du survol.
            guard nouvelle else { continue }
            change = true
            for membre in membres {
                complete.secondaires[membre.id] = neuve.secondaires[membre.id]
                if neuve.reduites.contains(membre.id) {
                    complete.reduites.insert(membre.id)
                }
            }
        }
        guard change else { return nil }
        complete.horsGroupes.formUnion(neuve.horsGroupes)
        // Une icône placée dans un groupe y reste, parmi ses fenêtres.
        var groupes = groupeDe
        for case let (id, .groupe(groupe)) in complete.placees.mapValues(\.lieu) {
            groupes[id] = groupe
        }
        complete.fenetres = OrdreGroupes.regrouper(
            complete.fenetres,
            groupeDe: groupes.filter { !complete.horsGroupes.contains($0.key) }
        )
        return complete
    }

    /// Rang de l'icône qui montre déjà l'une des fenêtres `membres` du logo de `neuve`, ou de l'icône placée de son
    /// app que `neuve` n'a plus.
    private func rang(de logo: Fenetre, membres: [Fenetre], neuve: ContenuPastille) -> Int? {
        let ids = Set(membres.map(\.id))
        return fenetres.firstIndex { !ids.isDisjoint(with: representees(par: $0).map(\.id)) }
            ?? fenetres.firstIndex { placees[$0.id]?.bundle == logo.bundle && neuve.placees[$0.id] == nil }
    }

    /// L'icône du rang `rang` devient celle de `logo`, à la même place ; les fenêtres qu'elle seule montrait encore
    /// y restent.
    private mutating func remplacer(_ rang: Int, par logo: Fenetre, membres: [Fenetre]) {
        let ancienne = fenetres[rang]
        let ids = Set(membres.map(\.id))
        let restantes = placees[ancienne.id] == nil
            ? representees(par: ancienne).filter { !ids.contains($0.id) } : []
        placees[ancienne.id] = nil
        placeesOuvertes.remove(ancienne.id)
        reunies[ancienne.id] = nil
        fenetres[rang] = logo
        let reunie = membres + restantes
        reunies[logo.id] = reunie.count > 1 ? reunie : nil
        if ancienne.id != logo.id {
            badges[logo.id] = badges.removeValue(forKey: ancienne.id) ?? badges[logo.id]
        }
    }
}
