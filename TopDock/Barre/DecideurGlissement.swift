import Foundation

/// Décide quand basculer pendant le glissement d'une fenêtre sur les pastilles. Logique pure, testée
/// avec une horloge factice.
///
/// - La pastille sous la souris est mise en évidence tout de suite.
/// - La bascule part après `delai` sur la même pastille : un passage rapide ne bascule pas. Souris
///   collée au bord haut de l'écran, `delaiBordHaut` : Rectangle et la mosaïque de macOS réagissent à
///   un relâchement là, il faut avoir le temps de relâcher sans changer de bureau.
/// - Hors des pastilles (ou hors de la barre), rien n'est en évidence et rien ne part ; le bureau
///   atteint reste affiché (pas de retour au bureau de départ, comme au bord de l'écran sous macOS).
/// - Une pastille vers laquelle on vient de basculer ne relance rien tant qu'on y reste.
struct DecideurGlissement: Equatable {
    /// Pastille visée : son écran, son rang dans la barre et son bureau.
    struct Cible: Equatable {
        let ecran: String
        let index: Int
        let bureau: UInt64

        /// Même pastille, même si son rang a changé.
        func meme(_ autre: Cible?) -> Bool {
            autre?.ecran == ecran && autre?.bureau == bureau
        }
    }

    /// Ce que le contrôleur doit faire après une étape.
    struct Decision: Equatable {
        /// Bureau vers lequel basculer maintenant.
        var basculer: Cible?
        /// Heure à laquelle rappeler `echeance` (bascule en attente).
        var echeance: Date?

        static let rien = Decision()
    }

    /// Délai sur une pastille avant la bascule.
    var delai: TimeInterval = 0.25
    /// Délai quand la souris est collée au bord haut de l'écran.
    var delaiBordHaut: TimeInterval = 0.5
    /// Glissement d'une fenêtre en cours (vu sur une barre, pas encore relâché).
    private(set) var enCours = false
    /// Pastille en évidence.
    private(set) var surlignee: Cible?
    private var depuis: Date?
    /// Souris collée au bord haut à la dernière étape, et depuis quand (sans en être sortie).
    private var auBordHaut = false
    private var depuisBordHaut: Date?
    /// Dernière pastille vers laquelle on a basculé pendant ce glissement.
    private(set) var basculee: Cible?

    /// La souris glisse une fenêtre sur `cible` (`nil` : sur une barre hors des pastilles, ou sortie) ;
    /// `bordHaut` : collée au bord haut de l'écran. Le délai du bord haut part de l'arrivée au bord, pas
    /// de l'arrivée sur la pastille : on traverse la pastille pour gagner le bord (sinon,
    /// bascule après 0,35 s au bord, la traversée ayant entamé le délai).
    mutating func survoler(_ cible: Cible?, bordHaut: Bool = false, a date: Date) -> Decision {
        enCours = true
        if bordHaut, !auBordHaut {
            depuisBordHaut = date
        } else if !bordHaut {
            depuisBordHaut = nil
        }
        auBordHaut = bordHaut
        guard let cible else {
            surlignee = nil
            depuis = nil
            return .rien
        }
        if !cible.meme(surlignee) {
            depuis = date
        }
        // Le rang peut changer sans que la pastille change : on garde le plus récent.
        surlignee = cible
        return echeance(a: date)
    }

    /// Rappel à l'heure demandée (ou à chaque étape) : bascule si la souris est restée assez longtemps.
    mutating func echeance(a date: Date) -> Decision {
        guard let cible = surlignee, let depuis, !cible.meme(basculee) else { return .rien }
        // Au bord haut : depuis l'arrivée sur cette pastille ou au bord, la plus récente.
        let fin = auBordHaut
            ? max(depuis, depuisBordHaut ?? depuis).addingTimeInterval(delaiBordHaut)
            : depuis.addingTimeInterval(delai)
        guard date >= fin else { return Decision(echeance: fin) }
        basculee = cible
        return Decision(basculer: cible)
    }

    /// Relâchement (ou glissement perdu) : tout est oublié.
    mutating func terminer() {
        self = DecideurGlissement(delai: delai, delaiBordHaut: delaiBordHaut)
    }

    init(delai: TimeInterval = 0.25, delaiBordHaut: TimeInterval = 0.5) {
        self.delai = delai
        self.delaiBordHaut = delaiBordHaut
    }
}
