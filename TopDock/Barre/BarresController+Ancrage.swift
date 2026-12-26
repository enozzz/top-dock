import AppKit

// MARK: - Ancrage pendant un survol

extension BarresController {
    /// Pendant un survol de cette barre, l'élément sous la souris garde son abscisse (`Ancrage`) : la
    /// nouvelle disposition est translatée d'autant. Rend le cadre de la barre, ancré ou non. De même sans survol,
    /// pour une fenêtre ouverte depuis la barre qui y entre sous la souris.
    func ancrer(_ barre: inout Barre, vers cadre: NSRect) -> NSRect {
        let souris = dependances.ecrans.souris
        let visee = survol.map { $0.ecran == barre.ecran.identifiant } ?? ouvertures.enPose
        guard visee, let disposition = barre.disposition,
              Self.contient(barre.panel.frame, souris)
        else {
            return cadre
        }
        let origine = barre.ecran.cadre.minX
        let resultat = Ancrage.ancrer(
            disposition,
            contenus: barre.contenus,
            avant: barre.panel.vue.elementsAffiches(origineEcran: origine),
            vises: barre.panel.vue.elementsVises(origineEcran: origine),
            souris: souris.x - origine,
            cadre: Ancrage.Cadre(
                largeurEcran: barre.ecran.zoneBarre(a: disposition.x).upperBound,
                tailleLogo: parametresMiseEnPage(de: barre.ecran.identifiant).tailleLogo,
                debut: barre.ecran.zoneBarre(a: disposition.x).lowerBound
            )
        )
        let ancree = resultat.disposition
        if let reste = resultat.reste {
            suiviVise.noter(ecran: barre.ecran.identifiant, deplacement: reste)
            // La barre bute sur le bord de sa zone : l'élément tenu en place, pour un rapport.
            if reste > 1, let cible = resultat.cible {
                noter(
                    .survol,
                    "\(barre.ecran.identifiant) : \(cible) visé déplacé de \(Int(reste.rounded())) pt (bord)"
                )
            }
        }
        guard ancree != disposition else { return cadre }
        barre.disposition = ancree
        barre.cadre = Self.cadre(ancree, ecran: barre.ecran)
        return barre.cadre
    }
}
