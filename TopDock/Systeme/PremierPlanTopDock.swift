import AppKit

/// Amène une fenêtre de Top Dock (Réglages, Autorisations) devant, sur le bureau affiché, avec Top Dock au
/// premier plan.
///
/// Depuis macOS 14, l'activation est coopérative : `NSApp.activate()` venant d'une app qui n'est pas au
/// premier plan est ignoré, et Top Dock ne l'est jamais (l'interception des clics garde le focus à l'app de
/// devant). La fenêtre restait alors derrière celles de l'app active, ou semblait ne pas s'ouvrir. Constaté
/// avec une app `LSUIElement` d'essai : après `NSApp.activate()`, `NSApp.isActive` reste faux ;
/// après `kAXFrontmostAttribute` posé sur notre propre app hors du fil principal, il est vrai.
///
/// Chaque étape est notée au journal d'activité (`noter`) : affichage, activation demandée, activation
/// reçue ou délai dépassé, fenêtre clé.
@MainActor
enum PremierPlanTopDock {
    typealias Noter = @Sendable (String) -> Void
    /// Relu sur le fil principal : faux, une demande plus récente l'emporte.
    typealias Valide = @MainActor @Sendable () -> Bool
    /// Activation de secours de Top Dock par l'accessibilité, puis la fenêtre `numero` rendue clé.
    typealias Secours = @Sendable (
        _ pid: pid_t,
        _ numero: Int,
        _ noter: @escaping Noter,
        _ valide: @escaping Valide
    ) -> Void

    /// Après le suivi d'un menu (un élément de menu appelle pendant que le menu est encore ouvert, et
    /// l'activation y est perdue) : au prochain tour de la boucle principale.
    static func amener(
        _ fenetre: NSWindow,
        noter: @escaping Noter = { _ in },
        secours: @escaping Secours = activerParAccessibilite
    ) {
        DispatchQueue.main.async {
            montrer(fenetre, noter: noter, secours: secours)
        }
    }

    /// Laissé à macOS pour honorer `NSApp.activate()` avant le repli par l'accessibilité.
    static let attenteAvantSecours: TimeInterval = 0.15

    /// Sur le bureau affiché (sans en changer), rouverte si réduite, devant tout de suite. Top Dock pas
    /// encore actif : macOS honore souvent `NSApp.activate()` après un vrai clic (au premier plan en 4 ms,
    /// constaté) ; le repli par l'accessibilité ne part que s'il ne l'a pas fait au bout de
    /// `attenteAvantSecours`. Parti pendant cette activation, il la bloquait 1 s (fenêtre devant et clé
    /// seulement après : le décalage ressenti au clic sur le logo des Réglages). `valide` est relu avant
    /// le repli : une demande plus récente l'emporte.
    static func montrer(
        _ fenetre: NSWindow,
        actif: () -> Bool = { NSApp.isActive },
        centre: NotificationCenter = .default,
        noter: @escaping Noter = { _ in },
        valide: @escaping () -> Bool = { true },
        secours: @escaping Secours = activerParAccessibilite
    ) {
        // AppKit refuse ce drapeau (exception) sur une fenêtre déjà présente sur tous les bureaux.
        if !fenetre.collectionBehavior.contains(.canJoinAllSpaces) {
            fenetre.collectionBehavior.insert(.moveToActiveSpace)
        }
        if fenetre.isMiniaturized {
            fenetre.deminiaturize(nil)
        }
        NSApp.activate()
        fenetre.makeKeyAndOrderFront(nil)
        fenetre.orderFrontRegardless()
        let estActif = actif()
        noter("fenêtre \(fenetre.windowNumber) devant (Top Dock actif : \(estActif ? "oui" : "non"))")
        guard !estActif else { return }
        let numero = fenetre.windowNumber
        AttenteActivation.attendre(delaiMaximal: attenteAvantSecours, centre: centre) { active in
            guard valide() else {
                noter("fenêtre \(numero) : abandonnée (autre demande)")
                return
            }
            guard !active else {
                noter("Top Dock actif (activation de macOS)")
                rendreCle(numero, noter: noter)
                return
            }
            noter("activation demandée par l'accessibilité")
            secours(ProcessInfo.processInfo.processIdentifier, numero, noter) { @MainActor in valide() }
        }
    }

    /// Attente de l'activation après le repli : au-delà, la fenêtre est remise devant quand même.
    static let attenteMaximale: TimeInterval = 1

    /// `kAXFrontmostAttribute` sur Top Dock lui-même, hors du fil principal (c'est lui qui y répond),
    /// puis, une fois l'app vraiment active, la fenêtre rendue clé : le clavier va dans ses champs.
    /// Constaté : juste après le repli, l'app n'est pas toujours déjà active (la fenêtre ne
    /// peut pas encore devenir clé) ; elle l'est 0,3 s après. `valide` est relu avant : une fenêtre mise
    /// devant entre-temps ne repasse pas derrière celle-ci.
    nonisolated static func activerParAccessibilite(
        _ pid: pid_t,
        numero: Int,
        noter: @escaping Noter,
        valide: @escaping Valide
    ) {
        DispatchQueue.global(qos: .userInitiated).async {
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.5)
            let resultat = AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
            noter("accessibilité : premier plan demandé (code \(resultat.rawValue))")
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if NSApp.isActive {
                        noter("Top Dock actif")
                        if valide() {
                            rendreCle(numero, noter: noter)
                        }
                    } else {
                        AttenteActivation.attendre(delaiMaximal: attenteMaximale) { active in
                            noter(active ? "Top Dock actif (didBecomeActive)" : "activation : délai dépassé")
                            if valide() {
                                rendreCle(numero, noter: noter)
                            }
                        }
                    }
                }
            }
        }
    }

    /// La fenêtre `numero` devant et clé ; sans répondeur choisi, son premier champ.
    static func rendreCle(_ numero: Int, noter: Noter = { _ in }) {
        guard let fenetre = NSApp.windows.first(where: { $0.windowNumber == numero }) else { return }
        fenetre.makeKeyAndOrderFront(nil)
        if fenetre.firstResponder === fenetre, let premier = fenetre.initialFirstResponder {
            fenetre.makeFirstResponder(premier)
        }
        noter("fenêtre \(numero) clé : \(fenetre.isKeyWindow ? "oui" : "non")")
    }
}

/// Une seule attente de `didBecomeActiveNotification`, bornée par un seul délai (aucune minuterie qui
/// tourne) : `puis` est appelé une fois, à l'activation (vrai) ou au bout du délai (faux), et
/// l'observateur retiré.
@MainActor
final class AttenteActivation {
    private var observateur: NSObjectProtocol?
    private let centre: NotificationCenter
    private var puis: ((Bool) -> Void)?

    private init(centre: NotificationCenter, puis: @escaping (Bool) -> Void) {
        self.centre = centre
        self.puis = puis
    }

    /// L'attente se garde elle-même (observateur et délai) jusqu'à sa fin.
    static func attendre(
        delaiMaximal: TimeInterval,
        centre: NotificationCenter = .default,
        puis: @escaping (Bool) -> Void
    ) {
        let attente = AttenteActivation(centre: centre, puis: puis)
        attente.observateur = centre.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated { attente.finir(active: true) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delaiMaximal) {
            MainActor.assumeIsolated { attente.finir(active: false) }
        }
    }

    private func finir(active: Bool) {
        guard let puis else { return }
        self.puis = nil
        if let observateur {
            centre.removeObserver(observateur)
            self.observateur = nil
        }
        puis(active)
    }
}
