import AppKit

// MARK: - Section « Bureaux » du menu de l'icône

/// Le chemin au clavier et pour VoiceOver (VO + M M) : la barre, panneau non activant, n'est pas
/// atteinte par la navigation de VoiceOver. La section est construite à l'ouverture du menu de l'icône
/// (`MenuBarreController.menuNeedsUpdate`), jamais en continu. Ses éléments prennent les chemins du
/// clic sur une pastille et du menu de la pastille ; les bureaux sont retrouvés par leur identifiant au
/// moment du choix (les pastilles ont pu changer pendant que le menu était ouvert).
extension BarresController {
    /// `noms` : nom de chaque écran (identifiant des bureaux), pour les titres de section quand il y
    /// a plusieurs barres.
    func elementsMenuBureaux(noms: [String: String]) -> [NSMenuItem] {
        let identifiants = barres.keys.sorted().filter { !(barres[$0]?.contenus.isEmpty ?? true) }
        guard !identifiants.isEmpty else { return [] }
        var elements: [NSMenuItem] = []
        let espaces = dependances.espaces.lire()
        for (rang, identifiant) in identifiants.enumerated() {
            guard let barre = barres[identifiant] else { continue }
            let titre = identifiants.count > 1
                ? noms[identifiant] ?? String(localized: "Écran \(rang + 1)", comment: "Menu section: display number")
                : String(localized: "Bureaux", comment: "Menu section title: desktops (Spaces)")
            elements.append(.sectionHeader(title: titre))
            let affiche = espaces.pour(identifiant)?.actif
            let titres = dependances.fenetres.titres(barre.contenus.flatMap(\.vraiesFenetres).map(\.id))
            // L'étagère n'est pas un bureau.
            for contenu in barre.contenus where !contenu.etagere {
                elements.append(elementBureau(contenu, identifiant: identifiant, affiche: affiche, titres: titres))
            }
        }
        return elements
    }

    /// « Bureau 2 — 3 fenêtres », ou « 3 fenêtres » pour la pastille sans numéro d'« Icônes seules ».
    private func titreBureau(_ numero: Int, fenetres nombre: Int) -> String {
        switch (numero > 0, nombre) {
        case (false, 0): String(localized: "Aucune fenêtre")
        case (false, _): TextesAccessibilite.nombreFenetres(nombre)
        case (true, 0): String(localized: "Bureau \(numero) — aucune fenêtre", comment: "Menu item: desktop number")
        case (true, _): String(localized: "Bureau \(numero) — \(nombre) fenêtres", comment: "Desktop number, count")
        }
    }

    /// Le bureau (coché s'il est affiché), avec son sous-menu : y aller, ses fenêtres, puis créer et fermer un
    /// bureau. « Icônes seules », une pastille pour tous les bureaux : ni y aller ni la fermer.
    private func elementBureau(
        _ contenu: ContenuPastille,
        identifiant: String,
        affiche: UInt64?,
        titres: [CGWindowID: String]
    ) -> NSMenuItem {
        let bureau = contenu.bureau
        // Toutes ses fenêtres, celles des icônes réunies comprises, sans les icônes placées (des apps sans fenêtre).
        let fenetres = contenu.vraiesFenetres
        let nombre = fenetres.count
        let numerote = contenu.numero > 0
        let titre = titreBureau(contenu.numero, fenetres: nombre)
        let element = NSMenuItem(title: titre, action: nil, keyEquivalent: "")
        element.state = bureau == affiche ? .on : .off
        let sousMenu = NSMenu(title: titre)
        sousMenu.autoenablesItems = false
        if numerote {
            sousMenu.addItem(ElementMenuBureaux(String(localized: "Aller au bureau \(contenu.numero)")) { [weak self] in
                self?.allerAuBureau(bureau, identifiant: identifiant)
            })
        }
        let actions = dependances.actions
        for fenetre in fenetres {
            let nomApp = actions.nomApp(fenetre.pid) ?? fenetre.bundle
            let titre = titres[fenetre.id].flatMap { $0.isEmpty ? nil : MenusContextuels.titreDeListe($0) }
            let element = ElementMenuBureaux(titre.map { "\(nomApp) — \($0.libelle)" } ?? nomApp) { [weak self] in
                self?.afficherDepuisMenu(fenetre, bureau: bureau, identifiant: identifiant)
            }
            element.toolTip = titre?.infobulle
            sousMenu.addItem(element)
        }
        if operationsBureaux.proposee {
            let offre = offreBureaux(bureau, ecran: identifiant)
            if sousMenu.numberOfItems > 0 {
                sousMenu.addItem(.separator())
            }
            let nouveau = ElementMenuBureaux(String(localized: "Nouveau bureau à la fin")) { [weak self] in
                self?.creerBureau(identifiant: identifiant)
            }
            nouveau.isEnabled = offre.creationPossible
            nouveau.toolTip = offre.infobulleCreation
            sousMenu.addItem(nouveau)
            guard numerote else {
                element.submenu = sousMenu
                return element
            }
            let fermer = ElementMenuBureaux(String(localized: "Fermer le bureau \(contenu.numero)")) { [weak self] in
                self?.fermerBureau(identifiant: identifiant, bureau: bureau)
            }
            fermer.isEnabled = offre.fermeturePossible
            fermer.toolTip = offre.infobulleFermeture(fenetres: nombre)
            sousMenu.addItem(fermer)
        }
        element.submenu = sousMenu
        return element
    }

    /// Menu de l'icône ouvert ou fermé : comme pour un menu de pastille, aucune zone n'est donnée à
    /// l'interception pendant qu'il est ouvert (un clic sur une pastille le ferme, il n'est pas avalé).
    func menuIconeOuvert(_ ouvert: Bool) {
        noter(.menu, ouvert ? "menu de l'icône ouvert" : "menu de l'icône fermé")
        menuOuvert = ouvert
        publierZones()
        // Ce qui a changé de fond pendant le menu (retenu, `retenirSousLaSouris`) est repris à sa fermeture.
        appliquerDispositionDifferee()
        montrerOuverturesApresMenu()
    }

    /// Le chemin du clic sur la pastille de ce bureau.
    private func allerAuBureau(_ bureau: UInt64, identifiant: String) {
        guard let index = barres[identifiant]?.contenus.firstIndex(where: { $0.bureau == bureau }) else { return }
        cliquer(identifiant: identifiant, index: index)
    }

    /// Le chemin d'une fenêtre choisie dans le menu de la pastille.
    private func afficherDepuisMenu(_ fenetre: Fenetre, bureau: UInt64, identifiant: String) {
        guard let barre = barres[identifiant],
              let index = barre.contenus.firstIndex(where: { $0.bureau == bureau }),
              barre.contenus[index].vraiesFenetres.contains(fenetre)
        else {
            return
        }
        afficher(fenetre, identifiant: identifiant, index: index)
    }
}

/// Élément du menu de l'icône qui porte son action.
final class ElementMenuBureaux: NSMenuItem {
    private let choix: () -> Void

    init(_ titre: String, choix: @escaping () -> Void) {
        self.choix = choix
        super.init(title: titre, action: #selector(choisir), keyEquivalent: "")
        target = self
    }

    @available(*, unavailable)
    required init(coder _: NSCoder) {
        fatalError("init(coder:) n'est pas pris en charge")
    }

    /// Exécute le choix (aussi utilisé par les tests).
    @objc func choisir() {
        choix()
    }
}
