import AppKit

// MARK: - Fenêtres fermées sous la souris

/// Souris sur la barre ou sur les miniatures : le panneau ne se réarrange pas (ni ordre, ni fenêtre
/// arrivée). Seule une fenêtre qui n'existe plus change : sa miniature reste à sa place, estompée et
/// inactive, plutôt que de faire glisser les autres. La prochaine ouverture repart de l'état du moment.
extension Apercus {
    /// Opacité d'une miniature dont la fenêtre n'existe plus.
    static let opaciteDisparue: Float = 0.35

    /// Estompe les miniatures des fenêtres absentes des pastilles et de `ouvertes` (l'index : une fenêtre
    /// secondaire n'est pas un logo, et son hôte a pu changer) ; tout le panneau se ferme s'il n'en reste
    /// aucune. Les fenêtres d'ailleurs (portée des aperçus) ne sont pas jugées.
    func estomperDisparues(_ contenus: [ContenuPastille], ouvertes: Set<CGWindowID> = []) {
        let presentes = Set(contenus.flatMap { $0.toutesLesFenetres.map(\.id) }).union(ouvertes)
        let absentes = Set(elements.map(\.fenetre).filter { !$0.estBureauVide }.map(\.id).filter {
            ailleurs[$0] == nil && !presentes.contains($0)
        })
        guard absentes != disparues else { return }
        guard absentes.count < elements.count else {
            fermerEtSortir()
            return
        }
        disparues = absentes
        if let montree = reel.fenetre, absentes.contains(montree) {
            cacherReel()
        }
        if let retenue, absentes.contains(retenue.fenetre) {
            oublierSansClic()
        }
        panel.vue.estomper(Set(elements.indices.filter { absentes.contains(elements[$0].fenetre.id) }))
    }

    /// La miniature `rang` montre une fenêtre qui n'existe plus : ni clic, ni taille réelle.
    func disparue(_ rang: Int) -> Bool {
        elements.indices.contains(rang) && disparues.contains(elements[rang].fenetre.id)
    }
}

extension ApercusVue {
    /// Estompe les miniatures `rangs` (fenêtres fermées), avec l'animation habituelle.
    func estomper(_ rangs: Set<Int>) {
        changerCalques(anime: true) {
            for (index, miniature) in calquesMiniatures.enumerated() {
                miniature.cadre.opacity = rangs.contains(index) ? Apercus.opaciteDisparue : 1
            }
        }
        // Une fenêtre fermée n'est plus un bouton pour VoiceOver : son appui ne ferait rien.
        for (index, bouton) in boutons.enumerated() {
            bouton.setAccessibilityElement(!rangs.contains(index))
        }
        poster(self, .layoutChanged)
    }

    /// Miniatures estompées (tests).
    var miniaturesEstompees: [Int] {
        calquesMiniatures.indices.filter { calquesMiniatures[$0].cadre.opacity < 1 }
    }
}
