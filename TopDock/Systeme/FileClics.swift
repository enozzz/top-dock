import Foundation

/// Clics avalés en route vers le fil principal : un seul envoi à la fois ; tant qu'il n'est pas parti,
/// un glissement remplace le glissement en attente (seule la dernière position compte, même à
/// 120 événements par seconde), les appuis et relâchements gardent leur ordre.
final class FileClics: @unchecked Sendable {
    private let verrou = NSLock()
    private var enAttente: [ClicIntercepte] = []
    private var envoiPrevu = false

    /// Ajoute un clic ; vrai s'il faut prévoir un envoi (aucun n'est en route).
    func ajouter(_ clic: ClicIntercepte) -> Bool {
        verrou.withLock {
            if clic.phase == .glisse, enAttente.last?.phase == .glisse {
                enAttente[enAttente.count - 1] = clic
            } else {
                enAttente.append(clic)
            }
            guard !envoiPrevu else { return false }
            envoiPrevu = true
            return true
        }
    }

    /// Prend les clics en attente (sur le fil principal) ; l'envoi suivant pourra être prévu.
    func vider() -> [ClicIntercepte] {
        verrou.withLock {
            let clics = enAttente
            enAttente.removeAll()
            envoiPrevu = false
            return clics
        }
    }
}
