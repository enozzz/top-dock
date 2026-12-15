import AppKit

// MARK: - Retour calé sur les logos affichés

extension IconesAligneesPanel {
    /// Les copies reviennent vers des logos que la loupe de la barre déplace encore (elle rejoint la souris
    /// image par image) : à chaque image du retour, puis de leur dissolution, chacune prend la place affichée de
    /// son logo, et le trajet en cours ne porte que l'écart qui reste. Elles se posent et se dissolvent
    /// exactement sur eux ; sans cela, le fondu montrait la copie et le logo décalés. Rien sans `logosAffiches`.
    func suivreLesLogos() {
        guard logosAffiches != nil else { return }
        // Le délai compte depuis ce retour, même si l'horloge d'un retour précédent tourne encore.
        tempsRetour = 0
        if horlogeRetour == nil {
            horlogeRetour = HorlogeSuivi(vue: vue) { [weak self] duree in self?.imageRetour(duree) }
        }
    }

    /// Le trajet et le fondu durent 0,6 s : passé ce délai, plus rien à suivre, même si leur fin n'est pas venue.
    static let dureeMaxRetour: CFTimeInterval = 1

    /// Une image du retour (`duree` depuis la précédente) : chaque copie sur son logo tel qu'il est affiché. Le
    /// retour fini, un nouvel alignement commencé ou le délai passé, l'horloge s'arrête.
    func imageRetour(_ duree: CFTimeInterval = 0) {
        tempsRetour += duree
        guard enRetour, tempsRetour <= Self.dureeMaxRetour, let repos = logosAffiches?() else {
            arreterRetour()
            return
        }
        couvrir(places(repos))
        changerCalques(anime: false) {
            for (id, calque) in icones {
                guard let arrivee = logoDe[id].flatMap({ repos[$0] }) else { continue }
                let place = local(arrivee.cadre)
                calque.bounds.size = place.size
                calque.position = CGPoint(x: place.midX, y: place.midY)
            }
        }
    }

    func arreterRetour() {
        horlogeRetour?.arreter()
        horlogeRetour = nil
        logosAffiches = nil
    }
}
