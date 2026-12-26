import AppKit

/// Ce dont les aperçus ont besoin.
@MainActor
struct DependancesApercus {
    let captures: CapturesFenetres
    let fenetres: FenetresSysteme
    let actions: ActionsFenetres
    let apparence: ServiceApparence
    let ecrans: EcransSysteme
    let ressorts: Ressorts
    /// Le bureau d'un écran est affiché (ou demandé par le survol en cours) : lu à chaque capture.
    var bureauAffiche: @MainActor (_ ecran: String, _ bureau: UInt64) -> Bool = { _, _ in true }
    /// Cadre visible d'un écran (sans le Dock), en coordonnées d'AppKit.
    var cadreVisible: @MainActor (Ecran) -> CGRect = { ecran in
        NSScreen.screens.first { $0.frame == ecran.cadre }?.visibleFrame ?? ecran.cadre
    }

    /// Hauteur réservée par la barre de menus en haut d'un écran ; `nil` : celle de son cadre visible du moment.
    var bandeBarreMenus: (@MainActor (Ecran) -> CGFloat)?

    /// Mouvements de la souris sur tout l'écran, et souris posée à un point (coordonnées du haut).
    var mouvementsSouris: SourisMouvements = SourisSysteme()
    var remettreSouris: @MainActor (CGPoint) -> Void = SourisSysteme.remettre
    /// Mur au bord des languettes, dans le flux des événements de la souris ; sans lui (ou si macOS refuse son tap),
    /// la souris qui le franchit est ramenée après coup (`buterSouris`).
    var murSouris: PoseurMurSouris?
    /// Attente d'un délai (remplacée dans les tests) ; lève une erreur si la tâche est annulée.
    var attendre: @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    var maintenant: @MainActor () -> Date = Date.init
    /// Coups de molette involontaires d'un clic du milieu, sur la barre comme sur les aperçus.
    var molette = MoletteApresClic()
    /// Image du fond d'un bureau (écran, bureau), lue hors du fil principal ; `nil` si elle ne se lit pas.
    var urlFond: @Sendable (String, UInt64) -> URL? = { FondsBureaux.url(ecran: $0, bureau: $1) }
    /// Image du fond du bureau affiché de cet écran, lue par `NSWorkspace` (repli).
    var urlFondEcran: @MainActor (Ecran) -> URL? = { ecran in
        NSScreen.screens.first { $0.frame == ecran.cadre }.flatMap { NSWorkspace.shared.desktopImageURL(for: $0) }
    }
}

/// Délais réglables des aperçus. Par défaut, ceux d'`Apercus`.
struct DelaisApercus: Equatable, Sendable {
    /// Délai d'ouverture quand la loupe est active.
    var loupe = Apercus.delaiLoupe
    /// Pause sur une miniature avant l'aperçu taille réelle.
    var tailleReelle = Apercus.pauseReelle
    /// Aperçu taille réelle montré : arrêt avant que la voisine le remplace.
    var voisine = Apercus.pauseVoisine
    /// Temps laissé pour aller du logo au panneau sans refermer.
    var grace = Apercus.grace
    /// Souris sur une languette : attente avant le premier aperçu qui entre, puis entre les suivants.
    var languette = Apercus.delaiLanguette
    var repetitionLanguette = Apercus.repetitionLanguette
    /// Panneau ouvert : attente avant de passer aux miniatures d'une autre app.
    var visee = Apercus.visee
}
