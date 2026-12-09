import AppKit

// MARK: - Disposition retenue sous la souris

/// Tant que la souris est sur une barre ou sur les aperçus, ce qui change de fond (fenêtres, bureaux,
/// focus, suite d'un clic) ne réarrange rien : la barre reste prévisible sous la main, et la dernière
/// disposition vient d'un coup, avec l'animation habituelle, quand la souris en sort.
extension BarresController {
    /// Souris sur une barre ou sur les aperçus sans survol (après un clic, en « clic seulement ») : rien
    /// ne se réarrange sous elle, la dernière disposition vient d'un coup quand elle en sort (`sortir`,
    /// le filet tant qu'il tourne, sinon le prochain changement de fond : aucune minuterie de plus). Menu
    /// ouvert non plus, la souris sur le menu : la barre reste telle qu'on l'a quittée jusqu'à sa fermeture.
    func retenirSousLaSouris(force: Bool) -> Bool {
        guard survol == nil, menuOuvert || sourisSurBarreOuApercus() else { return false }
        dispositionDifferee = true
        forceDifferee = forceDifferee || force
        return true
    }

    /// La souris a quitté les barres et les aperçus : la disposition retenue sous elle est appliquée.
    func appliquerDispositionDifferee() {
        guard dispositionDifferee, survol == nil, !menuOuvert, !sourisSurBarreOuApercus() else { return }
        noter(.survol, "souris sortie des barres et des aperçus : disposition reprise")
        rafraichir()
    }
}
