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

    /// Clic du milieu sur une barre : l'action réglée pour le logo ou la pastille sous la souris (un logo d'un
    /// autre écran compris : c'est une vraie fenêtre, comme sa miniature ; et une icône de l'étagère). Sur ce qui va
    /// déjà se fermer, il l'annule.
    func cliquerMilieu(en point: CGPoint) {
        // Pendant un appui gauche, un geste est peut-être en cours sur cette barre.
        guard !geste.decideur.attendRelachement else { return }
        switch prise(en: point) ?? logoHorsRangee(en: point) {
        case let .logo(ecran, index, _, fenetre):
            guard !annulerFermeture(identifiant: ecran, index: index, logo: fenetre.id) else { return }
            executer(reglages.actionLogo(.clicMilieu), identifiant: ecran, index: index, fenetre: fenetre.id)
        case let .pastille(ecran, index, _):
            guard !annulerFermeture(identifiant: ecran, index: index, logo: nil) else { return }
            executer(reglages.actionPastille(.clicMilieu), identifiant: ecran, index: index)
        case nil:
            break
        }
    }

    /// Logo d'une pastille d'un autre écran, ou icône de l'étagère, sous `point` (coordonnées du haut), que `prise`
    /// laisse hors de la rangée.
    private func logoHorsRangee(en point: CGPoint) -> PriseGeste? {
        for identifiant in barres.keys.sorted() {
            guard let barre = barres[identifiant], barre.visible else { continue }
            let origine = origineHaut(barre)
            let local = NSPoint(x: point.x - origine.x, y: point.y - origine.y)
            guard barre.panel.frame.size.width > local.x, local.x >= 0, local.y >= 0,
                  let index = barre.panel.vue.pastille(a: local), let contenu = barre.contenus[safe: index],
                  contenu.horsRangee, let id = barre.panel.vue.fenetre(a: local, pastille: index),
                  let fenetre = contenu.fenetres.first(where: { $0.id == id })
            else {
                continue
            }
            return .logo(ecran: identifiant, index: index, bureau: contenu.bureau, fenetre: fenetre)
        }
        return nil
    }

    private func executer(_ action: Reglages.ActionPastille, identifiant: String, index: Int, focus: Bool = true) {
        switch action {
        case .allerAuBureau: cliquer(identifiant: identifiant, index: index, focus: focus)
        case .fermerSiVide: fermerBureauSiVide(identifiant: identifiant, index: index)
        case .rien: break
        }
    }

    /// Action d'un geste sur un logo. « Fermer la fenêtre » sur une icône réunie : la fenêtre qu'elle montre (la
    /// plus récente, cochée dans son menu), une par geste ; sur une icône de l'étagère, son app est quittée.
    private func executer(_ action: Reglages.ActionLogo, identifiant: String, index: Int, fenetre id: CGWindowID) {
        guard action != .premierPlan else {
            // Le clic habituel : étagère, icône placée, autre écran et groupes compris.
            cliquerLogo(identifiant: identifiant, index: index, fenetre: id)
            return
        }
        // Un logo d'un autre écran est une vraie fenêtre : il se ferme comme sa miniature ; les autres actions
        // restent à la rangée de cet écran.
        guard !refuserPendantOperation(), let contenu = barres[identifiant]?.contenus[safe: index],
              action == .fermerFenetre || !contenu.horsRangee, contenu.placees[id] == nil,
              let fenetre = contenu.fenetres.first(where: { $0.id == id })
        else {
            return
        }
        guard !contenu.etagere else {
            quitterParClic(fenetre)
            return
        }
        executer(action, sur: fenetre, identifiant: identifiant, bureau: contenu.bureau)
    }

    /// Action d'un geste sur cette fenêtre (son logo, ou sa miniature dans les aperçus).
    private func executer(_ action: Reglages.ActionLogo, sur fenetre: Fenetre, identifiant: String, bureau: UInt64) {
        switch action {
        case .nouvelleFenetre:
            dupliquerFenetre(fenetre, identifiant: identifiant)
        case .fermerFenetre:
            fermerParClic(fenetre, identifiant: identifiant, bureau: bureau)
        case .masquerApp:
            dependances.actions.masquerApp(fenetre.pid)
        case .premierPlan, .rien:
            break
        }
    }

    /// Clic du milieu sur une miniature des aperçus : l'action réglée pour le logo, sur sa fenêtre. Vrai pour
    /// « Mettre au premier plan » : les aperçus en font un clic.
    func cliquerMilieuApercu(_ fenetre: Fenetre, identifiant: String, bureau: UInt64) -> Bool {
        // Aussi un clic reçu par la fenêtre des aperçus, sans interception.
        molette.noterClic(a: horloge())
        let action = reglages.actionLogo(.clicMilieu)
        guard action != .premierPlan else { return true }
        guard !fenetre.estBureauVide, !refuserPendantOperation() else { return false }
        executer(action, sur: fenetre, identifiant: identifiant, bureau: bureau)
        return false
    }

    /// Clic du milieu (réglage « Fermer le bureau s'il est vide ») : le bureau de la pastille est fermé s'il n'a
    /// aucune icône (ni fenêtre, ni app placée) et aucune fenêtre que les réglages cacheraient (réduites
    /// comprises, même non montrées) ; des fenêtres qui vont toutes se fermer ne comptent pas. Une pastille avec
    /// d'autres icônes : rien, sans un bruit. Une pastille sans icône
    /// qui ne peut pas se fermer (fenêtre cachée, dernier bureau de l'écran, opération en cours, pas
    /// d'Accessibilité) : le son d'alerte, pour que le clic ne passe pas pour perdu.
    func fermerBureauSiVide(identifiant: String, index: Int) {
        guard let contenu = barres[identifiant]?.contenus[safe: index], !contenu.horsRangee, contenu.numero > 0,
              contenu.toutesLesFenetres.allSatisfy({ fermetures.estompees.contains($0.id) }),
              !refuserPendantOperation()
        else {
            return
        }
        guard seVide(contenu.bureau), operationsBureaux.autorise,
              operationsBureaux.peutFermer(contenu.bureau, ecran: identifiant),
              resteUnBureau(sans: contenu.bureau, ecran: identifiant)
        else {
            noter(.clic, "bureau \(contenu.bureau) de \(identifiant) pas fermé (geste) : pas vide ou dernier")
            geste.bip()
            return
        }
        fermerBureauParClic(contenu.bureau, identifiant: identifiant)
    }

    /// Raccourci « Aller au bureau N » : sur l'écran sous la souris.
    func allerAuBureau(numero: Int) {
        let souris = dependances.ecrans.souris
        guard actif, !refuserPendantOperation(),
              let ecran = dependances.ecrans.ecrans.first(where: { NSMouseInRect(souris, $0.cadre, false) })
              ?? dependances.ecrans.ecrans.first,
              let bureaux = dependances.espaces.lire().pour(ecran.identifiant),
              bureaux.numerotes.indices.contains(numero - 1)
        else {
            return
        }
        let bureau = bureaux.numerotes[numero - 1].id
        // Un survol qui attend son délai, ou un aperçu qui montre une fenêtre sur son bureau, ne le remplace pas.
        oublierEntreeDifferee()
        if visiteApercu?.ecran == ecran.identifiant {
            visiteApercu = nil
            fermerApercus()
        }
        // Souris sur la barre : on reste sur le bureau demandé, la sortie n'y revient pas.
        if survol?.ecran == ecran.identifiant {
            survol?.origine = bureau
            survol?.vu = bureau
        }
        if visiteAutreEcran?.ecran == ecran.identifiant {
            finirVisiteAutreEcran(resteSur: ecran.identifiant)
        }
        retenir(bureau, ecran: ecran.identifiant)
        dependances.bascule.aller(vers: bureau, ecran: ecran.identifiant)
    }
}
