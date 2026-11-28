import AppKit
import ApplicationServices

/// Étape d'un glissement de fenêtre au-dessus des barres, rendue sur le fil principal.
enum EvenementGlissement: Sendable, Equatable {
    /// Une fenêtre tenue est glissée sur une barre, souris en `point` (coordonnées du haut).
    case dedans(CGPoint)
    /// Le glissement est ressorti des barres, bouton toujours enfoncé.
    case dehors
    /// Bouton relâché après un passage sur une barre.
    case fin
}

/// Événement de la souris écouté pendant un glissement.
enum EvenementSouris: Sendable, Equatable {
    case appui
    case glisse
    case relache

    /// Événement de macOS correspondant, `nil` pour les autres.
    init?(_ type: CGEventType) {
        switch type {
        case .leftMouseDown: self = .appui
        case .leftMouseDragged: self = .glisse
        case .leftMouseUp: self = .relache
        default: return nil
        }
    }
}

/// Une fenêtre et son cadre (coordonnées du haut), lus par CGWindowList.
struct CadreFenetre: Sendable, Equatable {
    let numero: Int
    let cadre: CGRect
}

/// Ce que le suivi lit de macOS, sur le fil de l'écoute (derrière un protocole pour les tests).
protocol LecteurFenetres: Sendable {
    /// Fenêtre d'app d'une autre app (couche 0) sous la souris à l'appui : `numero` donné par macOS,
    /// ou à défaut (numéro 0) la plus en avant au point. `nil` pour tout le reste (barre de menus,
    /// bureau du Finder, Dock, nos barres), avec le motif du refus (`--diagnostic`), tiré de la même
    /// lecture.
    func lireTenue(numero: Int, en point: CGPoint) -> (CadreFenetre?, refus: String?)
    /// Cadre actuel d'une fenêtre, `nil` si elle n'existe plus.
    func cadre(de numero: Int) -> CGRect?
}

/// Suit un glissement de la souris et dit quand une fenêtre tenue passe sur une barre. Logique pure,
/// testée directement ; elle tourne sur le fil de l'écoute.
///
/// Une fenêtre est tenue si, pendant le glissement, elle s'est déplacée sans changer de taille depuis
/// le début : une sélection de texte, un curseur ou un fichier glissé ne déplacent pas leur fenêtre,
/// un redimensionnement change sa taille. On ne se fie pas à la barre de titre (les apps qui dessinent
/// la leur, ou se déplacent par leur fond, comptent aussi).
///
/// Coût : une lecture de la fenêtre au début du glissement ; ensuite, hors des barres, un test de
/// position par événement, rien d'autre. Sur une barre, une relecture au plus toutes les 50 ms tant
/// que la fenêtre n'a pas encore bougé.
struct SuiviGlissement: Sendable {
    /// Bandes des barres visibles (coordonnées du haut), données par le fil principal.
    var bandes: [CGRect] = []

    /// Écart minimal (pt) pour dire qu'une fenêtre a bougé.
    static let seuil: CGFloat = 2
    /// Intervalle minimal entre deux relectures tant que la fenêtre n'a pas bougé.
    static let intervalleLectures: TimeInterval = 0.05

    private var appui: (numero: Int, point: CGPoint)?
    private var referenceLue = false
    private var reference: CadreFenetre?
    private var tenue = false
    private var derniereLecture: TimeInterval = -.infinity
    private var dedans = false
    private var vuSurUneBarre = false
    private var dernierPoint: CGPoint?
    /// Ce que le suivi a vu depuis le dernier appui, et s'il a changé depuis `prendreConstat`.
    private(set) var constat: ConstatGlissement?
    /// Dernier constat d'un appui suivi d'au moins un glissement : un simple clic ne l'efface pas.
    private(set) var dernierGlissement: ConstatGlissement?
    private var constatChange = false

    /// Les constats s'ils ont changé depuis la dernière prise (un booléen lu par événement, rien d'autre).
    mutating func prendreConstat() -> (appui: ConstatGlissement, glissement: ConstatGlissement?)? {
        guard constatChange, let constat else { return nil }
        constatChange = false
        return (constat, dernierGlissement)
    }

    private mutating func noter(_ changer: (inout ConstatGlissement) -> Void) {
        guard var copie = constat else { return }
        changer(&copie)
        guard copie != constat else { return }
        constat = copie
        constatChange = true
        if copie.glissements > 0 {
            dernierGlissement = copie
        }
    }

    /// Le bord haut compte : la souris collée en haut de l'écran est exactement à `minY`.
    static func contient(_ zone: CGRect, _ point: CGPoint) -> Bool {
        point.x >= zone.minX && point.x < zone.maxX && point.y >= zone.minY && point.y < zone.maxY
    }

    /// Même taille, position changée de plus de `seuil`.
    static func deplacee(_ depart: CGRect, _ actuel: CGRect) -> Bool {
        abs(depart.width - actuel.width) <= 1 && abs(depart.height - actuel.height) <= 1
            && (abs(depart.minX - actuel.minX) > seuil || abs(depart.minY - actuel.minY) > seuil)
    }

    /// Étape à rendre au fil principal pour cet événement, ou `nil`. `fenetre` est le numéro de la
    /// fenêtre sous la souris donné par macOS ; `instant` est en secondes (horloge monotone).
    mutating func traiter(
        _ evenement: EvenementSouris,
        en point: CGPoint,
        fenetre: Int,
        instant: TimeInterval,
        lecteur: LecteurFenetres
    ) -> EvenementGlissement? {
        switch evenement {
        case .appui:
            // Un relâchement manqué (écoute coupée entre-temps) termine l'ancien glissement.
            let fin: EvenementGlissement? = vuSurUneBarre ? .fin : nil
            oublier()
            appui = (fenetre, point)
            constat = ConstatGlissement(appui: point, numeroMacOS: fenetre)
            constatChange = true
            return fin
        case .relache:
            defer { oublier() }
            let fin: EvenementGlissement? = vuSurUneBarre ? .fin : nil
            noter {
                $0.relache = true
                if fin != nil {
                    $0.derniereEtape = .fin
                }
            }
            return fin
        case .glisse:
            return glisser(en: point, instant: instant, lecteur: lecteur)
        }
    }

    private mutating func glisser(
        en point: CGPoint,
        instant: TimeInterval,
        lecteur: LecteurFenetres
    ) -> EvenementGlissement? {
        guard let appui else { return nil }
        // Compté sans marquer le constat changé : publié avec la prochaine étape notable.
        constat?.glissements += 1
        if !referenceLue {
            referenceLue = true
            let (lue, refus) = lecteur.lireTenue(numero: appui.numero, en: appui.point)
            reference = lue
            noter {
                $0.lue = true
                $0.tenue = lue
                $0.refus = refus
            }
        }
        guard bandes.contains(where: { Self.contient($0, point) }) else {
            guard dedans else { return nil }
            dedans = false
            dernierPoint = nil
            noter { $0.derniereEtape = .dehors }
            return .dehors
        }
        guard let reference else { return nil }
        if !tenue {
            guard instant - derniereLecture >= Self.intervalleLectures else { return nil }
            derniereLecture = instant
            let cadre = lecteur.cadre(de: reference.numero)
            guard let cadre, Self.deplacee(reference.cadre, cadre) else {
                noter { $0.dernierCadre = cadre }
                return nil
            }
            tenue = true
            noter {
                $0.bougee = true
                $0.dernierCadre = nil
            }
        }
        dedans = true
        vuSurUneBarre = true
        guard point != dernierPoint else { return nil }
        dernierPoint = point
        noter { $0.derniereEtape = .dedans(point) }
        return .dedans(point)
    }

    private mutating func oublier() {
        appui = nil
        referenceLue = false
        reference = nil
        tenue = false
        derniereLecture = -.infinity
        dedans = false
        vuSurUneBarre = false
        dernierPoint = nil
    }
}

/// Écoute des glissements de fenêtres au-dessus des barres : quand l'utilisateur glisse une fenêtre
/// par sa barre de titre sur une pastille, la barre bascule sur ce bureau et macOS y emporte la
/// fenêtre. L'écoute n'avale jamais rien : le relâchement garde le comportement normal de la barre
/// de menus (Rectangle, ancrage de macOS). Sans Accessibilité, rien n'est écouté.
@MainActor
protocol GlissementsFenetres: AnyObject {
    /// Vrai si l'écoute est installée et active.
    var active: Bool { get }
    /// Appelé sur le fil principal pour chaque étape d'un glissement de fenêtre sur une barre.
    var evenement: ((EvenementGlissement) -> Void)? { get set }
    /// Bandes des barres visibles, en coordonnées du haut.
    func definirBandes(_ bandes: [CGRect])
    /// Installe l'écoute (si l'Accessibilité est accordée).
    func demarrer()
    /// Retire l'écoute (pause, veille des écrans, fin de l'app).
    func arreter()
    /// Ligne de `--diagnostic` : état de l'écoute, bandes et dernier glissement vu.
    var ligneDiagnostic: String { get }
    /// Fenêtre tenue au dernier glissement (lue au premier glissement), `nil` si aucune.
    var fenetreTenue: CGWindowID? { get }
}

extension GlissementsFenetres {
    var ligneDiagnostic: String {
        "Glissement (écoute) : \(active ? "active" : "inactive")"
    }
}

/// État partagé avec le fil de l'écoute. `SuiviGlissement` n'est touché que par ce fil, sans verrou ;
/// les bandes (écrites par le fil principal) et le port ont chacun leur verrou, pris un instant.
final class EtatGlissements: @unchecked Sendable {
    private var suivi = SuiviGlissement()
    private let verrouBandes = NSLock()
    private var _bandes: [CGRect] = []
    private let verrouPort = NSLock()
    private var _port: PortInterception?
    private let verrouConstat = NSLock()
    private var _constat: ConstatGlissement?
    private var _glissement: ConstatGlissement?
    private let lecteur: LecteurFenetres
    private let rappel: @Sendable (EvenementGlissement) -> Void

    init(lecteur: LecteurFenetres, rappel: @escaping @Sendable (EvenementGlissement) -> Void) {
        self.lecteur = lecteur
        self.rappel = rappel
    }

    var bandes: [CGRect] {
        get { verrouBandes.withLock { _bandes } }
        set { verrouBandes.withLock { _bandes = newValue } }
    }

    var port: PortInterception? {
        get { verrouPort.withLock { _port } }
        set { verrouPort.withLock { _port = newValue } }
    }

    /// Constat du dernier appui (pour `--diagnostic`), copié sous son verrou quand il change.
    var constat: ConstatGlissement? {
        verrouConstat.withLock { _constat }
    }

    /// Constat du dernier glissement (appui suivi d'au moins un glissement), qu'un clic n'efface pas.
    var dernierGlissement: ConstatGlissement? {
        verrouConstat.withLock { _glissement }
    }

    /// Appelé sur le fil de l'écoute seulement. Une coupure par macOS relance aussitôt l'écoute. Rien
    /// n'est jamais avalé : il n'y a rien à rendre.
    func traiter(_ type: CGEventType, en point: CGPoint, fenetre: Int, instant: TimeInterval) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            port?.activer()
            return
        }
        guard let evenement = EvenementSouris(type) else { return }
        // Copie des bandes sous leur verrou ; les lectures de fenêtres se font sans aucun verrou.
        suivi.bandes = bandes
        let etape = suivi.traiter(evenement, en: point, fenetre: fenetre, instant: instant, lecteur: lecteur)
        if let constats = suivi.prendreConstat() {
            verrouConstat.withLock {
                _constat = constats.appui
                _glissement = constats.glissement
            }
        }
        if let etape {
            rappel(etape)
        }
    }
}

/// Étapes en route vers le fil principal : un seul envoi à la fois ; tant qu'il n'est pas parti, un
/// `.dedans` remplace le `.dedans` en attente (seule la dernière position compte), `.dehors` et
/// `.fin` gardent leur ordre.
final class FileEtapes: @unchecked Sendable {
    private let verrou = NSLock()
    private var enAttente: [EvenementGlissement] = []
    private var envoiPrevu = false

    /// Ajoute une étape ; vrai s'il faut prévoir un envoi (aucun n'est en route).
    func ajouter(_ etape: EvenementGlissement) -> Bool {
        verrou.withLock {
            if case .dedans = etape, case .dedans = enAttente.last {
                enAttente[enAttente.count - 1] = etape
            } else {
                enAttente.append(etape)
            }
            guard !envoiPrevu else { return false }
            envoiPrevu = true
            return true
        }
    }

    /// Prend les étapes en attente (sur le fil principal) ; l'envoi suivant pourra être prévu.
    func vider() -> [EvenementGlissement] {
        verrou.withLock {
            let etapes = enAttente
            enAttente.removeAll()
            envoiPrevu = false
            return etapes
        }
    }
}

/// Écoute par un CGEventTap en écoute seule (`listenOnly`), placé après l'interception des clics,
/// sur son propre fil.
@MainActor
final class GlissementsCGEventTap: GlissementsFenetres {
    var evenement: ((EvenementGlissement) -> Void)?
    private(set) var etat: EtatGlissements?
    private var port: PortInterception?
    private var bandes: [CGRect] = []
    private let autorise: () -> Bool
    private let lecteur: LecteurFenetres
    private let creerPort: (EtatGlissements) -> PortInterception?
    /// Filet qui installe l'écoute une fois l'Accessibilité accordée ; arrêté dès qu'elle l'est.
    private var filet: Task<Void, Never>?

    static let periodeFilet: Duration = .seconds(5)

    init(
        autorise: @escaping () -> Bool = { AXIsProcessTrusted() },
        lecteur: LecteurFenetres = LecteurCGWindowList(),
        creerPort: @escaping (EtatGlissements) -> PortInterception? = PortEcouteGlissements.creer
    ) {
        self.autorise = autorise
        self.lecteur = lecteur
        self.creerPort = creerPort
    }

    var active: Bool {
        port?.actif == true
    }

    /// Filet en marche (pour les tests).
    var filetEnMarche: Bool {
        filet != nil
    }

    var ligneDiagnostic: String {
        Self.ligneDiagnostic(active: active, bandes: bandes, constat: etat?.dernierGlissement)
    }

    /// « Glissement (écoute) : active, bandes …, dernier glissement : … ». Pur.
    nonisolated static func ligneDiagnostic(active: Bool, bandes: [CGRect], constat: ConstatGlissement?) -> String {
        let zones = bandes.isEmpty ? "aucune" : bandes.map(ConstatGlissement.texte).joined(separator: " ; ")
        let vu = constat.map { "dernier glissement : \($0.description)" }
            ?? "aucun glissement vu depuis le lancement"
        return "Glissement (écoute) : \(active ? "active" : "inactive"), bandes \(zones) ; \(vu)"
    }

    func definirBandes(_ bandes: [CGRect]) {
        guard bandes != self.bandes else { return }
        self.bandes = bandes
        etat?.bandes = bandes
    }

    func demarrer() {
        installer()
        guard port == nil, filet == nil else { return }
        filet = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.periodeFilet, tolerance: Self.periodeFilet / 4)
                guard let self, !Task.isCancelled else { return }
                installer()
                if port != nil {
                    filet = nil
                    return
                }
            }
        }
    }

    func arreter() {
        filet?.cancel()
        filet = nil
        port?.fermer()
        port = nil
        etat?.port = nil
        etat = nil
    }

    /// Étape reçue sur le fil principal.
    func livrer(_ etape: EvenementGlissement) {
        guard port != nil else { return }
        evenement?(etape)
    }

    private func installer() {
        guard port == nil, autorise() else { return }
        let file = FileEtapes()
        let etat = EtatGlissements(lecteur: lecteur) { [weak self] etape in
            // Un seul bloc à la fois sur le fil principal, même à 120 événements par seconde.
            guard file.ajouter(etape) else { return }
            let principale = CFRunLoopGetMain()
            CFRunLoopPerformBlock(principale, CFRunLoopMode.commonModes.rawValue) {
                MainActor.assumeIsolated {
                    for etape in file.vider() {
                        self?.livrer(etape)
                    }
                }
            }
            CFRunLoopWakeUp(principale)
        }
        etat.bandes = bandes
        guard let port = creerPort(etat) else { return }
        etat.port = port
        self.etat = etat
        self.port = port
    }
}

/// Port de l'écoute des glissements : CGEventTap en écoute seule, qui ne peut rien avaler.
final class PortEcouteGlissements: PortInterception, @unchecked Sendable {
    private let fil: FilPort

    /// Écoute seule : un relâchement ne peut être ni avalé ni transformé.
    static let options: CGEventTapOptions = .listenOnly
    /// Après les autres interceptions : un appui avalé sur une pastille n'est pas vu.
    static let place: CGEventTapPlacement = .tailAppendEventTap
    static let types: [CGEventType] = [.leftMouseDown, .leftMouseDragged, .leftMouseUp]

    private init(fil: FilPort) {
        self.fil = fil
    }

    static func creer(_ etat: EtatGlissements) -> PortInterception? {
        let masque = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: place,
            options: options,
            eventsOfInterest: masque,
            callback: rappelGlissements,
            userInfo: Unmanaged.passUnretained(etat).toOpaque()
        ),
            let fil = FilPort(port: port, retenu: etat, nom: "Top Dock — écoute des glissements de fenêtres")
        else {
            return nil
        }
        CGEvent.tapEnable(tap: port, enable: true)
        return PortEcouteGlissements(fil: fil)
    }

    var actif: Bool {
        CGEvent.tapIsEnabled(tap: fil.port)
    }

    func activer() {
        CGEvent.tapEnable(tap: fil.port, enable: true)
    }

    func fermer() {
        CGEvent.tapEnable(tap: fil.port, enable: false)
        fil.fermer()
    }
}

/// Appelé par macOS sur le fil de l'écoute : l'événement continue toujours son chemin.
private func rappelGlissements(
    _: CGEventTapProxy,
    type: CGEventType,
    evenement: CGEvent,
    reference: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if let reference {
        let etat = Unmanaged<EtatGlissements>.fromOpaque(reference).takeUnretainedValue()
        etat.traiter(
            type,
            en: evenement.location,
            fenetre: Int(evenement.getIntegerValueField(.mouseEventWindowUnderMousePointer)),
            instant: ProcessInfo.processInfo.systemUptime
        )
    }
    return Unmanaged.passUnretained(evenement)
}
