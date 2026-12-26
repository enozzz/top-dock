import AppKit

// MARK: - Fenêtres fermées sous la souris

/// Souris sur la barre ou sur les miniatures : le panneau ne se réarrange pas (ni ordre, ni fenêtre
/// arrivée). Seule une fenêtre qui n'existe plus change : sa miniature reste à sa place, estompée et
/// inactive, plutôt que de faire glisser les autres. La prochaine ouverture repart de l'état du moment, sauf celles
/// que la barre montre encore (`FermeturesEnAttente.parties`). Réglé pour fermer tout de suite (`fermeAussitot`), rien
/// ne reste estompé : la miniature s'efface, et les autres reprennent sa place.
extension Apercus {
    /// Estompe les miniatures des fenêtres absentes des pastilles et de `ouvertes` (l'index : une fenêtre
    /// secondaire n'est pas un logo, et son hôte a pu changer) ; tout le panneau se ferme s'il n'en reste
    /// aucune. Sans index, les fenêtres d'ailleurs (portée des aperçus) ne sont pas jugées, sauf celles déjà jugées
    /// fermées.
    func estomperDisparues(_ contenus: [ContenuPastille], ouvertes: Set<CGWindowID> = []) {
        let presentes = Set(contenus.flatMap { $0.toutesLesFenetres.map(\.id) }).union(ouvertes)
            .subtracting(fermetures.parties)
        let absentes = fenetresMontrees.filter {
            !presentes.contains($0) && (ailleurs[$0] == nil || !ouvertes.isEmpty || disparues.contains($0))
        }
        guard absentes != disparues else { return }
        guard absentes.count < elements.count else {
            fermerEtSortir()
            return
        }
        disparues = absentes
        montrerFermetures()
        if fermeAussitot {
            accueilAttendu = true
            reprendreAccueil()
        }
    }

    /// La miniature `rang` montre une fenêtre qui n'existe plus : ni clic, ni taille réelle.
    func disparue(_ rang: Int) -> Bool {
        elements.indices.contains(rang) && disparues.contains(elements[rang].fenetre.id)
    }
}
