import AppKit

// MARK: - Focus gardé pendant une opération sur les bureaux

/// Ce qu'une opération fait du focus : la fenêtre qui l'avait le garde. `arrivee` : le survol montrait un autre
/// bureau de cet écran, le focus est lu une fois l'écran revenu sur ce bureau de départ.
struct GardeFocus: Equatable {
    var ecran: String
    var arrivee: UInt64?
}

/// Un écran juste avant qu'une opération ne quitte son survol (`BarresController.departOperation`).
struct DepartOperation {
    let ecran: String
    /// Bureau d'où part le survol, ou le bureau affiché : seul un retour sur lui garde le focus.
    let depart: UInt64?
    /// Bureau que macOS affiche.
    let actif: UInt64?
    /// Un bureau est montré ailleurs (autre écran, aperçu en taille réelle) : le focus y bouge, rien n'est gardé.
    let visiteAilleurs: Bool

    /// Rien si l'opération quitte le bureau de départ (bureau affiché fermé : l'écran change de bureau, le focus suit).
    func garde(vers destination: UInt64?) -> GardeFocus? {
        guard !visiteAilleurs, let destination, destination == depart else { return nil }
        return GardeFocus(ecran: ecran, arrivee: destination == actif ? nil : destination)
    }
}

/// Fenêtre qui avait le focus au début d'une opération sur les bureaux, et ce qui permet de voir qu'on a agi depuis :
/// jeton et compteur des mises au premier plan, instant du dernier appui.
struct FocusAvantOperation {
    let fenetre: Fenetre
    let jeton: UInt64
    let demandes: UInt64
    let appui: TimeInterval
}

/// Lecture du focus bornée dans le temps (`lireFocusBorne`).
enum LectureFocus: Sendable {
    case lue(FenetreAvecFocus?)
    case delai
}

/// Créer ou fermer un bureau passe par Mission Control. À sa fermeture, macOS peut donner le focus à une autre fenêtre
/// de l'app active (après la fermeture d'un bureau, l'autre fenêtre de l'app passait
/// devant, sans rien avoir demandé). La fenêtre qui l'avait le reprend, seulement si c'est bien une autre fenêtre de la
/// même app qui l'a pris, qu'elle est toujours sur un bureau affiché, et que rien n'a bougé entre-temps : ni clic sur
/// une barre ni survol vers un autre bureau (jeton), ni fenêtre mise devant par Top Dock (« Focus entre écrans »,
/// compteur des demandes), ni appui de souris ou de touche. Un focus parti vers une autre app reste où il est.
extension BarresController {
    /// Relectures du focus après la fin de l'opération (Mission Control refermé), comme après un clic sur une pastille.
    static let relecturesFocusOperation: [Duration] = [.milliseconds(150), .milliseconds(450)]
    /// Une file d'accessibilité occupée par une app lente ne retarde pas Mission Control plus que cela.
    static let delaiLectureFocus: Duration = .milliseconds(300)
    /// Retour au bureau de départ d'une visite : une fois l'écran arrivé, le focus de macOS y revient en ce temps.
    static let reposArriveeFocus: Duration = .milliseconds(150)
    /// Écart d'horloge toléré entre deux lectures de l'instant du dernier appui.
    static let toleranceAppui: TimeInterval = 0.01

    /// L'écran `identifiant` avant `quitterSurvolPourBureaux`.
    func departOperation(_ identifiant: String) -> DepartOperation {
        let actif = dependances.espaces.lire().pour(identifiant)?.actif
        let depart = survol?.ecran == identifiant ? survol?.origine : actif
            .map { bureauAffiche(identifiant, actif: $0) }
        let ailleurs = visiteApercu != nil || visiteAutreEcran.map { $0.vu != $0.origine } ?? false
            || survol.map { $0.ecran != identifiant && $0.bascule && $0.vu != $0.origine } ?? false
        return DepartOperation(ecran: identifiant, depart: depart, actif: actif, visiteAilleurs: ailleurs)
    }

    /// Avant l'opération : la fenêtre qui a le focus, lue dans la file des actions (avant l'ouverture de Mission
    /// Control, que l'opération attend).
    func noterFocusAvantOperation(_ garde: GardeFocus) async {
        oublierFocusOperation()
        if let arrivee = garde.arrivee {
            guard await attendreRetourDuFocus(arrivee, ecran: garde.ecran) else {
                noter(.operation, "focus pas lu : bureau \(arrivee) de \(garde.ecran) pas atteint")
                return
            }
        }
        let actions = dependances.actions
        let jeton = actions.jetonPremierPlan
        let demandes = actions.demandesPremierPlan
        let appui = outilsBureaux.dernierAppui()
        guard case let .lue(lu) = await lireFocusBorne() else {
            noter(.operation, "focus pas lu à temps avant l'opération")
            return
        }
        guard let lu else {
            noter(.operation, "focus avant l'opération : aucune fenêtre")
            return
        }
        guard let fenetre = fenetreIndexee(lu.id), surUnBureauAffiche(lu.id) else {
            noter(.operation, "focus avant l'opération : fenêtre \(lu.id), pas sur un bureau affiché")
            return
        }
        outilsBureaux.focusAvant = FocusAvantOperation(fenetre: fenetre, jeton: jeton, demandes: demandes, appui: appui)
        noter(.operation, "focus avant l'opération : fenêtre \(lu.id) (app \(fenetre.pid))")
    }

    /// Après l'opération : le focus pris par une autre fenêtre de la même app est rendu (`abandonner` : l'opération a
    /// emmené l'écran ailleurs, rien à rendre).
    func rendreFocusApresOperation(abandonner: Bool = false) {
        guard let avant = outilsBureaux.focusAvant else { return }
        outilsBureaux.focusAvant = nil
        guard !abandonner else { return }
        let attendre = dependances.attendre
        outilsBureaux.retourFocus = Task { [weak self] in
            var ecoule = Duration.zero
            for delai in Self.relecturesFocusOperation {
                do {
                    try await attendre(delai - ecoule)
                } catch {
                    return
                }
                ecoule = delai
                guard let self, !Task.isCancelled, await relireFocus(avant) else { return }
            }
            self?.noter(.operation, "focus : rien à rendre à la fenêtre \(avant.fenetre.id)")
        }
    }

    /// Barres masquées : plus de focus à rendre.
    func oublierFocusOperation() {
        outilsBureaux.retourFocus?.cancel()
        outilsBureaux.retourFocus = nil
        outilsBureaux.focusAvant = nil
    }

    /// Une relecture : vrai s'il faut relire encore (focus toujours là, ou aucun pour l'instant).
    private func relireFocus(_ avant: FocusAvantOperation) async -> Bool {
        if let raison = interruption(avant) {
            noter(.operation, "focus pas rendu à la fenêtre \(avant.fenetre.id) : \(raison)")
            return false
        }
        guard case let .lue(lu) = await lireFocusBorne() else { return true }
        guard !Task.isCancelled else { return false }
        if let raison = interruption(avant) {
            noter(.operation, "focus pas rendu à la fenêtre \(avant.fenetre.id) : \(raison)")
            return false
        }
        guard let lu, lu.id != avant.fenetre.id else { return true }
        guard let prise = fenetreIndexee(lu.id), prise.pid == avant.fenetre.pid else {
            noter(.operation, "focus parti vers la fenêtre \(lu.id), d'une autre app : laissé")
            return false
        }
        guard surUnBureauAffiche(avant.fenetre.id) else {
            noter(.operation, "focus pris par la fenêtre \(lu.id) : la fenêtre \(avant.fenetre.id) n'est plus affichée")
            return false
        }
        noter(.operation, "focus rendu à la fenêtre \(avant.fenetre.id), pris par la fenêtre \(lu.id) de la même app")
        dependances.actions.mettreAuPremierPlan(avant.fenetre, jeton: avant.jeton)
        return false
    }

    /// Ce qui a bougé depuis le début de l'opération, `nil` si rien.
    private func interruption(_ avant: FocusAvantOperation) -> String? {
        let actions = dependances.actions
        if !actif {
            return "barres masquées"
        }
        if actions.jetonPremierPlan != avant.jeton {
            return "autre demande sur les barres"
        }
        if actions.demandesPremierPlan != avant.demandes {
            return "fenêtre mise devant entre-temps"
        }
        if outilsBureaux.dernierAppui() > avant.appui + Self.toleranceAppui {
            return "appui de souris ou de touche entre-temps"
        }
        return nil
    }

    /// `lireFocus`, borné par `delaiLectureFocus`.
    private func lireFocusBorne() async -> LectureFocus {
        var delai: Task<Void, Never>?
        let lecture = await withCheckedContinuation { (suite: CheckedContinuation<LectureFocus, Never>) in
            let reponse = PremiereLecture(suite)
            Task { [weak self] in
                let lu = await self?.dependances.actions.lireFocus()
                reponse.repondre(.lue(lu))
            }
            delai = Task { [weak self] in
                do {
                    try await self?.dependances.attendre(Self.delaiLectureFocus)
                } catch {
                    return
                }
                reponse.repondre(.delai)
            }
        }
        delai?.cancel()
        return lecture
    }

    /// Attend que l'écran soit sur `bureau` (`attendreArrivee`), puis que macOS y rende le focus. Faux au délai ou
    /// annulé.
    private func attendreRetourDuFocus(_ bureau: UInt64, ecran: String) async -> Bool {
        guard await attendreArrivee(bureau, ecran: ecran) else { return false }
        do {
            try await dependances.attendre(Self.reposArriveeFocus)
        } catch {
            return false
        }
        return !Task.isCancelled
    }

    /// La fenêtre `id` dans l'index, sur n'importe quel bureau.
    private func fenetreIndexee(_ id: CGWindowID) -> Fenetre? {
        for fenetres in dependances.index.fenetresParBureau.values {
            if let fenetre = fenetres.first(where: { $0.id == id }) {
                return fenetre
            }
        }
        return nil
    }

    /// La fenêtre `id` est sur le bureau affiché d'un écran.
    private func surUnBureauAffiche(_ id: CGWindowID) -> Bool {
        dependances.espaces.lire().contains { ecran in
            dependances.index.fenetresParBureau[ecran.actif]?.contains { $0.id == id } == true
        }
    }
}

/// La première de deux réponses (la lecture ou le délai) reprend l'attente ; l'autre ne fait rien.
@MainActor
private final class PremiereLecture {
    private var suite: CheckedContinuation<LectureFocus, Never>?

    init(_ suite: CheckedContinuation<LectureFocus, Never>) {
        self.suite = suite
    }

    func repondre(_ lecture: LectureFocus) {
        suite?.resume(returning: lecture)
        suite = nil
    }
}
