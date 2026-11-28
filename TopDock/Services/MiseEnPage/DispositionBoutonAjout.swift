import CoreGraphics

// MARK: - Bouton « + » dans la rangée

/// Bouton « + » placé dans la barre.
struct PlaceBoutonAjout: Equatable, Sendable {
    /// Abscisse du bouton depuis le bord gauche de la barre.
    var x: CGFloat
    var largeur: CGFloat
    /// Début de sa zone sensible (milieu de l'écart avec la pastille qu'il suit) ; elle va jusqu'au
    /// milieu de l'écart avec la suivante, ou jusqu'au bord droit de la barre (`BoutonAjout.zone`).
    var debutZone: CGFloat
    /// Pastille qu'il suit : la dernière des bureaux de l'écran survolé, celui où il crée un bureau
    /// (`BarresController+Bureaux`). Ce qui vient après elle (étagère, bureaux d'un autre écran) suit le « + ».
    var apres: Int

    /// Le « + » vient après la dernière des `nombre` pastilles.
    func dernier(_ nombre: Int) -> Bool {
        apres >= nombre - 1
    }
}

/// Le « + » suit la dernière pastille des bureaux de l'écran survolé (`PlaceBoutonAjout.apres`) : ce qui vient
/// après elle (étagère, bureaux d'un autre écran) glisse de sa place. Logique pure.
extension ParametresMiseEnPage {
    /// Les pastilles de `disposition` côte à côte depuis le bord intérieur, à leurs largeurs, le « + » juste
    /// après la sienne, ceux des autres écrans après les leurs (`placesAjoutGardees`) ; la largeur de la barre suit.
    /// Ni l'abscisse de la barre ni les logos ne changent.
    func enchainer(_ disposition: inout DispositionBarre) {
        let ecart = ecartPastilles
        var x = Self.bordInterieur
        let apres = disposition.boutonAjout.map { min($0.apres, disposition.pastilles.count - 1) }
        for index in disposition.pastilles.indices {
            disposition.pastilles[index].x = x
            x += disposition.pastilles[index].largeur + ecart
            if index == apres, var bouton = disposition.boutonAjout {
                bouton.x = x
                bouton.largeur = largeurBoutonAjout
                bouton.debutZone = x - ecart / 2
                bouton.apres = index
                disposition.boutonAjout = bouton
                x += largeurBoutonAjout + ecart
            } else if disposition.placesAjoutGardees.contains(index) {
                x += largeurBoutonAjout + ecart
            }
        }
        disposition.largeur = x - ecart + Self.bordInterieur
    }

    /// La barre sans son « + », la pastille `ancre` gardant son bord gauche à l'écran. Avec `garder`, il reste à sa
    /// place jusqu'à la fin du survol, celui des bureaux qu'il quitte (`placesAjoutGardees`, `PlusGardes`), et il le
    /// redevient en revenant (`etendre`) : en refermant sa place, ce qui le précédait glissait vers la souris, et la
    /// barre avançait de sa largeur à chaque aller-retour entre les bureaux de deux écrans ;
    /// laissée vide, elle faisait un trou. Sans `garder`, ce qui le suivait
    /// reprend sa place. Telle quelle sans « + ».
    func sansBouton(_ disposition: DispositionBarre, ancre: Int, garder: Bool = true) -> DispositionBarre {
        guard let bouton = disposition.boutonAjout, disposition.pastilles.indices.contains(ancre) else {
            return disposition
        }
        var sans = disposition
        sans.boutonAjout = nil
        if garder {
            sans.placesAjoutGardees.insert(bouton.apres)
        }
        enchainer(&sans)
        sans.x = disposition.x + disposition.pastilles[ancre].x - sans.pastilles[ancre].x
        return sans
    }

    /// La barre avec son « + » après la pastille `apres` (déplacé s'il était ailleurs, sa place gardée), la pastille
    /// `ancre` gardant son bord gauche à l'écran, dans la zone `zone` de la barre. Sans place, sa place quittée se
    /// referme d'abord (elle en fait), puis il s'en va. `nil` si rien ne change.
    func deplacerBouton(
        _ disposition: DispositionBarre,
        apres: Int,
        ancre: Int,
        zone: ClosedRange<CGFloat>
    ) -> DispositionBarre? {
        guard disposition.boutonAjout?.apres != apres else { return nil }
        let logos = disposition.pastilles.map { $0.logos.positions.count + $0.logos.reste }
        let ajouter = { (sans: DispositionBarre) in
            etendre(
                sans,
                logos: logos,
                ancre: ancre,
                largeurEcran: zone.upperBound,
                debut: zone.lowerBound,
                boutonAjout: apres,
                logosEntiers: false
            )
        }
        let sans = sansBouton(disposition, ancre: ancre)
        if let avec = ajouter(sans) {
            return avec
        }
        let fermee = sansBouton(disposition, ancre: ancre, garder: false)
        if fermee != sans, let avec = ajouter(fermee) {
            return avec
        }
        return sans == disposition ? nil : sans
    }

    /// Les « + » des bureaux que le « + » de la barre a quittés pendant ce survol (`placesAjoutGardees`), chacun après
    /// la dernière pastille de ses bureaux, dans l'ordre de la rangée.
    func boutonsGardes(_ disposition: DispositionBarre) -> [PlaceBoutonAjout] {
        disposition.placesAjoutGardees.sorted().compactMap { rang in
            disposition.pastilles[safe: rang].map { pastille in
                let x = pastille.x + pastille.largeur + ecartPastilles
                return PlaceBoutonAjout(
                    x: x,
                    largeur: largeurBoutonAjout,
                    debutZone: x - ecartPastilles / 2,
                    apres: rang
                )
            }
        }
    }

    /// Fin de la zone sensible de la dernière pastille, depuis le bord gauche de la barre : le début de celle du « + »
    /// qui la suit, s'il y en a un, sinon le bord droit de la barre.
    func finZonesPastilles(_ disposition: DispositionBarre) -> CGFloat {
        guard let dernier = boutonsGardes(disposition).last, dernier.dernier(disposition.pastilles.count) else {
            return disposition.finZonesPastilles
        }
        return dernier.debutZone
    }
}
