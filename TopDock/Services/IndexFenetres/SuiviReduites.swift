import CoreGraphics

/// Fenêtres réduites : macOS les retire de la liste de leur bureau, mais les y rattache encore
/// (`bureaux(deLaFenetre:)`). Une fenêtre d'app hors de l'écran, absente de toutes les listes et
/// rattachée à un seul bureau lu, est une candidate ; l'accessibilité dit si elle est réduite. Les
/// réponses sont gardées d'une lecture à l'autre : seules les nouvelles candidates sont demandées, et
/// celles dont l'app n'a pas pu répondre (`ReductionFenetre.inconnue`, `.muette`).
struct SuiviReduites: Sendable, Equatable {
    /// App qui n'a pas répondu : redemandée après un délai qui double, pour ne pas l'attendre à chaque
    /// lecture.
    struct Attente: Sendable, Equatable {
        static let premierDelai: Double = 5
        static let delaiMaximal: Double = 60

        let prochaine: Double
        let delai: Double

        init(apres precedente: Attente?, instant: Double) {
            delai = precedente.map { min($0.delai * 2, Self.delaiMaximal) } ?? Self.premierDelai
            prochaine = instant + delai
        }
    }

    var reduites: Set<CGWindowID> = []
    var ecartees: Set<CGWindowID> = []
    var muettes: [pid_t: Attente] = [:]

    nonisolated func lire(
        presentes: Set<CGWindowID>,
        bureaux: Set<UInt64>,
        espaces: SourceEspaces,
        systeme: FenetresSysteme,
        instant: Double
    ) -> (parBureau: [UInt64: [DescriptionFenetre]], suivi: SuiviReduites) {
        var suivi = SuiviReduites()
        var parBureau: [UInt64: [DescriptionFenetre]] = [:]
        for candidate in systeme.horsEcran() where candidate.estFenetreDApp && !presentes.contains(candidate.id) {
            guard !ecartees.contains(candidate.id) else {
                suivi.ecartees.insert(candidate.id)
                continue
            }
            let siens = espaces.bureaux(deLaFenetre: candidate.id).filter(bureaux.contains)
            guard siens.count == 1, let bureau = siens.first else { continue }
            let reduction = reduites.contains(candidate.id)
                ? .reduite
                : demander(candidate, systeme: systeme, instant: instant, suivi: &suivi)
            switch reduction {
            case .reduite:
                suivi.reduites.insert(candidate.id)
                parBureau[bureau, default: []].append(candidate)
            case .pasReduite:
                suivi.ecartees.insert(candidate.id)
            case .inconnue, .muette:
                break
            }
        }
        return (parBureau, suivi)
    }

    /// Demande à l'app si `candidate` est réduite, sauf si elle vient de ne pas répondre.
    private nonisolated func demander(
        _ candidate: DescriptionFenetre,
        systeme: FenetresSysteme,
        instant: Double,
        suivi: inout SuiviReduites
    ) -> ReductionFenetre {
        let pid = candidate.pid
        guard suivi.muettes[pid] == nil else { return .muette }
        let precedente = muettes[pid]
        if let precedente, instant < precedente.prochaine {
            suivi.muettes[pid] = precedente
            return .muette
        }
        let reduction = systeme.reduction(de: candidate.id, pid: pid)
        if case .muette = reduction {
            suivi.muettes[pid] = Attente(apres: precedente, instant: instant)
        }
        return reduction
    }
}
