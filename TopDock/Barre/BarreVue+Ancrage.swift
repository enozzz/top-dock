import AppKit

// MARK: - Éléments affichés (règle « rien ne se dérobe sous le curseur »)

extension BarreVue {
    /// Éléments tels que la barre les montre (cadres voulus, sans la loupe), en abscisses depuis le bord
    /// gauche de l'écran d'origine `origineEcran` (coordonnées d'AppKit) : ceux de la dernière disposition
    /// appliquée, pour `Ancrage`.
    func elementsAffiches(origineEcran: CGFloat) -> [Ancrage.Element] {
        guard let fenetre = window else { return [] }
        let base = fenetre.frame.minX - origineEcran + rangee.frame.minX
        var elements: [Ancrage.Element] = []
        for bureau in ordre {
            guard let calques = pastilles[bureau] else { continue }
            let fond = calques.fond.frame
            elements.append(Ancrage.Element(cible: .pastille(bureau), debut: base + fond.minX, largeur: fond.width))
            for (fenetre, cadre) in calques.montrees {
                elements.append(Ancrage.Element(
                    cible: .logo(bureau: bureau, fenetre: fenetre.id),
                    debut: base + fond.minX + cadre.minX,
                    largeur: cadre.width
                ))
            }
        }
        if let place = boutonAjout.place, let suivie = ordre[safe: place.apres] {
            elements.append(Ancrage.Element(cible: .plus(apres: suivie), debut: base + place.x, largeur: place.largeur))
        }
        return elements
    }

    /// Éléments tels que la souris les vise, dans le même repère que `elementsAffiches` : les logos là où la loupe
    /// les montre (agrandis, poussés), le « + » sur sa zone et chaque pastille sur sa zone visée (`zonesVisees`,
    /// écarts compris). La loupe étire la rangée autour de la souris : au repos, sous elle, il peut y avoir un autre
    /// élément que celui qu'elle survole (le « + » quand elle vient d'en passer à la pastille voisine). `Ancrage` y
    /// cherche l'élément visé, puis lit son déplacement sur les cadres voulus.
    func elementsVises(origineEcran: CGFloat) -> [Ancrage.Element] {
        guard let fenetre = window else { return [] }
        let vue = fenetre.frame.minX - origineEcran
        let base = vue + rangee.frame.minX
        var elements: [Ancrage.Element] = []
        for (bureau, zone) in zip(ordre, zonesVisees) {
            guard let calques = pastilles[bureau] else { continue }
            elements.append(Ancrage.Element(
                cible: .pastille(bureau),
                debut: vue + zone.lowerBound,
                largeur: zone.upperBound - zone.lowerBound
            ))
            let fond = calques.fond.frame.minX
            for (fenetre, cadre) in calques.montrees {
                let affiche = calques.logos[fenetre.id]?.frame ?? cadre
                elements.append(Ancrage.Element(
                    cible: .logo(bureau: bureau, fenetre: fenetre.id),
                    debut: base + fond + affiche.minX,
                    largeur: affiche.width
                ))
            }
        }
        if let zone = boutonAjout.zone(hauteur: hauteurBarre),
           let suivie = boutonAjout.place.flatMap({ ordre[safe: $0.apres] })
        {
            elements.append(Ancrage.Element(cible: .plus(apres: suivie), debut: vue + zone.minX, largeur: zone.width))
        }
        return elements
    }
}
