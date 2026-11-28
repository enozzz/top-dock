import AppKit

// MARK: - Pastille sous la souris

/// La pastille sous la souris se teinte toujours, avec l'animation du survol, même si le bureau ne change
/// pas (« clic seulement », ou délai du survol en cours).
extension BarresController {
    /// Pastille sous la souris, ou du bureau sous elle dans les aperçus (`bureauApercus`) : elle se teinte.
    struct PastilleSurvolee: Equatable {
        let ecran: String
        let bureau: UInt64
    }

    /// La pastille sous la souris prend la teinte du survol, avec son animation.
    func surligner(identifiant: String, bureau: UInt64) {
        let survolee = PastilleSurvolee(ecran: identifiant, bureau: bureau)
        guard pastilleSurvolee != survolee else { return }
        pastilleSurvolee = survolee
        colorer()
    }

    /// La pastille reprend sa teinte. Rien à recolorer si un bureau visité la montrait déjà.
    func oublierPastilleSurvolee() {
        guard pastilleSurvolee != nil else { return }
        pastilleSurvolee = nil
        if survol.map({ $0.vu == $0.origine }) ?? true {
            colorer()
        }
    }

    /// La souris change de bureau dans les aperçus : l'attention passe à sa pastille ; `nil` : elle en est
    /// sortie, tout reprend sa teinte.
    func suivreBureauApercus(_ bureau: PastilleSurvolee?) {
        guard bureauApercus != bureau else { return }
        bureauApercus = bureau
        if let bureau {
            noter(.survol, "aperçus : bureau \(bureau.bureau) désigné (\(bureau.ecran))")
        }
        colorer()
    }

    /// Entrée refusée : la prochaine sera de nouveau signalée, même sur cette pastille.
    func refuserEntree(_ barre: Barre, identifiant: String, index: Int) {
        barre.panel.vue.oublierSurvol()
        if pastilleSurvolee?.bureau != barre.contenus[index].bureau {
            oublierPastilleSurvolee()
        }
        etendrePourSelection(identifiant: identifiant, ancre: index)
    }
}
