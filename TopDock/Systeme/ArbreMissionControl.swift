import AppKit
import ApplicationServices

/// Barre des bureaux d'un écran dans Mission Control, telle qu'on vient de la lire.
struct BarreBureauxMC: Equatable, Sendable {
    /// Actions du bouton d'ajout (`mc.spaces.add`) ; `nil` s'il est absent.
    var ajout: [String]?
    /// Actions de chaque bouton de bureau (`mc.spaces.list`, plein écran compris) ; `nil` si la liste
    /// est absente.
    var bureaux: [[String]]?
}

/// Réponse de Mission Control à une action.
enum ResultatActionMC: Equatable, Sendable {
    case reussie
    /// Refus passager (`kAXErrorCannotComplete`, Mission Control encore en mouvement) : on réessaie.
    case passagere
    case refusee(Int32)
}

/// Processus qui montre l'arbre d'accessibilité de Mission Control.
enum ProcessusMC: String, Equatable, Sendable {
    /// macOS 27 : les `mc.display` sont les enfants directs de l'application WindowManager.
    case windowManager = "com.apple.WindowManager"
    /// Avant macOS 27 : les `mc.display` sont dans le groupe `mc` du Dock (qui reste vide sur macOS 27).
    case dock = "com.apple.dock"

    var nom: String {
        switch self {
        case .windowManager: "WindowManager"
        case .dock: "Dock"
        }
    }
}

/// Arbre d'accessibilité de Mission Control et son ouverture. Appelé hors du fil principal, une
/// lecture à la fois (`PiloteMissionControl`).
protocol ArbreMissionControl: Sendable {
    /// Mission Control est affiché d'après CGWindowList (`PortCGEventTap.missionControlActif`, même
    /// règle que l'interception des clics), sans dépendre de l'arbre d'accessibilité.
    var ouvert: Bool { get }
    /// Ouvre ou ferme Mission Control.
    func basculer()
    /// `AXDisplayID` de chaque `mc.display` (`nil` si l'attribut manque) ; `nil` si aucun processus ne
    /// montre Mission Control (ni `mc.display` sous WindowManager, ni groupe `mc` lisible dans le
    /// Dock) ; vide si seul le groupe `mc` du Dock est là, lu sans écran.
    func ecrans() -> [UInt32?]?
    /// Barre des bureaux du `mc.display` de rang `ecran` ; `nil` si elle n'existe pas (encore).
    func barre(ecran: Int) -> BarreBureauxMC?
    /// Presse le bouton d'ajout lu par le dernier `barre(ecran:)`.
    func appuyerAjout(ecran: Int) -> ResultatActionMC
    /// `AXRemoveDesktop` sur le bouton de bureau de rang `bureau` lu par le dernier `barre(ecran:)`.
    func retirer(bureau: Int, ecran: Int) -> ResultatActionMC
    /// Processus où les écrans ont été lus pour la dernière fois (`nil` : jamais).
    var source: ProcessusMC? { get }
}

/// Accès élémentaire à l'accessibilité des processus de Mission Control (doublure dans les tests).
/// Chaque lecture a un délai de réponse court : elle ne bloque jamais.
protocol AccesArbreMC: Sendable {
    /// Élément d'accessibilité ; `==` : le même élément (`CFEqual` pour un `AXUIElement`).
    associatedtype Element: Equatable
    var ouvert: Bool { get }
    func basculer()
    /// Élément application du processus ; `nil` s'il ne tourne pas.
    func application(_ processus: ProcessusMC) -> Element?
    /// Enfants lus avec succès (liste vide comprise) ; `nil` si macOS n'a pas répondu.
    func enfants(_ element: Element) -> [Element]?
    func identifiant(_ element: Element) -> String?
    /// `AXDisplayID` d'un `mc.display`.
    func ecran(_ element: Element) -> UInt32?
    func actions(_ element: Element) -> [String]
    func agir(_ element: Element, _ action: String) -> AXError
}

/// Lecture de l'arbre de Mission Control, d'abord sous WindowManager (macOS 27 :
/// application › `mc.display` (`AXDisplayID`) › `mc.spaces` › `mc.spaces.add` et `mc.spaces.list`),
/// puis en repli dans le groupe `mc` du Dock (avant macOS 27 : groupe `mc` › `mc.display` › même
/// suite). Les applications, le groupe et, par écran, `mc.spaces`, la liste et le bouton d'ajout sont
/// gardés tant qu'ils répondent et sont encore à leur place.
class ArbreMissionControlLu<Acces: AccesArbreMC>: ArbreMissionControl, @unchecked Sendable {
    let acces: Acces
    private let verrou = NSLock()
    private var applications: [ProcessusMC: Acces.Element] = [:]
    private var groupe: Acces.Element?
    private var displays: [Acces.Element] = []
    /// Éléments de la barre des bureaux de chaque écran, gardés tant que le `mc.display` est le même.
    private var barres: [Int: BarreGardee] = [:]
    private var ajouts: [Int: Acces.Element] = [:]
    private var boutons: [Int: [Acces.Element]] = [:]
    /// Son propre verrou : `source` est lu sur le fil principal (`--diagnostic`) sans attendre une
    /// lecture de l'arbre en cours (jusqu'à 0,2 s par élément) sous `verrou`.
    private let verrouSource = NSLock()
    private var _source: ProcessusMC?

    private struct BarreGardee {
        let display: Acces.Element
        let espaces: Acces.Element
        var liste: Acces.Element?
        var ajout: Acces.Element?

        init(display: Acces.Element, espaces: Acces.Element) {
            self.display = display
            self.espaces = espaces
        }
    }

    /// Ce que montre un processus.
    private enum LectureApplication {
        /// Il ne tourne pas.
        case absente
        /// Il tourne mais n'a pas répondu (même après avoir été cherché de nouveau).
        case muette
        case lue([Acces.Element])
    }

    init(acces: Acces) {
        self.acces = acces
    }

    var ouvert: Bool {
        acces.ouvert
    }

    func basculer() {
        acces.basculer()
    }

    var source: ProcessusMC? {
        verrouSource.withLock { _source }
    }

    func ecrans() -> [UInt32?]? {
        verrou.withLock {
            // 1. WindowManager : seuls des `mc.display` comptent (l'application existe aussi fermé). Sans
            // réponse, on ne sait pas : `nil`, jamais le groupe vide du Dock (qui pourrait faire conclure
            // à tort que l'arbre est vide).
            switch lireApplication(.windowManager) {
            case .muette:
                displays = []
                return nil
            case let .lue(enfants):
                let trouves = enfants.filter { acces.identifiant($0) == "mc.display" }
                if !trouves.isEmpty {
                    return garder(trouves, source: .windowManager)
                }
            case .absente:
                break
            }
            // 2. Dock. Lecture des enfants en échec : comme sans groupe (seule une liste lue et vide est
            // un arbre vide).
            guard let groupe = groupeDock(), let enfants = acces.enfants(groupe) else {
                displays = []
                return nil
            }
            return garder(enfants.filter { acces.identifiant($0) == "mc.display" }, source: .dock)
        }
    }

    private func garder(_ trouves: [Acces.Element], source: ProcessusMC) -> [UInt32?] {
        displays = trouves
        if !trouves.isEmpty {
            verrouSource.withLock { _source = source }
        }
        return trouves.map(acces.ecran)
    }

    func barre(ecran: Int) -> BarreBureauxMC? {
        verrou.withLock {
            guard displays.indices.contains(ecran), let espaces = espaces(ecran) else {
                barres[ecran] = nil
                return nil
            }
            let enfants = acces.enfants(espaces) ?? []
            var gardee = barres[ecran] ?? BarreGardee(display: displays[ecran], espaces: espaces)
            gardee.ajout = retrouver(gardee.ajout, "mc.spaces.add", enfants)
            gardee.liste = retrouver(gardee.liste, "mc.spaces.list", enfants)
            barres[ecran] = gardee
            ajouts[ecran] = gardee.ajout
            boutons[ecran] = gardee.liste.map { acces.enfants($0) ?? [] }
            return BarreBureauxMC(
                ajout: gardee.ajout.map(acces.actions),
                bureaux: boutons[ecran]?.map(acces.actions)
            )
        }
    }

    /// `mc.spaces` de l'écran : gardé tant que son `mc.display` est le même et qu'il en est encore un
    /// enfant (une seule lecture, sans identifiants), sinon cherché en partant de la fin (il suit les
    /// vignettes des fenêtres). Un changement oublie la liste et le bouton gardés.
    private func espaces(_ ecran: Int) -> Acces.Element? {
        let display = displays[ecran]
        if let gardee = barres[ecran], gardee.display == display,
           acces.enfants(display)?.contains(gardee.espaces) == true
        {
            return gardee.espaces
        }
        barres[ecran] = nil
        let trouve = descendant(display, "mc.spaces", profondeur: 2)
        barres[ecran] = trouve.map { BarreGardee(display: display, espaces: $0) }
        return trouve
    }

    /// Élément gardé s'il est encore parmi `enfants`, sinon cherché par son identifiant.
    private func retrouver(_ garde: Acces.Element?, _ cherche: String, _ enfants: [Acces.Element]) -> Acces.Element? {
        if let garde, enfants.contains(garde) {
            return garde
        }
        return enfants.first { acces.identifiant($0) == cherche }
    }

    func appuyerAjout(ecran: Int) -> ResultatActionMC {
        guard let bouton = verrou.withLock({ ajouts[ecran] }) else { return .passagere }
        return Self.resultat(acces.agir(bouton, kAXPressAction))
    }

    func retirer(bureau: Int, ecran: Int) -> ResultatActionMC {
        let bouton = verrou.withLock { boutons[ecran].flatMap { $0.indices.contains(bureau) ? $0[bureau] : nil } }
        guard let bouton else { return .passagere }
        return Self.resultat(acces.agir(bouton, ArbreMissionControlAX.actionRetrait))
    }

    // MARK: - Lecture

    /// Enfants de l'application gardée ; sans réponse, elle est oubliée (processus relancé : nouveau
    /// pid) et cherchée de nouveau une fois.
    private func lireApplication(_ processus: ProcessusMC) -> LectureApplication {
        if let app = applications[processus], let enfants = acces.enfants(app) {
            return .lue(enfants)
        }
        applications[processus] = acces.application(processus)
        guard let app = applications[processus] else { return .absente }
        return acces.enfants(app).map(LectureApplication.lue) ?? .muette
    }

    /// Groupe `mc` gardé s'il est encore un enfant du Dock, sinon cherché parmi eux. Un groupe retiré du
    /// Dock (Mission Control refermé) peut encore répondre, vide : il ne compte plus, sinon Mission
    /// Control paraîtrait ouvert et serait rouvert en voulant le refermer.
    private func groupeDock() -> Acces.Element? {
        guard case let .lue(enfants) = lireApplication(.dock) else {
            groupe = nil
            return nil
        }
        if let groupe, enfants.contains(groupe) {
            return groupe
        }
        groupe = enfants.first { acces.identifiant($0) == "mc" }
        return groupe
    }

    private static func resultat(_ erreur: AXError) -> ResultatActionMC {
        switch erreur {
        case .success: .reussie
        case .cannotComplete: .passagere
        default: .refusee(erreur.rawValue)
        }
    }

    /// Premier descendant (en largeur, jusqu'à `profondeur` niveaux, chaque niveau lu en partant de la
    /// fin) qui a cet identifiant.
    private func descendant(_ element: Acces.Element, _ cherche: String, profondeur: Int) -> Acces.Element? {
        var niveau = [element]
        for _ in 0 ..< profondeur {
            niveau = niveau.flatMap { acces.enfants($0) ?? [] }
            if let trouve = niveau.reversed().first(where: { acces.identifiant($0) == cherche }) {
                return trouve
            }
        }
        return nil
    }
}

/// Arbre réel, lu par l'accessibilité de WindowManager puis du Dock.
final class ArbreMissionControlAX: ArbreMissionControlLu<AccesMissionControlAX>, @unchecked Sendable {
    static let actionRetrait = "AXRemoveDesktop"
    /// Délai maximal d'une requête d'accessibilité vers WindowManager ou le Dock.
    static let delai: Float = 0.2

    init() {
        super.init(acces: AccesMissionControlAX())
    }

    /// Élément application d'un processus de Mission Control ; `nil` s'il ne tourne pas.
    static func application(_ processus: ProcessusMC) -> AXUIElement? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: processus.rawValue).first
        else {
            return nil
        }
        return AXUIElementCreateApplication(app.processIdentifier)
    }

    /// Attribut d'un élément, avec un délai de réponse court.
    static func attribut<T>(_ element: AXUIElement, _ nom: String) -> T? {
        AXUIElementSetMessagingTimeout(element, delai)
        return ElementsAX.attribut(element, nom)
    }

    static func enfants(_ element: AXUIElement) -> [AXUIElement] {
        enfantsLus(element) ?? []
    }

    /// Enfants lus avec succès (liste vide comprise) ; `nil` si macOS n'a pas répondu.
    static func enfantsLus(_ element: AXUIElement) -> [AXUIElement]? {
        AXUIElementSetMessagingTimeout(element, delai)
        var valeur: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &valeur) == .success else {
            return nil
        }
        return valeur as? [AXUIElement]
    }

    static func identifiant(_ element: AXUIElement) -> String? {
        attribut(element, kAXIdentifierAttribute)
    }

    static func actions(_ element: AXUIElement) -> [String] {
        AXUIElementSetMessagingTimeout(element, delai)
        var noms: CFArray?
        guard AXUIElementCopyActionNames(element, &noms) == .success else { return [] }
        return noms as? [String] ?? []
    }
}

/// Accès réel : accessibilité de macOS, CGWindowList et notification du Dock.
struct AccesMissionControlAX: AccesArbreMC {
    var ouvert: Bool {
        let infos = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        return PortCGEventTap.missionControlActif(
            infos.compactMap(FenetreVisible.init),
            ecrans: PortCGEventTap.bornesEcrans()
        )
    }

    func basculer() {
        typealias EnvoiDock = @convention(c) (CFString, Int32) -> Void
        // RTLD_DEFAULT : la fonction privée de HIServices (comme `hs.spaces.toggleMissionControl`) ;
        // absente, on se replie sur l'app Mission Control.
        if let symbole = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CoreDockSendNotification") {
            unsafeBitCast(symbole, to: EnvoiDock.self)("com.apple.expose.awake" as CFString, 0)
        } else {
            let url = URL(fileURLWithPath: "/System/Applications/Mission Control.app")
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    func application(_ processus: ProcessusMC) -> AXUIElement? {
        ArbreMissionControlAX.application(processus)
    }

    func enfants(_ element: AXUIElement) -> [AXUIElement]? {
        ArbreMissionControlAX.enfantsLus(element)
    }

    func identifiant(_ element: AXUIElement) -> String? {
        ArbreMissionControlAX.identifiant(element)
    }

    func ecran(_ element: AXUIElement) -> UInt32? {
        let numero: NSNumber? = ArbreMissionControlAX.attribut(element, "AXDisplayID")
        return numero?.uint32Value
    }

    func actions(_ element: AXUIElement) -> [String] {
        ArbreMissionControlAX.actions(element)
    }

    func agir(_ element: AXUIElement, _ action: String) -> AXError {
        AXUIElementSetMessagingTimeout(element, ArbreMissionControlAX.delai)
        return AXUIElementPerformAction(element, action as CFString)
    }
}
