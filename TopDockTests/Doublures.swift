import AppKit
@testable import TopDock

// Doublures des accès au système, pour tester les services et les barres sans macOS réel.

final class EspacesFactices: SourceEspaces, @unchecked Sendable {
    private let verrou = NSLock()
    private var _ecrans: [BureauxEcran]
    private var _fenetres: [UInt64: [CGWindowID]]
    private var _bureauxDesFenetres: [CGWindowID: [UInt64]]

    init(
        ecrans: [BureauxEcran] = [],
        fenetres: [UInt64: [CGWindowID]] = [:],
        bureauxDesFenetres: [CGWindowID: [UInt64]] = [:]
    ) {
        _ecrans = ecrans
        _fenetres = fenetres
        _bureauxDesFenetres = bureauxDesFenetres
    }

    var ecrans: [BureauxEcran] {
        get { verrou.withLock { _ecrans } }
        set { verrou.withLock { _ecrans = newValue } }
    }

    /// Change le bureau affiché d'un écran.
    func afficher(_ bureau: UInt64, ecran: String) {
        verrou.withLock {
            _ecrans = _ecrans.map { $0.identifiant == ecran ? BureauxEcran(
                identifiant: $0.identifiant,
                tous: $0.tous,
                actif: bureau
            ) : $0 }
        }
    }

    private var _lectures = 0

    /// Nombre de lectures des bureaux (`lire`).
    var lectures: Int {
        get { verrou.withLock { _lectures } }
        set { verrou.withLock { _lectures = newValue } }
    }

    func lire() -> [BureauxEcran] {
        verrou.withLock { _lectures += 1 }
        return ecrans
    }

    func fenetres(du bureau: UInt64) -> [CGWindowID] {
        verrou.withLock { _fenetres[bureau] ?? [] }
    }

    func bureaux(deLaFenetre fenetre: CGWindowID) -> [UInt64] {
        verrou.withLock { _bureauxDesFenetres[fenetre] ?? [] }
    }

    /// Fenêtres de chaque bureau, remplacées (une fenêtre qui change de bureau).
    func changerFenetres(_ fenetres: [UInt64: [CGWindowID]]) {
        verrou.withLock { _fenetres = fenetres }
    }

    /// Bureaux sur lesquels le serveur de fenêtres dit qu'est une fenêtre.
    func placer(fenetre: Int, sur bureaux: [UInt64]) {
        verrou.withLock { _bureauxDesFenetres[CGWindowID(fenetre)] = bureaux }
    }
}

/// Réparation du rattachement aux bureaux : notée, et réussie seulement si `repare` le dit.
@MainActor
final class RattachementFactice: RattachementBureaux {
    private(set) var fenetres: [Int] = []
    /// Appelé à chaque réparation (pour simuler une réparation réussie).
    var repare: ((NSWindow) -> Void)?

    func rattacher(_ fenetre: NSWindow) {
        fenetres.append(fenetre.windowNumber)
        repare?(fenetre)
    }
}

/// Lue hors du fil principal par IndexFenetres : tout passe par un verrou.
final class FenetresFactices: FenetresSysteme, @unchecked Sendable {
    private let verrou = NSLock()
    private var _descriptions: [DescriptionFenetre] = []
    private var _affichage: [DescriptionFenetre] = []
    private var _titres: [CGWindowID: String] = [:]
    private var _bundles: [pid_t: String] = [:]
    private var _pidAppDevant: pid_t?
    private var _lectures = 0

    var descriptions: [DescriptionFenetre] {
        get { verrou.withLock { _descriptions } }
        set { verrou.withLock { _descriptions = newValue } }
    }

    var affichage: [DescriptionFenetre] {
        get { verrou.withLock { _affichage } }
        set { verrou.withLock { _affichage = newValue } }
    }

    var titresConnus: [CGWindowID: String] {
        get { verrou.withLock { _titres } }
        set { verrou.withLock { _titres = newValue } }
    }

    var bundles: [pid_t: String] {
        get { verrou.withLock { _bundles } }
        set { verrou.withLock { _bundles = newValue } }
    }

    var pidAppDevant: pid_t? {
        get { verrou.withLock { _pidAppDevant } }
        set { verrou.withLock { _pidAppDevant = newValue } }
    }

    /// Nombre d'appels à `decrire` (une lecture complète).
    var lectures: Int {
        verrou.withLock { _lectures }
    }

    func decrire(_ ids: [CGWindowID]) -> [DescriptionFenetre] {
        verrou.withLock {
            _lectures += 1
            return _descriptions.filter { ids.contains($0.id) }
        }
    }

    /// Lectures de CGWindowList autres que `decrire` : fenêtres affichées, titres, bundles.
    struct AutresLectures {
        var affichees = 0
        var titres = 0
        var bundles = 0
    }

    private var _autres = AutresLectures()
    var autresLectures: AutresLectures {
        verrou.withLock { _autres }
    }

    /// Lecture lente des fenêtres affichées (secondes), pour les décisions prises hors du fil principal.
    var delaiAffichees: TimeInterval {
        get { verrou.withLock { _delaiAffichees } }
        set { verrou.withLock { _delaiAffichees = newValue } }
    }

    private var _delaiAffichees: TimeInterval = 0

    func affichees() -> [DescriptionFenetre] {
        let delai = delaiAffichees
        if delai > 0 {
            Thread.sleep(forTimeInterval: delai)
        }
        return verrou.withLock {
            _autres.affichees += 1
            return _affichage
        }
    }

    /// Mission Control (ou App Exposé) affiché, rendu par `lireAffichage`.
    var missionControl: Bool {
        get { verrou.withLock { _missionControl } }
        set { verrou.withLock { _missionControl = newValue } }
    }

    private var _missionControl = false

    /// Comptée comme une lecture des fenêtres affichées.
    func lireAffichage() -> AffichageFenetres {
        AffichageFenetres(fenetres: affichees(), missionControl: missionControl)
    }

    func titres(_ ids: [CGWindowID]) -> [CGWindowID: String] {
        verrou.withLock {
            _autres.titres += 1
            return _titres.filter { ids.contains($0.key) }
        }
    }

    func bundle(de pid: pid_t) -> String? {
        verrou.withLock {
            _autres.bundles += 1
            return _bundles[pid]
        }
    }

    /// Ce que l'accessibilité voit des apps (`DoubluresAX`).
    let ax = ReponsesAXFactices()

    func nature(de pid: pid_t) -> NatureApp {
        ax.nature(de: pid)
    }

    var accessibiliteAccordee: Bool {
        true
    }

    func lireAX(pid: pid_t, voulues: Set<CGWindowID>, titres _: Bool) -> [CGWindowID: LectureAX]? {
        ax.lire(pid: pid, voulues: voulues)
    }
}

@MainActor
final class EcransFactices: EcransSysteme {
    var ecrans: [Ecran]
    var souris: CGPoint = .zero

    init(ecrans: [Ecran]) {
        self.ecrans = ecrans
    }
}

@MainActor
final class AccessibiliteFactice: AccessibiliteSysteme {
    var autorise = true
    var appDevant: AppInfo?
    var clavierSurAutreMac = false
    var apps: [pid_t: AppInfo] = [:]
    var menus: [pid_t: [CGRect]] = [:]
    /// Abscisses (coordonnées du haut) couvertes par des icônes de la barre de menus.
    var icones: ClosedRange<CGFloat>?
    /// Abscisses couvertes par une fenêtre de Top Dock (barre étendue), qui cache ce qui est dessous.
    var notrePanneau: ClosedRange<CGFloat>?
    /// Abscisses d'icônes vues comme le fond de la barre de leur app (écran sans focus).
    var iconesCommeFond: ClosedRange<CGFloat>?
    /// Abscisses d'une icône de l'app au premier plan, vue sur l'écran sans focus comme le fond de sa barre.
    var iconesDuDevant: ClosedRange<CGFloat>?
    /// Fenêtres de Top Dock lues à chaque sonde (barres affichées).
    var nosFenetres: (() -> [ClosedRange<CGFloat>])?
    /// Abscisses sans élément lisible.
    var rien: ClosedRange<CGFloat>?
    /// Abscisses de la bande des bureaux de Mission Control (éléments de WindowManager ou du Dock),
    /// affichée à la place de la barre de menus : elle passe devant tout le reste.
    var missionControl: ClosedRange<CGFloat>?
    /// Abscisses du fond de la barre de menus d'app de Top Dock (réglages au premier plan), classées
    /// comme le fait l'adaptateur réel (`SondeTopDock.classer`).
    var fondDeTopDock: (zone: ClosedRange<CGFloat>, pid: pid_t)?
    /// Abscisses couvertes par une fenêtre d'une autre app (pas une icône).
    var fenetres: ClosedRange<CGFloat>?
    var finder: AppInfo?
    /// App du fond de la barre de menus (l'app au premier plan, sinon 1).
    var pidFond: pid_t?
    /// Fond de la barre de menus par zone (ce qui est vraiment affiché sur chaque écran).
    var fondsParZone: [(zone: ClosedRange<CGFloat>, pid: pid_t)] = []
    /// Menus d'apps affichés (AXMenuBarItem), par zone.
    var menusAffiches: [(zone: ClosedRange<CGFloat>, pid: pid_t)] = []
    var titres: [pid_t: [String]] = [:]
    var sondes = 0
    private(set) var lecturesTitres = 0

    func app(_ pid: pid_t) -> AppInfo? {
        apps[pid]
    }

    func cadresMenus(_ pid: pid_t) -> [CGRect] {
        menus[pid] ?? []
    }

    func titresMenus(_ pid: pid_t) -> [String] {
        lecturesTitres += 1
        return titres[pid] ?? []
    }

    func sonder(_ point: CGPoint) -> SondeBarreMenus {
        sondes += 1
        if missionControl?.contains(point.x) == true {
            return .missionControl
        }
        if notrePanneau?.contains(point.x) == true || nosFenetres?().contains(where: { $0.contains(point.x) }) == true {
            return .notrePanneau
        }
        if icones?.contains(point.x) == true {
            return .icone
        }
        if let fond = fondDeTopDock, fond.zone.contains(point.x) {
            let barre = MaillonAX(role: kAXMenuBarRole, barre: .principale)
            return SondeTopDock.classer([barre], pid: fond.pid, auPremierPlan: appDevant?.pid == fond.pid)
        }
        if iconesDuDevant?.contains(point.x) == true {
            return .element(appDevant?.pid ?? 1)
        }
        if rien?.contains(point.x) == true {
            return .rien
        }
        if iconesCommeFond?.contains(point.x) == true {
            return .element(77)
        }
        if fenetres?.contains(point.x) == true {
            return .fenetre
        }
        if let menu = menusAffiches.first(where: { $0.zone.contains(point.x) }) {
            return .menu(menu.pid)
        }
        if let fond = fondsParZone.first(where: { $0.zone.contains(point.x) }) {
            return .element(fond.pid)
        }
        return .element(pidFond ?? appDevant?.pid ?? 1)
    }
}

@MainActor
final class BasculeFactice: ServiceBascule {
    var demandes: [(UInt64, String)] = []
    func demarrer() {}
    func arreter() {}
    func aller(vers cible: UInt64, ecran: String) {
        demandes.append((cible, ecran))
    }

    var abandons: [String] = []
    func abandonner(ecran: String) {
        abandons.append(ecran)
    }
}

@MainActor
final class IndexFactice: ServiceIndexFenetres {
    var fenetresReduites: [UInt64: [Fenetre]] = [:]
    var fenetresParBureau: [UInt64: [Fenetre]] = [:]
    var secondaires: [CGWindowID: [Fenetre]] = [:]
    var lectures = 0
    func demarrer() {}
    func arreter() {}
    func rafraichir() {
        lectures += 1
    }
}

@MainActor
final class ApparenceFactice: ServiceApparence {
    var couleurs: Couleurs = .sombre
    var animationsReduites = false
    func demarrer() {}
    func arreter() {}
}

@MainActor
final class MiseEnPageFactice: ServiceMiseEnPage {
    var parametres: ParametresMiseEnPage = .standard
    var ecranActif: String?
    var clavierAilleurs = false
    var placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 400, debutIcones: 400)
    var mesures = 0
    func demarrer() {}
    func arreter() {}
    func place(pour ecran: Ecran) -> PlaceBarre {
        PlaceBarre(largeurEcran: ecran.cadre.width, finMenus: placeFixe.finMenus, debutIcones: placeFixe.debutIcones)
    }

    var pidsDesMenus: [String: pid_t] = [:]
    func pidDesMenus(ecran: String) -> pid_t? {
        pidsDesMenus[ecran]
    }

    func prendrePlaceEnAttente() {}
    func mesurerTout() -> Bool {
        mesures += 1
        return false
    }

    var mesuresMenus = 0
    var mesuresIcones = 0

    func mesurerMenus() -> Bool {
        mesuresMenus += 1
        return false
    }

    func mesurerIcones() -> Bool {
        mesuresIcones += 1
        return false
    }

    var bornesPrises = 0
    var mesureEcartee: ((_ menus: Bool, _ icones: Bool) -> Void)?

    func prendreBorneIcones() -> Bool {
        bornesPrises += 1
        return false
    }
}

/// Suivi de l'app au premier plan sans accessibilité : les notifications sont simulées.
@MainActor
final class ObservationFactice: ObservationAccessibilite {
    private(set) var suivies: [pid_t?] = []
    private var changement: (@MainActor () -> Void)?

    func suivre(_ pid: pid_t?, changement: @escaping @MainActor () -> Void) {
        suivies.append(pid)
        self.changement = pid == nil ? nil : changement
    }

    /// Une notification d'accessibilité de l'app suivie (fenêtre active changée, fenêtre déplacée…).
    func notifier() {
        changement?()
    }
}

/// Interception des clics sans CGEventTap : les événements sont simulés avec les zones données par les barres.
@MainActor
final class InterceptionFactice: InterceptionClics {
    var active = true
    var clic: ((ClicIntercepte) -> Void)?
    private(set) var zones = ZonesClic.aucune
    /// Nombre de zones reçues (des zones inchangées ne doivent pas être renvoyées).
    private(set) var envois = 0
    private(set) var demarrages = 0
    private(set) var arrets = 0
    private var filtre = FiltreClics()
    /// ⌘ et ⇧ tenus aux appuis gauches simulés.
    var modificateurs: ModificateursClic = []
    /// ⌥ dans les drapeaux des appuis gauches et des glissements simulés.
    var option = false

    var dernierAppui: AppuiVu? {
        filtre.dernierAppui
    }

    func definirZones(_ zones: ZonesClic) {
        envois += 1
        self.zones = zones
        filtre.zones = zones
    }

    func demarrer() {
        demarrages += 1
    }

    func arreter() {
        arrets += 1
    }

    /// Événement de la souris (coordonnées du haut) : vrai s'il est avalé ; un appui avalé est rendu
    /// aux barres, comme le fait l'interception réelle. Sans `fenetre`, la souris est sur une barre.
    func simuler(_ evenement: EvenementClic, en point: CGPoint, fenetre: Int? = nil) -> Bool {
        guard active else { return false }
        let numero = fenetre ?? zones.fenetres.first ?? 0
        let avale = filtre.avaler(evenement, en: point, fenetre: numero) { _ in .autre("Dock, couche 20") }
        guard avale else { return passer(evenement, en: point) }
        if case let .appui(bouton) = evenement {
            clic?(ClicIntercepte(
                bouton: bouton,
                point: point,
                modificateurs: bouton == .gauche ? modificateurs : [],
                option: bouton == .gauche && option
            ))
        } else if evenement != .relache(.droit) {
            let glisse = evenement == .glisse
            clic?(ClicIntercepte(
                bouton: .gauche,
                point: point,
                phase: glisse ? .glisse : .relache,
                option: glisse && option
            ))
        }
        return true
    }
}

/// Port d'interception sans macOS : coupé ou non à la demande.
final class PortFactice: PortInterception, @unchecked Sendable {
    private let verrou = NSLock()
    private var _actif = true
    private var _activations = 0
    private var _fermetures = 0

    var actif: Bool {
        get { verrou.withLock { _actif } }
        set { verrou.withLock { _actif = newValue } }
    }

    var activations: Int {
        verrou.withLock { _activations }
    }

    var fermetures: Int {
        verrou.withLock { _fermetures }
    }

    /// Invalidé par macOS : `activer` ne le rallume plus.
    var invalide = false

    func activer() {
        verrou.withLock {
            _activations += 1
            _actif = !invalide
        }
    }

    func fermer() {
        verrou.withLock {
            _fermetures += 1
            _actif = false
        }
    }
}
