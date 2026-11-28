import AppKit
import SwiftUI

/// Fenêtre « Réglages de Top Dock » : les réglages s'appliquent aussitôt. Recréée à chaque ouverture, pour partir
/// des réglages actuels et de l'état réel du lancement à l'ouverture de session.
@MainActor
final class PreferencesWindowController: NSWindowController, NSWindowDelegate {
    let modele: ModelePreferences
    /// 720 pt, élargie si la barre latérale l'est (titres plus longs dans une autre langue) : le formulaire
    /// garde au moins 480 pt.
    static var largeur: CGFloat {
        max(720, PreferencesVue.largeurBarreLaterale + 480)
    }

    static let hauteurParDefaut: CGFloat = 680
    static let hauteurMinimale: CGFloat = 320
    /// Nom sous lequel macOS garde la hauteur et la position de la fenêtre.
    static let nomSauvegarde = "Réglages de Top Dock"

    /// `nomSauvegarde` : `nil` pour ne pas garder le cadre (tests).
    init(modele: ModelePreferences, nomSauvegarde: String? = PreferencesWindowController.nomSauvegarde) {
        self.modele = modele
        // Barre latérale et formulaire qui défile : largeur fixe, hauteur réglable.
        let fenetre = FenetreSwiftUI.creer(
            PreferencesVue(modele: modele),
            titre: String(localized: "Préférences de Top Dock", comment: "Settings window title"),
            taille: .hauteurVariable(
                largeur: Self.largeur,
                hauteur: Self.hauteurParDefaut,
                minimum: Self.hauteurMinimale,
                nomSauvegarde: nomSauvegarde
            )
        )
        super.init(window: fenetre)
        fenetre.delegate = self
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) n'est pas pris en charge")
    }

    /// Retour depuis les Réglages Système : l'état du lancement et les autorisations ont pu changer.
    func windowDidBecomeKey(_: Notification) {
        modele.actualiser()
    }
}

/// Délégué d'une fenêtre qui prévient quand elle se ferme.
@MainActor
final class DelegueFermeture: NSObject, NSWindowDelegate {
    private let fermeture: () -> Void

    init(_ fermeture: @escaping () -> Void) {
        self.fermeture = fermeture
    }

    func windowWillClose(_: Notification) {
        fermeture()
    }
}
