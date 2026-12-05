import Foundation

/// Création, fermeture et rangement des bureaux par le pont de SkyLight (`PontBureaux`), sans ouvrir Mission
/// Control ; Mission Control (`GestionMissionControl`) en secours de la création et de la fermeture quand le
/// pont manque, n'a pas pu faire la demande ou ne change rien à temps. Le rangement n'a pas de secours. Chaque demande
/// au pont est confirmée par la lecture des bureaux, hors
/// du fil principal : une version de macOS qui refuse le pont aux apps tierces l'accepte sans rien faire.
/// Après `Disjoncteur.seuil` échecs de suite, Mission Control seul jusqu'au prochain lancement (ou à
/// « Réessayer », montré quand Mission Control est indisponible). Le disjoncteur est propre aux bureaux :
/// couper le pont ici ne coupe pas l'envoi des fenêtres, et inversement.
@MainActor
final class GestionParPont: GestionBureaux {
    let pont: PontBureaux
    let espaces: SourceEspaces
    let secours: GestionBureaux
    /// Coupe le pont pour la session quand macOS ignore les demandes.
    let disjoncteur = Disjoncteur()
    /// Étapes et durées, pour le journal d'activité.
    var journal: (String) -> Void = { _ in }
    /// Attente entre deux lectures des bureaux (pilotée dans les tests). Les délais se comptent en lectures
    /// (délai / pas).
    var attendre: @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    var pas: Duration = .milliseconds(10)
    /// Sans bureau rendu par macOS, un bureau nouveau doit être vu dans ce délai (moins de 20 ms d'habitude).
    var delaiCreation: Duration = .milliseconds(300)
    /// Le bureau que macOS dit avoir créé existe : attendu plus longtemps, Mission Control en créerait un
    /// second s'il arrivait après.
    var delaiBureauRendu: Duration = .seconds(1)
    /// Le bureau fermé doit avoir disparu de son écran dans ce délai.
    var delaiFermeture: Duration = .milliseconds(500)
    /// Le bureau rangé doit être à son nouveau rang dans ce délai.
    var delaiRangement: Duration = .milliseconds(300)
    /// Un appel au pont qui n'est pas revenu dans ce délai a échoué ; il peut encore aboutir.
    var delaiAppel: Duration = .seconds(1)
    /// Voie de la dernière création, fermeture ou du dernier rangement demandés ; `nil` avant le premier.
    private(set) var derniere: OperationBureauxNotee?

    init(pont: PontBureaux, espaces: SourceEspaces, secours: GestionBureaux) {
        self.pont = pont
        self.espaces = espaces
        self.secours = secours
    }

    /// Le pont sera essayé à la prochaine demande.
    var pontEnJeu: Bool {
        pont.disponible && !disjoncteur.coupe
    }

    /// Pourquoi la prochaine demande ira à Mission Control ; `nil` si elle ira au pont.
    private var raisonSansPont: String? {
        if let raison = pont.indisponibilite {
            return "pont indisponible : \(raison)"
        }
        return disjoncteur.coupe ? "pont écarté pour la session" : nil
    }

    /// Celle de Mission Control : le pont n'en a pas besoin, mais changer de bureau, si (fermer le bureau
    /// affiché, aller sur un bureau créé caché), et sans elle l'app est en mode réduit.
    var autorise: Bool {
        secours.autorise
    }

    /// Celle de Mission Control, sans le constat d'indisponibilité tant que le pont est en jeu : il crée et
    /// ferme sans lui, rien n'est grisé.
    var voie: VoieBureaux {
        let voie = secours.voie
        return pontEnJeu && voie == .indisponible ? .inconnue : voie
    }

    var sourceArbre: ProcessusMC? {
        secours.sourceArbre
    }

    /// Le pont ferme : les fenêtres vont sur le bureau affiché de l'écran.
    var fenetresVersBureauAffiche: Bool {
        pontEnJeu
    }

    /// Le pont est en jeu et sait ranger sur ce macOS.
    var rangementPossible: Bool {
        pontEnJeu && pont.rangementDisponible
    }

    /// Le pont sait ranger sur ce macOS, mais il est coupé pour la session.
    var rangementCoupe: Bool {
        pont.disponible && pont.rangementDisponible && disjoncteur.coupe
    }

    /// Remet le pont en jeu et oublie le constat de Mission Control.
    func reessayer() {
        if disjoncteur.coupe {
            journal("pont des bureaux remis en jeu")
        }
        disjoncteur.rearmer()
        secours.reessayer()
    }

    // MARK: - Créer

    func creer(ecran: String) async throws(ErreurBureaux) {
        if let raison = raisonSansPont {
            noterSecours(.creation, raison: raison)
            return try await secours.creer(ecran: ecran)
        }
        guard let bureaux = espaces.lire().strictementPour(ecran) else { throw .ecranIntrouvable }
        guard bureaux.numerotes.count < OperationsBureaux.limite else { throw .limiteAtteinte }
        // Comme Mission Control, qui renonce avant de s'ouvrir (barres masquées entre-temps).
        guard !Task.isCancelled else { throw .annulee }
        // L'identifiant que macOS donne à ces bureaux (« Main » quand les écrans les partagent).
        let cible = bureaux.identifiant
        let avant = Set(espaces.lire().flatMap(\.tous).map(\.id))
        let debut = ContinuousClock.now
        let pont = pont
        guard let rendu = await FilePont.executer(delai: delaiAppel, { pont.creer(ecran: cible) }) else {
            try creationSansReponse(cible: cible, avant: avant, depuis: debut)
            return
        }
        // Un bureau rendu existe ; sans réponse lisible (repli du pont), il existe peut-être : attendu plus
        // longtemps, Mission Control en créerait un second.
        let delai = rendu != nil || !pont.creationRendLeBureau ? delaiBureauRendu : delaiCreation
        let issue = await Self.guetter(espaces, pas: pas, delai: delai, attendre: attendre) { lus in
            Self.cree(dans: lus, rendu: rendu, avant: avant)
        }
        switch issue {
        case .annule:
            throw .annulee
        case let .vu(cree) where cree.ecran == cible:
            let sansRendu = rendu == nil ? " (sans bureau rendu)" : ""
            noterReussite(.creation, "bureau \(cree.bureau) créé sur l'écran \(cible)\(sansRendu)", depuis: debut)
        case let .vu(cree):
            // Créé ailleurs : un échec du pont (deux de suite l'écartent), mais Mission Control en ferait un
            // second.
            let detail = "bureau \(cree.bureau) créé sur l'écran \(cree.ecran) au lieu de \(cible)"
            noterSansSecours(.creation, raison: noterEchec(detail))
            throw .pontSansEffet
        case .pasVu:
            let detail = rendu.map { "bureau \($0) rendu mais pas vu" } ?? "aucun bureau rendu ni vu"
            try preparerSecours(.creation, raison: noterEchec("\(detail) en \(Self.texte(delai))"))
            try await secours.creer(ecran: ecran)
        }
    }

    /// L'appel n'est pas revenu : il peut encore créer le bureau, et Mission Control en ferait alors un
    /// second. Un bureau déjà arrivé est une réussite ; sinon l'échec, dont la barre guette encore la fin.
    private func creationSansReponse(
        cible: String,
        avant: Set<UInt64>,
        depuis debut: ContinuousClock.Instant
    ) throws(ErreurBureaux) {
        if let cree = Self.cree(dans: espaces.lire(), rendu: nil, avant: avant), cree.ecran == cible {
            noterReussite(.creation, "bureau \(cree.bureau) créé sur l'écran \(cible) (sans réponse)", depuis: debut)
            return
        }
        noterSansSecours(.creation, raison: noterEchec("création sans réponse en \(Self.texte(delaiAppel))"))
        throw .pontSansEffet
    }

    /// Le bureau rendu par macOS, où qu'il soit ; sans lui, un bureau numéroté nouveau sur un écran
    /// quelconque (une app passée en plein écran entre-temps ne compte pas).
    private nonisolated static func cree(
        dans lus: [BureauxEcran],
        rendu: UInt64?,
        avant: Set<UInt64>
    ) -> BureauCree? {
        for bureaux in lus {
            if let rendu {
                if bureaux.index(de: rendu) != nil {
                    return BureauCree(bureau: rendu, ecran: bureaux.identifiant)
                }
            } else if let nouveau = bureaux.numerotes.first(where: { !avant.contains($0.id) }) {
                return BureauCree(bureau: nouveau.id, ecran: bureaux.identifiant)
            }
        }
        return nil
    }

    private struct BureauCree: Sendable {
        let bureau: UInt64
        /// L'identifiant de ses bureaux.
        let ecran: String
    }

    // MARK: - Fermer

    func fermer(rang: Int, nombre: Int, ecran: String) async throws(ErreurBureaux) {
        if let raison = raisonSansPont {
            noterSecours(.fermeture, raison: raison)
            return try await secours.fermer(rang: rang, nombre: nombre, ecran: ecran)
        }
        let (bureau, bureaux) = try bureauAFermer(rang: rang, nombre: nombre, ecran: ecran)
        // Une app en plein écran affichée : où le pont enverrait les fenêtres n'est pas connu, Mission Control
        // les met sur le bureau voisin. Pas un échec du pont.
        if bureaux.tous.first(where: { $0.id == bureaux.actif })?.genre != .utilisateur,
           secours.voie != .indisponible
        {
            noterSecours(.fermeture, raison: "app en plein écran affichée")
            return try await secours.fermer(rang: rang, nombre: nombre, ecran: ecran)
        }
        guard !Task.isCancelled else { throw .annulee }
        let debut = ContinuousClock.now
        let pont = pont
        let id = bureau.id
        let demande = await FilePont.executer(delai: delaiAppel) { pont.fermer(id) }
        guard demande == true else {
            let detail = demande == nil ? "demande sans réponse en \(Self.texte(delaiAppel))" : "demande impossible"
            return try await fermerParSecours(id, ecran: ecran, raison: noterEchec(detail), depuis: debut)
        }
        let issue = await Self.guetter(espaces, pas: pas, delai: delaiFermeture, attendre: attendre) { lus in
            Self.parti(id, ecran: ecran, dans: lus) ? true : nil
        }
        switch issue {
        case .annule:
            throw .annulee
        case .vu:
            noterReussite(.fermeture, "bureau \(id) fermé sur l'écran \(ecran)", depuis: debut)
        case .pasVu:
            let raison = noterEchec("bureau \(id) encore là après \(Self.texte(delaiFermeture))")
            try await fermerParSecours(id, ecran: ecran, raison: raison, depuis: debut)
        }
    }

    /// Les mêmes refus que Mission Control. L'écran doit compter exactement `nombre` bureaux, sinon le rang ne
    /// désignerait peut-être pas le bon.
    private func bureauAFermer(
        rang: Int,
        nombre: Int,
        ecran: String
    ) throws(ErreurBureaux) -> (Bureau, BureauxEcran) {
        guard let bureaux = espaces.lire().strictementPour(ecran), bureaux.tous.count == nombre,
              bureaux.tous.indices.contains(rang)
        else {
            throw .bureauIntrouvable
        }
        let bureau = bureaux.tous[rang]
        guard bureau.genre == .utilisateur else { throw .pleinEcran }
        guard bureaux.numerotes.count > 1 else { throw .dernierBureau }
        guard bureau.id != bureaux.actif else { throw .bureauAffiche }
        return (bureau, bureaux)
    }

    /// Mission Control ferme le bureau que le pont n'a pas fermé à temps : relu juste avant (le pont a pu le
    /// fermer entre-temps, et son rang changer), et encore après un échec de Mission Control.
    private func fermerParSecours(
        _ bureau: UInt64,
        ecran: String,
        raison: String,
        depuis debut: ContinuousClock.Instant
    ) async throws(ErreurBureaux) {
        guard let bureaux = espaces.lire().strictementPour(ecran) else { throw .ecranIntrouvable }
        guard let rang = bureaux.index(de: bureau) else {
            noterReussite(.fermeture, "bureau \(bureau) fermé sur l'écran \(ecran) en retard", depuis: debut)
            return
        }
        try preparerSecours(.fermeture, raison: raison)
        do throws(ErreurBureaux) {
            try await secours.fermer(rang: rang, nombre: bureaux.tous.count, ecran: ecran)
        } catch {
            guard error != .annulee, Self.parti(bureau, ecran: ecran, dans: espaces.lire()) else { throw error }
            // Mission Control n'a plus trouvé le bureau : le pont l'a fermé pendant qu'il s'ouvrait.
            noterReussite(.fermeture, "bureau \(bureau) fermé sur l'écran \(ecran) en retard", depuis: debut)
        }
    }

    private nonisolated static func parti(_ bureau: UInt64, ecran: String, dans lus: [BureauxEcran]) -> Bool {
        lus.strictementPour(ecran).map { $0.index(de: bureau) == nil } == true
    }

    // MARK: - Issues

    enum Issue<Valeur: Sendable>: Sendable {
        case vu(Valeur)
        case pasVu
        /// Interrompue (barres masquées) : ni réussite, ni échec, ni secours.
        case annule
    }

    /// Lit les bureaux tout de suite, puis à chaque pas, hors du fil principal, jusqu'à ce que `trouver` rende
    /// une valeur ou au délai. Une interruption l'emporte sur le délai : elle ne compte jamais comme un échec.
    nonisolated static func guetter<Valeur: Sendable>(
        _ espaces: SourceEspaces,
        pas: Duration,
        delai: Duration,
        attendre: @Sendable (Duration) async -> Void,
        _ trouver: @Sendable ([BureauxEcran]) -> Valeur?
    ) async -> Issue<Valeur> {
        var restantes = max(1, Int((delai / pas).rounded(.up)))
        while true {
            if let valeur = trouver(espaces.lire()) {
                return .vu(valeur)
            }
            guard !Task.isCancelled else { return .annule }
            guard restantes > 0 else { return .pasVu }
            restantes -= 1
            await attendre(pas)
        }
    }

    func noterReussite(
        _ genre: OperationBureauxNotee.Genre,
        _ texte: String,
        depuis debut: ContinuousClock.Instant
    ) {
        derniere = OperationBureauxNotee(genre: genre, voie: .pont)
        _ = disjoncteur.noter(arrivees: 1)
        journal("pont : \(texte) en \(Self.texte(ContinuousClock.now - debut))")
    }

    /// L'ordre attendu est arrivé après le délai : le pont a répondu, l'échec compté ne compte plus. S'il avait
    /// coupé le pont (deuxième échec de suite), le pont est remis en jeu.
    func noterRangementTardif() {
        derniere = OperationBureauxNotee(genre: .rangement, voie: .pont)
        if disjoncteur.coupe {
            disjoncteur.rearmer()
            journal("pont des bureaux remis en jeu : rangement arrivé en retard")
        } else {
            _ = disjoncteur.noter(arrivees: 1)
        }
    }

    /// Note l'échec du pont ; rend la raison du secours.
    func noterEchec(_ detail: String) -> String {
        if disjoncteur.noter(arrivees: 0) {
            journal("pont des bureaux : \(Disjoncteur.seuil) échecs de suite, Mission Control seul pour la session")
        }
        return "pont sans effet, \(detail)"
    }

    /// Mission Control va faire l'opération à la place du pont.
    private func noterSecours(_ genre: OperationBureauxNotee.Genre, raison: String) {
        derniere = OperationBureauxNotee(genre: genre, voie: .missionControl(raison))
        journal("\(genre.rawValue) par Mission Control (\(raison))")
    }

    /// Ni le pont ni Mission Control : l'échec est signalé tel quel.
    func noterSansSecours(_ genre: OperationBureauxNotee.Genre, raison: String) {
        derniere = OperationBureauxNotee(genre: genre, voie: .echec(raison))
        journal("\(genre.rawValue) en échec, sans secours (\(raison))")
    }

    /// Avant le secours : Mission Control constaté indisponible sur ce macOS dirait l'opération impossible
    /// (bulle et éléments grisés), alors que le pont reste en jeu. L'échec reste alors passager.
    private func preparerSecours(_ genre: OperationBureauxNotee.Genre, raison: String) throws(ErreurBureaux) {
        guard !pontEnJeu || secours.voie != .indisponible else {
            noterSansSecours(genre, raison: "\(raison) ; Mission Control indisponible sur cette version de macOS")
            throw .pontSansEffet
        }
        noterSecours(genre, raison: raison)
    }

    /// Durée en millisecondes entières (« 12 ms »).
    static func texte(_ duree: Duration) -> String {
        "\(Int((duree / .milliseconds(1)).rounded())) ms"
    }

    // MARK: - Diagnostic

    var ligneVoie: String? {
        let etat = if let raison = pont.indisponibilite {
            "INDISPONIBLE (\(raison))"
        } else if disjoncteur.coupe {
            "écarté pour la session (\(Disjoncteur.seuil) échecs de suite, Mission Control seul jusqu'au prochain "
                + "lancement)"
        } else {
            "disponible"
        }
        let operation = derniere.map { derniere in
            let voie = switch derniere.voie {
            case .pont: "par le pont"
            case let .missionControl(raison): "par Mission Control (\(raison))"
            case let .echec(raison): "en échec (\(raison))"
            }
            return "\(derniere.genre.rawValue) \(voie)"
        } ?? "aucune"
        let missionControl = pontEnJeu && secours.voie == .indisponible
            ? " ; Mission Control indisponible sur cette version de macOS" : ""
        return "Bureaux par le pont : \(etat) ; dernière opération : \(operation)\(missionControl)"
    }
}

/// Création, fermeture ou rangement demandés à `GestionParPont`, et la voie prise (ligne de diagnostic).
struct OperationBureauxNotee: Equatable {
    enum Genre: String {
        case creation = "création"
        case fermeture
        case rangement
    }

    enum Voie: Equatable {
        case pont
        /// Pourquoi Mission Control.
        case missionControl(String)
        /// Ni l'un ni l'autre, et pourquoi.
        case echec(String)
    }

    let genre: Genre
    let voie: Voie
}
