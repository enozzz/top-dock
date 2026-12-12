import AppKit

// MARK: - Menus du clic droit

extension BarresController {
    /// Actions des menus du clic droit pour la pastille `contenu` de cette barre.
    private func brancherMenus(identifiant: String, contenu: ContenuPastille) {
        menus.allerAuBureau = { [weak self] index in self?.cliquer(identifiant: identifiant, index: index) }
        menus.afficherFenetre = { [weak self] index, fenetre in
            self?.afficher(fenetre, identifiant: identifiant, index: index)
        }
        menus.deplacerVers = { [weak self] fenetre in
            // Ni l'étagère, ni une icône placée : pas une vraie fenêtre.
            guard !contenu.etagere, contenu.placees[fenetre.id] == nil else { return nil }
            let ids = contenu.representees(par: fenetre).map(\.id)
            guard let self else { return nil }
            // Un logo groupé : sa seule fenêtre part, et quitte son groupe (le groupe a son propre élément).
            let titre = ids.count > 1 ? Self.texteDeplacerFenetresVers(ids.count)
                : etatGroupes.groupe(de: fenetre.id) != nil ? Self.texteDeplacerFenetreVers : Self.texteDeplacerVersMenu
            return elementDeplacerVers(ids, titre: titre, ecran: identifiant)
        }
        menus.apresAction = { [weak self] in
            self?.apres(.milliseconds(300)) { self?.dependances.index.rafraichir() }
        }
        menus.fermerFenetres = { [weak self] fenetres in
            self?.fermerFenetres(fenetres, bureau: contenu.bureau)
        }
        brancherMenusBureaux(identifiant: identifiant)
    }

    private func gelerBarres(_ gelees: Bool) {
        for barre in barres.values {
            barre.panel.vue.geleeParMenu = gelees
        }
    }

    /// Écart entre le bord gauche du menu et le milieu de l'icône : la place de la flèche du menu du Dock, qui
    /// s'ouvre au-dessus de l'icône, bord gauche un peu avant elle.
    static let decalageMenu: CGFloat = 24
    /// Écart entre le bas de la pastille et le haut du menu.
    static let ecartMenu: CGFloat = 4

    /// Le menu, sous la barre, toutes les barres gelées tant qu'il est ouvert. L'icône cliquée s'assombrit, comme
    /// dans le Dock (pas pour une miniature des aperçus : ce n'est pas l'icône qu'on a cliquée).
    private func presenter(
        _ menu: NSMenu,
        vue: BarreVue,
        contenu: ContenuPastille,
        fenetre id: CGWindowID?,
        evenement: NSEvent
    ) {
        gelerBarres(true)
        let ancre = Self.ancreMenu(vue: vue, contenu: contenu, fenetre: id, evenement: evenement)
        vue.ancreMenu = ancre
        if ancre != nil, let id {
            vue.assombrir(id, bureau: contenu.bureau)
        }
        let retards = RetardsPendantMenu()
        retards.demarrer()
        ouvrirMenuContextuel(menu, evenement, vue)
        noter(.menu, "menu fermé : " + retards.arreter())
        vue.assombrir(nil)
        vue.ancreMenu = nil
        gelerBarres(false)
    }

    /// Menu refermé la souris sur une pastille : sa barre reste telle qu'elle était pendant le menu jusqu'à ce que
    /// la souris bouge (`BarreVue.retenueApresMenu`). Un clic droit sur une autre icône referme le menu et en ouvre
    /// un autre aussitôt : rien ne bouge entre les deux, comme rien ne bougeait pendant le premier.
    private func retenirApresMenu() {
        let souris = dependances.ecrans.souris
        for barre in barres.values {
            let vue = barre.panel.vue
            let point = vue.convert(barre.panel.convertPoint(fromScreen: souris), from: nil)
            let dessus = barre.visible && Self.contient(barre.panel.frame, souris) && vue.pastille(a: point) != nil
            vue.pointApresMenu = dessus ? souris : nil
            if dessus {
                noter(.menu, "menu fermé : \(barre.ecran.identifiant) retenue jusqu'à un mouvement de la souris")
            }
        }
    }

    /// Coin haut gauche du menu, comme le Dock retourné : juste sous la pastille telle qu'elle s'affiche (descendue
    /// par la loupe comprise), pour qu'il ne recouvre jamais la barre, et l'icône au-dessus de son coin ; sans
    /// icône (fond de la pastille), sous le point du clic ; jamais avant le bord gauche de son écran (un écran
    /// posé à gauche le prendrait). macOS le garde dans l'écran de l'autre côté. `nil` pour un clic sous la barre
    /// (une miniature des aperçus) : le menu s'ouvre au point du clic, comme avant, pour qu'un bouton relâché
    /// sur place ne choisisse aucun élément.
    static func ancreMenu(
        vue: BarreVue,
        contenu: ContenuPastille,
        fenetre id: CGWindowID?,
        evenement: NSEvent
    ) -> NSPoint? {
        let clic = vue.convert(evenement.locationInWindow, from: nil)
        let bas = max(vue.basPastille(bureau: contenu.bureau) ?? 0, vue.hauteurBarre)
        guard clic.y <= bas else { return nil }
        let x = id.flatMap { vue.cadreLogo($0, bureau: contenu.bureau)?.midX } ?? clic.x
        var gauche = -CGFloat.greatestFiniteMagnitude
        if let fenetre = vue.window, let ecran = fenetre.screen {
            gauche = vue.convert(NSPoint(x: ecran.frame.minX - fenetre.frame.minX, y: 0), from: nil).x
        }
        return NSPoint(x: max(x - decalageMenu, gauche), y: bas + ecartMenu)
    }

    /// Ouvre le menu à l'ancre de la vue (`ancreMenu`), sinon au point du clic, et rend la main à sa fermeture.
    static func presenterMenu(_ menu: NSMenu, _ evenement: NSEvent, _ vue: NSView) {
        if let ancre = (vue as? BarreVue)?.ancreMenu {
            menu.popUp(positioning: nil, at: ancre, in: vue)
        } else {
            NSMenu.popUpContextMenu(menu, with: evenement, for: vue)
        }
    }

    /// Pastille dont le menu prend les actions : celle du clic, ou pour un bureau d'un autre écran, la même sur la
    /// barre de son écran (`surSonEcran`).
    struct PastilleDuMenu {
        let ecran: String
        let index: Int
        let contenu: ContenuPastille
    }

    /// Le menu de la pastille (ou de son logo `id`) et ses actions. Élément sélectionné : les actions groupées,
    /// puis ses éléments habituels ; sinon son menu habituel avec « Sélectionner » (la sélection est vidée).
    private func construireMenu(_ pastille: PastilleDuMenu, fenetre id: CGWindowID?, cible: Fenetre?) -> NSMenu {
        let (ecran, index, contenu) = (pastille.ecran, pastille.index, pastille.contenu)
        brancherMenus(identifiant: ecran, contenu: contenu)
        let choisi = id.map { selection.contenu.contient(fenetre: $0) } ?? selection.contenu
            .contient(bureau: contenu.bureau)
        dernierMenu = "Menu : pastille \(contenu.numero), fenêtre \(id.map(String.init) ?? "aucune"), "
            + "sélectionnée \(choisi ? "oui" : "non")"
        let placee = id.flatMap { id in contenu.placees[id].map { ($0, id) } }
        if let (icone, id) = placee, let fenetre = contenu.fenetres.first(where: { $0.id == id }) {
            return menuPlacee(icone, fenetre: fenetre, identifiant: ecran, index: index)
        }
        if contenu.ecranAutre != nil {
            return menuAutreEcran(contenu, fenetre: id)
        }
        if contenu.etagere {
            return menuEtagere(contenu, fenetre: id, identifiant: ecran)
        }
        return menuAvecSelection(identifiant: ecran, index: index, contenu: contenu, fenetre: id, cible: cible)
    }

    /// Clic droit : le menu s'ouvre sans quitter le bureau prévisualisé (ni le filet, ni les
    /// rafraîchissements, ni la sortie de la souris vers le menu ne ramènent au bureau de départ) ;
    /// fermé sans choix, on revient au bureau de départ si la souris a quitté la barre. `cible` : la fenêtre que
    /// « Fermer la fenêtre » vise dans une icône réunie (celle d'une miniature), sinon celle que le logo montre.
    func ouvrirMenu(
        identifiant: String,
        index: Int,
        fenetre id: CGWindowID?,
        evenement: NSEvent,
        cible: Fenetre? = nil
    ) {
        fermerApercus()
        // Pendant une opération, pas de menu (VoiceOver, fenêtre de la barre) : refusé ou arrêt demandé.
        if refuserClicDroitPendantOperation() {
            return
        }
        guard let barre = barres[identifiant], index < barre.contenus.count else { return }
        noter(.menu, "menu de la pastille \(index) de \(identifiant)" + (id.map { ", fenêtre \($0)" } ?? ""))
        let contenu = barre.contenus[index]
        let avaitSelection = selectionActive
        let menu = construireMenu(
            surSonEcran(contenu, fenetre: id) ?? PastilleDuMenu(ecran: identifiant, index: index, contenu: contenu),
            fenetre: id,
            cible: cible
        )
        let selectionVidee = avaitSelection && !selectionActive
        ajouterElementMasquage(menu, ecran: identifiant)
        suspendreSurveillancePourMenu()
        verificationSortie?.cancel()
        verificationSortie = nil
        // Une entrée qui attendait son délai ne part pas sous le menu (changement de bureau, barre étendue) : la
        // vue n'en verra pas la sortie. Le prochain mouvement sur la pastille, après le menu, la relance.
        entreeDifferee?.cancel()
        entreeDifferee = nil
        outilsBureaux.entreeSuspendue = nil
        menuOuvert = true
        // Pas d'interception pendant le menu : un clic sur une pastille le ferme, comme ailleurs.
        publierZones()
        // Toutes les barres gardent leur état tant que le menu est ouvert, comme le Dock : la souris qui passe
        // sur le menu (sous la barre) ou sur une autre barre ne referme ni ne déplace rien.
        presenter(menu, vue: barre.panel.vue, contenu: contenu, fenetre: id, evenement: evenement)
        menuOuvert = false
        publierZones()
        reprendreSurveillanceApresMenu()
        barre.panel.vue.oublierSurvol()
        retenirApresMenu()
        // Le menu tient les événements de la souris tant qu'il est ouvert : la vue ne voit pas la souris partir
        // vers un clic ailleurs ou vers un élément du menu, et sa loupe restait ouverte, logos agrandis, jusqu'au
        // survol suivant. Refermée ici si la souris a quitté la barre, avant la sortie, comme après une sortie vue.
        fermerLoupesOubliees()
        if survol != nil, !sourisSurUneBarre() {
            sortir()
        }
        // Sans survol, rien d'autre ne reprend ce qui a changé de fond sous le menu.
        appliquerDispositionDifferee()
        ramenerBarreDefilee()
        // Sélection vidée à l'ouverture (sans redisposer) et menu fermé sans choix qui redispose : la
        // barre étendue pour la sélection reprend sa disposition.
        if selectionVidee, !selectionActive, survol == nil {
            rafraichir(force: true)
        }
    }
}
