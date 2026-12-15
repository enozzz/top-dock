import AppKit

/// Bureaux côte à côte : d'un geste vif presque à plat vers la case de son bureau (bien plus large que sa pastille,
/// elle se vise en traversant la voisine dans la bande de la barre), la souris ne se distingue pas, en route, de celle
/// qui parcourt vite les pastilles : vitesse et angle mêmes. Tout la suit en route, comme pour le balayage, et c'est à
/// l'arrivée sur le panneau que l'aperçu visé au départ revient.
extension Apercus {
    /// La souris a bougé sur la barre (`dansLaBande` : là où la rangée peut la suivre). Lente sur la pastille des
    /// aperçus ouverts, ce qu'elle voit est retenu (`GesteVif.posee`) ; devenue lancée (`TrajetSouris.lancee`) peu
    /// après, c'est le départ du geste : la vitesse moyenne n'atteint le seuil qu'après quelques dizaines de points,
    /// souvent déjà sur la voisine, la rangée ayant commencé à la suivre. Ralentie dans la bande, elle ne fait plus ce
    /// geste. Le geste commencé reste retenu sous la bande, où elle descend vers les aperçus.
    func noterGesteVif(dansLaBande: Bool, trajet: TrajetSouris) {
        guard dansLaBande else { return }
        let maintenant = dependances.maintenant()
        if trajet.lancee {
            if gesteVif.depart == nil, let posee = gesteVif.posee,
               maintenant.timeIntervalSince(posee.quand) <= Self.accelerationGesteVif
            {
                gesteVif.depart = posee
            }
            return
        }
        gesteVif.depart = nil
        // Elle accélère : ce qu'elle voyait avant reste le départ possible.
        guard trajet.vitesse.map({ $0 < TrajetSouris.vitesseRelachee }) ?? true else { return }
        gesteVif.posee = nil
        guard let ouverts, let logo, !ouverts.autrePastille(que: logo) else { return }
        gesteVif.posee = DepartLance(
            logo: ouverts,
            origine: origineRangee,
            cases: casesGrossies,
            caseVisee: caseVisee,
            quand: maintenant
        )
    }

    /// La souris arrive sur le panneau, peu après le départ d'un geste vif (`dureeGesteVif`), au-dessus de la case
    /// qu'elle visait au départ : les aperçus et les Préférences de sa pastille, la rangée et ses cases y reviennent
    /// d'un coup (en glissant, l'aperçu voisin, sous la souris, était désigné le temps du retour).
    func rattraperGesteVif() {
        guard let depart = gesteVif.depart else { return }
        gesteVif = GesteVif()
        let souris = dependances.ecrans.souris.x
        guard let ouverts, ouverts.memesApercus(que: depart.logo),
              dependances.maintenant().timeIntervalSince(depart.quand) <= Self.dureeGesteVif,
              let cadre = cadreCase(depart), souris >= cadre.minX, souris <= cadre.maxX
        else {
            return
        }
        let autre = ouverts.autrePastille(que: depart.logo)
        guard autre || abs(origineVisee - depart.origine) >= 1 else { return }
        // Préférences de sa pastille (bureau courant ou non) ; l'un des deux réglages écarte tous les bureaux dès
        // l'ouverture : les aperçus se sont rouverts, rien ne revient.
        reglerPour?(self, depart.logo)
        guard panel.vue.peutSuivre(superposition) else {
            reglerPour?(self, ouverts)
            return
        }
        let bureau = depart.logo.contenu.bureau
        journal?("aperçus : arrivée d'un geste vif vers le bureau \(bureau), rangée ramenée de \(Int(origineRangee)) à "
            + "\(Int(depart.origine))" + (autre ? ", depuis le bureau \(ouverts.contenu.bureau)" : ""))
        if autre {
            suivrePastille(depart.logo, ouverts: ouverts)
        }
        // La fenêtre de son logo, comme à une arrivée depuis lui : marquée, et gardée en place le temps du maintien.
        let rang = depart.logo.marque ? elements.firstIndex { $0.fenetre.id == depart.logo.fenetre.id } : nil
        panel.vue.marquer(rang)
        panel.vue.regler(visee: visee)
        let garde = superposition.maintien != nil ? rang : nil
        panel.vue.etatEcart.ancre = garde
        panel.vue.etatEcart.maintenue = garde
        noterMouvement(.pastille(bureau), vers: depart.origine)
        origineVisee = depart.origine
        casesGrossies = depart.cases
        caseVisee = depart.caseVisee
        if poserRangee(depart.origine) {
            suivreCases()
        }
        changement?()
    }

    /// Au-delà, depuis le départ du geste vif, la souris arrivée sur le panneau a pu regarder ce qui a défilé.
    static let dureeGesteVif: TimeInterval = 0.4
    /// Au-delà, depuis le dernier mouvement lent, la souris qui devient lancée ne part pas de là.
    static let accelerationGesteVif: TimeInterval = 0.15

    /// Case du bureau des aperçus ouverts telle qu'elle est montrée (grossie par la loupe des bureaux, rangée où
    /// elle est affichée), à l'écran (coordonnées d'AppKit) ; `nil` hors des bureaux côte à côte.
    var cadreCaseOuverte: CGRect? {
        ouverts.flatMap { cadreCase(bureau: $0.contenu.bureau, origine: origineRangee, cases: casesGrossies) }
    }

    /// Case du bureau du départ d'un geste vif, telle qu'elle était montrée.
    private func cadreCase(_ depart: DepartLance) -> CGRect? {
        cadreCase(bureau: depart.logo.contenu.bureau, origine: depart.origine, cases: depart.cases)
    }

    /// Case du bureau `bureau`, la rangée à `origine` et ses cases grossies comme `cases`, à l'écran.
    private func cadreCase(bureau: UInt64, origine: CGFloat, cases: LoupeCases) -> CGRect? {
        guard let rangee else { return nil }
        let montree = cases.appliquer(rangee)
        guard let cadre = montree.rangee.groupesInclus.first(where: { $0.superpose && $0.bureau == bureau })?.cadre
        else {
            return nil
        }
        // Les cases comptent y vers le bas depuis le haut du panneau.
        return CGRect(
            x: origine + montree.decalage + cadre.minX,
            y: panel.corps.maxY - cadre.maxY,
            width: cadre.width,
            height: cadre.height
        )
    }
}

/// Geste vif vers les aperçus ouverts : ce que la souris voyait, lente, sur leur pastille, et le départ du geste.
struct GesteVif {
    var posee: DepartLance?
    var depart: DepartLance?
}

/// Ce que la souris voyait au départ d'un geste vif : la pastille des aperçus ouverts, la rangée affichée et ses
/// cases grossies, la case visée par la loupe des bureaux, et quand.
struct DepartLance {
    let logo: LogoSurvole
    let origine: CGFloat
    let cases: LoupeCases
    let caseVisee: UInt64?
    let quand: Date
}
