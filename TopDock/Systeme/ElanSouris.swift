import Foundation

/// Vitesse horizontale de la souris : le chemin fait sur une courte fenêtre, divisé par la fenêtre entière. Un seul
/// mouvement, quelques mouvements reçus d'un coup après un retard, ou réunis en un seul par macOS quand il est occupé,
/// ne la font donc pas paraître plus vive qu'elle n'est. Pur.
struct ElanSouris: Sendable {
    /// Assez pour lisser une souris à 125 Hz, assez court pour suivre un geste qui commence.
    static let fenetre: TimeInterval = 0.03
    /// Sans mouvement depuis plus longtemps, la souris était au repos, et son mouvement commence à peine. En deçà,
    /// macOS
    /// a pu être occupé tout ce temps : le mouvement reçu ensuite réunit tous ceux faits depuis.
    static let repos: TimeInterval = 0.25

    /// Un mouvement, fait entre l'instant du précédent et le sien.
    private struct Mouvement {
        var debut: TimeInterval
        var fin: TimeInterval
        var dx: CGFloat
    }

    private var mouvements: [Mouvement] = []
    private var dernier: TimeInterval = -.infinity

    mutating func noter(dx: CGFloat, a instant: TimeInterval) {
        mouvements.removeAll { $0.fin <= instant - Self.fenetre }
        let debut = instant - dernier > Self.repos ? instant - Self.fenetre : min(dernier, instant)
        mouvements.append(Mouvement(debut: debut, fin: instant, dx: dx))
        dernier = instant
    }

    /// Pt/s, positive vers la droite ; 0 sans mouvement récent. D'un mouvement à cheval sur le début de la fenêtre,
    /// seule
    /// compte la part qui y tombe.
    func vitesse(a instant: TimeInterval) -> CGFloat {
        let ouverture = instant - Self.fenetre
        let parcours = mouvements.reduce(CGFloat(0)) { somme, mouvement in
            guard mouvement.fin > ouverture else { return somme }
            guard mouvement.debut < ouverture else { return somme + mouvement.dx }
            return somme + mouvement.dx * (mouvement.fin - ouverture) / (mouvement.fin - mouvement.debut)
        }
        return parcours / Self.fenetre
    }
}

/// Quand un événement de macOS a eu lieu, et non quand il est reçu : des mouvements retenus par macOS puis reçus d'un
/// coup gardent chacun leur instant. Pur.
enum InstantEvenement {
    /// Au-delà, l'horodatage n'est pas cru (événement imité sans le sien).
    static let retardMax: TimeInterval = 5

    /// En secondes depuis le démarrage, comme `maintenant`. macOS écrit l'horodatage en nanosecondes ou, selon le
    /// processeur, en tops de son horloge : celui des deux qui tombe juste avant `maintenant` est le bon.
    static func secondes(
        _ horodatage: UInt64,
        maintenant: TimeInterval,
        top: TimeInterval = dureeDuTop
    ) -> TimeInterval {
        [Double(horodatage) * 1e-9, Double(horodatage) * top]
            .first { $0 <= maintenant + 0.001 && $0 > maintenant - retardMax } ?? maintenant
    }

    /// Durée d'un top de l'horloge du processeur, en secondes.
    static let dureeDuTop: TimeInterval = {
        var base = mach_timebase_info_data_t()
        guard mach_timebase_info(&base) == KERN_SUCCESS, base.denom > 0 else { return 1e-9 }
        return Double(base.numer) / Double(base.denom) * 1e-9
    }()
}
