import AppKit

/// Donne le focus après un changement de bureau, sans faire sauter macOS sur un autre bureau.
@MainActor
struct Focaliseur {
    let espaces: SourceEspaces
    let fenetres: FenetresSysteme
    let actions: ActionsFenetres
    let accessibilite: AccessibiliteSysteme
    let monPid: pid_t
    /// Fenêtres de Top Dock qui peuvent recevoir le focus, lues ici, sur le fil principal.
    var mesFenetres: @MainActor () -> Set<CGWindowID> = { IndexFenetres.fenetresDeTopDock(NSApp.windows) }

    /// Donne le focus à la fenêtre la plus en avant du bureau `bureau` sur l'écran `ecran`,
    /// seulement si aucune fenêtre de cet écran ne l'a déjà (macOS le donne souvent tout seul),
    /// et seulement à une fenêtre de ce bureau (sinon macOS saute sur un autre bureau). La lecture du
    /// focus et le choix se font dans la file des actions (`ActionsFenetres.focaliser`), hors du fil
    /// principal, avec le jeton du clic qui l'a demandée (`jeton`) : rien d'autre n'est annulé, et un clic
    /// suivant l'abandonne.
    func donner(ecran: Ecran, bureau: UInt64, jeton: UInt64) {
        guard accessibilite.autorise, espaces.lire().pour(ecran.identifiant)?.actif == bureau else { return }
        let choix = ChoixFocus(
            ecran: ecran,
            bureau: bureau,
            espaces: espaces,
            fenetres: fenetres,
            monPid: monPid,
            miennes: mesFenetres()
        )
        actions.focaliser(jeton: jeton) { choix.choisir(actuelle: $0) }
    }
}

/// Choix de la fenêtre qui reçoit le focus, fait dans la file des actions (lectures thread-safe).
struct ChoixFocus: Sendable {
    let ecran: Ecran
    let bureau: UInt64
    let espaces: SourceEspaces
    let fenetres: FenetresSysteme
    let monPid: pid_t
    let miennes: Set<CGWindowID>

    /// Fenêtre à mettre devant, ou `nil` si une fenêtre de cet écran a déjà le focus sur le bureau
    /// choisi (une fenêtre restée sur l'ancien bureau ferait revenir macOS sur celui-ci). Les Préférences
    /// de Top Dock comptent comme les autres : écartées, une fenêtre derrière elles passerait devant.
    func choisir(actuelle: FenetreAvecFocus?) -> Fenetre? {
        if let actuelle,
           ecran.cadreHaut.contains(CGPoint(x: actuelle.cadre.midX, y: actuelle.cadre.midY)),
           espaces.bureaux(deLaFenetre: actuelle.id).contains(bureau)
        {
            return nil
        }
        let candidate = fenetres.affichees().first { description in
            description.recoitLeFocus(monPid: monPid, miennes: miennes)
                && ecran.cadreHaut.contains(CGPoint(x: description.cadre.midX, y: description.cadre.midY))
                && espaces.bureaux(deLaFenetre: description.id).contains(bureau)
        }
        guard let candidate, let bundle = fenetres.bundle(de: candidate.pid) else { return nil }
        return Fenetre(id: candidate.id, pid: candidate.pid, bundle: bundle)
    }
}
