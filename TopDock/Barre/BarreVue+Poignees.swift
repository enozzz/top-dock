import AppKit

/// Ce qui se tire sous la souris : un bord de la barre, ou le trait entre deux de ses parties.
enum PoigneeBarre: Equatable, Sendable {
    case bord(CoteBarre)
    case trait(TraitParties)
}

/// Endroits de resize de la barre affichée (`EndroitResize`), recalculés à chaque disposition appliquée : au repos
/// comme pendant un survol qui l'étend, chacun garde le rôle qu'il a au repos, et ce que le survol fait apparaître
/// en ajoute.
struct EndroitsVue {
    /// Ce que le contrôleur sait des parties de la barre au repos (`noterParties`).
    var regles = ReglesResize() {
        didSet {
            if regles != oldValue {
                calculer()
            }
        }
    }

    /// Disposition appliquée, ses parties et ses endroits.
    private var disposition: DispositionBarre?
    private(set) var parties: [PartiePlacee] = []
    private(set) var endroits: [EndroitResize] = []

    mutating func poser(_ disposition: DispositionBarre, contenus: [ContenuPastille]) {
        self.disposition = disposition
        parties = disposition.parties(contenus)
        calculer()
    }

    private mutating func calculer() {
        endroits = disposition?.endroits(parties, regles: regles) ?? []
    }
}

// MARK: - Poignées des endroits de resize

/// Sous la souris, un endroit de resize prend le curseur de redimensionnement : le bord de la barre comme celui
/// d'une fenêtre, le trait entre deux parties comme une colonne de tableur (`BarresController+Endroits`).
extension BarreVue {
    /// Souris à `point` : poignée de l'endroit tout proche, s'il y en a un. ⌥ tenu, aucune : ⌥ + clic garde son
    /// action sur la pastille d'à côté, rien ne se tire (`commencerTirage`).
    func suivrePoignee(_ point: NSPoint) {
        poignee = NSEvent.modifierFlags.contains(.option) ? nil : endroit(a: point)?.poignee
        // À chaque mouvement : l'app au premier plan peut avoir remis son propre curseur entre-temps.
        if poignee != nil {
            NSCursor.resizeLeftRight.set()
        }
    }

    /// Endroit de resize sous `point` (repère de la vue), s'il y en a un. Pendant un glissement, la fenêtre couvre
    /// l'ancienne et la nouvelle place : rien ne se tire. Pendant la loupe, elle s'élargit sur les côtés : les bords
    /// sont ceux de la barre (`bordsBarre`), dedans ; un bord coupé par le fondu n'est pas celui de la barre.
    func endroit(a point: NSPoint) -> EndroitResize? {
        guard point.y >= 0, point.y <= hauteurBarre, !enGlissement else { return nil }
        let bords = bordsBarre ?? 0 ... bounds.width
        let origine = rangee.frame.minX
        let dedans = TirageEndroit.dedans
        let dehors = TirageEndroit.dehors
        return resize.endroits.first { endroit in
            switch endroit.poignee {
            case .bord(.gauche):
                !bordsCoupes.gauche && point.x >= bords.lowerBound - dehors && point.x < bords.lowerBound + dedans
            case .bord(.droite):
                !bordsCoupes.droite && point.x >= bords.upperBound - dedans && point.x < bords.upperBound + dehors
            case .trait:
                abs(point.x - origine - endroit.x) < EndroitResize.zone
            }
        }
    }

    /// Tirage fini ou barre déplacée sous une souris immobile : aucune sortie de zone n'arrivera, la poignée et le
    /// curseur sont revus d'après la souris.
    func reverifierPoignee() {
        guard poignee != nil else { return }
        guard let fenetre = window else {
            poignee = nil
            return
        }
        let point = convert(fenetre.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        if bounds.contains(point) {
            suivrePoignee(point)
        } else {
            poignee = nil
        }
    }

    /// Curseur de redimensionnement sur un endroit de resize, flèche ailleurs.
    func afficherPoignee() {
        (poignee == nil ? NSCursor.arrow : NSCursor.resizeLeftRight).set()
    }
}
