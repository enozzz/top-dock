import AppKit
import ApplicationServices
import SkyLightPrive

/// Lecture de la barre de menus par l'API d'accessibilité.
@MainActor
protocol AccessibiliteSysteme {
    /// Autorisation Accessibilité accordée.
    var autorise: Bool { get }
    /// App au premier plan.
    var appDevant: AppInfo? { get }
    /// Le clavier est parti sur un autre Mac (Contrôle universel) : aucun écran de ce Mac n'a le focus.
    var clavierSurAutreMac: Bool { get }
    /// Nom d'une app.
    func app(_ pid: pid_t) -> AppInfo?
    /// Le Finder (ses menus restent sur un écran sans fenêtre).
    var finder: AppInfo? { get }
    /// Cadres des menus d'une app (logo Apple compris), en coordonnées du haut.
    func cadresMenus(_ pid: pid_t) -> [CGRect]
    /// Titres des menus d'une app (« Apple », le nom de l'app, puis ses menus), lus seulement quand
    /// ses cadres sont inutilisables.
    func titresMenus(_ pid: pid_t) -> [String]
    /// Ce qui est à ce point de la barre de menus (coordonnées du haut).
    func sonder(_ point: CGPoint) -> SondeBarreMenus
    /// Une mesure des icônes commence : ce que les sondes gardent d'une sonde à l'autre (barres de menus
    /// de Top Dock) est relu à la première qui en a besoin.
    func commencerMesure()
}

extension AccessibiliteSysteme {
    func commencerMesure() {}
    var clavierSurAutreMac: Bool {
        false
    }
}

/// Barres de menus de Top Dock (`kAXMenuBarAttribute`, `AXExtrasMenuBar`), lues une fois par mesure.
@MainActor
final class BarresDeTopDockLues {
    private var lues: (principale: AXUIElement?, icones: AXUIElement?)?

    func oublier() {
        lues = nil
    }

    func barres() -> (principale: AXUIElement?, icones: AXUIElement?) {
        if let lues {
            return lues
        }
        let app = AXUIElementCreateApplication(ProcessInfo.processInfo.processIdentifier)
        let barres: (principale: AXUIElement?, icones: AXUIElement?) = (
            ElementsAX.attribut(app, kAXMenuBarAttribute),
            ElementsAX.attribut(app, "AXExtrasMenuBar")
        )
        lues = barres
        return barres
    }
}

/// Processus qui montrent Mission Control et App Exposé (WindowManager, le Dock), lus une fois par
/// mesure, au premier élément d'une autre app sondé.
@MainActor
final class ProcessusMissionControlLus {
    private var lus: Set<pid_t>?

    func oublier() {
        lus = nil
    }

    func pids() -> Set<pid_t> {
        if let lus {
            return lus
        }
        let pids = Set([ProcessusMC.windowManager, .dock].flatMap { processus in
            NSRunningApplication.runningApplications(withBundleIdentifier: processus.rawValue)
                .map(\.processIdentifier)
        })
        lus = pids
        return pids
    }
}

/// Résultat d'une sonde de la barre de menus.
enum SondeBarreMenus: Equatable, Sendable {
    /// Une icône de la barre de menus (sous-rôle AXMenuExtra).
    case icone
    /// Un autre élément d'une app : ses menus, ou le fond de la barre de menus. Sur un écran sans
    /// focus, macOS ne donne pour les icônes des autres apps que le fond de leur barre (AXMenuBar) :
    /// l'app de l'élément les distingue du fond (voir `MiseEnPage.estIcone`).
    case element(pid_t)
    /// Aucun élément lisible (sur un écran sans focus, certaines icônes ne répondent pas).
    case rien
    /// Une fenêtre, ou un élément plus haut que la barre de menus : pas une icône.
    case fenetre
    /// Un menu d'une app (AXMenuBarItem sans sous-rôle AXMenuExtra) : pas une icône, et son app est le
    /// fond de la barre.
    case menu(pid_t)
    /// Une fenêtre de Top Dock (barre étendue, loupe) : on ne sait pas ce qu'il y a dessous.
    case notrePanneau
    /// Un élément de WindowManager ou du Dock : la bande des bureaux de Mission Control (ou d'App
    /// Exposé), affichée à la place de la barre de menus. Rien de ce que voit la mesure n'est sûr.
    case missionControl
}

struct AccessibiliteAX: AccessibiliteSysteme {
    private let barresDeTopDock = BarresDeTopDockLues()
    private let processusMissionControl = ProcessusMissionControlLus()

    func commencerMesure() {
        barresDeTopDock.oublier()
        processusMissionControl.oublier()
    }

    /// Délai maximal d'une requête d'accessibilité, pour tous les éléments (le délai réglé sur un élément
    /// ne vaut pas pour ses enfants). Une app figée ne doit jamais bloquer la souris ni les barres.
    static func limiterLesDelais(_ secondes: Float = 0.25) {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), secondes)
    }

    var autorise: Bool {
        AXIsProcessTrusted()
    }

    var appDevant: AppInfo? {
        NSWorkspace.shared.frontmostApplication.map { AppInfo(pid: $0.processIdentifier, nom: $0.localizedName ?? "") }
    }

    /// Contrôle universel passe lui-même au premier plan quand un clic sur l'autre Mac y emmène le clavier,
    /// et lâche la place quand le clavier revient : relevé sur macOS 27, dans ses journaux
    /// (« Deactivating key focus appearance », `SetFrontProcess`) et par `frontmostApplication`.
    var clavierSurAutreMac: Bool {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.bundleControleUniversel
    }

    static let bundleControleUniversel = "com.apple.universalcontrol"

    func app(_ pid: pid_t) -> AppInfo? {
        NSRunningApplication(processIdentifier: pid).map { AppInfo(pid: pid, nom: $0.localizedName ?? "") }
    }

    var finder: AppInfo? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first.map {
            AppInfo(pid: $0.processIdentifier, nom: $0.localizedName ?? "Finder")
        }
    }

    /// Hauteur au-delà de laquelle un élément n'est pas dans la barre de menus.
    static let hauteurMaxBarreMenus: CGFloat = 44

    /// Un élément sondé en haut de l'écran est la bande des bureaux de Mission Control : il appartient à
    /// WindowManager ou au Dock (`processus`, lu seulement pour un élément assez bas) et tient dans la
    /// hauteur de la barre de menus.
    static func bandeDeMissionControl(hauteur: CGFloat, processus: @autoclosure () -> Bool) -> Bool {
        hauteur <= hauteurMaxBarreMenus && processus()
    }

    func cadresMenus(_ pid: pid_t) -> [CGRect] {
        menusDeLaBarre(pid).compactMap(ElementsAX.cadre)
    }

    func titresMenus(_ pid: pid_t) -> [String] {
        menusDeLaBarre(pid).compactMap { ElementsAX.attribut($0, kAXTitleAttribute) }
    }

    private func menusDeLaBarre(_ pid: pid_t) -> [AXUIElement] {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.3)
        guard let barre: AXUIElement = ElementsAX.attribut(element, kAXMenuBarAttribute) else { return [] }
        return ElementsAX.attribut(barre, kAXChildrenAttribute) ?? []
    }

    func sonder(_ point: CGPoint) -> SondeBarreMenus {
        let systeme = AXUIElementCreateSystemWide()
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(systeme, Float(point.x), Float(point.y), &element) == .success,
              let element
        else {
            return .rien
        }
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success else { return .rien }
        // Sous-rôle, rôle et taille en une seule requête.
        var valeurs: CFArray?
        let noms = [kAXSubroleAttribute, kAXRoleAttribute, kAXSizeAttribute] as CFArray
        let lues = AXUIElementCopyMultipleAttributeValues(element, noms, [], &valeurs) == .success
            ? valeurs as? [CFTypeRef] ?? [] : []
        let sousRole = lues.first as? String
        let role = lues.count > 1 ? lues[1] as? String : nil
        if sousRole == "AXMenuExtra" {
            return .icone
        }
        guard pid == ProcessInfo.processInfo.processIdentifier else {
            var taille = CGSize.zero
            if lues.count > 2, CFGetTypeID(lues[2]) == AXValueGetTypeID() {
                AXValueGetValue(unsafeDowncast(lues[2], to: AXValue.self), .cgSize, &taille)
            }
            // Ni WindowManager ni le Dock n'ont d'élément dans la barre de menus : un élément de leur
            // taille, en haut de l'écran, est la bande des bureaux de Mission Control (noms des bureaux)
            // ou App Exposé. Plus haut (fond d'écran de WindowManager sondé sous une barre de menus
            // masquée), c'est une fenêtre comme une autre.
            if Self.bandeDeMissionControl(
                hauteur: taille.height,
                processus: processusMissionControl.pids().contains(pid)
            ) {
                return .missionControl
            }
            if role == kAXWindowRole || taille.height > Self.hauteurMaxBarreMenus {
                return .fenetre
            }
            if role == kAXMenuBarItemRole {
                return .menu(pid)
            }
            return .element(pid)
        }
        // L'icône de Top Dock (souvent la plus à gauche ; son bord est un AXButton) est une icône comme
        // les autres ; sa barre de menus d'app (réglages au premier plan) est le fond de la barre ; seules
        // ses fenêtres (les barres) cachent ce qui est dessous.
        let premier = MaillonAX(role: role, sousRole: sousRole)
        return SondeTopDock.classer(
            chaine(element, premier: premier),
            pid: pid,
            auPremierPlan: NSApp?.isActive ?? false
        )
    }

    /// Chaîne d'un élément de Top Dock vers ses parents, jusqu'à la première barre de menus ou fenêtre
    /// (`premier` : rôle et sous-rôle de l'élément, déjà lus ; relus seulement si la lecture a échoué).
    private func chaine(_ element: AXUIElement, premier: MaillonAX) -> [MaillonAX] {
        var maillons: [MaillonAX] = []
        var courant: AXUIElement? = element
        for rang in 0 ..< 5 {
            guard let element = courant else { break }
            var maillon = rang == 0 && premier.role != nil ? premier : MaillonAX(
                role: ElementsAX.attribut(element, kAXRoleAttribute),
                sousRole: ElementsAX.attribut(element, kAXSubroleAttribute)
            )
            if maillon.role == kAXMenuBarRole {
                maillon.barre = barreDeTopDock(element)
            }
            maillons.append(maillon)
            if maillon.role == kAXMenuBarRole || maillon.role == kAXWindowRole {
                break
            }
            courant = ElementsAX.attribut(element, kAXParentAttribute)
        }
        return maillons
    }

    /// Laquelle des barres de menus de Top Dock est cet élément (barres lues une fois par mesure).
    private func barreDeTopDock(_ element: AXUIElement) -> BarreDeTopDock {
        let barres = barresDeTopDock.barres()
        if let principale = barres.principale, CFEqual(principale, element) {
            return .principale
        }
        if let icones = barres.icones, CFEqual(icones, element) {
            return .icones
        }
        return .inconnue
    }
}

/// Petites aides pour l'API d'accessibilité.
enum ElementsAX {
    static func attribut<T>(_ element: AXUIElement, _ nom: String) -> T? {
        var valeur: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, nom as CFString, &valeur) == .success else { return nil }
        return valeur as? T
    }

    /// Cadre d'un élément, en coordonnées du haut : position et taille lues en une seule requête
    /// (une lecture des menus d'une app coûte une requête par menu au lieu de deux).
    static func cadre(_ element: AXUIElement) -> CGRect? {
        var valeurs: CFArray?
        let noms = [kAXPositionAttribute, kAXSizeAttribute] as CFArray
        guard AXUIElementCopyMultipleAttributeValues(element, noms, [], &valeurs) == .success,
              let lues = valeurs as? [CFTypeRef], lues.count == 2,
              CFGetTypeID(lues[0]) == AXValueGetTypeID(), CFGetTypeID(lues[1]) == AXValueGetTypeID()
        else {
            return nil
        }
        // Types vérifiés juste au-dessus (une erreur d'attribut est rendue comme une autre valeur).
        let position = unsafeDowncast(lues[0], to: AXValue.self)
        let taille = unsafeDowncast(lues[1], to: AXValue.self)
        var point = CGPoint.zero
        var dimensions = CGSize.zero
        guard AXValueGetValue(position, .cgPoint, &point), AXValueGetValue(taille, .cgSize, &dimensions) else {
            return nil
        }
        return CGRect(origin: point, size: dimensions)
    }

    /// Élément d'accessibilité d'une fenêtre.
    static func fenetre(_ id: CGWindowID, pid: pid_t, delai: Float = 0.3) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, delai)
        let fenetres: [AXUIElement] = attribut(app, kAXWindowsAttribute) ?? []
        return fenetres.first { element in
            NumeroFenetreAX.lire(element) == id
        }
    }

    /// Éléments d'accessibilité de toutes les fenêtres d'une app, par numéro, en une seule lecture.
    static func fenetres(pid: pid_t, delai: Float = 0.3) -> [CGWindowID: AXUIElement] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, delai)
        let fenetres: [AXUIElement] = attribut(app, kAXWindowsAttribute) ?? []
        var parNumero: [CGWindowID: AXUIElement] = [:]
        for element in fenetres {
            if let numero = NumeroFenetreAX.lire(element), parNumero[numero] == nil {
                parNumero[numero] = element
            }
        }
        return parNumero
    }
}

/// Numéro de fenêtre (CGWindowID) d'un élément d'accessibilité, par `_AXUIElementGetWindow` (privée,
/// liée en faible). Absente d'une version de macOS : `nil`, comme une fenêtre sans numéro (les actions
/// sur une fenêtre précise ne trouvent alors rien, au lieu de faire planter l'app).
enum NumeroFenetreAX {
    struct ErreurAX: Error {
        let code: AXError
    }

    /// La fonction existe sur ce macOS (lu une fois).
    static let disponible = NumeroFenetreAXDisponible()

    /// `disponible` : injecté par les tests ; sinon la présence réelle.
    static func lire(_ element: AXUIElement, disponible: Bool = NumeroFenetreAX.disponible) -> CGWindowID? {
        guard disponible, case let .success(numero) = demander(element) else { return nil }
        return numero
    }

    /// Numéro de fenêtre d'un élément, ou l'erreur : la demande peut attendre l'app, qui peut ne pas répondre.
    /// À n'appeler que si la fonction existe (`disponible`).
    static func demander(_ element: AXUIElement) -> Result<CGWindowID, ErreurAX> {
        var numero: CGWindowID = 0
        let erreur = _AXUIElementGetWindow(element, &numero)
        return erreur == .success ? .success(numero) : .failure(ErreurAX(code: erreur))
    }
}
