import AppKit

// MARK: - Clics interceptés

/// Les clics des pastilles sont avalés par `InterceptionClics` avant d'atteindre la fenêtre de la barre
/// (l'app au premier plan garde le focus, et le bord haut de l'écran compte) ; ils reprennent ici les
/// mêmes chemins que ceux reçus par la fenêtre (`BarreVue.cliquer`, `cliquerDroit`).
extension BarresController {
    /// Branche l'interception sur les barres (une fois, à la création du contrôleur).
    func brancherInterception() {
        dependances.interception?.clic = { [weak self] clic in self?.recevoir(clic) }
    }

    /// Les zones ont changé : elles sont transmises à l'interception à la fin de ce tour du fil
    /// principal, une fois les barres à jour (une seule fois pour plusieurs changements).
    func demanderZones() {
        guard dependances.interception != nil, publicationZones == nil else { return }
        publicationZones = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            publicationZones = nil
            publierZones()
        }
    }

    /// Transmet tout de suite les zones et les fenêtres des barres visibles (`remplacant` : une barre
    /// pas encore rangée dans `barres`). Aucune pendant un menu contextuel : un clic sur une pastille
    /// doit alors fermer le menu, comme ailleurs. Des zones inchangées ne sont pas renvoyées.
    func publierZones(remplacant: Barre? = nil) {
        publierBandesGlissement(remplacant: remplacant)
        guard let interception = dependances.interception else { return }
        publicationZones?.cancel()
        publicationZones = nil
        var zones = ZonesClic.aucune
        if actif, !menuOuvert {
            for identifiant in barres.keys.sorted() {
                guard var barre = barres[identifiant] else { continue }
                if let remplacant, remplacant.ecran.identifiant == identifiant {
                    barre = remplacant
                }
                // Cachée par le masquage automatique (ou en route) : ses clics vont à macOS.
                guard barre.visible, !masqueeAuto(identifiant) else { continue }
                zones.cadres += zonesClic(barre)
                zones.bords += zonesBords(barre)
                zones.fenetres.insert(barre.panel.windowNumber)
            }
            ajouterZonesApercus(&zones)
        }
        // Plus de zone (menu ouvert, barres cachées) : aucun relâchement n'est plus attendu.
        if zones.cadres.isEmpty {
            abandonnerTirage()
        }
        if zones.cadres.isEmpty, geste.decideur.attendRelachement {
            oublierGeste("plus de zones (menu ouvert ou barres cachées)")
        }
        if dependances.depot?.echap.active == true {
            actualiserZonesEchap()
        }
        guard zones != zonesPubliees else { return }
        zonesPubliees = zones
        interception.definirZones(zones)
        zonesChangeesPourLeFilet()
    }

    /// Zones d'une barre visible, en coordonnées du haut. Pendant un glissement, toute la bande de la
    /// fenêtre : les pastilles affichées sont quelque part entre l'ancienne et la nouvelle place.
    func zonesClic(_ barre: Barre) -> [CGRect] {
        guard barre.visible else { return [] }
        let origine = origineHaut(barre)
        if barre.glissement != nil {
            return [CGRect(origin: origine, size: CGSize(
                width: barre.panel.frame.width,
                height: barre.ecran.hauteurBarreMenus
            ))]
        }
        let zones = barre.panel.vue.zonesClic.map { $0.offsetBy(dx: origine.x, dy: origine.y) }
        guard zoneCoupante(barre.ecran.identifiant) != nil else { return zones }
        // Fondu : ce qui dépasse de la fenêtre coupée est aux menus et aux icônes, qui reçoivent leurs clics.
        let fenetre = CGRect(origin: CGPoint(x: origine.x, y: -CGFloat.greatestFiniteMagnitude / 2), size: CGSize(
            width: barre.panel.frame.width,
            height: .greatestFiniteMagnitude
        ))
        return zones.map { $0.intersection(fenetre) }.filter { !$0.isNull && !$0.isEmpty }
    }

    /// Coin haut gauche de la fenêtre d'une barre, en coordonnées du haut (origine en haut à gauche
    /// de l'écran principal) : c'est l'origine de la vue, retournée.
    func origineHaut(_ barre: Barre) -> CGPoint {
        // Haut de l'écran principal dans le repère d'AppKit.
        let hautPrincipal = barre.ecran.cadreHaut.minY + barre.ecran.cadre.maxY
        let cadre = barre.panel.frame
        return CGPoint(x: cadre.minX, y: hautPrincipal - cadre.maxY)
    }

    /// Clic avalé par l'interception : même traitement que s'il avait atteint la fenêtre de la barre.
    func recevoir(_ clic: ClicIntercepte) {
        guard actif, !menuOuvert else { return }
        // Appui laissé passer sous la barre, aperçus ouverts : ce qui est dessous le reçoit, l'interface se referme.
        if clic.phase == .passage {
            apercus?.arreterRelais()
            traverser(clic.point)
            return
        }
        // Glissements et relâchements : seulement pour le glisser-déposer (`BarresController+Geste`).
        guard clic.phase == .appui else {
            if !recevoirTirage(clic) {
                recevoirGeste(clic)
            }
            return
        }
        if clic.bouton == .droit, refuserClicDroitPendantOperation() {
            return
        }
        if clic.bouton == .milieu {
            molette.noterClic(a: horloge())
        }
        // Une fenêtre choisie juste avant dans les aperçus : son image ne reste pas devant ce que ce clic montre.
        apercus?.arreterRelais()
        // Le clic d'un appui retenu est rendu au relâchement : il garde les touches de l'appui.
        selection.modificateursAppui = clic.modificateurs
        if recevoirApercus(clic) || commencerTirage(clic) || retenirEtNoterAppui(clic) {
            return
        }
        cliquerBarre(clic)
    }

    /// Clic sur la barre sous `clic.point` : le chemin des clics reçus par sa fenêtre.
    func cliquerBarre(_ clic: ClicIntercepte) {
        // ⌘ ou ⇧ + clic : la sélection multiple ; un clic simple la vide d'abord.
        if clic.bouton == .gauche, selectionnerAuClic(clic.point, modificateurs: clic.modificateurs) {
            return
        }
        for identifiant in barres.keys.sorted() {
            guard let barre = barres[identifiant], barre.visible else { continue }
            let origine = origineHaut(barre)
            let point = NSPoint(x: clic.point.x - origine.x, y: clic.point.y - origine.y)
            let taille = barre.panel.frame.size
            // Bord haut compris (la souris collée en haut de l'écran est à 0).
            guard point.x >= 0, point.x < taille.width, point.y >= 0, point.y <= taille.height else { continue }
            let vue = barre.panel.vue
            switch clic.bouton {
            case .gauche:
                vue.cliquer(a: point)
            case .droit:
                guard let evenement = Self.evenementClicDroit(point, panel: barre.panel) else { return }
                vue.cliquerDroit(a: point, evenement: evenement)
            case .milieu:
                cliquerMilieu(en: clic.point)
            }
            return
        }
    }

    /// Événement d'un clic droit dans la fenêtre d'une barre, pour placer le menu contextuel.
    static func evenementClicDroit(_ point: NSPoint, panel: BarrePanel) -> NSEvent? {
        NSEvent.mouseEvent(
            with: .rightMouseDown,
            // Repère de la fenêtre : origine en bas à gauche.
            location: NSPoint(x: point.x, y: panel.frame.height - point.y),
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: panel.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        )
    }

    /// Lignes de `--diagnostic` : une par pastille, puis le dernier appui tombé dans une zone.
    func lignesDiagnostic() -> [String] {
        var lignes = descriptionPastilles().map { "Pastille \($0)" }
        lignes += descriptionLogos().map { "Logo \($0)" }
        lignes += descriptionReposLogos().map { "Repos \($0)" }
        lignes += lignesSecondaires()
        lignes += descriptionCibles().map { "Cible \($0)" }
        lignes += [ligneFantome(), ligneArretLogo()].compactMap(\.self)
        // Pastilles en train de glisser : les lignes Pastille et Logo disent déjà leur place d'arrivée.
        lignes += barres.keys.sorted()
            .filter { barres[$0]?.visible == true && barres[$0]?.panel.vue.enGlissement == true }
            .map { "Animation (barre) \($0) : glissement en cours" }
        lignes.append(ligneDisposition())
        lignes += [ligneDeplacement(), ligneRangement()].compactMap(\.self)
        lignes.append("Mode performance : \(reglages.modePerformance ? "actif" : "coupé")")
        lignes += lignesRattachement()
        lignes += lignesPlace() + lignesEcrans() + lignesZones() + lignesFondu() + lignesPosition()
        lignes += lignesMasquage()
        lignes += lignesParties()
        lignes += lignesRangee()
        lignes.append(ligneSortiePassage())
        lignes.append("Curseur en arrière-plan : \(curseurArrierePlan ? "autorisé" : "REFUSÉ")")
        lignes += [dependances.basculeEmportee?.ligneDiagnostic, operationsBureaux.ligneDiagnostic].compactMap(\.self)
        lignes += [ligneEnvoi, ligneAjustements, ligneFermetures].compactMap(\.self)
        lignes += lignesGlissement()
        lignes.append(ligneSelection())
        lignes += lignesCadresSelection()
        lignes.append(ligneFocus())
        lignes += lignesEtagere()
        lignes.append(lignePlacees())
        if let reordre = ligneReordre() {
            lignes.append(reordre)
        }
        if let dernierMenu {
            lignes.append(dernierMenu)
        }
        lignes += lignesDepot()
        lignes += lignesGroupes()
        lignes += mesurePlus.lignes()
        lignes += suiviVise.lignes()
        lignes += lignesBadges()
        if mesurePlus.active {
            lignes += mesureLoupe.lignes()
        }
        // « Aperçu : fenêtres 10, 11 ; devant 11 | aucune » : miniatures montrées, et celle remontée au-dessus
        // des autres dans le cadre commun d'un aperçu groupé.
        lignes += lignesApercus()
        if let interception = dependances.interception {
            let etat = interception.active ? "active" : "inactive (les barres reçoivent les clics)"
            lignes.append("Interception des clics : \(etat)")
            if let appui = interception.dernierAppui {
                lignes.append("Dernier appui sur une pastille : \(appui.description)")
            }
        }
        return lignes
    }

    /// Pastilles des barres visibles, une ligne chacune, pour `--diagnostic` :
    /// « <écran> <numéro> bureau <id> : x <x> y <y> l <largeur> h <hauteur> » (coordonnées du haut).
    func descriptionPastilles() -> [String] {
        barres.keys.sorted().flatMap { identifiant -> [String] in
            guard let barre = barres[identifiant], barre.visible else { return [] }
            let origine = origineHaut(barre)
            // L'étagère n'est pas un bureau : sa ligne est à part (`Étagère …`), absente de cette liste.
            let rangee = zip(barre.contenus, barre.panel.vue.zonesPastilles).filter { !$0.0.horsRangee }
            return rangee.map { contenu, zone in
                let cadre = zone.offsetBy(dx: origine.x, dy: origine.y)
                let valeurs = [cadre.minX, cadre.minY, cadre.width, cadre.height].map { String(format: "%.1f", $0) }
                return "\(identifiant) \(contenu.numero) bureau \(contenu.bureau) : "
                    + "x \(valeurs[0]) y \(valeurs[1]) l \(valeurs[2]) h \(valeurs[3])"
            }
        }
    }

    /// Lignes du diagnostic sur les aperçus ouverts : leurs fenêtres, et les logos posés sur elles.
    private func lignesApercus() -> [String] {
        guard let apercus, apercus.ouvert else {
            return dependances.captures?.suspendues == true
                ? ["Captures des aperçus : SUSPENDUES (refusées par macOS)"] : []
        }
        var lignes: [String] = []
        let ids = apercus.fenetres.map(\.id)
        let devant = apercus.panel.vue.miniatureDevant.flatMap { ids.indices.contains($0) ? ids[$0] : nil }
        lignes.append("Aperçu : fenêtres " + ids.map(String.init).joined(separator: ", ")
            + " ; devant " + (devant.map(String.init) ?? "aucune"))
        // « Icônes alignées : 10 x 512 y 64, 11 x 690 y 64 » : logos posés sur leurs miniatures (centres,
        // coordonnées du haut).
        let centres = apercus.centresAlignes.sorted { $0.value.x < $1.value.x }
        if !centres.isEmpty, let ecran = apercus.ouverts?.ecran {
            let haut = Apercus.hautPrincipal(ecran)
            lignes.append("Icônes alignées : " + centres.map {
                "\($0.key) x \(Int($0.value.x)) y \(Int(haut - $0.value.y))"
            }.joined(separator: ", "))
        }
        // « Repère des aperçus : fenêtre <id> » : logo mis en valeur sur son écran, miniature d'un autre écran.
        if let fenetre = apercus.repere.fenetre {
            lignes.append("Repère des aperçus : fenêtre \(fenetre)")
        }
        // « Cadre des aperçus : fenêtre x … l …, voulu x … l …, base x … l … » : la fenêtre du panneau
        // et le corps qu'elle doit avoir.
        lignes.append("Cadre des aperçus : fenêtre " + Self.texteCadre(apercus.panel.frame) + ", voulu "
            + (apercus.cadrePanneau.map(Self.texteCadre) ?? "aucun") + ", base "
            + (apercus.panneauDeBase.map(Self.texteCadre) ?? "aucune"))
        // « Passage des aperçus : x … y … l … h … » : bande entre la barre et le panneau (coordonnées du haut), où
        // un appui atteint ce qui est dessous et referme l'interface.
        if let passage = apercus.passage {
            lignes.append("Passage des aperçus : " + Self.texteCadre(passage.cadre))
        }
        // « Rangée des aperçus : origine O vers V ; <cause> : A → B, il y a s s ; … » : bureaux ou miniatures côte
        // à côte, derniers déplacements demandés et leur cause (le plus récent d'abord).
        if apercus.rangee != nil {
            let maintenant = Date()
            lignes.append("Rangée des aperçus : origine \(Int(apercus.origineRangee)) vers \(Int(apercus.origineVisee))"
                + apercus.mouvementsRangee.textes(maintenant: maintenant).map { " ; " + $0 }.joined())
        }
        // « Bande des aperçus : décalage D sur M, visibles <id>, … » : miniatures trop nombreuses qui défilent.
        if let disposition = apercus.panel.vue.disposition, let bande = disposition.bande {
            let visibles = disposition.visibles.compactMap { ids.indices.contains($0) ? String(ids[$0]) : nil }
            lignes.append("Bande des aperçus : décalage \(Int(bande.decalage)) sur \(Int(bande.decalageMax)), visibles "
                + visibles.joined(separator: ", "))
            let languettes = apercus.panel.vue.languettes.visibles.map(\.cote.rawValue)
            lignes
                .append("Languettes des aperçus : " +
                    (languettes.isEmpty ? "aucune" : languettes.joined(separator: ", ")))
        }
        return lignes
    }
}
