import AppKit

// MARK: - Diagnostic du glisser-déposer

extension BarresController {
    /// Lignes de `--diagnostic` : le dernier appui gauche avalé vu par le glisser-déposer (retenu ou non,
    /// seuil, relâchement, oubli et sa raison), le dernier dépôt vu par la barre (objet, cible, refus,
    /// fin), puis les étapes de la dernière fermeture de fenêtres et la raison d'un échec.
    func lignesDepot() -> [String] {
        let appui = "Geste (barre) : \(geste.journal.texte(vide: "aucun appui gauche avalé depuis le lancement"))"
        guard let depot = dependances.depot else { return [appui] }
        var lignes = [appui, "Dépôt (barre) : \(journalDepot.texte(vide: "aucun dépôt depuis le lancement"))"]
        let etapes = depot.rangement.journal
        if !etapes.isEmpty {
            lignes.append("Dépôt (rangement) : \(etapes.joined(separator: " → "))")
        }
        return lignes
    }

    /// Glissement d'un appui avalé : signe que le bouton est tenu (filet), compté pour le journal.
    func noterGlissement(_ point: CGPoint) {
        geste.signeRecu = true
        guard geste.decideur.attendRelachement, let depart = geste.depart else { return }
        geste.glissementsRecus += 1
        geste.distanceMax = max(geste.distanceMax, hypot(point.x - depart.x, point.y - depart.y))
    }

    /// « relâché en x … y … après N glissements (D pt au plus) : clic | dépôt | rien (annulé) ».
    func texteRelachement(_ fin: DecideurGeste.Fin, en point: CGPoint) -> String {
        let issue = switch fin {
        case .clic: "clic"
        case .clicSiSurPlace: "pastille bougée (clic si relâchée sur elle-même)"
        case .deposer: "dépôt"
        case .poserBarre: "barre posée"
        case .poserPastille: "pastille posée (rangement du bureau)"
        case .rien: "rien (annulé)"
        }
        let distance = String(format: "%.1f", geste.distanceMax)
        return "relâché en \(Self.texte(point)) après \(geste.glissementsRecus) glissements "
            + "(\(distance) pt au plus) : \(issue)"
    }

    /// Logos des barres visibles, une ligne chacun, pour `--diagnostic` :
    /// « <écran> <numéro> fenêtre <id> : x <x> y <y> l <largeur> h <hauteur> » (coordonnées du haut).
    func descriptionLogos() -> [String] {
        barres.keys.sorted().flatMap { identifiant -> [String] in
            guard let barre = barres[identifiant], barre.visible else { return [] }
            let origine = origineHaut(barre)
            return barre.contenus.filter { !$0.horsRangee }.flatMap { contenu in
                contenu.fenetres.filter { contenu.placees[$0.id] == nil }.compactMap { fenetre -> String? in
                    guard let cadre = barre.panel.vue.cadreLogo(fenetre.id, bureau: contenu.bureau) else { return nil }
                    return "\(identifiant) \(contenu.numero) fenêtre \(fenetre.id) : "
                        + Self.texteCadre(cadre.offsetBy(dx: origine.x, dy: origine.y))
                }
            }
        }
    }

    /// Fenêtres secondaires : `Secondaires <écran> <numéro> fenêtre <id> : <id> <genre>, …` pour chaque logo
    /// qui en porte, puis `Secondaires : <réglage> ; avec leur logo <id> <genre>, … | aucune`.
    func lignesSecondaires() -> [String] {
        let genres = dependances.index.genresSecondaires
        func texte(_ fenetre: Fenetre) -> String {
            "\(fenetre.id) " + (genres[fenetre.id]?.nomDiagnostic ?? "?")
        }
        let parLogo = barres.keys.sorted().flatMap { identifiant -> [String] in
            guard let barre = barres[identifiant], barre.visible else { return [] }
            return barre.contenus.filter { !$0.horsRangee }.flatMap { contenu in
                contenu.fenetres.compactMap { fenetre -> String? in
                    let siennes = contenu.secondairesDuLogo(fenetre)
                    guard !siennes.isEmpty else { return nil }
                    return "Secondaires \(identifiant) \(contenu.numero) fenêtre \(fenetre.id) : "
                        + siennes.map(texte).joined(separator: ", ")
                }
            }
        }
        let rattachees = Set(dependances.index.secondaires.values.joined().map(\.id))
        let aPart = dependances.index.fenetresParBureau.values.joined()
            .filter { genres[$0.id] != nil && !rattachees.contains($0.id) }
        return parLogo + ["Secondaires : \(reglages.fenetresSecondaires.rawValue) ; avec leur logo "
            + (aPart.isEmpty ? "aucune" : aPart.map(texte).joined(separator: ", "))]
    }

    /// « Disposition (barre) : libre » ou « … : figée (survol de <écran>, glissement de fenêtre, geste,
    /// sélection, souris sur la barre ou les aperçus) » : pourquoi un rafraîchissement ne redispose pas les barres (une
    /// fenêtre arrivée n'a pas
    /// encore son logo).
    func ligneDisposition() -> String {
        var raisons: [String] = []
        if let survol {
            raisons.append("survol de \(survol.ecran)")
        }
        if glissementFenetre.decideur.enCours {
            raisons.append("glissement de fenêtre")
        }
        if gesteEnCours {
            raisons.append("geste")
        }
        if selectionFigee {
            raisons.append("sélection")
        }
        if dispositionDifferee, survol == nil {
            raisons.append("souris sur la barre ou les aperçus")
        }
        let etat = raisons.isEmpty ? "libre" : "figée (\(raisons.joined(separator: ", ")))"
        return "Disposition (barre) : \(etat)"
    }

    /// Logos au repos (sans la loupe), une ligne chacun, pour viser un logo comme le ferait un
    /// utilisateur : « <écran> <numéro> fenêtre <id> : x … y … l … h … » (coordonnées du haut). Une souris
    /// posée au centre de ce cadre a ce logo sous elle, loupe ouverte (le plus grand).
    func descriptionReposLogos() -> [String] {
        barres.keys.sorted().flatMap { identifiant -> [String] in
            guard let barre = barres[identifiant], barre.visible else { return [] }
            let origine = origineHaut(barre)
            return barre.contenus.filter { !$0.horsRangee }.flatMap { contenu in
                contenu.fenetres.filter { contenu.placees[$0.id] == nil }.compactMap { fenetre -> String? in
                    guard let cadre = barre.panel.vue.cadreReposLogo(fenetre.id, bureau: contenu.bureau) else {
                        return nil
                    }
                    return "\(identifiant) \(contenu.numero) fenêtre \(fenetre.id) : "
                        + Self.texteCadre(cadre.offsetBy(dx: origine.x, dy: origine.y))
                }
            }
        }
    }

    /// Cibles ouvertes du geste en cours, une ligne chacune, pour `--diagnostic` :
    /// « <écran> <genre> : x <x> y <y> l <largeur> h <hauteur> » (coordonnées du haut, place d'arrivée).
    func descriptionCibles() -> [String] {
        guard let ecran = geste.ecranCibles, let geometrie = geste.geometrie else { return [] }
        return geometrie.cibles.map { "\(ecran) \($0.genre.rawValue) : " + Self.texteCadre($0.cadre) }
    }

    /// Fantôme du geste en cours, pour `--diagnostic` : « Fantôme <écran> : centre x <x>
    /// y <y> pastille x <x> y <y> l <largeur> h <hauteur> cible <texte de la cible> » (coordonnées du haut).
    func ligneFantome() -> String? {
        guard let prise = geste.prise, let fantome = geste.fantome, let pastille = geste.geometrie?.pastille else {
            return nil
        }
        let centre = String(format: "x %.1f y %.1f", fantome.position.x, fantome.position.y)
        // Maintien d'une cible : « ; chargement poubelle 0.42 » ou « ; poubelle armée » (`texteChargement`).
        let chargement = texteChargement().map { " ; " + $0 } ?? ""
        return "Fantôme \(prise.ecran) : centre \(centre) pastille \(Self.texteCadre(pastille)) "
            + "cible \(Self.texte(geste.cible))\(chargement)"
    }

    /// Arrêt sur un logo ou un groupe pendant le geste, pour `--diagnostic` : « Arrêt
    /// (geste) : logo <id> survolé depuis <s> s, receveurs <ids> », « Arrêt (geste) : groupe « nom » survolé
    /// depuis <s> s, receveurs … » ou « Arrêt (geste) : aucun logo survolé, receveurs … » ; les receveurs
    /// sont les logos seuls puis les groupes (« 12, groupe « Travail » »). Un receveur armé est dit par la
    /// ligne « Fantôme » (« cible sur le logo N », « cible sur le groupe « nom » »).
    func ligneArretLogo() -> String? {
        guard geste.prise != nil, let geometrie = geste.geometrie else { return nil }
        var noms = geometrie.logos.map { String($0.id) }
        for zone in geometrie.groupes where !noms.contains("groupe « \(zone.nom) »") {
            noms.append("groupe « \(zone.nom) »")
        }
        let receveurs = noms.isEmpty ? "aucun" : noms.joined(separator: ", ")
        guard let attente = geste.attenteReceveur, let debut = geste.debutAttente else {
            return "Arrêt (geste) : aucun logo survolé, receveurs \(receveurs)"
        }
        let duree = String(format: "%.2f", horloge().timeIntervalSince(debut))
        let survole = switch attente {
        case let .groupe(_, nom): "groupe « \(nom) »"
        case let .logo(id): "logo \(id)"
        case .aucune, .bureau, .cible: "rien"
        }
        return "Arrêt (geste) : \(survole) survolé depuis \(duree) s, receveurs \(receveurs)"
    }

    /// « x <x> y <y> l <largeur> h <hauteur> », au dixième de point.
    static func texteCadre(_ cadre: CGRect) -> String {
        let valeurs = [cadre.minX, cadre.minY, cadre.width, cadre.height].map { String(format: "%.1f", $0) }
        return "x \(valeurs[0]) y \(valeurs[1]) l \(valeurs[2]) h \(valeurs[3])"
    }

    static func texte(_ prise: PriseGeste) -> String {
        switch prise {
        case let .logo(_, _, bureau, fenetre): "logo de la fenêtre \(fenetre.id) (bureau \(bureau))"
        case let .pastille(_, _, bureau): "pastille du bureau \(bureau)"
        }
    }

    /// « nulle part (l'objet revient) », « sur la poubelle », « sur la cisaille », « sur sortir du
    /// groupe », « sur dupliquer », « sur le logo 12 », « sur le groupe « Travail » », « sur le bureau
    /// <id> » (pastille d'un autre bureau, où l'objet est envoyé) (format stable, lu
    /// mot à mot par des outils externes).
    static func texte(_ cible: CibleDepot) -> String {
        switch cible {
        case .aucune: "nulle part (l'objet revient)"
        case .cible(.poubelle): "sur la poubelle"
        case .cible(.cisaille): "sur la cisaille"
        case .cible(.sortir): "sur sortir du groupe"
        case .cible(.dupliquer): "sur dupliquer"
        case let .logo(id): "sur le logo \(id)"
        case let .groupe(_, nom): "sur le groupe « \(nom) »"
        case let .bureau(_, bureau): "sur le bureau \(bureau)"
        }
    }

    static func texte(_ point: CGPoint) -> String {
        String(format: "x %.0f y %.0f", point.x, point.y)
    }
}
