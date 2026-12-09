import AppKit
import ApplicationServices

/// Bouton de la souris d'un clic intercepté.
enum BoutonClic: Sendable, Hashable {
    case gauche
    case droit
    /// Bouton du milieu : action réglable du module Actions (fermer, par défaut). Les autres boutons (« Précédent »,
    /// « Suivant » des souris à boutons latéraux) ne sont pas interceptés : ils ne ferment rien par mégarde.
    case milieu
}

/// Événement de la souris vu par l'interception.
enum EvenementClic: Sendable, Equatable {
    case appui(BoutonClic)
    case relache(BoutonClic)
    /// Souris déplacée bouton gauche enfoncé (glisser-déposer dans la barre).
    case glisse

    /// Numéro du bouton du milieu dans les événements de macOS (0 : gauche, 1 : droit, 3 et plus : latéraux).
    static let numeroBoutonMilieu: Int64 = 2

    /// Événement de macOS correspondant, `nil` pour ceux qui ne sont pas des clics (ni pour un bouton autre que
    /// les trois principaux, `numeroBouton`).
    init?(_ type: CGEventType, numeroBouton: Int64 = numeroBoutonMilieu) {
        let milieu = numeroBouton == Self.numeroBoutonMilieu
        switch type {
        case .leftMouseDown: self = .appui(.gauche)
        case .leftMouseUp: self = .relache(.gauche)
        case .rightMouseDown: self = .appui(.droit)
        case .rightMouseUp: self = .relache(.droit)
        case .otherMouseDown where milieu: self = .appui(.milieu)
        case .otherMouseUp where milieu: self = .relache(.milieu)
        case .leftMouseDragged: self = .glisse
        default: return nil
        }
    }
}

/// Moment d'un clic avalé : l'appui, puis (bouton gauche seulement) les glissements et le relâchement,
/// pour le glisser-déposer dans la barre (`BarresController+Geste`).
enum PhaseClic: Sendable, Equatable {
    case appui
    case glisse
    case relache
    /// Appui dans un passage (`ZonesClic.passages`), jamais avalé : il atteint ce qui est sous Top Dock, et la
    /// barre l'apprend pour refermer son interface.
    case passage
}

/// Clic avalé sur une pastille, rendu à la barre sur le fil principal (ou appui laissé passer dans un
/// passage, signalé seulement).
struct ClicIntercepte: Sendable, Equatable {
    /// Bouton voulu : Ctrl + clic vaut clic droit.
    let bouton: BoutonClic
    /// Position, en coordonnées du haut (origine en haut à gauche de l'écran principal).
    let point: CGPoint
    var phase: PhaseClic = .appui
    /// ⌘ et ⇧ tenus à l'appui (sélection multiple) ; vides pour les glissements et le relâchement.
    var modificateurs: ModificateursClic = []
    /// ⌥ tenu d'après les drapeaux de l'événement (appui gauche, glissement) : le glisser-déposer le lit
    /// en plus de l'état du clavier (des événements imités le portent sans changer cet état).
    var option = false
}

/// Ce que l'interception doit savoir des barres visibles.
struct ZonesClic: Sendable, Equatable {
    /// Zones des pastilles (et des logos agrandis), en coordonnées du haut.
    var cadres: [CGRect] = []
    /// Bords des barres, qui se tirent à la souris (`BarresController+Endroits`).
    var bords: [CGRect] = []
    /// Numéros des fenêtres des barres visibles : un appui sur une autre fenêtre (Mission Control,
    /// capture d'écran, menu d'une autre app) n'est jamais avalé.
    var fenetres: Set<Int> = []
    /// Bandes entre une barre et ses aperçus ouverts (`Apercus.passage`) : un appui hors des zones y passe à
    /// ce qui est dessous (jamais avalé) et referme l'interface de Top Dock.
    var passages: [CGRect] = []

    static let aucune = ZonesClic()

    /// Un appui en `point` tombe dans une zone.
    func contient(_ point: CGPoint) -> Bool {
        (cadres + bords).contains { FiltreClics.contient($0, point) }
    }

    /// Un appui en `point` tombe dans un passage, hors des zones (une pastille étendue y reste une pastille).
    func traverse(_ point: CGPoint) -> Bool {
        passages.contains { FiltreClics.contient($0, point) } && !contient(point)
    }
}

/// Fenêtre sous la souris au moment d'un appui dans une zone.
enum FenetreSous: Sendable, Equatable {
    /// La fenêtre d'une barre visible.
    case notre
    /// La fenêtre d'une barre visible, devant Mission Control ouvert (diagnostic : macOS donne alors une fenêtre de
    /// Mission Control, ou aucune, sous la souris).
    case notreDevantMissionControl
    /// La barre de menus de macOS : le clic tout en haut de l'écran peut lui revenir et non à la barre.
    case barreDeMenus
    /// Aucune fenêtre trouvée : macOS n'a donné aucun numéro (constaté à y = 0 et
    /// avec des clics simulés), et aucune fenêtre affichée ne contient le point. Jamais avalé. Avec un
    /// numéro 0, `PortCGEventTap.decrire` cherche d'abord la fenêtre la plus en avant au point.
    case inconnue
    /// Une autre fenêtre (propriétaire et couche, pour le diagnostic).
    case autre(String)

    /// Un appui sur cette fenêtre peut être avalé.
    var acceptee: Bool {
        switch self {
        case .barreDeMenus, .notre, .notreDevantMissionControl: true
        case .autre, .inconnue: false
        }
    }

    var description: String {
        switch self {
        case .notre: "notre barre"
        case .notreDevantMissionControl: "notre barre, devant Mission Control"
        case .barreDeMenus: "barre de menus"
        case .inconnue: "inconnue"
        case let .autre(texte): "autre : \(texte)"
        }
    }
}

/// Dernier appui tombé dans une zone, avalé ou laissé passer (pour `--diagnostic`).
struct AppuiVu: Sendable, Equatable {
    let point: CGPoint
    let fenetre: Int
    let sous: FenetreSous
    let avale: Bool

    var description: String {
        String(format: "x %.1f y %.1f", point.x, point.y)
            + ", fenêtre \(fenetre) (\(sous.description)), \(avale ? "avalé" : "laissé passer")"
    }
}

/// Interception des clics sur les pastilles, avant qu'ils atteignent la fenêtre de la barre : l'app
/// au premier plan ne perd jamais le focus, et le clic tout en haut de l'écran (que macOS ne donne pas
/// à la fenêtre) compte aussi. Sans Accessibilité, rien n'est intercepté : les fenêtres des barres
/// reçoivent les clics elles-mêmes.
@MainActor
protocol InterceptionClics: AnyObject {
    /// Vrai si les clics des pastilles sont interceptés : les fenêtres des barres ne les traitent plus.
    var active: Bool { get }
    /// Appelé sur le fil principal pour chaque appui avalé.
    var clic: ((ClicIntercepte) -> Void)? { get set }
    /// Dernier appui tombé dans une zone, avalé ou non (pour `--diagnostic`).
    var dernierAppui: AppuiVu? { get }
    /// Zones et fenêtres des barres visibles.
    func definirZones(_ zones: ZonesClic)
    /// Installe l'interception (si l'Accessibilité est accordée) et son filet.
    func demarrer()
    /// Retire l'interception et arrête son filet (pause, veille des écrans, fin de l'app).
    func arreter()
}

/// Décide pour chaque événement s'il est avalé : un appui seulement dans une zone (bord haut compris)
/// et sur une fenêtre acceptée, et le relâchement d'un appui avalé. Logique pure, testée directement.
struct FiltreClics: Sendable {
    /// Sans zone (menu contextuel ouvert, barres cachées), aucun relâchement n'est plus attendu : celui
    /// du bouton droit revient au menu.
    var zones = ZonesClic.aucune {
        didSet {
            if zones.cadres.isEmpty {
                avales.removeAll()
            }
        }
    }

    private var avales: Set<BoutonClic> = []
    /// Vrai dès qu'un glissement de l'appui avalé en cours a été avalé : l'appui est alors bien arrivé à la barre.
    private var glissementAvale = false
    private(set) var dernierAppui: AppuiVu?

    /// Le bord haut compte : la souris collée en haut de l'écran est exactement à `minY`.
    static func contient(_ zone: CGRect, _ point: CGPoint) -> Bool {
        point.x >= zone.minX && point.x < zone.maxX && point.y >= zone.minY && point.y < zone.maxY
    }

    /// Vrai si l'événement doit être avalé. `fenetre` est le numéro de la fenêtre sous la souris ;
    /// `decrire` dit ce qu'est une fenêtre qui n'est pas une barre (appelé seulement dans une zone).
    mutating func avaler(
        _ evenement: EvenementClic,
        en point: CGPoint,
        fenetre: Int,
        decrire: (Int) -> FenetreSous
    ) -> Bool {
        switch evenement {
        case let .appui(bouton):
            var avale = false
            if zones.contient(point) {
                let sous = zones.fenetres.contains(fenetre) ? .notre : decrire(fenetre)
                avale = sous.acceptee
                dernierAppui = AppuiVu(point: point, fenetre: fenetre, sous: sous, avale: avale)
            }
            // Un appui laissé passer oublie un relâchement manqué (interception coupée entre-temps).
            if avale {
                avales.insert(bouton)
                glissementAvale = false
            } else {
                avales.remove(bouton)
            }
            return avale
        case let .relache(bouton):
            let avale = avales.remove(bouton) != nil
            if avales.isEmpty {
                glissementAvale = false
            }
            return avale
        case .glisse:
            // Glissement d'un appui avalé : avalé aussi (aucune app ne voit un glissement sans appui).
            let avale = avales.contains(.gauche)
            glissementAvale = glissementAvale || avale
            return avale
        }
    }

    /// Interception coupée par macOS (délai dépassé) avant tout glissement : l'appui en cours a pu passer quand même
    /// à la fenêtre dessous ; ses glissements et son relâchement passent aussi, pour qu'elle ne garde pas un appui
    /// sans fin (le filet du geste voit le relâchement côté barre). Coupée en plein glissement, l'appui était déjà
    /// à la barre : la fenêtre dessous ne l'a jamais vu, et le relâchement reste avalé pour finir le geste.
    mutating func oublierAvales() {
        guard !glissementAvale else { return }
        avales.removeAll()
    }
}

/// Port d'interception de macOS, derrière un protocole pour les tests.
protocol PortInterception: AnyObject, Sendable {
    /// Faux si macOS a coupé l'interception.
    var actif: Bool { get }
    func activer()
    /// Retire l'interception (définitif).
    func fermer()
}

/// État partagé avec le fil de l'interception : chaque événement y est traité sans jamais attendre
/// le fil principal (un appui avalé y est seulement envoyé).
final class EtatInterception: @unchecked Sendable {
    private let verrou = NSLock()
    private var filtre = FiltreClics()
    private var _port: PortInterception?
    private let rappel: @Sendable (ClicIntercepte) -> Void
    private let decrire: @Sendable (Int, CGPoint, Set<Int>) -> FenetreSous

    /// `decrire` dit ce qu'est une fenêtre sous la souris qui n'est pas une barre.
    init(
        decrire: @escaping @Sendable (Int, CGPoint, Set<Int>) -> FenetreSous = { _, _, _ in .autre("?") },
        rappel: @escaping @Sendable (ClicIntercepte) -> Void
    ) {
        self.decrire = decrire
        self.rappel = rappel
    }

    var zones: ZonesClic {
        get { verrou.withLock { filtre.zones } }
        set { verrou.withLock { filtre.zones = newValue } }
    }

    var port: PortInterception? {
        get { verrou.withLock { _port } }
        set { verrou.withLock { _port = newValue } }
    }

    var dernierAppui: AppuiVu? {
        verrou.withLock { filtre.dernierAppui }
    }

    /// macOS a coupé l'interception : elle est relancée aussitôt ; coupée pour un délai dépassé, elle oublie les
    /// appuis avalés (`FiltreClics.oublierAvales`). Faux pour tout autre événement.
    private func relancerSiCoupee(_ type: CGEventType) -> Bool {
        guard type == .tapDisabledByTimeout || type == .tapDisabledByUserInput else { return false }
        if type == .tapDisabledByTimeout {
            verrou.withLock { filtre.oublierAvales() }
        }
        port?.activer()
        return true
    }

    /// Vrai si l'événement est avalé. Une coupure par macOS relance aussitôt l'interception.
    /// `controle` : touche Ctrl enfoncée (Ctrl + clic vaut clic droit). `modificateurs` : ⌘ et ⇧ à
    /// l'appui gauche, rendus avec lui (un ⌘ + clic sur une pastille est avalé comme les autres : il
    /// ne part jamais vers l'app au premier plan). `option` : ⌥ dans les drapeaux de l'appui gauche ou du
    /// glissement.
    func traiter(
        _ type: CGEventType,
        en point: CGPoint,
        fenetre: Int,
        controle: Bool = false,
        modificateurs: ModificateursClic = [],
        option: Bool = false,
        numeroBouton: Int64 = EvenementClic.numeroBoutonMilieu
    ) -> Bool {
        if relancerSiCoupee(type) {
            return false
        }
        guard let evenement = EvenementClic(type, numeroBouton: numeroBouton) else { return false }
        // La description d'une autre fenêtre se fait hors du verrou (elle lit la liste des fenêtres).
        // Un glissement (tous ceux du système passent ici) ne copie pas les zones.
        var sous: FenetreSous?
        var passage: BoutonClic?
        if case let .appui(bouton) = evenement {
            let zones = zones
            if !zones.fenetres.contains(fenetre), zones.contient(point) {
                sous = decrire(fenetre, point, zones.fenetres)
            }
            passage = zones.traverse(point) ? bouton : nil
        }
        let avale = verrou.withLock {
            filtre.avaler(evenement, en: point, fenetre: fenetre) { _ in sous ?? .autre("?") }
        }
        guard avale else {
            // Appui dans un passage : il atteint ce qui est dessous, la barre l'apprend.
            passage.map { rappel(ClicIntercepte(bouton: $0, point: point, phase: .passage)) }
            return false
        }
        switch evenement {
        case .appui(.milieu):
            rappel(ClicIntercepte(bouton: .milieu, point: point))
        case let .appui(bouton):
            let droit = controle || bouton == .droit
            rappel(ClicIntercepte(
                bouton: droit ? .droit : .gauche,
                point: point,
                modificateurs: droit ? [] : modificateurs,
                option: !droit && option
            ))
        case .glisse:
            rappel(ClicIntercepte(bouton: .gauche, point: point, phase: .glisse, option: option))
        case .relache(.gauche):
            rappel(ClicIntercepte(bouton: .gauche, point: point, phase: .relache))
        case .relache(.droit), .relache(.milieu):
            break
        }
        return true
    }
}

/// Interception par un CGEventTap actif (session, en tête), sur son propre fil : le fil principal
/// occupé ne la ralentit jamais (macOS coupe une interception qui répond trop lentement).
@MainActor
final class InterceptionCGEventTap: InterceptionClics {
    var clic: ((ClicIntercepte) -> Void)?
    private var etat: EtatInterception?
    private let autorise: () -> Bool
    private let creerPort: (EtatInterception) -> PortInterception?
    private let decrire: @Sendable (Int, CGPoint, Set<Int>) -> FenetreSous
    private var port: PortInterception?
    private var filet: Task<Void, Never>?
    /// Zones gardées pour une interception installée plus tard (Accessibilité accordée en route).
    private var zones = ZonesClic.aucune
    /// Numéro de l'installation : un clic d'une interception retirée, livré après coup, est jeté.
    private var generation = 0
    /// Installations refusées de suite par macOS (tap non créé malgré l'Accessibilité), et tours du filet
    /// à laisser passer avant le prochain essai : 1, 3, 7, 15… tours (5 s chacun), 31 au plus (2,5 min).
    private var echecsInstallation = 0
    private var toursAvantEssai = 0
    /// Essais d'installation faits (tests).
    private(set) var essaisInstallation = 0
    static let toursMaxEntreEssais = 31

    /// Période du filet qui relance une interception coupée (ou l'installe une fois l'Accessibilité accordée).
    static let periodeFilet: Duration = .seconds(5)

    init(
        autorise: @escaping () -> Bool = { AXIsProcessTrusted() },
        decrire: @escaping @Sendable (Int, CGPoint, Set<Int>) -> FenetreSous = PortCGEventTap.decrire,
        creerPort: @escaping (EtatInterception) -> PortInterception? = PortCGEventTap.creer
    ) {
        self.autorise = autorise
        self.decrire = decrire
        self.creerPort = creerPort
    }

    var active: Bool {
        port?.actif == true
    }

    var dernierAppui: AppuiVu? {
        etat?.dernierAppui
    }

    /// Filet en marche (pour les tests).
    var filetEnMarche: Bool {
        filet != nil
    }

    func definirZones(_ zones: ZonesClic) {
        guard zones != self.zones else { return }
        self.zones = zones
        etat?.zones = zones
    }

    func demarrer() {
        essayerInstaller()
        guard filet == nil else { return }
        filet = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.periodeFilet, tolerance: Self.periodeFilet / 4)
                guard let self, !Task.isCancelled else { return }
                verifier()
            }
        }
    }

    func arreter() {
        filet?.cancel()
        filet = nil
        retirer()
    }

    /// Filet : Accessibilité retirée → interception retirée (les fenêtres reprennent les clics) ;
    /// coupée → relancée ; pas encore installée → installée si l'Accessibilité est accordée.
    func verifier() {
        guard autorise() else {
            retirer()
            return
        }
        if let port {
            if !port.actif {
                port.activer()
            }
            // Toujours coupé (port invalidé par macOS) : une interception neuve.
            if !port.actif {
                retirer()
                essayerInstaller()
            }
        } else if toursAvantEssai > 0 {
            // Refusée durablement : les essais s'espacent.
            toursAvantEssai -= 1
        } else {
            essayerInstaller()
        }
    }

    /// Installe l'interception ; refusée, le prochain essai attend deux fois plus de tours.
    private func essayerInstaller() {
        guard port == nil, autorise() else { return }
        essaisInstallation += 1
        installer()
        if port == nil {
            echecsInstallation += 1
            toursAvantEssai = min((1 << min(echecsInstallation, 5)) - 1, Self.toursMaxEntreEssais)
        } else {
            echecsInstallation = 0
            toursAvantEssai = 0
        }
    }

    /// Appui avalé, reçu sur le fil principal ; jeté s'il vient d'une interception retirée depuis.
    func livrer(_ clic: ClicIntercepte, generation numero: Int) {
        guard port != nil, numero == generation else { return }
        self.clic?(clic)
    }

    private func retirer() {
        generation &+= 1
        port?.fermer()
        port = nil
        etat?.port = nil
        etat = nil
    }

    private func installer() {
        guard port == nil, autorise() else { return }
        generation &+= 1
        let numero = generation
        // Un état neuf à chaque installation : aucun relâchement attendu d'une interception précédente.
        // Un seul envoi à la fois : seul le dernier glissement en attente compte (`FileClics`).
        let file = FileClics()
        let etat = EtatInterception(decrire: decrire) { [weak self] clic in
            guard file.ajouter(clic) else { return }
            // Réponse immédiate à macOS ; le travail se fait sur le fil principal, dans sa boucle et
            // non dans sa file : un menu contextuel ouvert par ce clic n'y bloque pas les autres tâches.
            let principale = CFRunLoopGetMain()
            CFRunLoopPerformBlock(principale, CFRunLoopMode.commonModes.rawValue) {
                MainActor.assumeIsolated {
                    for clic in file.vider() {
                        self?.livrer(clic, generation: numero)
                    }
                }
            }
            CFRunLoopWakeUp(principale)
        }
        etat.zones = zones
        guard let port = creerPort(etat) else { return }
        etat.port = port
        self.etat = etat
        self.port = port
    }
}
