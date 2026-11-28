import AppKit
import SwiftUI

/// Fenêtre AppKit dont le contenu SwiftUI a sa taille dès l'ouverture.
///
/// `NSWindow(contentViewController:)` prend la taille de la vue au moment de sa création, avant que
/// SwiftUI l'ait calculée : la fenêtre s'ouvre en 1 × 32 pt (barre de titre seule), centrée sur
/// cette taille. Un `Form` en style groupé défile et n'a pas de hauteur idéale : sa fenêtre restait
/// à 32 pt même après la mise en page. La taille est donc donnée ici avant `center()`.
@MainActor
enum FenetreSwiftUI {
    enum Taille {
        /// Contenu de hauteur naturelle (texte, boutons), à cette largeur : la fenêtre suit le contenu.
        case ajustee(largeur: CGFloat)
        /// Contenu qui défile (formulaire) : largeur fixe, hauteur réglable, par défaut réduite si
        /// l'écran est plus petit. `nomSauvegarde` : hauteur et position gardées d'une ouverture à
        /// l'autre (`nil` dans les tests, pour ne rien écrire dans les préférences de l'app).
        case hauteurVariable(largeur: CGFloat, hauteur: CGFloat, minimum: CGFloat, nomSauvegarde: String?)
    }

    /// Marge laissée en haut et en bas de l'écran quand la hauteur par défaut ne tient pas.
    static let margeEcran: CGFloat = 40

    static func creer(_ vue: some View, titre: String, taille: Taille, ecran: NSScreen? = NSScreen.main) -> NSWindow {
        let hebergeur = NSHostingController(rootView: vue)
        let fenetre = NSWindow(contentViewController: hebergeur)
        fenetre.title = titre
        fenetre.isReleasedWhenClosed = false
        switch taille {
        case let .ajustee(largeur):
            fenetre.styleMask = [.titled, .closable]
            // Calcul immédiat (sans attendre un tour de boucle). Les options par défaut de
            // `sizingOptions` font ensuite suivre le contenu (ligne « Relancer » qui apparaît).
            let ideale = hebergeur.sizeThatFits(in: NSSize(width: largeur, height: .greatestFiniteMagnitude))
            fenetre.setContentSize(NSSize(width: largeur, height: ideale.height.rounded(.up)))
            fenetre.center()
        case let .hauteurVariable(largeur, hauteur, minimum, nomSauvegarde):
            fenetre.styleMask = [.titled, .closable, .resizable]
            // La taille de la fenêtre est la nôtre, pas celle que SwiftUI déduirait du formulaire.
            hebergeur.sizingOptions = []
            fenetre.contentMinSize = NSSize(width: largeur, height: minimum)
            fenetre.contentMaxSize = NSSize(width: largeur, height: .greatestFiniteMagnitude)
            let hauteurInitiale = hauteurInitiale(hauteur, minimum: minimum, ecran: ecran, fenetre: fenetre)
            fenetre.setContentSize(NSSize(width: largeur, height: hauteurInitiale))
            fenetre.center()
            if let nomSauvegarde {
                // Reprend le cadre gardé s'il y en a un, puis garde la largeur fixe.
                fenetre.setFrameAutosaveName(nomSauvegarde)
                let contenu = fenetre.contentRect(forFrameRect: fenetre.frame)
                if contenu.width != largeur {
                    fenetre.setContentSize(NSSize(width: largeur, height: max(minimum, contenu.height)))
                }
            }
        }
        return fenetre
    }

    /// Hauteur par défaut, réduite à la hauteur visible de l'écran (moins la barre de titre et une
    /// marge), jamais sous le minimum.
    static func hauteurInitiale(_ hauteur: CGFloat, minimum: CGFloat, ecran: NSScreen?, fenetre: NSWindow) -> CGFloat {
        guard let visible = ecran?.visibleFrame else { return hauteur }
        let barreTitre = fenetre.frame.height - fenetre.contentLayoutRect.height
        let disponible = visible.height - max(0, barreTitre) - 2 * margeEcran
        return max(minimum, min(hauteur, disponible))
    }
}
