import ServiceManagement

/// État réel du lancement à l'ouverture de session, tel que macOS le voit.
enum EtatLancement: Equatable, Sendable {
    /// Top Dock s'ouvre avec la session.
    case actif
    /// Inscrit, mais l'utilisateur doit l'autoriser dans Réglages Système > Général > Ouverture, ou l'y
    /// a désactivé (`.requiresApproval`).
    case aApprouver
    /// Non inscrit ou introuvable (`.notRegistered`, `.notFound`).
    case inactif
}

/// Lancement de Top Dock à l'ouverture de session.
@MainActor
protocol LancementAuDemarrage {
    var etat: EtatLancement { get }
    func activer(_ actif: Bool) throws
    /// Ouvre le volet « Ouverture » des Réglages Système.
    func ouvrirReglagesSysteme()
}

/// Ce que Top Dock demande à `SMAppService`, derrière un protocole pour les tests.
@MainActor
protocol ServiceOuverture {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: ServiceOuverture {}

/// Lancement à l'ouverture de session par `SMAppService`. Chaque `register()` peut faire afficher par
/// macOS la notification « Élément d'ouverture ajouté » (Centre de notifications plein écran, couche
/// 21) : il n'est demandé que si macOS ne connaît pas encore Top Dock (`.notRegistered`, `.notFound`),
/// jamais quand il est déjà actif ou en attente de l'accord de l'utilisateur. Rien n'est demandé au
/// lancement de l'app : seulement quand l'utilisateur change l'interrupteur des Préférences ; un
/// lancement désactivé dans Réglages Système (`.requiresApproval`) le reste, même alors.
struct LancementSMAppService: LancementAuDemarrage {
    private let service: ServiceOuverture

    init(service: ServiceOuverture = SMAppService.mainApp) {
        self.service = service
    }

    var etat: EtatLancement {
        Self.etat(service.status)
    }

    static func etat(_ statut: SMAppService.Status) -> EtatLancement {
        switch statut {
        case .enabled: .actif
        case .requiresApproval: .aApprouver
        case .notFound, .notRegistered: .inactif
        @unknown default: .inactif
        }
    }

    func activer(_ actif: Bool) throws {
        let etat = etat
        if actif {
            // Déjà inscrit (actif ou à approuver) : une nouvelle inscription ne ferait que redemander.
            guard etat == .inactif else { return }
            try service.register()
        } else {
            guard etat != .inactif else { return }
            try service.unregister()
        }
    }

    func ouvrirReglagesSysteme() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
