import AppKit

/// Échec à montrer dans la bulle sous la barre d'un écran.
struct Signalement: Equatable {
    let ecran: String
    let texte: String
    /// Bouton « Ouvrir Réglages Système » (autorisation Accessibilité manquante).
    let reglages: Bool
    /// Bouton « Ouvrir Mission Control » (créer ou fermer un bureau indisponible sur cette version de
    /// macOS).
    var missionControl = false
    /// Bulle brève (2 s) : un constat sans suite à donner.
    var breve = false

    /// Un bouton est affiché.
    var bouton: Bool {
        reglages || missionControl
    }
}

/// Barre d'où vient la création d'un bureau sur un autre écran (le « + » de ses bureaux, bureaux unifiés) : ses
/// messages s'affichent sous elle, là où l'on a cliqué, et l'annonce nomme l'écran du bureau.
struct SourceCreation: Equatable, Sendable {
    let ecran: String
    /// Numéro de l'écran du bureau créé, tel que ses pastilles le montrent (« 2·3 »).
    let numeroEcran: Int
}

/// Création, fermeture et rangement d'un bureau depuis la barre : une opération à la fois, vérifiée d'après les
/// bureaux que lit macOS, un message clair en cas d'échec et une annonce VoiceOver en cas de réussite.
/// Le pont de SkyLight et le pilotage de Mission Control sont derrière `GestionBureaux`.
@MainActor
final class OperationsBureaux {
    /// macOS ne crée pas plus de 16 bureaux par écran.
    static let limite = 16

    let gestion: GestionBureaux?
    let espaces: SourceEspaces
    /// Une opération est en cours : les autres demandes sont ignorées (un double clic sur « + » ne
    /// crée qu'un bureau).
    private(set) var enCours = false
    /// Une opération va commencer (sa tâche n'a pas encore démarré).
    private(set) var reservee = false

    /// Opération en cours ou sur le point de commencer : les autres demandes sont ignorées.
    var occupe: Bool {
        enCours || reservee
    }

    /// Réserve la prochaine opération, dès la demande (deux clics rapprochés n'en lancent qu'une). Le guet d'un
    /// échec précédent s'arrête aussitôt : il ne terminera pas l'opération qui va commencer.
    func reserver() {
        reservee = true
        guet?.cancel()
        guet = nil
    }

    /// Fin de la tâche qui avait réservé (même si l'opération n'a pas eu lieu).
    func liberer() {
        reservee = false
    }

    /// Montre un échec (bulle sous la barre de l'écran ; remplacé dans les tests).
    var signaler: @MainActor (Signalement) -> Void = { _ in }
    /// Retire la bulle d'un écran (le bureau est finalement arrivé).
    var retirerSignalement: @MainActor (String) -> Void = { _ in }
    /// Annonce VoiceOver d'une réussite (« Bureau 5 créé »).
    var annoncer: @MainActor (String) -> Void = OperationsBureaux.annonceVoiceOver
    /// Après chaque opération, avant tout message (les barres sont redisposées) ; le bureau créé s'il
    /// y en a un.
    var terminee: ((UInt64?) -> Void)?
    /// Détails techniques des échecs (jamais montrés).
    var journal: (String) -> Void = { print("Top Dock : \($0)") }
    /// Intervalle et durée maximale des vérifications d'après les bureaux lus.
    var pas: Duration = .milliseconds(50)
    var attente: Duration = .seconds(3)
    /// Attente entre deux vérifications (celle des barres ; pilotée dans les tests). Les délais se
    /// comptent en vérifications (délai / pas).
    var attendre: @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    /// Après un échec de création, on guette encore un bureau arrivé en retard (la bulle est alors
    /// retirée).
    var guetDuree: Duration = .seconds(10)
    private var guet: Task<Void, Never>?

    init(gestion: GestionBureaux?, espaces: SourceEspaces) {
        self.gestion = gestion
        self.espaces = espaces
    }

    /// Les bureaux peuvent être créés et fermés ici (un adaptateur existe), même s'il manque
    /// l'Accessibilité ou si la voie est indisponible (les éléments sont alors grisés).
    var proposee: Bool {
        gestion != nil
    }

    /// Accessibilité accordée (adaptateur présent).
    var autorise: Bool {
        gestion?.autorise == true
    }

    /// Créer ou fermer est possible maintenant : adaptateur, Accessibilité, et voie pas constatée
    /// indisponible sur cette version de macOS.
    var disponible: Bool {
        autorise && !indisponible
    }

    /// Mission Control s'est montré sans arbre d'accessibilité sur cette version de macOS : éléments
    /// grisés avec une infobulle, ni « + ».
    var indisponible: Bool {
        gestion?.voie == .indisponible
    }

    /// Ligne de `--diagnostic` ; `nil` sans adaptateur.
    var ligneDiagnostic: String? {
        guard let gestion else { return nil }
        let etat = switch gestion.voie {
        case .indisponible:
            "INDISPONIBLE sur cette version de macOS (Mission Control sans arbre d'accessibilité, "
                + "ni sous WindowManager ni dans le Dock), "
                + "plus d'essai avant « Réessayer » dans les Préférences ou une mise à jour de macOS"
        case .disponible:
            "disponibles (Mission Control a répondu, arbre lu dans \(gestion.sourceArbre?.nom ?? "?"))"
        case .inconnue:
            "pas encore essayées (connu à la première tentative)"
        }
        return "Création et fermeture des bureaux : \(etat)\(gestion.autorise ? "" : ", sans Accessibilité")"
    }

    /// Les bureaux se rangent maintenant (pont de SkyLight en jeu) : sinon ni geste ni menu pour les ranger.
    var rangementPossible: Bool {
        gestion?.rangementPossible == true
    }

    /// macOS a refusé les rangements du pont : coupé pour la session (sinon, ce macOS ne sait pas ranger).
    var rangementCoupe: Bool {
        gestion?.rangementCoupe == true
    }

    /// Les fenêtres d'un bureau fermé iront sur le bureau affiché de son écran, et non sur son voisin.
    var fenetresVersBureauAffiche: Bool {
        gestion?.fenetresVersBureauAffiche == true
    }

    /// Seize bureaux sur l'écran : plus de création.
    func limiteAtteinte(ecran: String) -> Bool {
        (espaces.lire().strictementPour(ecran)?.numerotes.count ?? 0) >= Self.limite
    }

    /// Le bureau peut être fermé : bureau utilisateur (pas une app en plein écran), pas le dernier de l'écran.
    func peutFermer(_ bureau: UInt64, ecran: String) -> Bool {
        guard let bureaux = espaces.lire().strictementPour(ecran),
              bureaux.tous.first(where: { $0.id == bureau })?.genre == .utilisateur
        else {
            return false
        }
        return bureaux.numerotes.count > 1
    }

    // MARK: - Créer

    /// Crée un bureau à la fin de ceux de l'écran, après l'arrivée sur `apres` (retour au bureau de
    /// départ d'un survol, attendu sans l'exiger) ; renvoie le bureau créé.
    @discardableResult
    func creer(ecran: String, apres arrivee: UInt64? = nil, depuis source: SourceCreation? = nil) async -> UInt64? {
        guard let gestion, !enCours else { return nil }
        reservee = false
        enCours = true
        guet?.cancel()
        var cree: UInt64?
        var echec: ErreurBureaux?
        let avant = Set(espaces.lire().strictementPour(ecran)?.tous.map(\.id) ?? [])
        do throws(ErreurBureaux) {
            cree = try await creer(ecran: ecran, apres: arrivee, avant: avant, gestion: gestion)
        } catch {
            echec = error
        }
        enCours = false
        terminee?(cree)
        if let cree {
            annoncerCreation(cree, ecran: ecran, depuis: source)
        } else if let echec {
            signalerEchec(echec, ecran: source?.ecran ?? ecran)
            if echec == .pasDeChangement || echec == .pontSansEffet {
                guetter(ecran: ecran, depuis: source, avant: avant)
            }
        }
        return cree
    }

    private func creer(
        ecran: String,
        apres arrivee: UInt64?,
        avant: Set<UInt64>,
        gestion: GestionBureaux
    ) async throws(ErreurBureaux) -> UInt64 {
        guard gestion.autorise else { throw .sansAccessibilite }
        // Écran débranché depuis la demande : rien n'est créé (Mission Control viserait un autre écran).
        guard espaces.lire().strictementPour(ecran) != nil else { throw .ecranIntrouvable }
        guard !limiteAtteinte(ecran: ecran) else { throw .limiteAtteinte }
        if let arrivee {
            let arrive = await attendre { [espaces] in espaces.lire().strictementPour(ecran)?.actif == arrivee }
            guard !Task.isCancelled else { throw .annulee }
            if !arrive {
                // Le retour au bureau de départ n'est pas vu : la création ne dépend pas du bureau affiché.
                journal("création sur l'écran \(ecran) avant l'arrivée sur le bureau \(arrivee)")
            }
        }
        try await gestion.creer(ecran: ecran)
        guard let cree = await attendreValeur({ [espaces] in Self.nouveau(espaces, ecran: ecran, avant: avant) }) else {
            throw .pasDeChangement
        }
        return cree
    }

    private static func nouveau(_ espaces: SourceEspaces, ecran: String, avant: Set<UInt64>) -> UInt64? {
        espaces.lire().strictementPour(ecran)?.numerotes.first { !avant.contains($0.id) }?.id
    }

    /// Réussite annoncée ; demandée depuis la barre d'un autre écran, l'annonce nomme l'écran du bureau, comme son
    /// menu (« Écran 2 · Bureau 3 »).
    private func annoncerCreation(_ bureau: UInt64, ecran: String, depuis source: SourceCreation?) {
        guard let rang = espaces.lire().strictementPour(ecran)?.numerotes.firstIndex(where: { $0.id == bureau })
        else { return }
        if let source {
            annoncer(String(
                localized: "Écran \(source.numeroEcran) · Bureau \(rang + 1) créé",
                comment: "VoiceOver: desktop (Space) N was created on another display; display number, desktop number"
            ))
        } else {
            annoncer(String(localized: "Bureau \(rang + 1) créé", comment: "VoiceOver: desktop (Space) N was created"))
        }
    }

    /// Bureau arrivé après le délai : la bulle est retirée (sous la barre d'où vient la demande) et la réussite
    /// annoncée.
    private func guetter(ecran: String, depuis source: SourceCreation?, avant: Set<UInt64>) {
        let tours = Int((guetDuree / .milliseconds(500)).rounded(.up))
        guet = Task { [weak self, espaces, attendre] in
            for _ in 0 ..< tours {
                do {
                    try await attendre(.milliseconds(500))
                } catch {
                    return
                }
                guard let self else { return }
                if let cree = Self.nouveau(espaces, ecran: ecran, avant: avant) {
                    retirerSignalement(source?.ecran ?? ecran)
                    terminee?(cree)
                    annoncerCreation(cree, ecran: ecran, depuis: source)
                    return
                }
            }
        }
    }

    // MARK: - Fermer

    /// Ferme un bureau ; macOS déplace ses fenêtres sur un bureau voisin. Le bureau ne doit plus être
    /// affiché : l'appelant l'a quitté juste avant (on attend l'arrivée). Vrai si macOS l'a fermé.
    @discardableResult
    func fermer(_ bureau: UInt64, ecran: String) async -> Bool {
        await fermer(bureau, ecran: ecran, annoncer: true)
    }

    /// `annoncer` faux : pas d'annonce de la réussite (fermeture groupée, qui fait une seule phrase).
    @discardableResult
    func fermer(_ bureau: UInt64, ecran: String, annoncer annonce: Bool) async -> Bool {
        guard let gestion, !enCours else { return false }
        reservee = false
        enCours = true
        guet?.cancel()
        let avant = espaces.lire().strictementPour(ecran)
        let numero = (avant?.numerotes.firstIndex { $0.id == bureau }).map { $0 + 1 }
        // Ses fenêtres, pour dire où macOS les a mises.
        let fenetres = Set(espaces.fenetres(du: bureau))
        var echec: ErreurBureaux?
        do throws(ErreurBureaux) {
            guard gestion.autorise else { throw .sansAccessibilite }
            try await fermer(bureau, ecran: ecran, gestion: gestion)
        } catch {
            echec = error
        }
        enCours = false
        terminee?(nil)
        if let echec {
            signalerEchec(echec, ecran: ecran)
            return false
        }
        if annonce, let numero {
            annoncer(annonceFermeture(numero, fenetres: fenetres, ecran: ecran))
        }
        return true
    }

    private func fermer(_ bureau: UInt64, ecran: String, gestion: GestionBureaux) async throws(ErreurBureaux) {
        guard let bureaux = espaces.lire().strictementPour(ecran), let rang = bureaux.index(de: bureau) else {
            throw .bureauIntrouvable
        }
        guard bureaux.tous[rang].genre == .utilisateur else { throw .pleinEcran }
        guard bureaux.numerotes.count > 1 else { throw .dernierBureau }
        let quitte = await attendre { [espaces] in espaces.lire().strictementPour(ecran)?.actif != bureau }
        guard quitte else { throw .bureauAffiche }
        // Relu après l'arrivée (un bureau a pu être ajouté ou retiré entre-temps) : le rang et le
        // nombre que Mission Control doit montrer.
        guard let apres = espaces.lire().strictementPour(ecran), let rangActuel = apres.index(de: bureau) else {
            throw .bureauIntrouvable
        }
        guard apres.numerotes.count > 1 else { throw .dernierBureau }
        try await gestion.fermer(rang: rangActuel, nombre: apres.tous.count, ecran: ecran)
        let ferme = await attendre { [espaces] in espaces.lire().strictementPour(ecran)?.index(de: bureau) == nil }
        guard ferme else { throw .pasDeChangement }
    }

    /// « Bureau 3 fermé, ses fenêtres sont sur le bureau 2 » : le bureau où l'on retrouve ses fenêtres,
    /// sinon celui que macOS choisit d'habitude (le voisin de gauche, ou le nouveau premier bureau).
    private func annonceFermeture(_ numero: Int, fenetres: Set<CGWindowID>, ecran: String) -> String {
        guard !fenetres.isEmpty else {
            return String(localized: "Bureau \(numero) fermé", comment: "VoiceOver: desktop (Space) N was closed")
        }
        let numerotes = espaces.lire().strictementPour(ecran)?.numerotes ?? []
        let constate = numerotes.firstIndex { !fenetres.isDisjoint(with: espaces.fenetres(du: $0.id)) }
        let destination = constate.map { $0 + 1 } ?? max(numero - 1, 1)
        return String(
            localized: "Bureau \(numero) fermé, ses fenêtres sont sur le bureau \(destination)",
            comment: "VoiceOver: desktop N was closed; its windows moved to desktop M"
        )
    }

    // MARK: - Ranger

    /// Range les bureaux du bloc pour que l'écran ait l'ordre `final` (tous ses bureaux, plein écran compris, ordre
    /// de SkyLight), sans changer le bureau affiché, après l'arrivée sur `arrivee` (retour au bureau de départ d'un
    /// survol, attendu sans l'exiger : le Dock range mal un bureau en plein changement). Un déplacement par bureau du
    /// bloc, dans l'ordre, chacun juste après celui qui le précède dans `final` et confirmé par la lecture avant le
    /// suivant ; le premier qui échoue arrête la suite, sans revenir sur ceux déjà faits. `remettre` : aussitôt
    /// fini, avant tout message (vrai : rangé), pour que la bulle soit placée sous la barre redisposée ; encore une
    /// fois, vrai, si l'ordre final arrive en retard (la bulle est alors retirée). Vrai si tout est rangé.
    @discardableResult
    func ranger(
        bloc: [UInt64],
        vers final: [UInt64],
        ecran: String,
        apres arrivee: UInt64? = nil,
        remettre: @escaping @MainActor (Bool) -> Void = { _ in }
    ) async -> Bool {
        guard let gestion, !enCours else { return false }
        reservee = false
        enCours = true
        guet?.cancel()
        if let arrivee, await !attendre({ [espaces] in espaces.lire().strictementPour(ecran)?.actif == arrivee }) {
            journal("rangement sur l'écran \(ecran) avant l'arrivée sur le bureau \(arrivee)")
        }
        let issue = await rangerUnParUn(bloc, vers: final, ecran: ecran, gestion: gestion)
        enCours = false
        remettre(issue == nil)
        guard let issue else {
            annoncerRangement(bloc, ecran: ecran)
            return true
        }
        signalerEchecRangement(
            issue.erreur,
            ecran: ecran,
            coupe: !gestion.rangementPossible,
            partiel: issue.partiel
        )
        if issue.erreur == .pontSansEffet, let bureau = issue.bureau, let attendu = issue.attendu {
            guet = guetterRangement(
                bloc,
                ecran: ecran,
                echec: (bureau, attendu),
                final: final,
                remettre: remettre
            )
        }
        return false
    }

    // MARK: - Messages

    func signalerEchec(_ erreur: ErreurBureaux, ecran: String) {
        // Barres masquées pendant l'opération : rien n'est signalé.
        guard erreur != .annulee, !Task.isCancelled else { return }
        journal("échec sur l'écran \(ecran) : \(erreur.detail)")
        signaler(Signalement(
            ecran: ecran,
            texte: erreur.message,
            reglages: erreur == .sansAccessibilite,
            missionControl: erreur == .indisponible
        ))
    }

    /// Attend que `condition` soit vraie (vérifiée tout de suite, puis à chaque pas) ; faux au délai.
    private func attendre(_ condition: () -> Bool) async -> Bool {
        await attendreValeur { condition() ? true : nil } ?? false
    }

    private func attendreValeur<T>(_ lire: () -> T?) async -> T? {
        var restantes = max(1, Int((attente / pas).rounded(.up)))
        while true {
            if let valeur = lire() {
                return valeur
            }
            guard restantes > 0 else { return nil }
            restantes -= 1
            do {
                try await attendre(pas)
            } catch {
                return nil
            }
        }
    }

    /// Annonce VoiceOver de priorité haute.
    static func annonceVoiceOver(_ texte: String) {
        guard let cible = NSApp.mainWindow ?? NSApp.windows.first else { return }
        NSAccessibility.post(
            element: cible,
            notification: .announcementRequested,
            userInfo: [
                .announcement: texte,
                .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ]
        )
    }
}
