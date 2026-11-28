import AppKit
import ApplicationServices

/// Un élément d'un menu de la barre de menus d'une app, tel que le donne l'accessibilité.
struct ElementMenuApp: Equatable, Sendable {
    let titre: String
    /// Touche du raccourci (« N »), vide sans raccourci.
    let touche: String
    /// Modificateurs du raccourci (`AXMenuItemCmdModifiers`) : 0 pour ⌘ seul, 1 ⇧⌘, 2 ⌥⌘, 4 ⌃⌘,
    /// 8 sans ⌘.
    let modificateurs: Int
    let actif: Bool
    /// L'élément ouvre un sous-menu (le presser ne fait rien).
    let sousMenu: Bool

    init(_ titre: String, touche: String = "", modificateurs: Int = 0, actif: Bool = true, sousMenu: Bool = false) {
        self.titre = titre
        self.touche = touche
        self.modificateurs = modificateurs
        self.actif = actif
        self.sousMenu = sousMenu
    }

    /// Raccourci ⌘N, sans autre modificateur.
    var estCommandeN: Bool {
        touche.uppercased() == "N" && modificateurs == 0
    }
}

/// Emplacement d'un élément de menu : rang du menu dans la barre (0 : menu Pomme, 1 : menu de l'app,
/// 2 : en général Fichier), rang de l'élément dans ce menu, puis dans son sous-menu s'il y en a un,
/// et le titre qu'il doit avoir (vérifié avant d'agir : le menu a pu changer).
struct CheminMenu: Equatable, Sendable {
    var menu: Int
    var elements: [Int]
    var titre: String
}

/// Barre de menus d'une app, lue une seule fois ; ses menus sont lus à la demande.
protocol BarreMenusApp {
    /// Éléments du menu de rang `menu` ; vide si ce menu n'existe pas.
    func elements(menu: Int) -> [ElementMenuApp]
    /// Éléments du sous-menu de l'élément `elements` du menu `menu`.
    func sousElements(menu: Int, elements: [Int]) -> [ElementMenuApp]
}

/// Menus des apps, lus et activés par l'accessibilité (pour « Nouvelle fenêtre »). Appelé hors du fil
/// principal : une app lente ne bloque jamais les barres.
protocol MenusApps: Sendable {
    /// Autorisation Accessibilité accordée (sans elle, rien ne se lit ni ne s'envoie).
    var autorise: Bool { get }
    /// Barre de menus de l'app, ou `nil` si elle est illisible.
    func barre(pid: pid_t) -> (any BarreMenusApp)?
    /// Titre actuel de l'élément au chemin donné (sans le titre attendu), `nil` s'il n'existe plus.
    func titre(menu: Int, elements: [Int], pid: pid_t) -> String?
    /// Active l'élément (comme un clic) ; vrai si l'app l'a accepté.
    @discardableResult func activer(_ chemin: CheminMenu, pid: pid_t) -> Bool
    /// Envoie ⌘N à cette app (à son pid, même si une autre app est au premier plan).
    func envoyerCommandeN(pid: pid_t)
}

struct MenusAppsAX: MenusApps {
    /// Délai maximal d'une requête vers l'app.
    static let delai: Float = 0.1

    var autorise: Bool {
        AXIsProcessTrusted()
    }

    func barre(pid: pid_t) -> (any BarreMenusApp)? {
        Self.menusDeLaBarre(pid).map(BarreAX.init)
    }

    func titre(menu: Int, elements: [Int], pid: pid_t) -> String? {
        element(menu: menu, elements: elements, pid: pid).map { Self.attribut($0, kAXTitleAttribute) ?? "" }
    }

    func activer(_ chemin: CheminMenu, pid: pid_t) -> Bool {
        guard let element = element(menu: chemin.menu, elements: chemin.elements, pid: pid) else { return false }
        return AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
    }

    func envoyerCommandeN(pid: pid_t) {
        let source = CGEventSource(stateID: .hidSystemState)
        // Touche N (kVK_ANSI_N), avec le caractère « n » quelle que soit la disposition du clavier.
        for appui in [true, false] {
            guard let evenement = CGEvent(keyboardEventSource: source, virtualKey: 0x2D, keyDown: appui) else {
                continue
            }
            evenement.flags = .maskCommand
            var caractere: UniChar = 0x6E
            evenement.keyboardSetUnicodeString(stringLength: 1, unicodeString: &caractere)
            evenement.postToPid(pid)
        }
    }

    // MARK: - Lecture

    private struct BarreAX: BarreMenusApp {
        let menus: [AXUIElement]

        func elements(menu: Int) -> [ElementMenuApp] {
            guard menus.indices.contains(menu) else { return [] }
            return MenusAppsAX.lire(MenusAppsAX.elementsDuMenu(menus[menu]))
        }

        func sousElements(menu: Int, elements: [Int]) -> [ElementMenuApp] {
            guard menus.indices.contains(menu),
                  let element = MenusAppsAX.descendre(menus[menu], elements)
            else {
                return []
            }
            return MenusAppsAX.lire(MenusAppsAX.elementsDuMenu(element))
        }
    }

    private static func attribut<T>(_ element: AXUIElement, _ nom: String) -> T? {
        AXUIElementSetMessagingTimeout(element, delai)
        return ElementsAX.attribut(element, nom)
    }

    private static func menusDeLaBarre(_ pid: pid_t) -> [AXUIElement]? {
        let app = AXUIElementCreateApplication(pid)
        guard let barre: AXUIElement = attribut(app, kAXMenuBarAttribute) else { return nil }
        return attribut(barre, kAXChildrenAttribute)
    }

    /// Éléments d'un menu de la barre (ou d'un élément à sous-menu) : les enfants de son `AXMenu`.
    private static func elementsDuMenu(_ element: AXUIElement) -> [AXUIElement] {
        guard let menu = (attribut(element, kAXChildrenAttribute) as [AXUIElement]?)?.first else { return [] }
        return attribut(menu, kAXChildrenAttribute) ?? []
    }

    private static func descendre(_ depart: AXUIElement, _ rangs: [Int]) -> AXUIElement? {
        var courant = depart
        for rang in rangs {
            let elements = elementsDuMenu(courant)
            guard elements.indices.contains(rang) else { return nil }
            courant = elements[rang]
        }
        return courant
    }

    private func element(menu: Int, elements: [Int], pid: pid_t) -> AXUIElement? {
        guard let menus = Self.menusDeLaBarre(pid), menus.indices.contains(menu) else { return nil }
        return Self.descendre(menus[menu], elements)
    }

    /// Titre, raccourci, état et sous-menu de chaque élément, en une requête par élément.
    private static func lire(_ elements: [AXUIElement]) -> [ElementMenuApp] {
        let noms = [
            kAXTitleAttribute, kAXMenuItemCmdCharAttribute, kAXMenuItemCmdModifiersAttribute,
            kAXEnabledAttribute, kAXChildrenAttribute,
        ] as CFArray
        return elements.map { element in
            AXUIElementSetMessagingTimeout(element, delai)
            var valeurs: CFArray?
            let lues = AXUIElementCopyMultipleAttributeValues(element, noms, [], &valeurs) == .success
                ? valeurs as? [Any] ?? [] : []
            func valeur<T>(_ rang: Int) -> T? {
                rang < lues.count ? lues[rang] as? T : nil
            }
            let enfants: [Any]? = valeur(4)
            return ElementMenuApp(
                valeur(0) ?? "",
                touche: valeur(1) ?? "",
                modificateurs: (valeur(2) as NSNumber?)?.intValue ?? 0,
                actif: valeur(3) ?? false,
                sousMenu: enfants?.isEmpty == false
            )
        }
    }
}
