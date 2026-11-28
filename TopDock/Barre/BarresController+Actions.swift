import AppKit

// MARK: - Actions des gestes

/// Module Actions : ce que font le clic, ⌥ + clic et le clic du milieu sur un logo ou une pastille
/// (le clic droit ouvre toujours le menu). Par défaut, chaque geste garde son action habituelle.
extension BarresController {
    /// Clic de la vue sur une pastille (⌥ lu sur le dernier appui).
    func cliquerPastilleGeste(identifiant: String, index: Int) {
        let geste: Reglages.GesteSouris = geste.optionEvenement ? .optionClic : .clic
        executer(reglages.actionPastille(geste), identifiant: identifiant, index: index)
    }

    /// Clic simple tout en haut d'une pastille, logo dessous ou non : le bureau seul, sans fenêtre mise
    /// devant. Faux pour un clic ordinaire : marge coupée dans les Préférences ou bureau courant qui en est
    /// exempté, ⌥, étagère (pas de bureau), ou écran posé au-dessus de celui-ci (la souris y passe sans se
    /// coller à ce bord, ce point est une rangée comme une autre).
    func cliquerBordHaut(identifiant: String, index: Int) -> Bool {
        guard reglages.margeHautBureau, !geste.optionEvenement, let barre = barres[identifiant],
              let contenu = barre.contenus[safe: index], !contenu.etagere,
              !barre.ecran.aUnEcranAuDessus(parmi: dependances.ecrans.ecrans),
              !reglages.margeHautSaufCourant || !pastilleCourante(identifiant, contenu)
        else {
            return false
        }
        noter(.clic, "bord haut de la pastille \(index) de \(identifiant)")
        executer(reglages.actionPastille(.clic), identifiant: identifiant, index: index, focus: false)
        return true
    }

    /// Clic de la vue sur un logo (⌥ lu sur le dernier appui).
    func cliquerLogoGeste(identifiant: String, index: Int, fenetre id: CGWindowID) {
        let geste: Reglages.GesteSouris = geste.optionEvenement ? .optionClic : .clic
        executer(reglages.actionLogo(geste), identifiant: identifiant, index: index, fenetre: id)
    }

    /// Clic du milieu sur une barre : l'action réglée pour le logo ou la pastille sous la souris.
    func cliquerMilieu(en point: CGPoint) {
        switch prise(en: point) {
        case let .logo(ecran, index, _, fenetre):
            executer(reglages.actionLogo(.clicMilieu), identifiant: ecran, index: index, fenetre: fenetre.id)
        case let .pastille(ecran, index, _):
            executer(reglages.actionPastille(.clicMilieu), identifiant: ecran, index: index)
        case nil:
            break
        }
    }

    private func executer(_ action: Reglages.ActionPastille, identifiant: String, index: Int, focus: Bool = true) {
        switch action {
        case .allerAuBureau: cliquer(identifiant: identifiant, index: index, focus: focus)
        case .rien: break
        }
    }

    private func executer(_ action: Reglages.ActionLogo, identifiant: String, index: Int, fenetre id: CGWindowID) {
        guard action != .premierPlan else {
            // Le clic habituel : étagère, icône placée, autre écran et groupes compris.
            cliquerLogo(identifiant: identifiant, index: index, fenetre: id)
            return
        }
        guard !refuserPendantOperation(), let contenu = barres[identifiant]?.contenus[safe: index],
              !contenu.horsRangee, contenu.placees[id] == nil,
              let fenetre = contenu.fenetres.first(where: { $0.id == id })
        else {
            return
        }
        switch action {
        case .nouvelleFenetre:
            dupliquerFenetre(fenetre, identifiant: identifiant)
        case .fermerFenetre:
            dependances.actions.fermer(fenetre)
        case .masquerApp:
            dependances.actions.masquerApp(fenetre.pid)
        case .premierPlan, .rien:
            break
        }
    }

    /// Raccourci « Aller au bureau N » : sur l'écran sous la souris.
    func allerAuBureau(numero: Int) {
        let souris = dependances.ecrans.souris
        guard actif, !refuserPendantOperation(),
              let ecran = dependances.ecrans.ecrans.first(where: { $0.cadreHaut.contains(souris) })
              ?? dependances.ecrans.ecrans.first,
              let bureaux = dependances.espaces.lire().pour(ecran.identifiant),
              bureaux.numerotes.indices.contains(numero - 1)
        else {
            return
        }
        let bureau = bureaux.numerotes[numero - 1].id
        retenir(bureau, ecran: ecran.identifiant)
        dependances.bascule.aller(vers: bureau, ecran: ecran.identifiant)
    }
}
