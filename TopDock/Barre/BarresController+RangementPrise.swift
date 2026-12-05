import AppKit

/// Ranger un bureau, à l'appui : la pastille prise peut-elle se ranger (`pastilleRangeable`), ou l'appui le
/// voulait-il sans qu'elle le puisse (`rangementRefuse`, dit par `refuserRangement` une fois emmenée de côté) ?
extension BarresController {
    /// Un appui sur cette pastille, ou sur un de ses logos hors de la sélection, peut la ranger : ⌘ seul, ou sans
    /// touche le fond d'une pastille sélectionnée (un logo sans touche glisse sa fenêtre) ; une pastille de l'écran
    /// parmi au moins deux (pas le « + »), pont en jeu, aucune opération en cours, bureaux de l'écran lus.
    func pastilleRangeable(_ prise: PriseGeste, clic: ClicIntercepte) -> Bool {
        guard modificateursDeRangement(prise, clic: clic), !clic.option, operationsBureaux.rangementPossible,
              !operationExclusive, !priseDansSelection(prise), let barre = barres[prise.ecran], barre.visible,
              barre.contenus[safe: prise.index]?.horsRangee == false
        else {
            return false
        }
        let origine = origineHaut(barre)
        guard !barre.panel.vue.surLePlus(NSPoint(x: clic.point.x - origine.x, y: clic.point.y - origine.y)) else {
            return false
        }
        let rangeables = pastillesRangeables(prise.ecran)
        return rangeables.count > 1 && rangeables.contains(prise.bureau)
            && dependances.espaces.lire().strictementPour(prise.ecran) != nil
    }

    /// L'appui voulait ranger la pastille de l'écran prise par son fond (⌘ seul, ou sans touche une pastille
    /// sélectionnée ; pas le « + »), qui ne le peut pas (`rangeable` faux) : emmenée de côté, elle le dira
    /// (`refuserRangement`) plutôt que de rester en place sans rien dire.
    func rangementRefuse(_ prise: PriseGeste, clic: ClicIntercepte, rangeable: Bool) -> Bool {
        guard !rangeable, case .pastille = prise, modificateursDeRangement(prise, clic: clic), !clic.option,
              let barre = barres[prise.ecran], barre.visible, barre.contenus[safe: prise.index]?.horsRangee == false
        else {
            return false
        }
        let origine = origineHaut(barre)
        return !barre.panel.vue.surLePlus(NSPoint(x: clic.point.x - origine.x, y: clic.point.y - origine.y))
    }

    /// Une pastille qui devait se ranger, mais ne le peut pas, est emmenée de côté : le son d'alerte le dit ; si
    /// c'est que macOS ne permet pas de ranger les bureaux (pont absent ou coupé pour la session), la bulle le dit
    /// aussi, avec le bouton de Mission Control.
    func refuserRangement(_ prise: PriseGeste) {
        geste.bip()
        guard !operationsBureaux.rangementPossible else {
            geste.journal.noter("rangement refusé : une seule pastille ou bureaux de l'écran pas encore lus")
            noter(.geste, "rangement refusé sur \(prise.ecran) : une seule pastille ou bureaux pas lus")
            return
        }
        let coupe = operationsBureaux.rangementCoupe
        geste.journal.noter("rangement refusé : \(coupe ? "pont coupé pour la session" : "pas de pont qui range")")
        noter(.geste, "rangement refusé sur \(prise.ecran) : \(coupe ? "pont coupé" : "pont indisponible")")
        montrerBulle(Signalement(
            ecran: prise.ecran,
            texte: coupe ? OperationsBureaux.texteRangementRefuse : OperationsBureaux.texteRangementIndisponible,
            reglages: false,
            missionControl: true
        ))
    }

    /// ⌘ seul, quelle que soit la prise ; sans touche, seulement le fond d'une pastille sélectionnée (sinon la
    /// pastille emmène la barre).
    private func modificateursDeRangement(_ prise: PriseGeste, clic: ClicIntercepte) -> Bool {
        if clic.modificateurs == [.commande] {
            return true
        }
        guard clic.modificateurs.isEmpty, case .pastille = prise else { return false }
        return selection.contenu.contient(bureau: prise.bureau)
    }
}
