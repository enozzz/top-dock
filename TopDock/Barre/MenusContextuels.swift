import AppKit

/// Menus du clic droit : sur une pastille (bureau) et sur un logo (app).
@MainActor
final class MenusContextuels: NSObject {
    var allerAuBureau: ((Int) -> Void)?
    var afficherFenetre: ((Int, Fenetre) -> Void)?
    var apresAction: (() -> Void)?
    /// « Nouvelle fenêtre » : (fenêtre du logo, moyen trouvé dans les menus de son app). Le bureau est
    /// retrouvé au moment du choix (les pastilles ont pu changer pendant que le menu était ouvert).
    var nouvelleFenetre: ((Fenetre, MoyenNouvelleFenetre) -> Void)?
    /// Ce que le menu d'une pastille propose pour les bureaux ; `nil` : ni « Nouveau bureau » ni
    /// « Fermer le bureau ».
    var offreBureaux: ((UInt64) -> OffreBureaux)?
    /// « Nouveau bureau à la fin », sur l'écran de la pastille.
    var nouveauBureau: (() -> Void)?
    /// « Fermer le bureau » : l'identifiant du bureau, jamais un rang (les pastilles ont pu changer).
    var fermerBureau: ((UInt64) -> Void)?
    /// « Déplacer à gauche » et « Déplacer à droite » : l'identifiant du bureau et le côté.
    var rangerBureau: ((UInt64, CoteRangement) -> Void)?
    /// « Déplacer vers ▸ » pour le logo de cette fenêtre (les fenêtres qu'il représente) ; `nil` : pas
    /// proposé (macOS ne le permet pas).
    var deplacerVers: ((Fenetre) -> NSMenuItem?)?
    /// Menus des apps, pour « Nouvelle fenêtre » (sans eux, l'élément n'est pas proposé).
    var menusApps: MenusApps?
    /// Heure courante (remplacée dans les tests), pour le cache des menus des apps.
    var horloge: () -> Date = Date.init
    /// Lecture en cours des menus d'une app (attendue par les tests).
    private(set) var lecture: Task<Void, Never>?

    private let actions: ActionsFenetres
    private let fenetres: FenetresSysteme
    private var choix: [Int: () -> Void] = [:]
    /// Moyen trouvé pour l'élément « Nouvelle fenêtre » du menu ouvert.
    private var moyenAffiche: MoyenNouvelleFenetre?
    /// Choix déjà faits, par app (identifiant de bundle), gardés `dureeCache`.
    private var cache: [String: (date: Date, moyen: MoyenNouvelleFenetre?)] = [:]
    static let dureeCache: TimeInterval = 30
    /// Rien trouvé (app peut-être occupée) : redemandé plus tôt.
    static let dureeCacheSansMoyen: TimeInterval = 3
    nonisolated static let sansAccessibilite = String(
        localized: "Nécessite l'autorisation Accessibilité",
        comment: "Tooltip of a disabled menu item: needs the Accessibility permission"
    )

    init(actions: ActionsFenetres, fenetres: FenetresSysteme, menusApps: MenusApps? = nil) {
        self.actions = actions
        self.fenetres = fenetres
        self.menusApps = menusApps
    }

    /// Menu du bureau : y aller, ses fenêtres, puis créer un bureau, Mission Control, et fermer ce
    /// bureau (sans confirmation : ses fenêtres vont sur un bureau voisin).
    func menuPastille(index: Int, contenu: ContenuPastille) -> NSMenu {
        let menu = nouveauMenu()
        let allerA = String(localized: "Aller au bureau \(contenu.numero)", comment: "Menu: go to desktop N")
        ajouter(menu, allerA) { [weak self] in self?.allerAuBureau?(index) }
        let titres = fenetres.titres(contenu.fenetres.map(\.id))
        for fenetre in contenu.fenetres {
            let nomApp = actions.nomApp(fenetre.pid) ?? fenetre.bundle
            let titre = titres[fenetre.id].flatMap { $0.isEmpty ? nil : "\(nomApp) — \($0)" } ?? nomApp
            let element = ajouter(menu, titre) { [weak self] in self?.afficherFenetre?(index, fenetre) }
            element.image = actions.icone(fenetre.bundle).map(Self.petiteIcone)
        }
        menu.addItem(.separator())
        let offre = offreBureaux?(contenu.bureau)
        if let offre {
            let titre = String(
                localized: "Nouveau bureau à la fin",
                comment: "Menu: create a desktop (Space) after the last one"
            )
            let nouveau = ajouter(menu, titre) { [weak self] in self?.nouveauBureau?() }
            nouveau.isEnabled = offre.creationPossible
            nouveau.toolTip = offre.infobulleCreation
        }
        let missionControl = String(localized: "Ouvrir Mission Control", comment: "Button or menu item")
        ajouter(menu, missionControl) { [actions] in actions.ouvrirMissionControl() }
        if let cotes = offre?.rangement {
            menu.addItem(.separator())
            let bureau = contenu.bureau
            let occupe = offre?.occupe == true
            for (cote, possible) in [(CoteRangement.gauche, cotes.gauche), (.droite, cotes.droite)] {
                let titre = cote == .gauche ? BarresController.texteDeplacerAGauche
                    : BarresController.texteDeplacerADroite
                let element = ajouter(menu, titre) { [weak self] in self?.rangerBureau?(bureau, cote) }
                element.isEnabled = possible && !occupe
                element.toolTip = occupe ? BarresController.autreOperation : nil
            }
        }
        if let offre {
            menu.addItem(.separator())
            let bureau = contenu.bureau
            let titre = String(localized: "Fermer le bureau \(contenu.numero)", comment: "Menu: close desktop N")
            let fermer = ajouter(menu, titre) { [weak self] in
                self?.fermerBureau?(bureau)
            }
            fermer.isEnabled = offre.fermeturePossible
            fermer.toolTip = offre.infobulleFermeture(fenetres: contenu.fenetres.count)
        }
        return menu
    }

    /// Infobulle de « Fermer le bureau » : où iront ses fenêtres.
    nonisolated static func destinationFenetres(_ nombre: Int, vers destination: Int?) -> String? {
        guard nombre > 0, let destination else { return nil }
        // Une seule clé, variantes du pluriel dans le catalogue (« Sa fenêtre ira sur le bureau 2 »).
        return String(
            localized: "Ses \(nombre) fenêtres iront sur le bureau \(destination)",
            comment: "Tooltip of Close Desktop: where its windows will go; plural variations on the window count"
        )
    }

    /// Menu de l'app : afficher la fenêtre, nouvelle fenêtre, la déplacer vers un autre bureau, fermer la
    /// fenêtre, masquer l'app, quitter l'app. Top Dock ne force rien : une app qui refuse de fermer affiche sa propre
    /// demande.
    /// « Nouvelle fenêtre » est lu hors du fil principal dès l'ouverture du menu (grisé en attendant),
    /// puis prend le vrai titre de l'élément trouvé quand ce n'est pas une fenêtre (« Nouvelle note ») ;
    /// grisé si l'app n'a ni élément de menu pour cela ni ⌘N. Les fenêtres secondaires rattachées au
    /// logo (dialogues, palettes, Coup d'œil) suivent les actions sur sa fenêtre, sous leur en-tête, une par
    /// élément, à leur titre (ou à leur genre, `genres`, sans titre lisible).
    func menuLogo(
        index: Int,
        fenetre: Fenetre,
        secondaires: [Fenetre] = [],
        genres: [CGWindowID: GenreFenetre] = [:]
    ) -> NSMenu {
        let menu = nouveauMenu()
        let nom = actions.nomApp(fenetre.pid) ?? fenetre.bundle
        let afficher = String(localized: "Afficher la fenêtre", comment: "Menu: bring the window to the front")
        ajouter(menu, afficher) { [weak self] in self?.afficherFenetre?(index, fenetre) }
        if let menusApps {
            let element = ajouter(menu, ChoixNouvelleFenetre.libelle) { [weak self] in
                guard let self, let moyen = moyenAffiche else { return }
                nouvelleFenetre?(fenetre, moyen)
            }
            lireNouvelleFenetre(fenetre, dans: menusApps, element: element)
        }
        if let deplacer = deplacerVers?(fenetre) {
            menu.addItem(deplacer)
        }
        ajouter(menu, String(localized: "Fermer la fenêtre", comment: "Menu")) { [weak self] in
            self?.actions.fermer(fenetre)
            self?.apresAction?()
        }
        ajouterSecondaires(menu, index: index, secondaires: secondaires, genres: genres)
        menu.addItem(.separator())
        ajouter(menu, String(localized: "Masquer \(nom)", comment: "Menu: hide the app; app name")) { [weak self] in
            self?.actions.masquerApp(fenetre.pid)
            self?.apresAction?()
        }
        ajouter(menu, String(localized: "Quitter \(nom)", comment: "Menu: quit the app; app name")) { [weak self] in
            self?.actions.quitterApp(fenetre.pid)
            self?.apresAction?()
        }
        return menu
    }

    /// En-tête « Fenêtres secondaires », puis une entrée par fenêtre, à son titre ; sans titre lisible
    /// (pas d'Enregistrement de l'écran), son genre : « Dialogue », « Palette », « Coup d'œil ».
    private func ajouterSecondaires(
        _ menu: NSMenu,
        index: Int,
        secondaires: [Fenetre],
        genres: [CGWindowID: GenreFenetre]
    ) {
        guard !secondaires.isEmpty else { return }
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: String(localized: "Fenêtres secondaires")))
        let titres = fenetres.titres(secondaires.map(\.id))
        for secondaire in secondaires {
            let titre = titres[secondaire.id].flatMap { $0.isEmpty ? nil : $0 }
                ?? Self.nomSansTitre(genres[secondaire.id])
            ajouter(menu, titre) { [weak self] in self?.afficherFenetre?(index, secondaire) }
        }
    }

    nonisolated static func nomSansTitre(_ genre: GenreFenetre?) -> String {
        switch genre {
        case .dialogue: String(localized: "Dialogue", comment: "Menu: a secondary window with no title, a dialog")
        case .flottante: String(localized: "Palette", comment: "Menu: a secondary window with no title, a palette")
        case .coupDOeil: ActionsSysteme.nomCoupDOeil
        case .exclue, nil, .normale:
            String(localized: "Fenêtre sans titre", comment: "Menu: a secondary window with no title")
        }
    }

    /// Choix de « Nouvelle fenêtre » : du cache (30 s par app), sinon lu hors du fil principal, et
    /// l'élément mis à jour à la réponse (le menu peut être déjà ouvert).
    private func lireNouvelleFenetre(_ fenetre: Fenetre, dans menusApps: MenusApps, element: NSMenuItem) {
        lecture?.cancel()
        lecture = nil
        if let connu = cache[fenetre.bundle],
           horloge().timeIntervalSince(connu.date) < (connu.moyen == nil ? Self.dureeCacheSansMoyen : Self.dureeCache)
        {
            appliquer(connu.moyen, a: element)
            return
        }
        appliquer(nil, a: element)
        let pid = fenetre.pid
        lecture = Task { [weak self] in
            let moyen = await Task.detached { ChoixNouvelleFenetre.choisir(dans: menusApps, pid: pid) }.value
            guard let self, !Task.isCancelled else { return }
            cache[fenetre.bundle] = (horloge(), moyen)
            appliquer(moyen, a: element)
        }
    }

    private func appliquer(_ moyen: MoyenNouvelleFenetre?, a element: NSMenuItem) {
        moyenAffiche = moyen
        element.title = moyen?.libelle ?? ChoixNouvelleFenetre.libelle
        element.isEnabled = moyen != nil
    }

    /// Exécute le choix d'un élément de menu (aussi utilisé par les tests).
    func choisir(_ element: NSMenuItem) {
        choix[element.tag]?()
    }

    private func nouveauMenu() -> NSMenu {
        choix.removeAll()
        moyenAffiche = nil
        let menu = NSMenu()
        menu.autoenablesItems = false
        return menu
    }

    @discardableResult
    func ajouter(_ menu: NSMenu, _ titre: String, action: @escaping () -> Void) -> NSMenuItem {
        let element = NSMenuItem(title: titre, action: #selector(elementChoisi(_:)), keyEquivalent: "")
        element.target = self
        element.tag = choix.count
        choix[element.tag] = action
        menu.addItem(element)
        return element
    }

    @objc private func elementChoisi(_ element: NSMenuItem) {
        choisir(element)
    }

    private static func petiteIcone(_ image: NSImage) -> NSImage {
        let copie = image.copy() as? NSImage ?? image
        copie.size = NSSize(width: 16, height: 16)
        return copie
    }
}

/// Ce que le menu d'une pastille propose pour les bureaux.
extension String {
    /// Sans point final : les infobulles n'en ont pas, même quand le texte vient d'une bulle.
    var sansPointFinal: String {
        hasSuffix(".") ? String(dropLast()) : self
    }
}

struct OffreBureaux: Equatable {
    /// Accessibilité accordée : sans elle, « Nouveau bureau à la fin » et « Fermer » sont grisés.
    var autorise: Bool
    /// Seize bureaux sur l'écran : « Nouveau bureau à la fin » est grisé.
    var limiteAtteinte: Bool
    /// Bureau utilisateur qui n'est pas le dernier de l'écran.
    var peutFermer: Bool
    /// Numéro du bureau où iront ses fenêtres.
    var destination: Int?
    /// Mission Control s'est montré sans arbre d'accessibilité (macOS 27) : tout est grisé.
    var indisponible = false
    /// Une autre opération est en cours (rangement, bureau créé ou fermé) : grisés le temps qu'elle finisse.
    var occupe = false
    /// « Déplacer à gauche » et « Déplacer à droite » (pont seulement) ; `nil` : pas proposés.
    var rangement: CotesRangement?

    static let infobulleIndisponible = String(
        localized: "Indisponible sur cette version de macOS ; utilisez Mission Control",
        comment: "Tooltip: creating or closing desktops is unavailable on this macOS version"
    )

    /// « Nouveau bureau à la fin » actif.
    var creationPossible: Bool {
        autorise && !indisponible && !occupe && !limiteAtteinte
    }

    /// « Fermer le bureau » actif.
    var fermeturePossible: Bool {
        autorise && !indisponible && !occupe && peutFermer
    }

    /// Pourquoi « Nouveau bureau à la fin » est grisé.
    var infobulleCreation: String? {
        raison ?? (limiteAtteinte ? ErreurBureaux.limiteAtteinte.message.sansPointFinal : nil)
    }

    /// Pourquoi « Fermer le bureau » est grisé, sinon où iront ses `fenetres`.
    func infobulleFermeture(fenetres: Int) -> String? {
        raison ?? MenusContextuels.destinationFenetres(fenetres, vers: destination)
    }

    /// Ce qui grise les deux éléments : la version de macOS d'abord (définitif), puis l'Accessibilité.
    private var raison: String? {
        indisponible ? Self.infobulleIndisponible : !autorise ? MenusContextuels.sansAccessibilite
            : occupe ? BarresController.autreOperation : nil
    }
}
