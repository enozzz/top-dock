import AppKit

// MARK: - Menus de la sélection

/// Clic droit sur un élément sélectionné : les actions groupées, puis, sous un en-tête à son nom, les
/// éléments habituels de l'élément cliqué. Sur un autre élément : son menu habituel, avec
/// « Sélectionner » (la sélection est vidée). Les éléments grisés disent pourquoi (infobulle).
extension BarresController {
    static let texteSelectionner = String(localized: "Sélectionner", comment: "Menu item: add to selection")
    static let aideSelectionner = String(localized: "Ou ⌘ + clic ; ⇧ + clic pour étendre la sélection")

    func menuAvecSelection(
        identifiant: String,
        index: Int,
        contenu: ContenuPastille,
        fenetre id: CGWindowID?,
        cible: Fenetre? = nil
    ) -> NSMenu {
        let fenetre = id.flatMap { id in contenu.fenetres.first { $0.id == id } }
        let constructeur = selection.menu
        constructeur.reinitialiser()
        let choisi = fenetre.map { selection.contenu.contient(fenetre: $0.id) }
            ?? selection.contenu.contient(bureau: contenu.bureau)
        let avecSelection = selectionActive && choisi
        if !avecSelection {
            viderSelection(redisposer: false)
        }
        // Les options du logo, entre « Masquer » et « Nouvelle fenêtre » : grouper, garder l'app, sélectionner,
        // puis la section de son groupe. Élément sélectionné : sa section de groupe seule.
        let habituel = fenetre.map { fenetre in
            menus.menuLogo(
                index: index,
                fenetre: fenetre,
                representees: contenu.representees(par: fenetre),
                cible: cible,
                secondaires: contenu.secondairesDuLogo(fenetre),
                genres: dependances.index.genresSecondaires
            ) { [weak self] menu in
                self?.ajouterOptionsLogo(
                    menu,
                    fenetre: fenetre,
                    contenu: contenu,
                    identifiant: identifiant,
                    seul: !avecSelection
                )
            }
        }
            ?? menus.menuPastille(index: index, contenu: contenu)
        guard avecSelection else {
            if fenetre == nil {
                habituel.addItem(.separator())
                ajouterSelectionner(habituel, identifiant: identifiant, bureau: contenu.bureau, fenetre: nil)
            }
            return habituel
        }
        return menuSelection(identifiant: identifiant, contenu: contenu, fenetre: fenetre, habituel: habituel)
    }

    /// Élément sélectionné : les actions de la sélection, puis, sous un en-tête à son nom, ses éléments habituels.
    private func menuSelection(
        identifiant: String,
        contenu: ContenuPastille,
        fenetre: Fenetre?,
        habituel: NSMenu
    ) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        if fenetre == nil {
            ajouterActionsBureaux(menu, identifiant: identifiant)
        } else {
            ajouterActionsFenetres(menu, identifiant: identifiant)
        }
        menu.addItem(.separator())
        let titre = fenetre.map { dependances.actions.nomApp($0.pid) ?? $0.bundle }
            ?? String(localized: "Bureau \(contenu.numero)", comment: "Menu section: desktop number")
        menu.addItem(.sectionHeader(title: titre))
        for element in habituel.items {
            habituel.removeItem(element)
            menu.addItem(element)
        }
        return menu
    }

    /// Options d'un logo : « Grouper avec ▸ » et « Ajouter au groupe ▸ » (logo seul), « Garder l'app ▸ »,
    /// « Sélectionner » ; puis la section de son groupe. `seul` : le logo n'est pas dans la sélection (sinon, sa
    /// section de groupe seule : les actions de la sélection sont au-dessus).
    private func ajouterOptionsLogo(
        _ menu: NSMenu,
        fenetre: Fenetre,
        contenu: ContenuPastille,
        identifiant: String,
        seul: Bool
    ) {
        let groupe = etatGroupes.groupe(de: fenetre.id)?.id
        if seul {
            if groupe == nil {
                ajouterSectionGroupe(menu, fenetre: fenetre, contenu: contenu, identifiant: identifiant, seul: true)
            }
            ajouterAppGardee(menu, bundle: fenetre.bundle, identifiant: identifiant, groupe: groupe, separateur: false)
            ajouterSelectionner(menu, identifiant: identifiant, bureau: contenu.bureau, fenetre: fenetre.id)
        }
        if groupe != nil {
            ajouterSectionGroupe(menu, fenetre: fenetre, contenu: contenu, identifiant: identifiant, seul: seul)
        }
    }

    private func ajouterSelectionner(_ menu: NSMenu, identifiant: String, bureau: UInt64, fenetre: CGWindowID?) {
        let element = selection.menu.ajouter(menu, Self.texteSelectionner) { [weak self] in
            self?.selectionnerDepuisMenu(identifiant: identifiant, bureau: bureau, fenetre: fenetre)
        }
        element.toolTip = Self.aideSelectionner
    }

    private func ajouterActionsFenetres(_ menu: NSMenu, identifiant: String) {
        let constructeur = selection.menu
        let choisies = fenetresSelectionnees
        let raison: String? = dependances.depot == nil ? MenusContextuels.sansAccessibilite
            : operationExclusive ? Self.autreOperation : nil
        // « Grouper N fenêtres », « Déplacer N fenêtres vers ▸ », séparateur, « Fermer N fenêtres »,
        // séparateur, « Tout désélectionner ».
        ajouterGrouper(menu, choisies: choisies, identifiant: identifiant)
        let titre = Self.texteDeplacerFenetresVers(choisies.count)
        if let deplacer = elementDeplacerVers(choisies.map(\.id), titre: titre, ecran: identifiant, selection: true) {
            menu.addItem(deplacer)
        }
        if !menu.items.isEmpty {
            menu.addItem(.separator())
        }
        let fermer = constructeur.ajouter(menu, String(localized: "Fermer \(choisies.count) fenêtres")) { [weak self] in
            self?.fermerSelection(choisies, ecran: identifiant)
        }
        fermer.isEnabled = raison == nil
        fermer.toolTip = raison
        ajouterToutDeselectionner(menu)
    }

    private func ajouterActionsBureaux(_ menu: NSMenu, identifiant: String) {
        let choisis = selection.contenu.bureaux
        ajouterDeplacerBureaux(menu, identifiant: identifiant)
        let titre = String(localized: "Fermer \(choisis.count) bureaux")
        let fermer = selection.menu.ajouter(menu, titre) { [weak self] in
            self?.fermerBureauxSelection(choisis)
        }
        let refus = refusFermetureBureaux(choisis)
        fermer.isEnabled = refus == nil
        fermer.toolTip = refus
        ajouterToutDeselectionner(menu)
    }

    /// « Déplacer N bureaux à gauche » et « … à droite », puis un séparateur : les pastilles sélectionnées de
    /// l'écran (au moins deux, pas toutes) d'une place, grisés au bout de la rangée et pendant une opération, ou si
    /// elles ne se suivent pas (l'infobulle le dit, et le geste qui les réunit s'il est possible). Absents sans
    /// pont. Le nombre dit lesquels : ceux de cet écran, même si la sélection en compte sur un autre.
    private func ajouterDeplacerBureaux(_ menu: NSMenu, identifiant: String) {
        let cotes = rangementBlocOffert(ecran: identifiant)
        let disperses = cotes == nil && operationsBureaux.rangementPossible && blocDisperse(ecran: identifiant)
        guard cotes != nil || disperses else { return }
        let nombre = pastillesSelectionnees(ecran: identifiant).count
        for cote in [CoteRangement.gauche, .droite] {
            let element = selection.menu.ajouter(menu, Self.texteDeplacerBureaux(nombre, vers: cote)) { [weak self] in
                self?.rangerSelection(identifiant: identifiant, vers: cote)
            }
            let possible = cote == .gauche ? cotes?.gauche : cotes?.droite
            element.isEnabled = possible == true && !operationExclusive
            element.toolTip = disperses ? Self.aideBureauxDisperses(geste: depotDisponible)
                : operationExclusive ? Self.autreOperation : nil
        }
        menu.addItem(.separator())
    }

    /// « Tout désélectionner », avec ⎋ affiché : Échap fait la même chose sur la barre.
    private func ajouterToutDeselectionner(_ menu: NSMenu) {
        menu.addItem(.separator())
        let element = selection.menu.ajouter(menu, String(localized: "Tout désélectionner")) { [weak self] in
            self?.viderSelection(annoncer: true)
        }
        element.keyEquivalent = "\u{1b}"
        element.keyEquivalentModifierMask = []
    }
}

/// Éléments des menus de la sélection : chacun garde son action (aussi appelée par les tests).
@MainActor
final class MenuSelection: NSObject {
    private var choix: [Int: () -> Void] = [:]

    /// Un nouveau menu s'ouvre : les actions du précédent sont oubliées.
    func reinitialiser() {
        choix.removeAll()
    }

    @discardableResult
    func ajouter(_ menu: NSMenu, _ titre: String, action: @escaping () -> Void) -> NSMenuItem {
        let element = NSMenuItem(title: titre, action: #selector(elementChoisi(_:)), keyEquivalent: "")
        element.target = self
        // Au-delà des étiquettes des menus habituels (`MenusContextuels`), qui partagent le menu.
        element.tag = 10000 + choix.count
        choix[element.tag] = action
        menu.addItem(element)
        return element
    }

    func choisir(_ element: NSMenuItem) {
        choix[element.tag]?()
    }

    @objc private func elementChoisi(_ element: NSMenuItem) {
        choisir(element)
    }
}
