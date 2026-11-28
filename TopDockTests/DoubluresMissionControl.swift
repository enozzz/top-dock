import AppKit
@testable import TopDock

/// Élément d'accessibilité factice de Mission Control (lu et changé sous le verrou de `AccesMCFactice`).
final class NoeudMC: Equatable, @unchecked Sendable {
    /// Le même élément.
    static func == (gauche: NoeudMC, droite: NoeudMC) -> Bool {
        gauche === droite
    }

    let identifiant: String?
    let ecran: UInt32?
    let actions: [String]
    var enfants: [NoeudMC]
    /// Ses enfants ne peuvent pas être lus (processus qui a quitté, macOS sans réponse).
    var illisible = false

    init(_ identifiant: String?, ecran: UInt32? = nil, actions: [String] = [], enfants: [NoeudMC] = []) {
        self.identifiant = identifiant
        self.ecran = ecran
        self.actions = actions
        self.enfants = enfants
    }

    /// Bouton d'un bureau dans `mc.spaces.list`, comme relevé sur macOS 27.
    static func bureau() -> NoeudMC {
        NoeudMC(nil, actions: [kAXPressAction, ArbreMissionControlAX.actionRetrait])
    }

    /// `mc.display` relevé sous WindowManager : vignettes des fenêtres, puis `mc.spaces`
    /// (`mc.spaces.list`, puis `mc.spaces.add`).
    static func display(ecran: UInt32?, bureaux: Int) -> NoeudMC {
        let liste = NoeudMC("mc.spaces.list", enfants: (0 ..< bureaux).map { _ in bureau() })
        let ajout = NoeudMC("mc.spaces.add", actions: [kAXPressAction])
        let espaces = NoeudMC("mc.spaces", enfants: [liste, ajout])
        let fenetre = NoeudMC("com.apple.Terminal.space.1", actions: [kAXPressAction])
        return NoeudMC("mc.display", ecran: ecran, enfants: [fenetre, espaces])
    }

    /// Liste des bureaux de ce `mc.display`.
    var liste: NoeudMC? {
        enfants.first { $0.identifiant == "mc.spaces" }?.enfants.first { $0.identifiant == "mc.spaces.list" }
    }

    var ajout: NoeudMC? {
        enfants.first { $0.identifiant == "mc.spaces" }?.enfants.first { $0.identifiant == "mc.spaces.add" }
    }
}

/// Deux processus factices, WindowManager et le Dock, qui montrent chacun leur part de Mission Control
/// une fois ouvert : macOS 27 met les écrans sous WindowManager et laisse vide le groupe `mc` du Dock ;
/// avant, tout est dans le groupe `mc`. Les actions réussies changent les listes comme Mission Control.
final class AccesMCFactice: AccesArbreMC, @unchecked Sendable {
    private let verrou = NSLock()
    private var _applications: [ProcessusMC: NoeudMC] = [
        .windowManager: NoeudMC(nil),
        .dock: NoeudMC(nil),
    ]
    private var _ecransWindowManager: [NoeudMC] = []
    private var _autresWindowManager: [NoeudMC] = []
    private var _ecransDock: [NoeudMC] = []
    private var _ouvert = false
    private var _resolutions: [ProcessusMC: Int] = [:]
    private var _actions: [(NoeudMC, String)] = []
    private var _bascules = 0
    private var _muet = false
    private var _lecturesApresFermeture = 0
    private var _restantes = 0
    private var _identifiantsLus = 0

    init(windowManager: [NoeudMC] = [], dock: [NoeudMC] = []) {
        _ecransWindowManager = windowManager
        _ecransDock = dock
        appliquer()
    }

    private func avec<T>(_ action: () -> T) -> T {
        verrou.withLock(action)
    }

    /// Enfants de WindowManager hors de Mission Control (ouvert ou fermé).
    var autresWindowManager: [NoeudMC] {
        get { avec { _autresWindowManager } }
        set {
            avec {
                _autresWindowManager = newValue
                appliquer()
            }
        }
    }

    /// `mc.display` montrés par WindowManager une fois Mission Control ouvert.
    var ecransWindowManager: [NoeudMC] {
        get { avec { _ecransWindowManager } }
        set {
            avec {
                _ecransWindowManager = newValue
                appliquer()
            }
        }
    }

    var vraimentOuvert: Bool {
        avec { _ouvert }
    }

    /// WindowManager tourne mais ne répond plus (même cherché de nouveau).
    var windowManagerMuet: Bool {
        get { avec { _muet } }
        set { avec { _muet = newValue } }
    }

    /// Mission Control refermé, WindowManager montre encore ses `mc.display` pendant ce nombre de
    /// lectures de ses enfants (arbre qui disparaît en retard).
    var lecturesApresFermeture: Int {
        get { avec { _lecturesApresFermeture } }
        set { avec { _lecturesApresFermeture = newValue } }
    }

    /// Identifiants lus depuis le début (coût des lectures : une requête d'accessibilité chacun).
    var identifiantsLus: Int {
        avec { _identifiantsLus }
    }

    var bascules: Int {
        avec { _bascules }
    }

    func resolutions(_ processus: ProcessusMC) -> Int {
        avec { _resolutions[processus] ?? 0 }
    }

    /// Actions faites, dans l'ordre : élément et action.
    var actionsFaites: [(NoeudMC, String)] {
        avec { _actions }
    }

    /// Le processus est relancé : l'ancien élément ne répond plus, un nouveau le remplace.
    func relancer(_ processus: ProcessusMC) {
        avec {
            _applications[processus]?.illisible = true
            _applications[processus] = NoeudMC(nil)
            appliquer()
        }
    }

    /// Enfants des applications d'après l'état de Mission Control.
    private func appliquer() {
        _applications[.windowManager]?.enfants = _autresWindowManager + (_ouvert ? _ecransWindowManager : [])
        let groupe = NoeudMC("mc", enfants: _ecransDock)
        _applications[.dock]?.enfants = [NoeudMC(nil)] + (_ouvert ? [groupe] : [])
    }

    // MARK: - AccesArbreMC

    var ouvert: Bool {
        avec { _ouvert }
    }

    func basculer() {
        avec {
            _bascules += 1
            _ouvert.toggle()
            _restantes = _ouvert ? 0 : _lecturesApresFermeture
            appliquer()
        }
    }

    func application(_ processus: ProcessusMC) -> NoeudMC? {
        avec {
            _resolutions[processus, default: 0] += 1
            return _applications[processus]
        }
    }

    /// Appelé à chaque lecture d'enfants, hors du verrou (lecture lente imitée).
    var pendantEnfants: (@Sendable () -> Void)? {
        get { avec { _pendantEnfants } }
        set { avec { _pendantEnfants = newValue } }
    }

    private var _pendantEnfants: (@Sendable () -> Void)?

    func enfants(_ element: NoeudMC) -> [NoeudMC]? {
        avec { _pendantEnfants }?()
        return avec {
            guard element === _applications[.windowManager] else {
                return element.illisible ? nil : element.enfants
            }
            if _muet || element.illisible {
                return nil
            }
            if _restantes > 0 {
                _restantes -= 1
                return _autresWindowManager + _ecransWindowManager
            }
            return element.enfants
        }
    }

    func identifiant(_ element: NoeudMC) -> String? {
        avec {
            _identifiantsLus += 1
            return element.identifiant
        }
    }

    func ecran(_ element: NoeudMC) -> UInt32? {
        element.ecran
    }

    func actions(_ element: NoeudMC) -> [String] {
        element.actions
    }

    func agir(_ element: NoeudMC, _ action: String) -> AXError {
        avec {
            _actions.append((element, action))
            guard element.actions.contains(action) else { return .actionUnsupported }
            let ecrans = _ecransWindowManager + _ecransDock
            if action == kAXPressAction, let display = ecrans.first(where: { $0.ajout === element }) {
                display.liste?.enfants.append(NoeudMC.bureau())
            } else if action == ArbreMissionControlAX.actionRetrait,
                      let liste = ecrans.compactMap(\.liste).first(where: { $0.enfants.contains { $0 === element } })
            {
                liste.enfants.removeAll { $0 === element }
            }
            return .success
        }
    }
}
