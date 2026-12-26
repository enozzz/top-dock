import AppKit
import ApplicationServices
import os
import SkyLightPrive

/// La fenêtre qui a le focus.
struct FenetreAvecFocus: Equatable, Sendable {
    let id: CGWindowID
    /// Cadre en coordonnées du haut.
    let cadre: CGRect
}

/// Actions sur les fenêtres et les apps (focus, fermeture, masquage…).
///
/// Mise au premier plan, fermeture, masquage et fin d'une app partent dans une file série hors du fil
/// principal (`FileActionsAX`) : une app lente ne fige jamais les barres. Elles sont faites dans l'ordre
/// des appels ; `terminerActions()` attend que celles déjà demandées soient faites.
///
/// Chaque mise au premier plan porte un jeton (`jetonPremierPlan`, lu à l'appel) : si le jeton a changé
/// quand son tour vient (`annulerPremiersPlansEnAttente`, après un clic ou une bascule vers un autre
/// bureau, des barres masquées, une nouvelle demande), elle est abandonnée avant d'activer son app.
@MainActor
protocol ActionsFenetres {
    /// Met une fenêtre et son app au premier plan, sauf si `jeton` n'est plus le jeton actuel à son tour.
    func mettreAuPremierPlan(_ fenetre: Fenetre, jeton: UInt64)
    /// Met toutes les fenêtres d'un groupe devant d'un coup (`fenetres` : de gauche à droite dans la
    /// barre) : la plus à gauche finit tout devant, avec le focus (`OrdreGroupes.etapesPremierPlan`).
    /// Abandonné, entre deux étapes, si `jeton` n'est plus le jeton actuel.
    func mettreGroupeAuPremierPlan(_ fenetres: [Fenetre], jeton: UInt64)
    /// Jeton actuel des mises au premier plan.
    var jetonPremierPlan: UInt64 { get }
    /// Compteur des fenêtres mises devant à la demande de Top Dock : `GardePremierPlan` s'efface devant
    /// elles. Le focus d'après une bascule vers une autre app n'en est pas : il suit l'ordre de macOS.
    var demandesPremierPlan: UInt64 { get }
    /// Les mises au premier plan déjà demandées et pas encore faites sont abandonnées.
    func annulerPremiersPlansEnAttente()
    /// Seul le repli d'activation d'une fenêtre de Top Dock déjà demandée est abandonné : un clic ou un
    /// premier plan de groupe en attente continue (`replis`).
    func annulerReplisTopDock()
    /// Dans la file : lit la fenêtre qui a le focus, puis met au premier plan celle que `choisir` donne
    /// (rien si `nil`), sauf si `jeton` n'est plus le jeton actuel.
    func focaliser(jeton: UInt64, _ choisir: @escaping @Sendable (FenetreAvecFocus?) -> Fenetre?)
    /// Dans la file, après les actions déjà demandées : la fenêtre qui a le focus.
    func lireFocus() async -> FenetreAvecFocus?
    /// Remet une app au premier plan (fin d'un rangement), dans la file, sauf si `jeton` n'est plus le
    /// jeton actuel à son tour (un clic sur un logo ou une nouvelle demande est passé entre-temps).
    func activerApp(_ pid: pid_t, jeton: UInt64)
    /// Ferme une fenêtre par son bouton de fermeture : rien n'est forcé.
    func fermer(_ fenetre: Fenetre)
    func masquerApp(_ pid: pid_t)
    /// Demande à l'app de quitter : une app avec un document non enregistré affiche sa propre demande.
    func quitterApp(_ pid: pid_t)
    /// Revient quand les actions déjà demandées (premier plan, fermeture, masquage, fin) sont faites.
    func terminerActions() async
    func ouvrirMissionControl()
    /// Icône d'une app, d'après son identifiant de bundle.
    func icone(_ bundle: String) -> NSImage?
    /// Nom de l'app d'un processus ; `nil` seulement si ce processus n'existe plus (app quittée).
    func nomApp(_ pid: pid_t) -> String?
    /// Nom d'une app d'après son identifiant de bundle, même éteinte (lu dans son paquet) ; `nil` si macOS ne
    /// la trouve pas.
    func nomPaquet(_ bundle: String) -> String?
    /// Rouvre une fenêtre réduite sans l'activer : macOS la remet sur son bureau sans changer de bureau.
    func rouvrirSurPlace(_ fenetre: Fenetre)
    /// Dans la file, après les actions déjà demandées : ramène la fenêtre dans la zone utile de `cible`, plus
    /// petite si elle n'y tient pas, déplacée juste assez pour y entrer (`CadreDansEcran`).
    func ramener(_ fenetre: Fenetre, vers cible: EcranCible) async -> AjustementFenetre
}

extension ActionsFenetres {
    func rouvrirSurPlace(_: Fenetre) {}

    /// Met une fenêtre au premier plan avec le jeton actuel.
    func mettreAuPremierPlan(_ fenetre: Fenetre) {
        mettreAuPremierPlan(fenetre, jeton: jetonPremierPlan)
    }

    func annulerReplisTopDock() {}

    var demandesPremierPlan: UInt64 {
        0
    }
}

/// Jeton des mises au premier plan, partagé par le fil principal et la file des actions.
final class JetonsPremierPlan: Sendable {
    private let compteur = OSAllocatedUnfairLock(initialState: UInt64(0))

    var actuel: UInt64 {
        compteur.withLock { $0 }
    }

    func changer() {
        compteur.withLock { $0 &+= 1 }
    }

    func valide(_ jeton: UInt64) -> Bool {
        actuel == jeton
    }
}

/// File série des actions d'accessibilité : hors du fil principal, dans l'ordre des demandes.
final class FileActionsAX: Sendable {
    private let file: DispatchQueue

    init(etiquette: String = "io.github.enozzz.topdock.actions") {
        file = DispatchQueue(label: etiquette, qos: .userInitiated)
    }

    func ajouter(_ travail: @escaping @Sendable () -> Void) {
        file.async(execute: travail)
    }

    /// Revient quand tout ce qui a été ajouté avant est fait.
    func attendre() async {
        await withCheckedContinuation { (suite: CheckedContinuation<Void, Never>) in
            file.async { suite.resume() }
        }
    }
}

struct ActionsSysteme: ActionsFenetres {
    var file = FileActionsAX()
    var jetons = JetonsPremierPlan()
    /// Compteur à part des replis d'activation : un passage de souris les annule sans toucher à `jetons`,
    /// partagé par les clics, les groupes et les opérations longues.
    var replis = JetonsPremierPlan()
    var demandes = JetonsPremierPlan()
    /// Journal d'activité : étapes du premier plan des fenêtres de Top Dock.
    var journal: JournalActivite?

    /// Une fenêtre de Top Dock (Réglages, Autorisations) : jamais d'accessibilité depuis la file sur notre
    /// propre processus (c'est notre fil principal qui y répondrait) ; AppKit, sur le fil principal.
    nonisolated static func estDeTopDock(_ fenetre: Fenetre) -> Bool {
        fenetre.pid == ProcessInfo.processInfo.processIdentifier
    }

    func mettreAuPremierPlan(_ fenetre: Fenetre, jeton: UInt64) {
        let jetons = jetons
        let valideRepli = validiteRepli(jeton: jeton)
        demandes.changer()
        guard !Self.estDeTopDock(fenetre) else {
            // AppKit la ramène tout de suite, sans attendre derrière les actions d'accessibilité en file
            // (constaté : environ 160 ms de plus avant qu'elle apparaisse, davantage si la
            // file est occupée) ; un clic suivant (jeton changé) l'abandonne.
            let id = fenetre.id
            let noter = noterPremierPlan
            noter("fenêtre de Top Dock \(id) : premier plan direct, sans la file")
            Self.surLeFilPrincipal {
                guard jetons.valide(jeton) else {
                    noter("fenêtre de Top Dock \(id) : abandonnée (autre clic)")
                    return
                }
                Self.ramenerFenetreDeTopDock(id, noter: noter, valide: valideRepli)
            }
            return
        }
        let noter = noterPremierPlan
        file.ajouter { OperationsAX.mettreAuPremierPlan(fenetre, noter: noter, valide: { jetons.valide(jeton) }) }
    }

    /// Sur le fil principal : tout de suite si on y est déjà, sinon au prochain tour.
    nonisolated static func surLeFilPrincipal(_ travail: @escaping @MainActor () -> Void) {
        guard !Thread.isMainThread else {
            MainActor.assumeIsolated { travail() }
            return
        }
        DispatchQueue.main.async {
            MainActor.assumeIsolated { travail() }
        }
    }

    /// Met devant une fenêtre de Top Dock, et Top Dock au premier plan (réduite : rouverte).
    @MainActor
    static func ramenerFenetreDeTopDock(
        _ id: CGWindowID,
        noter: @escaping PremierPlanTopDock.Noter = { _ in },
        valide: @escaping PremierPlanTopDock.Valide = { true }
    ) {
        guard let fenetre = fenetreDeTopDock(id, parmi: NSApp.windows) else {
            noter("fenêtre de Top Dock \(id) introuvable")
            return
        }
        PremierPlanTopDock.montrer(fenetre, noter: noter, valide: valide)
    }

    /// Note une étape du premier plan d'une fenêtre de Top Dock (rien sans journal).
    var noterPremierPlan: PremierPlanTopDock.Noter {
        let journal = journal
        return { texte in journal?.noter(.operation, texte) }
    }

    /// La fenêtre de Top Dock `id`. Une fenêtre jamais affichée ou déjà fermée a un numéro négatif : il
    /// est comparé tel quel, jamais converti en `CGWindowID` (non signé ; la conversion faisait planter
    /// Top Dock au clic sur le logo des Réglages).
    @MainActor
    static func fenetreDeTopDock(_ id: CGWindowID, parmi fenetres: [NSWindow]) -> NSWindow? {
        fenetres.first { $0.windowNumber > 0 && $0.windowNumber == Int(id) }
    }

    /// Les fenêtres de Top Dock du groupe sont ramenées par AppKit, après les autres.
    func mettreGroupeAuPremierPlan(_ fenetres: [Fenetre], jeton: UInt64) {
        let jetons = jetons
        let valideRepli = validiteRepli(jeton: jeton)
        let miennes = fenetres.filter(Self.estDeTopDock).map(\.id)
        let autres = fenetres.filter { !Self.estDeTopDock($0) }
        demandes.changer()
        file.ajouter {
            if !autres.isEmpty {
                OperationsAX.mettreGroupeAuPremierPlan(autres, valide: { jetons.valide(jeton) })
            }
            guard let premiere = miennes.first, jetons.valide(jeton) else { return }
            Self.surLeFilPrincipal { Self.ramenerFenetreDeTopDock(premiere, valide: valideRepli) }
        }
    }

    var jetonPremierPlan: UInt64 {
        jetons.actuel
    }

    var demandesPremierPlan: UInt64 {
        demandes.actuel
    }

    func annulerPremiersPlansEnAttente() {
        jetons.changer()
    }

    func annulerReplisTopDock() {
        replis.changer()
    }

    /// Vrai tant que ni le jeton `jeton` ni le compteur des replis, lu ici, n'ont changé.
    func validiteRepli(jeton: UInt64) -> @Sendable () -> Bool {
        let jetons = jetons
        let replis = replis
        let repli = replis.actuel
        return { jetons.valide(jeton) && replis.valide(repli) }
    }

    func focaliser(jeton: UInt64, _ choisir: @escaping @Sendable (FenetreAvecFocus?) -> Fenetre?) {
        let jetons = jetons
        let demandes = demandes
        let noter = noterPremierPlan
        let valideRepli = validiteRepli(jeton: jeton)
        file.ajouter {
            guard jetons.valide(jeton), let fenetre = choisir(OperationsAX.fenetreAvecFocus()) else { return }
            guard !Self.estDeTopDock(fenetre) else {
                demandes.changer()
                let id = fenetre.id
                Self.surLeFilPrincipal {
                    guard valideRepli() else { return }
                    Self.ramenerFenetreDeTopDock(id, noter: noter, valide: valideRepli)
                }
                return
            }
            OperationsAX.mettreAuPremierPlan(fenetre, noter: noter, valide: { jetons.valide(jeton) })
        }
    }

    func activerApp(_ pid: pid_t, jeton: UInt64) {
        let jetons = jetons
        file.ajouter {
            guard jetons.valide(jeton) else { return }
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, OperationsAX.delai)
            AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        }
    }

    func fermer(_ fenetre: Fenetre) {
        guard !Self.estDeTopDock(fenetre) else {
            let id = fenetre.id
            Self.surLeFilPrincipal { Self.fenetreDeTopDock(id, parmi: NSApp.windows)?.performClose(nil) }
            return
        }
        file.ajouter { OperationsAX.fermer(fenetre) }
    }

    func masquerApp(_ pid: pid_t) {
        file.ajouter { NSRunningApplication(processIdentifier: pid)?.hide() }
    }

    func quitterApp(_ pid: pid_t) {
        file.ajouter { NSRunningApplication(processIdentifier: pid)?.terminate() }
    }

    func terminerActions() async {
        await file.attendre()
    }

    func ouvrirMissionControl() {
        let url = URL(fileURLWithPath: "/System/Applications/Mission Control.app")
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    func icone(_ bundle: String) -> NSImage? {
        if bundle.hasPrefix(ClasseurFenetres.prefixeCoupDOeil) {
            return Self.iconeCoupDOeil
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return nil }
        return RenduLogo.pourCalque(NSWorkspace.shared.icon(forFile: url.path))
    }

    nonisolated static let nomCoupDOeil = String(
        localized: "Coup d'œil",
        comment: "Name of macOS Quick Look, as shown for its window"
    )

    /// Icône d'une fenêtre Coup d'œil qui a son propre logo (le processus n'a pas d'icône d'app) : un œil.
    static let iconeCoupDOeil: NSImage? = {
        let configuration = NSImage.SymbolConfiguration(pointSize: 44, weight: .regular)
            .applying(.init(paletteColors: [.white, .systemBlue]))
        return NSImage(systemSymbolName: "eye.circle.fill", accessibilityDescription: nomCoupDOeil)?
            .withSymbolConfiguration(configuration)
    }()

    /// Nom de l'app ; `nil` seulement si le processus n'existe plus. macOS ne donne pas toujours
    /// `localizedName` (constaté sur une app sans nom localisé : « Quitter com.exemple.app ») : le nom
    /// est alors lu dans son paquet.
    func nomApp(_ pid: pid_t) -> String? {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return nil }
        // Coup d'œil (qlmanage, QuickLookUIService) : son nom pour l'utilisateur, pas celui du processus.
        if app.bundleIdentifier?.hasPrefix(ClasseurFenetres.prefixeCoupDOeil) == true {
            return Self.nomCoupDOeil
        }
        // Juste après son lancement, macOS donne parfois l'identifiant du paquet pour nom : le nom du paquet
        // passe alors avant (« Quitter com.exemple.app » dans le menu d'un logo).
        let localise = app.localizedName.flatMap { $0 == app.bundleIdentifier ? nil : $0 }
        return localise ?? app.bundleURL.flatMap(Self.nomDuPaquet)
            ?? app.bundleURL?.deletingPathExtension().lastPathComponent
            ?? app.executableURL?.lastPathComponent ?? app.bundleIdentifier ?? "pid \(pid)"
    }

    func nomPaquet(_ bundle: String) -> String? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return nil }
        return Self.nomDuPaquet(url) ?? url.deletingPathExtension().lastPathComponent
    }

    static func nomDuPaquet(_ url: URL) -> String? {
        let paquet = Bundle(url: url)
        let infos = [paquet?.localizedInfoDictionary, paquet?.infoDictionary]
        return ["CFBundleDisplayName", "CFBundleName"].lazy
            .flatMap { cle in infos.lazy.compactMap { $0?[cle] as? String } }
            .first { !$0.isEmpty }
    }
}

/// Les actions elles-mêmes, faites dans la file `FileActionsAX` (jamais sur le fil principal).
enum OperationsAX {
    /// Délai maximal de chaque requête d'accessibilité d'une action, posé sur chaque élément. La borne
    /// vaut par requête : une mise au premier plan en fait trois (liste des fenêtres, lever, principale),
    /// une de plus avec le repli (app devant), soit environ 2 s au pire ; une fermeture trois (liste,
    /// bouton, appui), environ 1,5 s. Une app lente retarde seulement les actions suivantes, jamais les
    /// barres.
    static let delai: Float = 0.5
    /// Délai des lectures du focus (app au premier plan, puis sa fenêtre).
    static let delaiFocus: Float = 0.3

    /// Fenêtre qui a le focus (numéro et cadre en coordonnées du haut), lue par l'accessibilité seule.
    static func fenetreAvecFocus() -> FenetreAvecFocus? {
        // Pas de délai sur l'élément système : il vaudrait pour toute l'app ; la limite globale de 0,25 s
        // (`AccessibiliteAX.limiterLesDelais`) suffit.
        let systeme = AXUIElementCreateSystemWide()
        guard let app: AXUIElement = ElementsAX.attribut(systeme, kAXFocusedApplicationAttribute) else { return nil }
        AXUIElementSetMessagingTimeout(app, delaiFocus)
        guard let fenetre: AXUIElement = ElementsAX.attribut(app, kAXFocusedWindowAttribute) else { return nil }
        AXUIElementSetMessagingTimeout(fenetre, delaiFocus)
        guard let cadre = ElementsAX.cadre(fenetre), let numero = NumeroFenetreAX.lire(fenetre) else { return nil }
        return FenetreAvecFocus(id: numero, cadre: cadre)
    }

    /// `valide` est relu juste avant d'activer l'app : faux, la demande est abandonnée. Étapes dans
    /// `premierPlan` (`OperationsAX+PremierPlan.swift`).
    static func mettreAuPremierPlan(
        _ fenetre: Fenetre,
        noter: @escaping PremierPlanTopDock.Noter = { _ in },
        valide: @escaping () -> Bool
    ) {
        guard valide() else { return }
        let delai = OperationsAX.delai
        let element = ElementsAX.fenetre(fenetre.id, pid: fenetre.pid, delai: delai)
        if let element {
            AXUIElementSetMessagingTimeout(element, delai)
            // Réduite dans le Dock : rouverte (sur son bureau, le seul où macOS la rouvre).
            if ElementsAX.attribut(element, kAXMinimizedAttribute as String) == true {
                AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
        } else {
            noter("fenêtre \(fenetre.id) : sans élément d'accessibilité")
        }
        let etapes = EtapesPremierPlan(
            fenetreSeule: { pid, id in
                let activation = TopDockActiverFenetre(pid, id)
                if activation == .sansCle {
                    noter("fenêtre \(id) : premier plan, mais pas rendue clé (événement refusé)")
                }
                return activation != .refusee
            },
            fenetreDevantSeule: TopDockActiverFenetreDevant,
            lever: {
                guard let element else { return }
                AXUIElementPerformAction(element, kAXRaiseAction as CFString)
                AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
            },
            repli: { pid in
                noter("fenêtre \(fenetre.id) : premier plan par l'accessibilité (repli)")
                activerToutesSesFenetres(pid, valide: valide)
            },
            noter: noter
        )
        let masquee = NSRunningApplication(processIdentifier: fenetre.pid)?.isHidden == true
        premierPlan(fenetre, masquee: masquee, etapes: etapes, valide: valide)
    }

    /// Depuis macOS 14, l'activation est coopérative : `activate()` venant d'une app qui n'est pas au
    /// premier plan (Top Dock ne l'est jamais) peut être ignoré. L'accessibilité, elle, s'impose, mais
    /// ramène aussi les autres fenêtres de l'app (relevé sur macOS 27).
    private static func activerToutesSesFenetres(_ pid: pid_t, valide: () -> Bool) {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, delai)
        AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        // AXFrontmost a pu attendre une app lente : relu avant d'activer.
        guard valide() else { return }
        NSRunningApplication(processIdentifier: pid)?.activate()
    }

    /// Pause laissée au serveur de fenêtres après les activations d'un groupe, avant de lever ses
    /// fenêtres : une activation peut ramener devant la fenêtre principale de son app un peu après
    /// coup, et elle passerait alors devant les fenêtres levées.
    static let pauseApresActivation: TimeInterval = 0.03

    /// Un groupe d'un coup (`fenetres` : de gauche à droite) : les éléments des fenêtres sont lus
    /// d'abord, une requête par app ; une fenêtre sans élément (fermée en route) est retirée, et une app
    /// qui n'en a plus aucune n'est pas activée ; puis les étapes de `OrdreGroupes.etapesPremierPlan` sur
    /// celles qui restent : levées de droite à gauche, chacune son app au premier plan (une activation à
    /// chaque changement d'app, suivie d'une pause de 30 ms), le focus à la première de gauche. Pour 3
    /// fenêtres de 2 apps côte à côte : 2 lectures, 2 activations (2 requêtes chacune), 3 levées et 2 pour le
    /// focus. `valide` est relu avant chaque étape et juste avant `activate`.
    static func mettreGroupeAuPremierPlan(_ fenetres: [Fenetre], valide: () -> Bool) {
        let delai = OperationsAX.delai
        guard let elements = elements(fenetres, valide: valide) else { return }
        let existantes = fenetres.filter { elements[$0.id] != nil }
        for etape in OrdreGroupes.etapesPremierPlan(existantes) {
            guard valide() else { return }
            switch etape {
            case let .activer(pid, principale):
                rendrePrincipale(elements[principale])
                let app = AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(app, delai)
                AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
                // Le serveur de fenêtres range l'app activée avant la levée qui suit.
                Thread.sleep(forTimeInterval: pauseApresActivation)
            case let .lever(id, _):
                guard let fenetre = elements[id] else { continue }
                AXUIElementSetMessagingTimeout(fenetre, delai)
                AXUIElementPerformAction(fenetre, kAXRaiseAction as CFString)
            case let .focus(id, pid):
                rendrePrincipale(elements[id])
                // Et fenêtre clé de son app (sinon, la clé restait une autre fenêtre du groupe).
                if let fenetre = elements[id] {
                    AXUIElementSetAttributeValue(fenetre, kAXFocusedAttribute as CFString, kCFBooleanTrue)
                }
                // AXMain a pu attendre une app lente : relu avant d'activer.
                guard valide() else { return }
                // Activation coopérative depuis macOS 14 : l'accessibilité a déjà mis l'app devant ;
                // `activate` sans option ne ramène pas ses autres fenêtres.
                NSRunningApplication(processIdentifier: pid)?.activate()
            }
        }
    }

    /// La fenêtre devient la principale de son app (celle qu'une activation ramène devant).
    private static func rendrePrincipale(_ fenetre: AXUIElement?) {
        guard let fenetre else { return }
        AXUIElementSetMessagingTimeout(fenetre, delai)
        AXUIElementSetAttributeValue(fenetre, kAXMainAttribute as CFString, kCFBooleanTrue)
    }

    /// Éléments des fenêtres, lus une fois par app ; `nil` si `valide` devient faux en route.
    private static func elements(_ fenetres: [Fenetre], valide: () -> Bool) -> [CGWindowID: AXUIElement]? {
        var elements: [CGWindowID: AXUIElement] = [:]
        var lues: Set<pid_t> = []
        for fenetre in fenetres where lues.insert(fenetre.pid).inserted {
            guard valide() else { return nil }
            elements.merge(ElementsAX.fenetres(pid: fenetre.pid, delai: delai)) { premier, _ in premier }
        }
        return elements
    }

    static func fermer(_ fenetre: Fenetre) {
        let delai = OperationsAX.delai
        guard let element = ElementsAX.fenetre(fenetre.id, pid: fenetre.pid, delai: delai) else { return }
        AXUIElementSetMessagingTimeout(element, delai)
        guard let bouton: AXUIElement = ElementsAX.attribut(element, kAXCloseButtonAttribute) else { return }
        AXUIElementSetMessagingTimeout(bouton, delai)
        AXUIElementPerformAction(bouton, kAXPressAction as CFString)
    }
}
