import Foundation

// MARK: - Aperçus

extension ModelePreferences {
    /// Réglages d'aperçus à part laissés par une mise en commun, et les réglages communs qu'elle a donnés :
    /// rallumer sans avoir changé ces derniers rend les premiers.
    struct ApercusEcartes: Equatable {
        let courant: ReglagesApercus
        let autres: ReglagesApercus
        let communs: ReglagesApercus
    }

    /// Réglages d'aperçus montrés dans les Préférences (communs : ceux du bureau courant).
    var cheminApercus: WritableKeyPath<Reglages, ReglagesApercus> {
        autresMontres ? \.apercusAutres : \.apercusCourant
    }

    /// Recopie les réglages d'aperçus montrés sur l'autre genre de bureaux.
    func copierApercus() {
        if autresMontres {
            reglages.apercusCourant = reglages.apercusAutres
        } else {
            reglages.apercusAutres = reglages.apercusCourant
        }
    }

    /// Change les réglages d'aperçus montrés ; communs, ceux des autres bureaux suivent.
    func modifierApercus(_ changement: (inout ReglagesApercus) -> Void) {
        var nouveaux = reglages
        changement(&nouveaux[keyPath: cheminApercus])
        nouveaux.accorderApercus()
        reglages = nouveaux
    }

    /// Réglages d'aperçus à part pour le bureau courant et pour les autres bureaux, ou les mêmes pour tous.
    var apercusDistincts: Bool {
        get { reglages.apercusDistincts }
        set { distinguerApercus(newValue) }
    }

    /// À part, les autres bureaux partent des réglages communs, ou retrouvent les leurs si les réglages
    /// communs n'ont pas changé depuis leur mise en commun. Communs, ce sont les réglages montrés qui valent
    /// pour tous (ce qu'on voit ne change pas), sauf s'ils coupent les aperçus et pas les autres.
    private func distinguerApercus(_ distincts: Bool) {
        guard distincts != reglages.apercusDistincts else { return }
        var nouveaux = reglages
        let avant = (courant: nouveaux.apercusCourant, autres: nouveaux.apercusAutres)
        if distincts {
            if let ecartes = apercusEcartes, ecartes.communs == nouveaux.apercusCourant {
                nouveaux.apercusCourant = ecartes.courant
                nouveaux.apercusAutres = ecartes.autres
            } else {
                nouveaux.apercusAutres = nouveaux.apercusCourant
            }
        } else {
            let montres = nouveaux[keyPath: cheminApercus]
            let autres = autresMontres ? nouveaux.apercusCourant : nouveaux.apercusAutres
            nouveaux.apercusCourant = montres.actifs || !autres.actifs ? montres : autres
            apercusAutresMontres = false
        }
        nouveaux.apercusDistincts = distincts
        nouveaux.accorderApercus()
        apercusEcartes = distincts
            ? nil : ApercusEcartes(courant: avant.courant, autres: avant.autres, communs: nouveaux.apercusCourant)
        reglages = nouveaux
    }

    /// Une rangée d'icônes seules n'a pas de pastilles : ni autres bureaux à part, ni bureau de la pastille.
    var autresBureauxPossibles: Bool {
        reglages.contenu != .iconesSeules
    }

    /// Chaque genre de bureau a ses réglages d'aperçus dans les Préférences.
    var apercusParGenre: Bool {
        reglages.apercusDistincts && autresBureauxPossibles
    }

    /// Les réglages d'aperçus montrés sont ceux des autres bureaux seuls.
    var autresMontres: Bool {
        apercusParGenre && apercusAutresMontres
    }

    /// Les réglages d'aperçus montrés valent pour les autres bureaux (les leurs, ou les réglages communs).
    var autresConcernes: Bool {
        !reglages.apercusDistincts || autresMontres
    }

    /// Autres bureaux montrés, mais rien d'eux n'apparaît dans la barre, même au survol.
    var autresBureauxInvisibles: Bool {
        guard autresMontres else { return false }
        return reglages.apercusAutres.mode == .bureau
            ? reglages.manquePartout(pour: .bureauxDeLEcran, ecrans: ecrans.map(\.id)) != nil
            && reglages.bureauxMontres == .courant
            : reglages.manquePartout(pour: .bureauxDeLEcran, ecrans: ecrans.map(\.id)) != nil
    }

    /// Aperçus possibles pour le genre de bureau montré (communs : la même réponse pour les deux).
    var apercusMontresPossibles: Bool {
        reglages.apercusPermisQuelquePart(courant: !autresMontres)
    }
}
