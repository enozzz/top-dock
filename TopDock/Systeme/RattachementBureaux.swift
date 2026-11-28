import AppKit

/// Rattache une fenêtre de barre à tous les bureaux de son écran.
///
/// Le serveur de fenêtres peut ne laisser une fenêtre « sur tous les bureaux » que sur un seul
/// bureau (fenêtre créée ou déplacée pendant que les bureaux d'un écran se reconstruisent, au réveil
/// ou au branchement d'un écran) : sur les autres bureaux, la barre n'est alors jamais affichée.
/// `SourceEspaces.bureaux(deLaFenetre:)` le voit ; cet adaptateur répare.
@MainActor
protocol RattachementBureaux {
    /// Réapplique le comportement « sur tous les bureaux » de la fenêtre.
    func rattacher(_ fenetre: NSWindow)
}

/// Retire puis remet `.canJoinAllSpaces` : AppKit renvoie alors le comportement au serveur de fenêtres,
/// qui rattache la fenêtre à tous les bureaux de l'écran où elle est.
struct RattachementAppKit: RattachementBureaux {
    func rattacher(_ fenetre: NSWindow) {
        let comportement = fenetre.collectionBehavior
        fenetre.collectionBehavior = comportement.subtracting(.canJoinAllSpaces)
        fenetre.collectionBehavior = comportement.union(.canJoinAllSpaces)
    }
}
