import AppKit

// MARK: - Géométrie du geste et receveurs

/// Ce que le choix de la cible sait de la pastille d'origine : ses cibles, les logos seuls et les groupes
/// où l'objet pris peut aller (`GeometrieGeste`).
extension BarresController {
    /// Pastille d'origine (cibles ouvertes), ses cibles et les logos qui peuvent recevoir le logo pris,
    /// lus sur le modèle des calques (leur place d'arrivée) en coordonnées du haut.
    func geometrieGeste(_ prise: PriseGeste, fenetre: Fenetre) -> GeometrieGeste? {
        guard let barre = barres[prise.ecran], let bureau = barre.contenus[safe: prise.index]?.bureau,
              let cadre = barre.panel.vue.cadrePastille(bureau: bureau)
        else {
            return nil
        }
        let vue = barre.panel.vue
        let origine = origineHaut(barre)
        let pastille = cadre.offsetBy(dx: origine.x, dy: origine.y)
        let genres = geste.demandeCibles.map { $0.gauche + $0.droite } ?? []
        let cibles = genres.compactMap { genre in
            vue.cadreCible(genre, bureau: bureau).map { (genre, $0.offsetBy(dx: origine.x, dy: origine.y)) }
        }
        let zones = ChoixCible.zones(cibles, pastille: pastille)
        return GeometrieGeste(
            pastille: pastille,
            cibles: zones,
            logos: logosReceveurs(prise, fenetre: fenetre, barre: barre, bureau: bureau),
            groupes: groupesReceveurs(prise, fenetre: fenetre, barre: barre, bureau: bureau),
            bureaux: aEnvoyer(prise).isEmpty ? [] : zonesBureaux(
                depuis: bureau,
                ecran: prise.ecran,
                pastille: pastille,
                cibles: zones
            )
        )
    }

    /// Pastilles des autres bureaux ordinaires (numérotés), dans toutes les barres visibles, où envoyer ce
    /// qui est pris : seulement si macOS sait envoyer une fenêtre sur un autre bureau, depuis un bureau
    /// ordinaire (pas une app en plein écran), et si quelque chose de pris peut partir (`aEnvoyer`). Ni
    /// l'étagère ni un bureau plein écran ; les voisines de la pastille d'origine (`pastille`, dans la barre
    /// `ecran`), un peu en retrait de son bord, et de toute la tolérance d'une cible à maintien de ce côté
    /// (`cibles`) : la poubelle visée juste au-delà du bord reste la poubelle. Deux pastilles qui se suivent se
    /// partagent leur écart (`jointives`).
    func zonesBureaux(
        depuis bureau: UInt64,
        ecran: String,
        pastille origine: CGRect,
        cibles: [GeometrieGeste.ZoneCible]
    ) -> [GeometrieGeste.ZoneBureau] {
        guard dependances.deplacement?.disponible == true else { return [] }
        let ordinaires = Set(dependances.espaces.lire().flatMap(\.numerotes).map(\.id))
        guard ordinaires.contains(bureau) else { return [] }
        // Un point de plus que la tolérance : `placeMaintien` compte la pastille à un demi-point près.
        let ecarts = ChoixCible.ecartsVoisines(cibles, pastille: origine, tolerance: Self.toleranceCote + 1)
        return barres.keys.sorted().flatMap { identifiant -> [GeometrieGeste.ZoneBureau] in
            guard let barre = barres[identifiant], barre.visible, !masqueeAuto(identifiant) else { return [] }
            let decalage = origineHaut(barre)
            return ChoixCible.jointives(barre.contenus.map { contenu in
                guard !contenu.etagere, contenu.bureau != bureau, ordinaires.contains(contenu.bureau),
                      let cadre = barre.panel.vue.cadrePastille(bureau: contenu.bureau)
                else {
                    return nil
                }
                let pastille = cadre.offsetBy(dx: decalage.x, dy: decalage.y)
                let zone = ChoixCible.zoneBureau(pastille, hautEcran: barre.ecran.cadreHaut.minY)
                return GeometrieGeste.ZoneBureau(
                    barre: identifiant,
                    bureau: contenu.bureau,
                    zone: identifiant == ecran ? ChoixCible.zoneVoisine(zone, origine: origine, ecarts: ecarts) : zone
                )
            })
        }
    }

    /// Groupes de la pastille où l'objet pris peut entrer, visés par tout leur fond commun (logos et
    /// espaces entre eux) : pour un logo seul, un logo groupé pris seul (⌥) ou une sélection ; jamais son
    /// propre groupe, ni un groupe plein (grisé dans « Ajouter au groupe ▸ »). Une sélection n'entre que si
    /// toutes ses fenêtres sont sur ce bureau (un groupe vit sur un seul bureau). Un groupe emporté n'entre
    /// dans aucun autre : la fusion perdrait son nom et sa couleur, sans annulation possible.
    private func groupesReceveurs(
        _ prise: PriseGeste,
        fenetre: Fenetre,
        barre: Barre,
        bureau: UInt64
    ) -> [GeometrieGeste.ZoneGroupe] {
        guard dependances.groupes != nil else { return [] }
        let dansSelection = priseDansSelection(prise)
        if !dansSelection, groupeEmporte(prise) != nil {
            return []
        }
        if dansSelection {
            let ids = Set(fenetresSelectionnees.map(\.id))
            guard bureauxLus(ids).isSubset(of: [bureau]) else { return [] }
        }
        let etat = etatGroupes
        let propre = etat.groupe(de: fenetre.id)?.id
        let origine = origineHaut(barre)
        return barre.panel.vue.zonesGroupes(bureau: bureau).compactMap { id, cadre in
            guard id != propre, let groupe = etat.groupe(id: id),
                  groupe.membres.count < EtatGroupes.maximumMembres
            else {
                return nil
            }
            let zone = cadre.offsetBy(dx: origine.x, dy: origine.y)
            return GeometrieGeste.ZoneGroupe(id: id, nom: groupe.nom, cadre: zone)
        }
    }

    /// Logos où déposer le logo pris pour grouper : un logo seul (ni sélection, ni groupe emporté), sur
    /// les autres logos seuls de sa pastille (un logo groupé est visé par la zone de son groupe).
    private func logosReceveurs(
        _ prise: PriseGeste,
        fenetre: Fenetre,
        barre: Barre,
        bureau: UInt64
    ) -> [GeometrieGeste.ZoneLogo] {
        guard dependances.groupes != nil, fenetresEmportees(prise) == nil,
              let contenu = barre.contenus[safe: prise.index]
        else {
            return []
        }
        let etat = etatGroupes
        let origine = origineHaut(barre)
        return contenu.fenetres.compactMap { autre in
            guard autre.id != fenetre.id, etat.groupe(de: autre.id) == nil,
                  let cadre = barre.panel.vue.cadreLogo(autre.id, bureau: bureau)
            else {
                return nil
            }
            return GeometrieGeste.ZoneLogo(id: autre.id, cadre: cadre.offsetBy(dx: origine.x, dy: origine.y))
        }
    }
}
