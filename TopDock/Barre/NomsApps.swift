import CoreGraphics

/// Noms des apps gardés par processus, pour les chemins fréquents (tri des logos par app à chaque
/// passage du filet, bulle de la loupe) : `NSRunningApplication` n'est lu qu'une fois par app. Le
/// bundle est gardé avec le nom : un numéro de processus qui resservirait à une autre app est relu.
/// Une app qui n'a plus de nom (quittée) n'est pas gardée. Une icône sans processus (app éteinte de
/// l'étagère, icône placée : numéro fictif) ou d'une app quittée prend le nom lu dans son paquet, gardé
/// par bundle : jamais l'identifiant du bundle tant que macOS trouve l'app. Un paquet introuvable (app
/// désinstallée) n'est pas recherché à chaque disposition : retenu jusqu'au prochain changement des fenêtres
/// (`garder`). Borné : chaque cache est vidé au-delà de `maximum`.
struct NomsApps {
    static let maximum = 256
    private var noms: [pid_t: (bundle: String, nom: String)] = [:]
    private var paquets: [String: String] = [:]
    private var introuvables: Set<String> = []

    var nombre: Int {
        noms.count + paquets.count + introuvables.count
    }

    mutating func nom(
        _ fenetre: Fenetre,
        lire: (pid_t) -> String?,
        paquet: (String) -> String? = { _ in nil }
    ) -> String {
        if fenetre.pid > 0 {
            if let connu = noms[fenetre.pid], connu.bundle == fenetre.bundle {
                return connu.nom
            }
            if let lu = lire(fenetre.pid) {
                if noms.count >= Self.maximum {
                    noms.removeAll(keepingCapacity: true)
                }
                noms[fenetre.pid] = (fenetre.bundle, lu)
                return lu
            }
        }
        if let connu = paquets[fenetre.bundle] {
            return connu
        }
        guard !introuvables.contains(fenetre.bundle) else { return fenetre.bundle }
        guard let lu = paquet(fenetre.bundle) else {
            if introuvables.count >= Self.maximum {
                introuvables.removeAll(keepingCapacity: true)
            }
            introuvables.insert(fenetre.bundle)
            return fenetre.bundle
        }
        if paquets.count >= Self.maximum {
            paquets.removeAll(keepingCapacity: true)
        }
        paquets[fenetre.bundle] = lu
        return lu
    }

    /// Oublie les processus qui n'ont plus de fenêtre dans l'index et les paquets introuvables (une app installée
    /// depuis sera trouvée) ; les noms des paquets trouvés restent.
    mutating func garder(_ pids: Set<pid_t>) {
        noms = noms.filter { pids.contains($0.key) }
        introuvables.removeAll(keepingCapacity: true)
    }
}

extension BarresController {
    /// Nom de l'app d'une fenêtre ou d'une icône sans processus (son bundle si macOS ne trouve pas l'app).
    func nomApp(_ fenetre: Fenetre) -> String {
        let actions = dependances.actions
        return nomsApps.nom(fenetre, lire: { actions.nomApp($0) }, paquet: { actions.nomPaquet($0) })
    }
}
