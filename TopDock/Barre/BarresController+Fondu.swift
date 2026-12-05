import AppKit

/// Un fondu qui n'est pas au repos.
enum PhaseFondu: Equatable {
    /// La barre apparaît en entier.
    case montee
    /// La barre est entière : pas de masque.
    case levee
    /// La barre s'efface de nouveau ; sa fenêtre sera coupée à la fin.
    case retour
}

// MARK: - Mode « fondu »

/// `ChevauchementZones.fondu` : Top Dock garde sa place, quels que soient les menus et les icônes. Au repos, sa
/// fenêtre s'arrête aux bords de la zone libre (`ZoneFondu`) : ce qui passe sur les menus et les icônes n'existe
/// plus, si bien que la souris et les clics y atteignent macOS, et la rangée, plus longue que la fenêtre, s'efface
/// par un dégradé en approchant de ses bords. `Barre.cadre` reste la place entière : seule `cadreFenetre` coupe.
/// Le survol lève le fondu : la barre apparaît en entier, comme une barre étendue, jusqu'à la sortie. Sur un côté où
/// elle passe devant (`ReglagesZones.recouvrirMenus`, `recouvrirIcones`), la zone libre va jusqu'à la limite : la
/// fenêtre n'y est pas coupée, et survoler ce qui reste visible dégage ce côté en ramenant la zone aux menus.
extension BarresController {
    /// Durée de l'apparition et de la disparition.
    private static let dureeFondu: Duration = .milliseconds(200)

    /// Zone libre, si la fenêtre de cette barre y est coupée en ce moment.
    func zoneCoupante(_ identifiant: String) -> ZoneFondu? {
        guard etatZones.phasesFondu[identifiant] == nil else { return nil }
        return etatZones.bordsOuverts[identifiant] ?? etatZones.zonesFondu[identifiant]
    }

    /// La zone de cet écran change : ses bords glissent, la fenêtre couvrant l'ancienne et la nouvelle le temps du
    /// glissement. Rien à montrer la première fois, sur une barre cachée, ou avec « Réduire les animations ».
    func zoneFonduChangee(_ identifiant: String, de ancienne: ZoneFondu?, a nouvelle: ZoneFondu?) {
        guard ancienne != nouvelle else { return }
        guard let ancienne, let nouvelle, barres[identifiant]?.visible == true, !animationsReduites else {
            etatZones.finsBords.removeValue(forKey: identifiant)?.cancel()
            etatZones.bordsOuverts[identifiant] = nil
            return
        }
        etatZones.bordsOuverts[identifiant] = (etatZones.bordsOuverts[identifiant] ?? ancienne).union(nouvelle)
        etatZones.finsBords[identifiant]?.cancel()
        let attendre = dependances.attendre
        etatZones.finsBords[identifiant] = Task { [weak self] in
            do {
                try await attendre(.milliseconds(Int(MasqueFondu.dureeGlissement * 1000)))
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            etatZones.finsBords[identifiant] = nil
            etatZones.bordsOuverts[identifiant] = nil
            if let barre = barres[identifiant], barre.visible {
                placerFenetre(barre)
            }
        }
    }

    /// Ce que la barre recouvre vraiment, une fois à sa place : la souris n'est écoutée, et la sonde privée de la
    /// barre, que si elle est sur les menus ou les icônes.
    func noterRecouvertsFondu(_ identifiant: String, cadre: NSRect, ecran: Ecran) {
        guard let zone = etatZones.zonesFondu[identifiant] else {
            bornerRecouverts(identifiant, cadre: cadre, ecran: ecran)
            return
        }
        let stricte = dependances.miseEnPage.place(pour: ecran)
        let gauche = cadre.minX - ecran.cadre.minX
        let droite = cadre.maxX - ecran.cadre.minX
        etatZones.recouverts[identifiant] = (
            max(0, stricte.finMenus - max(gauche, zone.debut)),
            // Sans l'air que la sonde attend avant la fenêtre (`ZoneFondu.ecartIcones`), la barre compte comme
            // recouvrante : la sonde ne déduit rien d'une fenêtre collée aux icônes.
            max(0, min(droite, zone.fin) + ZoneFondu.ecartIcones - (stricte.largeurEcran - stricte.debutIcones))
        )
    }

    /// `cadre` (coordonnées d'AppKit), coupé à la zone libre de `barre` tant que sa fenêtre l'est.
    func coupe(_ cadre: NSRect, barre: Barre) -> NSRect {
        guard let zone = zoneCoupante(barre.ecran.identifiant) else { return cadre }
        return coupe(cadre, par: zone, barre: barre)
    }

    /// `cadre`, coupé à la zone où la fenêtre de `barre` s'arrêtera, même si des bords glissent encore.
    func coupeArrivee(_ cadre: NSRect, barre: Barre) -> NSRect {
        let identifiant = barre.ecran.identifiant
        guard etatZones.phasesFondu[identifiant] == nil, let zone = etatZones.zonesFondu[identifiant] else {
            return cadre
        }
        return coupe(cadre, par: zone, barre: barre)
    }

    private func coupe(_ cadre: NSRect, par zone: ZoneFondu, barre: Barre) -> NSRect {
        let origine = barre.ecran.cadre.minX
        let reste = zone.coupe((cadre.minX - origine) ... (cadre.maxX - origine))
        var coupe = cadre
        coupe.origin.x = origine + reste.lowerBound
        coupe.size.width = reste.upperBound - reste.lowerBound
        return coupe
    }

    /// Ce que la sonde des icônes doit savoir de `barre` au repos (coordonnées d'AppKit). Fondue, seulement le bout
    /// droit de sa zone, quelle que soit la phase : une icône qui y touche ne se suppose pas jusqu'au bord gauche, ce
    /// qui viderait la zone, mais juste assez pour que la zone recule et que la mesure suivante voie son vrai bord.
    /// Plus à droite, une fenêtre encore entière cache les icônes : la sonde n'en déduit rien (`masquee`).
    func cadreSonde(_ barre: Barre) -> NSRect {
        guard let zone = etatZones.zonesFondu[barre.ecran.identifiant] else { return barre.cadreRepos }
        var bout = coupe(barre.cadreRepos, par: zone, barre: barre)
        let largeur = min(bout.width, ZoneFondu.boutSonde)
        bout.origin.x = bout.maxX - largeur
        bout.size.width = largeur
        return bout
    }

    /// Décalage de la rangée dans la fenêtre : sa place à l'écran, moins celle de la fenêtre coupée.
    func decalageRangee(_ barre: Barre) -> CGFloat {
        barre.cadre.minX - barre.panel.frame.minX
    }

    /// Masque de `barre`, pour la fenêtre qu'elle doit avoir. Sans effet s'il n'a pas changé.
    func poserFondu(_ barre: Barre) {
        let identifiant = barre.ecran.identifiant
        let cadre = cadreFenetre(barre)
        let origine = barre.ecran.cadre.minX
        let vue = barre.panel.vue
        // Phase oubliée barre levée (veille, barre cachée) : le fond plein ne doit pas rester sur le dégradé.
        if etatZones.phasesFondu[identifiant] == nil {
            vue.fondu.relever(false, duree: 0)
        }
        if let zone = etatZones.zonesFondu[identifiant] {
            let fenetre = (cadre.minX - origine) ... (cadre.maxX - origine)
            let glisse = etatZones.bordsOuverts[identifiant] != nil
            // Pendant un glissement, un masque déjà posé reste jusqu'au bout ; loin des bords, aucun n'est posé.
            let utile = zone.fond(fenetre: fenetre) || (glisse && vue.fondu.masque)
            let masquer = etatZones.phasesFondu[identifiant] != .levee && utile
            let pose = MasqueFondu.Pose(zone: zone, fenetre: fenetre, hauteur: cadre.height, masquer: masquer)
            vue.fondu.poser(pose, glisser: glisse, sur: vue.layer)
        } else {
            vue.fondu.oublier(sur: vue.layer)
        }
        poserDetails(barre)
        let coupee = zoneCoupante(identifiant) != nil
        vue.bordsCoupes = coupee ? (cadre.minX > barre.cadre.minX, cadre.maxX < barre.cadre.maxX) : (false, false)
    }

    /// Numéros et séparateurs de `barre`, qui s'effacent avant le dégradé, ou entiers avec la barre levée.
    private func poserDetails(_ barre: Barre) {
        let identifiant = barre.ecran.identifiant
        let levee = etatZones.phasesFondu[identifiant] == .montee || etatZones.phasesFondu[identifiant] == .levee
        let duree = animationsReduites ? 0 : Self.dureeFondu / .seconds(1)
        let details = levee ? nil : etatZones.zonesFondu[identifiant].map {
            DetailsFondu(zone: $0, origineEcran: barre.ecran.cadre.minX, duree: duree)
        }
        barre.panel.vue.fondreDetails(details, duree: duree)
    }

    /// Le survol a changé d'écran.
    func survolChange(depuis ancien: Survol?) {
        guard ancien?.ecran != survol?.ecran else { return }
        for identifiant in [ancien?.ecran, survol?.ecran].compactMap(\.self) {
            actualiserFondu(identifiant)
        }
    }

    /// Chaque barre fondue, selon ce que fait la souris : à appeler quand commence ce qui demande la barre entière
    /// (geste, sélection, tirage, défilement, glissement d'une fenêtre). Une barre sans fondu oublie sa phase.
    func actualiserFondus() {
        for identifiant in Set(etatZones.phasesFondu.keys).union(etatZones.zonesFondu.keys) {
            actualiserFondu(identifiant)
        }
    }

    private func actualiserFondu(_ identifiant: String) {
        guard etatZones.zonesFondu[identifiant] != nil, let barre = barres[identifiant], barre.visible else {
            etatZones.transitionsFondu.removeValue(forKey: identifiant)?.cancel()
            etatZones.phasesFondu[identifiant] = nil
            return
        }
        let tiree = etatZones.tirage.map { $0.commence && $0.ecran == identifiant } ?? false
        // Sous Mission Control, le survol seul ne lève pas le fondu : la fenêtre garde son cadre
        // (`BarresController+MissionControl`). Un geste, une sélection ou un tirage le lèvent toujours (cibles,
        // cadres et bords dans la partie effacée).
        let survolee = survol?.ecran == identifiant && !survolSousMissionControl
        let doitEtreLevee = survolee || tiree || gesteEnCours || selectionFigee
            || glissementFenetre.decideur.enCours || barreDefilee == identifiant
        switch (doitEtreLevee, etatZones.phasesFondu[identifiant]) {
        case (true, nil), (true, .retour):
            changerFondu(barre, vers: .montee)
        case (false, .levee), (false, .montee):
            changerFondu(barre, vers: .retour)
        default:
            break
        }
    }

    private func changerFondu(_ barre: Barre, vers phase: PhaseFondu) {
        let identifiant = barre.ecran.identifiant
        etatZones.phasesFondu[identifiant] = phase
        etatZones.transitionsFondu.removeValue(forKey: identifiant)?.cancel()
        // Le dégradé d'abord (une barre levée n'en a plus), la fenêtre avec : ouverte, elle couvre toute la rangée.
        placerFenetre(barre)
        guard !animationsReduites else {
            barre.panel.vue.fondu.relever(phase == .montee, duree: 0)
            terminerFondu(identifiant)
            return
        }
        barre.panel.vue.fondu.relever(phase == .montee, duree: Self.dureeFondu / .seconds(1))
        let attendre = dependances.attendre
        etatZones.transitionsFondu[identifiant] = Task { [weak self] in
            do {
                try await attendre(Self.dureeFondu)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            etatZones.transitionsFondu[identifiant] = nil
            terminerFondu(identifiant)
        }
    }

    private func terminerFondu(_ identifiant: String) {
        switch etatZones.phasesFondu[identifiant] {
        case .montee: etatZones.phasesFondu[identifiant] = .levee
        case .retour: etatZones.phasesFondu[identifiant] = nil
        case .levee, nil: return
        }
        guard let barre = barres[identifiant], barre.visible else { return }
        placerFenetre(barre)
    }

    /// Barres masquées : rien de fondu ni en route.
    func oublierFondus() {
        etatZones.transitionsFondu.values.forEach { $0.cancel() }
        etatZones.transitionsFondu.removeAll()
        etatZones.finsBords.values.forEach { $0.cancel() }
        etatZones.finsBords.removeAll()
        etatZones.bordsOuverts.removeAll()
        etatZones.phasesFondu.removeAll()
        etatZones.zonesFondu.removeAll()
    }

    /// Lignes de `--diagnostic` : `Fondu <écran> : zone de <x> à <x>, fenêtre de <x> à <x>, <coupée | levée>`.
    func lignesFondu() -> [String] {
        barres.keys.sorted().compactMap { identifiant -> String? in
            guard let zone = etatZones.zonesFondu[identifiant], let barre = barres[identifiant], barre.visible else {
                return nil
            }
            let origine = barre.ecran.cadre.minX
            let fenetre = barre.panel.frame
            let etat = zoneCoupante(identifiant) == nil ? "levée" : "coupée"
            return "Fondu \(identifiant) : zone de \(Int(zone.debut)) à \(Int(zone.fin)), fenêtre de "
                + "\(Int(fenetre.minX - origine)) à \(Int(fenetre.maxX - origine)), \(etat)"
        }
    }
}
