import CoreGraphics
import Foundation

/// Un service lit macOS ; MiseEnPage, IndexFenetres et Apparence publient un événement quand quelque
/// chose change (BasculeBureau envoie et vérifie, sans publier) ; seules les barres dessinent.
@MainActor
protocol Service: AnyObject {
    func demarrer()
    func arreter()
}

/// Changement de bureau.
@MainActor
protocol ServiceBascule: Service {
    /// Va au bureau `cible` de l'écran `ecran` (la souris doit être sur cet écran).
    func aller(vers cible: UInt64, ecran: String)
    /// Oublie la demande en cours sur cet écran : plus d'envoi différé ni de renvoi (une fenêtre
    /// glissée sur une pastille prend la main).
    func abandonner(ecran: String)
}

/// Fenêtres de chaque bureau.
@MainActor
protocol ServiceIndexFenetres: Service {
    /// Fenêtres de chaque bureau, la plus récemment utilisée d'abord.
    var fenetresParBureau: [UInt64: [Fenetre]] { get }
    /// Fenêtres réduites dans le Dock, par bureau d'où elles ont été réduites.
    var fenetresReduites: [UInt64: [Fenetre]] { get }
    /// Fenêtres secondaires rattachées au logo d'une fenêtre de leur app, par fenêtre de ce logo.
    var secondaires: [CGWindowID: [Fenetre]] { get }
    /// Genre de chaque fenêtre secondaire (rattachée ou avec son logo).
    var genresSecondaires: [CGWindowID: GenreFenetre] { get }
    func rafraichir()
}

extension ServiceIndexFenetres {
    var fenetresReduites: [UInt64: [Fenetre]] {
        [:]
    }

    var secondaires: [CGWindowID: [Fenetre]] {
        [:]
    }

    var genresSecondaires: [CGWindowID: GenreFenetre] {
        [:]
    }
}

/// Place disponible sur la barre de menus de chaque écran.
@MainActor
protocol ServiceMiseEnPage: Service {
    var parametres: ParametresMiseEnPage { get set }
    /// Écran dont la barre de menus a le focus (le dernier connu quand le clavier est sur un autre Mac).
    var ecranActif: String? { get }
    /// Clavier parti sur un autre Mac (Contrôle universel) : aucun écran de ce Mac n'a le focus.
    var clavierAilleurs: Bool { get }
    func place(pour ecran: Ecran) -> PlaceBarre
    /// App dont les menus sont affichés sur cet écran.
    func pidDesMenus(ecran: String) -> pid_t?
    /// Prend la place gagnée à droite en attente (avec un autre changement).
    func prendrePlaceEnAttente()
    /// Mesure les menus et les icônes ; vrai si une mesure a changé.
    @discardableResult func mesurerTout() -> Bool
    @discardableResult func mesurerMenus() -> Bool
    @discardableResult func mesurerIcones() -> Bool
    /// Prend, sans rien sonder, la largeur que couvrent à coup sûr les icônes (de l'icône de Top Dock au
    /// bord droit) : à la fin d'un survol, elles ont pu grandir sous la barre étendue, qui empêchait de
    /// les sonder. Vrai si la place a changé (l'appelant redispose les barres).
    @discardableResult func prendreBorneIcones() -> Bool
    /// Appelé quand une mesure a été écartée (Mission Control ou App Exposé affiché), avec les côtés
    /// demandés (menus, icônes) : relié par `DeclencheursMesures`, qui la refait bientôt.
    var mesureEcartee: ((_ menus: Bool, _ icones: Bool) -> Void)? { get set }
}

/// Couleurs, thème et préférences d'animation.
@MainActor
protocol ServiceApparence: Service {
    var couleurs: Couleurs { get }
    var animationsReduites: Bool { get }
}

/// Groupes de fenêtres (état propre à Top Dock, gardé dans les réglages).
@MainActor
protocol ServiceGroupes: AnyObject {
    var etat: EtatGroupes { get }
    /// Appelé après chaque changement (création, ajout, renommage, couleur, dissolution, fenêtres retirées).
    var changement: ((EvenementGroupes) -> Void)? { get set }
    @discardableResult func creer(_ fenetres: [Fenetre], nom: String?) -> GroupeFenetres?
    /// « Grouper » : un groupe contenu tout entier dans `fenetres` absorbe les autres, sinon un nouveau.
    @discardableResult func grouper(_ fenetres: [Fenetre]) -> Groupement?
    /// Ajoute des fenêtres à un groupe ; rend le nombre de fenêtres ajoutées.
    @discardableResult func ajouter(_ fenetres: [Fenetre], a id: UUID) -> Int
    @discardableResult func renommer(_ id: UUID, en nom: String) -> Bool
    /// Couleur du fond commun du groupe ; faux si le groupe n'existe plus ou l'a déjà.
    @discardableResult func colorer(_ id: UUID, en couleur: CouleurGroupe) -> Bool
    @discardableResult func dissoudre(_ id: UUID) -> GroupeFenetres?
    func retirer(_ fenetres: Set<CGWindowID>)
    /// Garde les fenêtres qui existent encore (même numéro, même processus, même bundle).
    func nettoyer(existe: (MembreGroupe) -> Bool)
    /// Une lecture de l'index : une fenêtre lue sur un autre bureau que son groupe (deux lectures de
    /// suite) en sort.
    func suivreBureaux(_ lecture: LectureBureauxGroupes)
    /// Fenêtre déposée sur ce bureau par le glisser natif sur une pastille, vu par la barre.
    func noterDepot(_ fenetre: CGWindowID, sur bureau: UInt64)
    /// Rien n'est compté pendant `duree` secondes (réveil, écrans en cours de reconstruction).
    func suspendreSuiviBureaux(pendant duree: Double)
}
