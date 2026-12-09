import AppKit

/// Rangée retenue pour un écran (`BarresController.rangee`).
struct RangeeEcran {
    let contenus: [ContenuPastille]
    let actif: Int?
    let disposition: DispositionBarre
    /// Seule la pastille du bureau courant est montrée, faute de place.
    let repliee: Bool
}

// MARK: - Place libre

/// Règle de la place : hors survol, une barre affichée est toujours dans la place libre
/// mesurée (entre les menus de l'app et les icônes de droite), ou cachée. Seule l'extension au survol
/// peut passer devant les menus et les icônes.
extension BarresController {
    /// Vrai si la barre (sans glissement ni extension) tient entre les menus et les icônes de son écran.
    func dansLaPlaceLibre(_ barre: Barre) -> Bool {
        let place = etatZones.places[barre.ecran.identifiant] ?? dependances.miseEnPage.place(pour: barre.ecran)
        let gauche = barre.cadre.minX - barre.ecran.cadre.minX
        let droite = barre.cadre.maxX - barre.ecran.cadre.minX
        return place.contient(gauche: gauche, droite: droite)
    }

    /// Places au repos des barres visibles (sans glissement, loupe, extension ni cibles d'un geste), en
    /// coordonnées du haut ; `nil` pendant un survol (la barre étendue cache peut-être des icônes : on ne
    /// suppose rien). Une icône collée à l'une d'elles a pu pousser dessous.
    ///
    /// La place au repos, et non le cadre affiché : après un clic, la barre garde sa disposition étendue
    /// jusqu'au rafraîchissement qui suit la mesure (`cliquer`), et un geste commencé sans survol ouvre ses
    /// cibles. Une sonde tombée sur cette partie étendue la prenait pour une barre au repos que des icônes
    /// touchent, et les supposait jusqu'à son bord gauche (constaté : « icônes sur 2322 »
    /// sur l'écran de 2560 pt, barre cachée). Hors de la place au repos, notre fenêtre cache ce qui est
    /// dessous : la mesure n'en déduit rien (`MesureIcones`, `masquee`). De même pour une barre qui recouvre les
    /// icônes exprès (`ReglagesZones`) : elle en cache forcément, sans avoir à reculer pour autant.
    func cadresHorsSurvol() -> [CGRect]? {
        guard survol == nil else { return nil }
        return barres.values.filter { $0.visible && !recouvreIcones($0.ecran.identifiant) }.map { barre in
            let hautPrincipal = barre.ecran.cadreHaut.minY + barre.ecran.cadre.maxY
            let repos = cadreSonde(barre)
            return CGRect(
                x: repos.minX,
                y: hautPrincipal - repos.maxY,
                width: repos.width,
                height: repos.height
            )
        }
    }

    /// Places au repos des barres visibles qui recouvrent les icônes exprès, par écran
    /// (`MiseEnPage.cadresRecouvrants`) : pas leur cadre affiché, qu'une disposition étendue gardée après un clic ou
    /// un cadre retenu élargissent.
    func cadresRecouvrants() -> [String: CGRect] {
        var cadres: [String: CGRect] = [:]
        for (identifiant, barre) in barres where barre.visible && recouvreIcones(identifiant) {
            cadres[identifiant] = barre.cadreRepos
        }
        return cadres
    }

    /// Lignes de `--diagnostic` : place mesurée sur chaque écran et position de sa barre.
    func lignesPlace() -> [String] {
        // Un écran sans barre aussi : jamais assez de place depuis le lancement, sa barre n'existe pas.
        dependances.ecrans.ecrans.sorted { $0.identifiant < $1.identifiant }.map { ecran -> String in
            let identifiant = ecran.identifiant
            let place = dependances.miseEnPage.place(pour: barres[identifiant]?.ecran ?? ecran)
            let debut = "Place \(identifiant) : menus jusqu'à \(Self.format(place.finMenus)), icônes sur "
                + "\(Self.format(place.debutIcones)) à droite"
            guard let barre = barres[identifiant], barre.visible else { return debut + ", barre cachée" }
            let gauche = barre.cadre.minX - barre.ecran.cadre.minX
            let etat = dansLaPlaceLibre(barre) ? "dans la place libre" : "HORS de la place libre"
            let survole = survol?.ecran == identifiant ? " (survol)" : ""
            return debut + ", barre de \(Self.format(gauche)) à \(Self.format(gauche + barre.cadre.width)) : "
                + etat + survole
        }
    }

    /// Rangée d'un écran. Pas la place de toutes les pastilles : le bureau courant seul plutôt que rien, les
    /// autres au survol (`revelerBureaux`). `nil` : pas même sa place.
    func rangee(
        _ contenus: [ContenuPastille],
        affiche: UInt64,
        place: PlaceBarre,
        ecran: String
    ) -> RangeeEcran? {
        let parametres = parametresMiseEnPage(de: ecran)
        let actif = contenus.firstIndex { $0.bureau == affiche }
        if let disposition = parametres.disposer(logos: contenus.map(\.fenetres.count), place: place) {
            return RangeeEcran(contenus: contenus, actif: actif, disposition: disposition, repliee: false)
        }
        guard contenus.count > 1, let actif,
              let disposition = parametres.disposer(logos: [contenus[actif].fenetres.count], place: place)
        else {
            return nil
        }
        return RangeeEcran(contenus: [contenus[actif]], actif: 0, disposition: disposition, repliee: true)
    }

    func noterRepli(_ barre: inout Barre, repliee: Bool) {
        guard barre.repliee != repliee else { return }
        barre.repliee = repliee
        noter(.ecrans, "barre \(barre.ecran.identifiant) \(repliee ? "repliée sur le bureau courant" : "dépliée")")
    }

    /// Lignes de `--diagnostic` : `Encoche <écran> : de <x> à <x>, barre à <gauche | droite>` et `Repli
    /// <écran> : pastille du bureau courant seule` (place trop étroite pour toutes les pastilles).
    func lignesEcrans() -> [String] {
        dependances.ecrans.ecrans.sorted { $0.identifiant < $1.identifiant }.flatMap { ecran -> [String] in
            var lignes: [String] = []
            if let encoche = ecran.encoche {
                let zone = dependances.miseEnPage.place(pour: ecran).zone
                let cote = (zone?.lowerBound ?? 0) > 0 ? "droite" : "gauche"
                let bords = "de \(Self.format(encoche.debut)) à \(Self.format(encoche.fin))"
                lignes.append("Encoche \(ecran.identifiant) : \(bords), barre à \(cote)")
            }
            if barres[ecran.identifiant]?.repliee == true {
                lignes.append("Repli \(ecran.identifiant) : pastille du bureau courant seule")
            }
            return lignes
        }
    }

    private static func format(_ valeur: CGFloat) -> String {
        String(format: "%.0f", valeur)
    }
}
