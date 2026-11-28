import AppKit

/// Résultat d'un rangement : combien de fenêtres ont été fermées sur combien.
struct BilanRangement: Equatable, Sendable {
    var reussis = 0
    var total = 0
    /// Arrêté avant la fin (Échap, clic, souris reprise, barres masquées, écran débranché).
    var annule = false
    /// Fenêtres encore là après la demande de fermeture : leur app demande une confirmation.
    var enAttente = 0

    var complet: Bool {
        !annule && reussis == total
    }
}

/// Fermer des fenêtres depuis la barre, sur leur bureau. Une fenêtre ne change pas de bureau par la
/// barre : aucune API ne déplace la fenêtre d'une autre app vers un autre bureau sans désactiver SIP, et
/// imiter la saisie de sa barre de titre s'est montré trop irrégulier.
@MainActor
protocol ServiceRangementFenetres: AnyObject {
    /// Un rangement est en cours.
    var enCours: Bool { get }
    /// Ferme les fenêtres (par leur bouton de fermeture), en passant sur leur bureau s'il n'est pas
    /// affiché ; une fenêtre encore là 300 ms après n'est pas comptée (son app demande une confirmation)
    /// et l'on reste alors sur son bureau. Sinon, retour au bureau `retour`.
    func fermer(_ fenetres: [Fenetre], bureau: UInt64, ecran: String, retour: UInt64?) async -> BilanRangement
    /// Arrête avant de fermer si le bureau des fenêtres vient d'être atteint (Échap, clic).
    func arreterApresEtape()
    /// Arrête tout de suite, sans retour au bureau de départ (souris reprise, barres masquées, fin de
    /// l'app, écran débranché). Sans effet hors d'un rangement.
    func annuler()
    /// Étapes de la dernière fermeture et raison d'un échec, pour `--diagnostic`.
    var journal: [String] { get }
}

extension ServiceRangementFenetres {
    var journal: [String] {
        []
    }
}

/// Une fenêtre dans CGWindowList, après la demande de fermeture.
enum PresenceFenetre: Equatable, Sendable {
    /// Plus dans la liste : fermée.
    case absente
    /// Dans la liste et à l'écran : encore là.
    case affichee
    /// Dans la liste, hors de l'écran : encore là si elle est sur un bureau (réduite, masquée, sur un autre
    /// bureau, onglet), fermée sinon (gardée par son app après `orderOut`, `isReleasedWhenClosed` faux).
    case horsEcran
}

/// Ce dont le rangement a besoin en plus des services (doublé dans les tests).
@MainActor
struct OutilsRangement {
    /// Attend que l'écran affiche ce bureau ; faux après le délai.
    var attendreBureau: @MainActor (String, UInt64) async -> Bool
    /// Attente simple (300 ms avant de vérifier une fermeture).
    var attendre: @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    /// Ce que CGWindowList dit de la fenêtre (lu hors du fil principal).
    var presence: @MainActor (CGWindowID) async -> PresenceFenetre = { id in
        await Task.detached(priority: .userInitiated) {
            let infos = CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[String: Any]] ?? []
            guard !infos.isEmpty else { return .absente }
            let affichee = infos.contains { ($0[kCGWindowIsOnscreen as String] as? Bool) == true }
            return affichee ? .affichee : .horsEcran
        }.value
    }

    /// App au premier plan, et la remettre devant : hors du fil principal, avec le délai des actions
    /// (une app lente ne fige pas les barres).
    var premierPlan: @MainActor () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier }
}

/// Fermeture par l'accessibilité : sur le bureau des fenêtres (ISS, instantané), leur bouton de
/// fermeture est pressé (`ActionsFenetres`), puis on revient au bureau de départ (ISS) et à l'app qui
/// était devant.
@MainActor
final class RangementFenetresAX: ServiceRangementFenetres {
    private let espaces: SourceEspaces
    private let bascule: ServiceBascule
    private let actions: ActionsFenetres
    private let outils: OutilsRangement
    private var arret = false
    /// Arrêt immédiat (`annuler`) : pas de retour au bureau de départ.
    private var dur = false

    private(set) var enCours = false
    /// Étapes du dernier rangement, bornées (`--diagnostic`).
    private var etapes = JournalDepot()

    var journal: [String] {
        etapes.etapes
    }

    init(espaces: SourceEspaces, bascule: ServiceBascule, actions: ActionsFenetres, outils: OutilsRangement) {
        self.espaces = espaces
        self.bascule = bascule
        self.actions = actions
        self.outils = outils
    }

    /// Version branchée sur macOS : l'arrivée sur un bureau est attendue par `AttenteBureau`.
    static func systeme(
        espaces: SourceEspaces,
        bascule: ServiceBascule,
        actions: ActionsFenetres
    ) -> RangementFenetresAX {
        let attente = AttenteBureau(espaces: espaces)
        let outils = OutilsRangement(attendreBureau: { ecran, bureau in
            guard let actif = espaces.lire().strictementPour(ecran)?.actif else { return false }
            if actif != bureau {
                _ = await attente.attendre(ecran: ecran, depuis: actif)
            }
            return espaces.lire().strictementPour(ecran)?.actif == bureau
        })
        return RangementFenetresAX(espaces: espaces, bascule: bascule, actions: actions, outils: outils)
    }

    func fermer(_ fenetres: [Fenetre], bureau: UInt64, ecran: String, retour: UInt64?) async -> BilanRangement {
        var bilan = BilanRangement(total: fenetres.count)
        guard !enCours else {
            bilan.annule = true
            return bilan
        }
        let ids = fenetres.map { String($0.id) }.joined(separator: ", ")
        let devant = commencer("fermer les fenêtres \(ids) du bureau \(bureau)")
        defer { enCours = false }
        // L'accessibilité ne voit que les fenêtres du bureau affiché.
        guard await aller(bureau, ecran: ecran), !arret else {
            etapes.noter(arret ? "arrêté" : "bureau \(bureau) pas atteint")
            bilan.annule = arret
            await revenir(retour, ecran: ecran, devant: devant)
            return bilan
        }
        for fenetre in fenetres {
            actions.fermer(fenetre)
        }
        // Boutons pressés hors du fil principal : la vérification part de leur appui.
        await actions.terminerActions()
        etapes.noter("bouton de fermeture pressé")
        // Vérifiée à 300 ms, puis encore à 1 s pour une app lente à fermer, avant de conclure qu'elle
        // demande une confirmation.
        var restantes = fenetres
        for delai in [300, 700] where !restantes.isEmpty {
            try? await outils.attendre(.milliseconds(delai))
            var encore: [Fenetre] = []
            for fenetre in restantes where await encoreLa(fenetre.id) {
                encore.append(fenetre)
            }
            restantes = encore
        }
        etapes.noter(restantes.isEmpty
            ? "fermées"
            : "encore là après 1 s : \(restantes.map { String($0.id) }.joined(separator: ", "))")
        bilan.enAttente = restantes.count
        bilan.reussis = fenetres.count - restantes.count
        // Une app demande une confirmation : on reste sur son bureau, où est sa demande.
        if bilan.enAttente == 0 {
            await revenir(retour, ecran: ecran, devant: devant)
        }
        return bilan
    }

    func arreterApresEtape() {
        guard enCours else { return }
        arret = true
    }

    func annuler() {
        guard enCours else { return }
        arret = true
        dur = true
    }

    // MARK: - Étapes

    private func commencer(_ operation: String) -> pid_t? {
        etapes.commencer(operation)
        enCours = true
        arret = false
        dur = false
        return outils.premierPlan()
    }

    private func affiche(_ ecran: String) -> UInt64? {
        espaces.lire().strictementPour(ecran)?.actif
    }

    /// Va sur le bureau (ISS) s'il n'est pas affiché ; vrai une fois dessus.
    private func aller(_ bureau: UInt64, ecran: String) async -> Bool {
        guard affiche(ecran) != bureau else { return true }
        bascule.aller(vers: bureau, ecran: ecran)
        return await outils.attendreBureau(ecran, bureau)
    }

    /// Retour au bureau de départ et à l'app qui était devant, sauf après un arrêt immédiat.
    private func revenir(_ retour: UInt64?, ecran: String, devant: pid_t?) async {
        // Souris reprise, arrêt immédiat (veille, barres masquées) ou écran disparu : on reste où l'on est.
        guard !dur, espaces.lire().strictementPour(ecran) != nil else { return }
        if let retour, affiche(ecran) != retour {
            guard await aller(retour, ecran: ecran) else { return }
        }
        if let devant {
            // Par la file des actions, avec le jeton lu maintenant : un clic sur un logo (ou une
            // préparation) qui suit l'emporte, l'ancienne app ne repasse pas devant.
            actions.activerApp(devant, jeton: actions.jetonPremierPlan)
        }
    }

    /// La fenêtre n'est pas fermée : dans CGWindowList, et à l'écran ou sur un bureau.
    private func encoreLa(_ id: CGWindowID) async -> Bool {
        switch await outils.presence(id) {
        case .absente: false
        case .affichee: true
        case .horsEcran: !espaces.bureaux(deLaFenetre: id).isEmpty
        }
    }
}
