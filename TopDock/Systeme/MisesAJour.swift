import Foundation
import Sparkle

/// Mises à jour de Top Dock : Sparkle derrière ce protocole (doublure `MisesAJourFactices` dans les
/// tests). Sans adaptateur (`nil`), ni menu « Rechercher les mises à jour… » ni réglage.
@MainActor
protocol GestionMisesAJour: AnyObject {
    /// Vérification automatique en arrière-plan (une fois par jour). Sparkle garde ce choix dans les
    /// préférences de l'app (`SUEnableAutomaticChecks`), hors des `Reglages` de Top Dock.
    var verificationAutomatique: Bool { get set }
    /// Version trouvée par une vérification automatique et pas encore vue : le menu de l'icône le dit
    /// (rappel discret, sans fenêtre qui prend le focus à une app de barre de menus).
    var miseAJourEnAttente: String? { get }
    /// Recherche demandée par l'utilisateur : Sparkle affiche sa propre fenêtre (la mise à jour en
    /// attente s'il y en a une), même s'il n'y a rien.
    func rechercher()
}

/// Rappels discrets de Sparkle (« gentle reminders »), sans type de Sparkle : testés directement.
///
/// Une vérification automatique qui trouve une version alors que Top Dock n'a pas le focus (le cas
/// courant : app de barre de menus) n'ouvre pas de fenêtre ; la version attend dans le menu de l'icône
/// jusqu'à ce que l'utilisateur la regarde, ou que la session de mise à jour se termine.
@MainActor
final class RappelsMisesAJour {
    private(set) var enAttente: String?

    /// Sparkle demande s'il doit afficher lui-même une mise à jour trouvée en arrière-plan : seulement si
    /// l'app a déjà le focus ; sinon, rappel discret.
    func sparkleAffiche(auPremierPlan: Bool) -> Bool {
        auPremierPlan
    }

    /// Sparkle va montrer une mise à jour (`parSparkle`) ou nous laisse le rappel.
    func annoncee(_ version: String, parSparkle: Bool) {
        enAttente = parSparkle ? nil : version
    }

    /// L'utilisateur a vu la mise à jour, ou la session de mise à jour est finie.
    func oubliee() {
        enAttente = nil
    }
}

/// Mises à jour par Sparkle 2. N'existe que si l'Info.plist donne `SUFeedURL` et `SUPublicEDKey`
/// non vides (`Config/Sparkle.xcconfig`, renseignés par le workflow de publication) : avant la
/// première publication, rien n'est créé, aucune requête réseau n'est faite.
@MainActor
final class MisesAJourSparkle: GestionMisesAJour {
    private let rappels = RappelsMisesAJour()
    private let delegue: DelegueSparkle
    private let controleur: SPUStandardUpdaterController

    init?(bundle: Bundle = .main) {
        guard Self.configure(bundle) else { return nil }
        delegue = DelegueSparkle(rappels: rappels)
        controleur = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: delegue
        )
    }

    var verificationAutomatique: Bool {
        get { controleur.updater.automaticallyChecksForUpdates }
        set { controleur.updater.automaticallyChecksForUpdates = newValue }
    }

    var miseAJourEnAttente: String? {
        rappels.enAttente
    }

    func rechercher() {
        controleur.checkForUpdates(nil)
    }

    /// Vrai si l'Info.plist donne `SUFeedURL` et `SUPublicEDKey` non vides. Ils restent vides tant que
    /// la publication n'est pas configurée (voir `Config/Sparkle.xcconfig`).
    nonisolated static func configure(_ bundle: Bundle) -> Bool {
        ["SUFeedURL", "SUPublicEDKey"].allSatisfy { cle in
            (bundle.object(forInfoDictionaryKey: cle) as? String).map { !$0.isEmpty } ?? false
        }
    }
}

/// Délégué de l'interface standard de Sparkle : branche ses rappels discrets sur `RappelsMisesAJour`.
/// Sparkle l'appelle sur le fil principal.
@MainActor
private final class DelegueSparkle: NSObject, @preconcurrency SPUStandardUserDriverDelegate {
    private let rappels: RappelsMisesAJour

    init(rappels: RappelsMisesAJour) {
        self.rappels = rappels
    }

    var supportsGentleScheduledUpdateReminders: Bool {
        true
    }

    func standardUserDriverShouldHandleShowingScheduledUpdate(
        _: SUAppcastItem,
        andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        rappels.sparkleAffiche(auPremierPlan: immediateFocus)
    }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool,
        forUpdate update: SUAppcastItem,
        state _: SPUUserUpdateState
    ) {
        rappels.annoncee(update.displayVersionString, parSparkle: handleShowingUpdate)
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate _: SUAppcastItem) {
        rappels.oubliee()
    }

    func standardUserDriverWillFinishUpdateSession() {
        rappels.oubliee()
    }
}
