import Foundation

/// Journal borné d'une opération, pour `--diagnostic` : l'opération, ses étapes, la raison d'un refus.
/// Une nouvelle opération remplace la précédente ; une étape identique à la dernière n'est pas répétée ;
/// l'en-tête (l'opération) est toujours gardé, les étapes les plus anciennes partent d'abord.
struct JournalDepot: Equatable {
    static let taille = 12

    private(set) var etapes: [String] = []
    /// Un rangement lancé par `BarresController.lancer` attend sa fin.
    private(set) var finAttendue = false
    /// Un dépôt est en cours de traitement (entre `commencer` et `fermer`).
    private(set) var ouvert = false

    /// Nouvelle opération : le journal repart de cette étape.
    mutating func commencer(_ operation: String) {
        etapes = [operation]
        finAttendue = false
        ouvert = true
    }

    /// Fin du traitement du dépôt : un rangement lancé ensuite (menu de la sélection) ouvre son journal.
    mutating func fermer() {
        ouvert = false
    }

    mutating func noter(_ etape: String) {
        guard etapes.last != etape else { return }
        etapes.append(etape)
        if etapes.count > Self.taille {
            etapes.removeSubrange(1 ... etapes.count - Self.taille)
        }
    }

    /// Le rangement (ou un envoi vers un autre bureau) part : sa fin sera notée.
    mutating func lancer(
        _ etape: String = "rangement lancé",
        horsDepot: String = "rangement lancé hors d'un dépôt (menu de la sélection)"
    ) {
        if ouvert {
            noter(etape)
        } else {
            commencer(horsDepot)
            ouvert = false
        }
        finAttendue = true
    }

    /// Fin d'une opération : notée seulement pour un rangement lancé, et jamais sur un journal vide.
    mutating func finir(_ texte: String) {
        guard finAttendue, !etapes.isEmpty else { return }
        finAttendue = false
        noter("fin : \(texte)")
    }

    /// Étapes jointes, ou `vide` sans opération.
    func texte(vide: String) -> String {
        etapes.isEmpty ? vide : etapes.joined(separator: " → ")
    }
}
