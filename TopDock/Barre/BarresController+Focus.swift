import AppKit

// MARK: - Fenêtre au premier plan

/// Repère « Fenêtre au premier plan » (réglage `repereFocus`) : sur l'icône de la fenêtre qui a le focus
/// (l'icône réunie qui la représente avec « Regrouper par app »), sur chaque barre où elle est. Placée
/// avant les icônes de son bureau dans l'ordre d'importance, elle n'est jamais cachée derrière le « +n » :
/// elle prend la dernière place montrée de sa pastille.
extension BarresController {
    /// Démarre ou arrête le suivi du focus selon le réglage ; arrêté quand les barres sont masquées.
    func suivreFocus() {
        guard let focus = dependances.focus else { return }
        guard actif, quelquePart(\.logosAffiches), reglages.repereFocus != .aucun else {
            focus.changement = nil
            focus.arreter()
            return
        }
        focus.changement = { [weak self] in self?.focusChange() }
        focus.demarrer()
    }

    private func focusChange() {
        // L'icône au focus gardée hors du « +n » : la disposition change avec lui.
        if quelquePart(\.focusProtege) {
            rafraichir(deFond: true)
        }
        for identifiant in barres.keys {
            marquerFocus(identifiant)
        }
    }

    /// Fenêtre qui a le focus, quand le repère est demandé.
    var fenetreFocus: CGWindowID? {
        reglages.repereFocus == .aucun ? nil : dependances.focus?.fenetre
    }

    /// Pose le repère sur la barre de cet écran (après chaque coloration et à chaque changement de focus).
    func marquerFocus(_ identifiant: String) {
        guard let barre = barres[identifiant] else { return }
        let ids = fenetreFocus.map { focus in Set(barre.contenus.compactMap { Self.logo(de: focus, dans: $0) }) } ?? []
        let contraste = dependances.apparence.couleurs.accessibilite.contrasteAugmente
        barre.panel.vue.marquerFocus(ids, forme: reglages.repereFocus, contraste: contraste)
    }

    /// Logo qui représente `fenetre` dans une pastille : le sien, ou celui de son icône réunie.
    static func logo(de fenetre: CGWindowID, dans contenu: ContenuPastille) -> CGWindowID? {
        if contenu.fenetres.contains(where: { $0.id == fenetre }) {
            return fenetre
        }
        return contenu.reunies.first { $0.value.contains { $0.id == fenetre } }?.key
    }

    /// L'icône au focus, cachée derrière le « +n » d'une pastille, prend la dernière place montrée. Pur.
    static func garderFocus(
        _ contenus: [ContenuPastille],
        disposition: DispositionBarre,
        focus: CGWindowID?
    ) -> [ContenuPastille] {
        guard let focus else { return contenus }
        return zip(contenus, disposition.pastilles).map { contenu, pastille in
            let montres = pastille.logos.positions.count
            guard pastille.logos.reste > 0, montres > 0, let logo = logo(de: focus, dans: contenu),
                  let rang = contenu.fenetres.firstIndex(where: { $0.id == logo }), rang >= montres
            else {
                return contenu
            }
            var garde = contenu
            garde.fenetres.insert(garde.fenetres.remove(at: rang), at: montres - 1)
            return garde
        }
    }

    /// Ligne de `--diagnostic` : `Focus : fenêtre <id> | aucune ; repère <forme> sur <écran> logo <id>, …`.
    func ligneFocus() -> String {
        let fenetre = fenetreFocus.map { "fenêtre \($0)" } ?? "aucune"
        let poses = barres.keys.sorted().flatMap { identifiant in
            barres[identifiant]?.panel.vue.logosAvecFocus.sorted().map { "\(identifiant) logo \($0)" } ?? []
        }
        let sur = poses.isEmpty ? "aucun logo" : poses.joined(separator: ", ")
        return "Focus : \(fenetre) ; repère \(reglages.repereFocus.rawValue) sur \(sur)"
    }

    /// « Icônes seules » : la pastille unique mêle les fenêtres de tous les bureaux ; celle d'un autre
    /// bureau que l'affiché y est rejointe d'abord. Rend vrai si le bureau change.
    @discardableResult
    func rejoindreBureau(de fenetre: Fenetre, identifiant: String, index: Int) -> Bool {
        guard reglages(de: identifiant).contenu == .iconesSeules,
              let affiche = barres[identifiant]?.contenus[safe: index]?.bureau
        else {
            return false
        }
        guard let bureau = bureauDe(fenetre.id, ecran: identifiant) else {
            // Icônes seules unifiées : une fenêtre d'un autre écran, sur son bureau, sur son écran.
            return reglages.porteeIconesSeules == .unifie && rejoindreAutreEcran(fenetre)
        }
        guard bureau != affiche else { return false }
        retenir(bureau, ecran: identifiant)
        dependances.bascule.aller(vers: bureau, ecran: identifiant)
        return true
    }
}
