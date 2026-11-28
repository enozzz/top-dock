import CoreGraphics

/// Noms des apps gardés par processus, pour les chemins fréquents (tri des logos par app à chaque
/// passage du filet, bulle de la loupe) : `NSRunningApplication` n'est lu qu'une fois par app. Le
/// bundle est gardé avec le nom : un numéro de processus qui resservirait à une autre app est relu.
/// Une app qui n'a plus de nom (quittée) n'est pas gardée. Borné : vidé au-delà de `maximum`.
struct NomsApps {
    static let maximum = 256
    private var noms: [pid_t: (bundle: String, nom: String)] = [:]

    var nombre: Int {
        noms.count
    }

    mutating func nom(_ fenetre: Fenetre, lire: (pid_t) -> String?) -> String {
        if let connu = noms[fenetre.pid], connu.bundle == fenetre.bundle {
            return connu.nom
        }
        guard let lu = lire(fenetre.pid) else { return fenetre.bundle }
        if noms.count >= Self.maximum {
            noms.removeAll(keepingCapacity: true)
        }
        noms[fenetre.pid] = (fenetre.bundle, lu)
        return lu
    }

    /// Oublie les processus qui n'ont plus de fenêtre dans l'index.
    mutating func garder(_ pids: Set<pid_t>) {
        noms = noms.filter { pids.contains($0.key) }
    }
}

extension BarresController {
    /// Nom de l'app d'une fenêtre (son bundle si l'app ne répond plus).
    func nomApp(_ fenetre: Fenetre) -> String {
        let actions = dependances.actions
        return nomsApps.nom(fenetre) { actions.nomApp($0) }
    }
}
