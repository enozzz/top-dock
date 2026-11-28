import AppKit

/// Zone dont les numéros et les séparateurs d'une barre suivent le fondu, où commence son écran, et en combien de
/// secondes ils changent.
struct DetailsFondu: Equatable {
    var zone: ZoneFondu
    var origineEcran: CGFloat
    var duree: CFTimeInterval
}

// MARK: - Fondu des numéros et des séparateurs

/// En mode « fondu », le dégradé de `MasqueFondu` efface toute la barre d'un coup, mais un numéro ou un séparateur,
/// pleins et contrastés, se lisent encore là où le fond de leur pastille ne se voit plus. Ils s'effacent donc plus
/// tôt, chacun d'un bloc selon sa place (`ZoneFondu.opaciteDetails`), sans second masque : rien à rendre hors écran.
extension BarreVue {
    /// Nouvelle zone (`nil` : numéros et séparateurs entiers, en `duree` secondes). Gardée : une disposition
    /// reposera ce qu'elle a déplacé (`reposerDetails`).
    func fondreDetails(_ details: DetailsFondu?, duree: CFTimeInterval) {
        guard details != nil || detailsFondu != nil else { return }
        detailsFondu = details
        if details == nil {
            parcourirDetails { calque, _ in calque.fondre(vers: 1, duree: duree) }
        } else {
            reposerDetails()
        }
    }

    /// `point` est dans la fenêtre, mais hors de la zone : des bords glissent, ce qui est là s'efface.
    func horsDuFondu(_ point: NSPoint) -> Bool {
        guard let detailsFondu else { return false }
        let x = point.x + (window?.frame.minX ?? 0) - detailsFondu.origineEcran
        return x < detailsFondu.zone.debut || x > detailsFondu.zone.fin
    }

    /// Les pastilles ont pu bouger, ou de nouvelles arriver.
    func reposerDetails() {
        guard let detailsFondu else { return }
        let origine = (window?.frame.minX ?? 0) - detailsFondu.origineEcran
        parcourirDetails { calque, centre in
            let voulue = detailsFondu.zone.opaciteDetails(a: origine + centre)
            calque.fondre(vers: Float(voulue), duree: detailsFondu.duree)
        }
    }

    /// Chaque numéro et séparateur, avec son centre dans la vue.
    private func parcourirDetails(_ traiter: (CALayer, CGFloat) -> Void) {
        let rangeeX = rangee.frame.minX
        for calques in pastilles.values {
            let fondX = rangeeX + calques.fond.frame.minX
            traiter(calques.numero, fondX + calques.numero.frame.midX)
            if let trait = calques.fond.sublayers?.first(where: { $0.name == Self.nomSeparateurEtagere }) {
                traiter(trait, fondX + trait.frame.midX)
            }
        }
    }
}
