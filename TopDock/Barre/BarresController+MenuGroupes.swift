import AppKit

// MARK: - Menus des groupes

/// « Grouper N fenêtres » parmi les actions de la sélection (ou « Ajouter N fenêtres à Travail » quand
/// la sélection contient tout un groupe) ; dans le menu d'un logo groupé, une section sous un en-tête
/// au nom du groupe : premier plan, dupliquer, renommer, retirer la fenêtre, puis dissoudre et
/// fermer ; dans le menu d'un logo seul, « Grouper avec ▸ » (les autres fenêtres de sa pastille) et
/// « Ajouter au groupe ▸ ». Les éléments grisés disent pourquoi (infobulle) ; le groupe est relu au
/// moment du choix.
extension BarresController {
    static let textePremierPlanGroupe = String(localized: "Mettre le groupe au premier plan")
    static let texteDupliquerGroupe = String(localized: "Dupliquer le groupe")
    static let texteRenommerGroupe = String(localized: "Modifier le groupe…", comment: "Menu item: rename and recolor")
    static let texteRetirerDuGroupe = String(localized: "Retirer la fenêtre du groupe")
    static let texteDissoudreGroupe = String(localized: "Dissoudre le groupe", comment: "Ungroup the windows")
    static let texteGrouperAvec = String(localized: "Grouper avec", comment: "Submenu: group with another window")
    static let texteAjouterAuGroupe = String(localized: "Ajouter au groupe", comment: "Submenu: add to a group")
    static let texteMaximumMembres = String(localized: "\(EtatGroupes.maximumMembres) fenêtres au plus par groupe")
    static let aideGroupe = String(localized: "Le groupe dure tant que ses fenêtres restent ouvertes")

    /// « Grouper N fenêtres » (sélection de fenêtres) : une fenêtre déjà groupée change de groupe ; un
    /// groupe contenu tout entier dans la sélection absorbe les autres fenêtres.
    func ajouterGrouper(_ menu: NSMenu, choisies: [SelectionBarre.FenetreChoisie], identifiant: String) {
        guard dependances.groupes != nil else { return }
        let ids = Set(choisies.map(\.id))
        let absorbant = etatGroupes.groupes.first { Set($0.ids).isSubset(of: ids) }
        let ajoutees = absorbant.map { groupe in ids.count { !groupe.contient($0) } } ?? 0
        let titre = absorbant.flatMap { groupe in
            ajoutees > 0 ? String(localized: "Ajouter \(ajoutees) fenêtres à \(groupe.nom)") : nil
        } ?? String(localized: "Grouper \(choisies.count) fenêtres")
        let element = selection.menu.ajouter(menu, titre) { [weak self] in
            self?.grouperSelection(choisies, ecran: identifiant)
        }
        let raison: String? = choisies.count < EtatGroupes.minimumMembres
            ? String(localized: "Choisissez au moins deux fenêtres")
            : choisies.count > EtatGroupes.maximumMembres ? Self.texteMaximumMembres
            : bureauxLus(ids).count > 1
            ? String(localized: "Un groupe vit sur un seul bureau : choisissez des fenêtres d'une même pastille")
            : absorbant.flatMap { ajoutees == 0 ? String(localized: "Ces fenêtres forment déjà \($0.nom)") : nil }
        element.isEnabled = raison == nil
        element.toolTip = raison ?? Self.aideGroupe
    }

    /// Section du groupe de `fenetre`, ajoutée à la suite de ce que `menu` contient déjà ; pour un logo seul
    /// (`seul`) hors de tout groupe, « Grouper avec » et « Ajouter au groupe ».
    func ajouterSectionGroupe(
        _ menu: NSMenu,
        fenetre: Fenetre,
        contenu: ContenuPastille,
        identifiant: String,
        seul: Bool
    ) {
        guard dependances.groupes != nil else { return }
        guard let groupe = etatGroupes.groupe(de: fenetre.id) else {
            if seul {
                ajouterGrouperAvec(menu, fenetre: fenetre, contenu: contenu, identifiant: identifiant)
            }
            return
        }
        let id = groupe.id
        let constructeur = selection.menu
        let refus = refusOperationGroupe
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: groupe.nom))
        // Ordre des logos tel qu'on le voit en ouvrant le menu : la barre peut se redisposer avant le choix
        // (menu fermé, survol fini), celui de gauche reste celui que l'on voyait.
        let logos = logosGaucheADroite(identifiant)
        let devant = constructeur.ajouter(menu, Self.textePremierPlanGroupe) { [weak self] in
            self?.premierPlanGroupe(id, identifiant: identifiant, fenetre: fenetre.id, logos: logos)
        }
        devant.isEnabled = refus == nil
        devant.toolTip = refus
        let localisees = localiser(groupe, ecran: identifiant)
        let dupliquer = constructeur.ajouter(menu, Self.texteDupliquerGroupe) { [weak self] in
            self?.dupliquerGroupe(id, identifiant: identifiant)
        }
        dupliquer.isEnabled = refusDuplication == nil
        dupliquer.toolTip = refusDuplication
            ?? String(localized: "Une nouvelle fenêtre de chaque app, sur le bureau affiché")
        let ids = localisees.map(\.fenetre.id)
        if let deplacer = elementDeplacerVers(ids, titre: Self.texteDeplacerGroupeVers, ecran: identifiant) {
            menu.addItem(deplacer)
        }
        constructeur.ajouter(menu, Self.texteRenommerGroupe) { [weak self] in
            self?.renommerGroupe(id, identifiant: identifiant)
        }
        if groupe.membres.count > EtatGroupes.minimumMembres {
            constructeur.ajouter(menu, Self.texteRetirerDuGroupe) { [weak self] in self?.retirerDuGroupe(fenetre.id) }
        }
        menu.addItem(.separator())
        constructeur.ajouter(menu, Self.texteDissoudreGroupe) { [weak self] in self?.dissoudreGroupe(id) }
        let raison = dependances.depot == nil ? MenusContextuels.sansAccessibilite : refus
        let titreFermer = String(localized: "Fermer \(localisees.count) fenêtres")
        let fermer = constructeur.ajouter(menu, titreFermer) { [weak self] in
            self?.fermerGroupe(id, ecran: identifiant)
        }
        fermer.isEnabled = raison == nil && !localisees.isEmpty
        fermer.toolTip = raison
    }

    /// « Grouper avec ▸ » (les autres fenêtres de la pastille ; une fenêtre groupée y mène à son groupe)
    /// et « Ajouter au groupe ▸ » (les groupes existants).
    private func ajouterGrouperAvec(_ menu: NSMenu, fenetre: Fenetre, contenu: ContenuPastille, identifiant: String) {
        let autres = contenu.fenetres.filter { $0.id != fenetre.id }
        let groupes = etatGroupes.groupes
        guard !autres.isEmpty || !groupes.isEmpty else { return }
        if !autres.isEmpty {
            let avec = NSMenuItem(title: Self.texteGrouperAvec, action: nil, keyEquivalent: "")
            let sousMenu = NSMenu()
            sousMenu.autoenablesItems = false
            let titres = dependances.fenetres.titres(autres.map(\.id))
            for autre in autres {
                let nomApp = dependances.actions.nomApp(autre.pid) ?? autre.bundle
                let lu = titres[autre.id].flatMap { $0.isEmpty ? nil : MenusContextuels.titreDeListe($0) }
                var titre = lu.map { "\(nomApp) — \($0.libelle)" } ?? nomApp
                if let groupe = etatGroupes.groupe(de: autre.id) {
                    titre += " (\(groupe.nom))"
                }
                let element = selection.menu.ajouter(sousMenu, titre) { [weak self] in
                    self?.grouperAvec(fenetre, autre: autre, ecran: identifiant)
                }
                element.image = dependances.actions.icone(autre.bundle).map(Self.petiteIcone)
                element.toolTip = lu?.infobulle
            }
            avec.submenu = sousMenu
            avec.toolTip = Self.aideGroupe
            menu.addItem(avec)
        }
        if !groupes.isEmpty {
            let ajouter = NSMenuItem(title: Self.texteAjouterAuGroupe, action: nil, keyEquivalent: "")
            let sousMenu = NSMenu()
            sousMenu.autoenablesItems = false
            for groupe in groupes {
                let id = groupe.id
                let element = selection.menu.ajouter(sousMenu, groupe.nom) { [weak self] in
                    self?.ajouterAuGroupe([fenetre], groupe: id)
                }
                let bureaux = bureauxLus(Set(groupe.ids))
                let raison: String? = groupe.membres.count >= EtatGroupes.maximumMembres
                    ? Self.texteMaximumMembres
                    : !bureaux.isEmpty && !bureaux.contains(contenu.bureau)
                    ? String(localized: "Un groupe vit sur un seul bureau : ce groupe est sur un autre bureau") : nil
                element.isEnabled = raison == nil
                element.toolTip = raison
            }
            ajouter.submenu = sousMenu
            menu.addItem(ajouter)
        }
    }

    private static func petiteIcone(_ image: NSImage) -> NSImage {
        let copie = image.copy() as? NSImage ?? image
        copie.size = NSSize(width: 16, height: 16)
        return copie
    }
}
