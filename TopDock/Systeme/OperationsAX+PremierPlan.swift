import CoreGraphics

/// Ce que fait chaque étape de la mise au premier plan d'une fenêtre (`OperationsAX.premierPlan`) ;
/// remplacées dans les tests.
struct EtapesPremierPlan {
    /// L'app activée avec cette fenêtre devant et clé (`TopDockActiverFenetre`) ; faux si refusé.
    var fenetreSeule: (pid_t, CGWindowID) -> Bool
    /// Voie de secours : l'app activée en ne levant que sa fenêtre de devant (`TopDockActiverFenetreDevant`).
    var fenetreDevantSeule: (pid_t) -> Bool
    /// La fenêtre levée et rendue principale, par l'accessibilité.
    var lever: () -> Void
    /// L'app au premier plan par l'accessibilité : macOS refuse la voie de secours, ou l'app est masquée.
    var repli: (pid_t) -> Void
    var noter: (String) -> Void = { _ in }
}

extension OperationsAX {
    /// Met `fenetre` au premier plan. D'abord l'app activée avec cette fenêtre-là, nommée au serveur de
    /// fenêtres et rendue clé (`fenetreSeule`), puis levée et rendue principale. L'ancienne voie (levée et
    /// principale, puis l'app activée sans nommer de fenêtre) laissait l'app remettre devant sa fenêtre
    /// clé à l'activation, même sur un autre écran (relevé sur macOS 27 avec deux fenêtres du Finder, une
    /// par écran : celle de l'écran principal passait devant à chaque clic sur l'autre) ; elle reste le
    /// secours si les fonctions manquent ou si macOS refuse. Une app masquée passe par `activer`, dont le
    /// repli la rend visible à coup sûr. `valide` est relu juste avant chaque activation : faux, la demande
    /// est abandonnée.
    static func premierPlan(_ fenetre: Fenetre, masquee: Bool, etapes: EtapesPremierPlan, valide: () -> Bool) {
        guard valide() else { return }
        if !masquee {
            if etapes.fenetreSeule(fenetre.pid, fenetre.id) {
                etapes.lever()
                return
            }
            etapes.noter("fenêtre \(fenetre.id) : premier plan sans la fenêtre nommée (refusé ou indisponible)")
        }
        etapes.lever()
        guard valide() else { return }
        activer(fenetre.pid, masquee: masquee, fenetreDevantSeule: etapes.fenetreDevantSeule, repli: etapes.repli)
    }

    /// Voie de secours de `premierPlan` : met l'app au premier plan en ne levant que sa fenêtre de devant
    /// (aucune attente de l'app), qui peut être sa fenêtre clé sur un autre écran ; `repli` si macOS
    /// refuse, ou pour une app masquée, que `activate()` rend visible à coup sûr.
    static func activer(
        _ pid: pid_t,
        masquee: Bool = false,
        fenetreDevantSeule: (pid_t) -> Bool,
        repli: (pid_t) -> Void
    ) {
        guard masquee || !fenetreDevantSeule(pid) else { return }
        repli(pid)
    }
}
