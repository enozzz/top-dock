import AppKit

/// Une app du groupe à dupliquer : l'une de ses fenêtres du groupe, et si elle est sur le bureau affiché
/// (elle passe alors devant avant l'ordre, comme « Nouvelle fenêtre » ; ailleurs, rien ne bascule).
struct AppADupliquer: Equatable {
    let fenetre: Fenetre
    let nom: String
    let surBureauAffiche: Bool
}

/// Ce qu'une duplication a donné.
struct BilanDuplication: Equatable {
    /// Nouvelles fenêtres repérées, dans l'ordre des apps.
    var nouvelles: [Fenetre] = []
    /// Apps sans « Nouvelle fenêtre » (ni élément de menu, ni ⌘N), sautées.
    var sansNouvelleFenetre: [String] = []
    /// Apps qui n'ont montré aucune nouvelle fenêtre avant l'échéance.
    var sansReponse: [String] = []
    /// Arrêtée (Échap, appui ailleurs, barres masquées, écran retiré) avant la dernière app.
    var arretee = false
}

/// Duplication d'un groupe : une nouvelle fenêtre de chaque app, sur le bureau affiché, par la voie de
/// « Nouvelle fenêtre » (`ChoixNouvelleFenetre`, `MenusApps`). Une app à la fois : toutes les fenêtres
/// de son processus (tous bureaux, `FenetresSysteme.toutes`) sont relevées juste avant l'ordre, puis les
/// fenêtres affichées relues tous les `pas` jusqu'à ce qu'une nouvelle apparaisse, `echeance` au plus
/// (CGWindowList, hors du fil principal). `arret` est relu entre deux apps. Rien ne tourne après.
@MainActor
struct DuplicationGroupe {
    let menusApps: MenusApps
    let fenetres: FenetresSysteme
    let actions: ActionsFenetres
    let attendre: @MainActor (Duration) async throws -> Void
    var arret: @MainActor () -> Bool = { false }
    /// Jeton des mises au premier plan, lu au choix de « Dupliquer » (sinon au début de `dupliquer`).
    var jeton: UInt64?
    var pas: Duration = .milliseconds(100)
    var echeance: Duration = .seconds(3)
    /// Après la mise au premier plan, le temps que l'app la prenne (comme « Nouvelle fenêtre »).
    var pause: Duration = .milliseconds(200)

    /// Une fenêtre par app (processus), dans l'ordre du groupe.
    static func uneParApp(_ fenetres: [Fenetre]) -> [Fenetre] {
        var vus = Set<pid_t>()
        return fenetres.filter { vus.insert($0.pid).inserted }
    }

    /// Fenêtres d'app de ce processus qui n'étaient pas là avant, dans l'ordre lu.
    nonisolated static func nouvelles(
        avant: Set<CGWindowID>,
        apres: [DescriptionFenetre],
        pid: pid_t
    ) -> [CGWindowID] {
        apres.filter { $0.pid == pid && $0.estFenetreDApp && !avant.contains($0.id) }.map(\.id)
    }

    func dupliquer(_ apps: [AppADupliquer]) async -> BilanDuplication {
        var bilan = BilanDuplication()
        // Jeton du choix « Dupliquer » : un clic ailleurs ensuite abandonne ses mises au premier plan.
        let jeton = jeton ?? actions.jetonPremierPlan
        for app in apps {
            guard !Task.isCancelled, !arret(), !bilan.arretee else {
                bilan.arretee = true
                break
            }
            await dupliquer(app, jeton: jeton, bilan: &bilan)
        }
        return bilan
    }

    private func dupliquer(_ app: AppADupliquer, jeton: UInt64, bilan: inout BilanDuplication) async {
        let pid = app.fenetre.pid
        let (menusApps, fenetres) = (menusApps, fenetres)
        guard let moyen = await Task.detached(operation: { ChoixNouvelleFenetre.choisir(dans: menusApps, pid: pid) })
            .value
        else {
            bilan.sansNouvelleFenetre.append(app.nom)
            return
        }
        if app.surBureauAffiche {
            actions.mettreAuPremierPlan(app.fenetre, jeton: jeton)
            // Faite hors du fil principal : terminée avant la pause, l'ordre « Nouvelle fenêtre » la suit.
            await actions.terminerActions()
            do {
                try await attendre(pause)
            } catch {
                bilan.arretee = true
                return
            }
        }
        // Juste avant l'ordre : une fenêtre ouverte entre-temps par l'utilisateur n'est pas prise.
        let avant = await Task.detached { Set(fenetres.toutes(de: pid).map(\.id)) }.value
        guard !Task.isCancelled else {
            bilan.arretee = true
            return
        }
        guard await Task.detached(operation: { menusApps.ouvrir(moyen, pid: pid) }).value != nil else {
            bilan.sansNouvelleFenetre.append(app.nom)
            return
        }
        var trouvees: [CGWindowID] = []
        var ecoule = Duration.zero
        while trouvees.isEmpty, ecoule < echeance {
            do {
                try await attendre(pas)
            } catch {
                bilan.arretee = true
                return
            }
            ecoule += pas
            trouvees = await Task.detached { Self.nouvelles(avant: avant, apres: fenetres.affichees(), pid: pid) }.value
        }
        if trouvees.isEmpty {
            bilan.sansReponse.append(app.nom)
        } else {
            bilan.nouvelles += trouvees.map { Fenetre(id: $0, pid: pid, bundle: app.fenetre.bundle) }
        }
    }

    static let duplicationArretee = String(localized: "Duplication arrêtée", comment: "Group duplication stopped")

    /// Message de fin ; `nom` : le nouveau groupe, s'il y en a un (deux nouvelles fenêtres au moins).
    static func message(_ bilan: BilanDuplication, nom: String?) -> Message {
        let ouvertes = EtatGroupes.fenetres(bilan.nouvelles.count)
        var parties: [String] = []
        if bilan.arretee {
            let nombre = bilan.nouvelles.count
            parties.append(nombre == 0 ? Self.duplicationArretee : String(
                localized: "Duplication arrêtée : \(nombre) fenêtres déjà ouvertes",
                comment: "Group duplication stopped; count of new windows already opened (plural variations)"
            ))
        } else if let nom {
            parties.append(String(
                localized: "\(nom) créé, \(ouvertes)",
                comment: "Group duplicated: new group name, then its window count (e.g. 3 windows)"
            ))
        } else if bilan.nouvelles.count == 1 {
            parties.append(String(
                localized: "1 nouvelle fenêtre ouverte, pas de groupe pour une seule fenêtre",
                comment: "Group duplication: only one new window, so no group was made"
            ))
        } else {
            parties.append(String(localized: "Aucune nouvelle fenêtre ouverte", comment: "Group duplication result"))
        }
        if !bilan.sansNouvelleFenetre.isEmpty {
            let apps = bilan.sansNouvelleFenetre.joined(separator: ", ")
            parties.append(String(
                localized: "sans « Nouvelle fenêtre » : \(apps)",
                comment: "Apps skipped because they have no New Window command; follows « ; »"
            ))
        }
        if !bilan.sansReponse.isEmpty {
            let apps = bilan.sansReponse.joined(separator: ", ")
            parties.append(String(
                localized: "pas de nouvelle fenêtre vue : \(apps)",
                comment: "Apps whose new window never appeared; follows « ; »"
            ))
        }
        let complet = nom != nil && !bilan.arretee && bilan.sansNouvelleFenetre.isEmpty && bilan.sansReponse.isEmpty
        return Message(texte: parties.joined(separator: " ; "), bulle: !complet)
    }
}

// MARK: - Dupliquer un groupe

extension BarresController {
    static let arretDuplication = String(
        localized: "Duplication arrêtée après l'app en cours",
        comment: "Shown while stopping a group duplication: it stops after the current app"
    )
    static let duplicationSansArrivee = String(
        localized: "Duplication annulée : le bureau affiché n'est pas arrivé",
        comment: "Group duplication cancelled: the switch to the desktop (Space) did not complete"
    )

    /// Pourquoi « Dupliquer le groupe » est grisé, ou `nil`.
    var refusDuplication: String? {
        guard dependances.menusApps?.autorise == true else { return MenusContextuels.sansAccessibilite }
        return refusOperationGroupe
    }

    /// « Dupliquer le groupe » : le survol s'arrête (on revient au bureau de départ, le bureau affiché),
    /// puis, à l'arrivée, une nouvelle fenêtre de chaque app du groupe s'ouvre, une app à la fois ; deux
    /// nouvelles fenêtres ou plus forment un nouveau groupe, « Travail copie ». Une app sans « Nouvelle
    /// fenêtre » est sautée, avec un message. C'est une opération comme un rangement (`geste.operation`) :
    /// Échap, un appui ailleurs, l'écran retiré ou les barres masquées l'arrêtent entre deux apps, et elle
    /// exclut les autres.
    func dupliquerGroupe(_ id: UUID, identifiant: String) {
        guard actif, refusDuplication == nil, let menusApps = dependances.menusApps,
              let groupe = etatGroupes.groupe(id: id), barres[identifiant] != nil,
              let destination = quitterSurvolPourBureaux(identifiant)
        else {
            return
        }
        groupesBarres.duplication = id
        var duplication = DuplicationGroupe(
            menusApps: menusApps,
            fenetres: dependances.fenetres,
            actions: dependances.actions,
            attendre: dependances.attendre
        )
        duplication.arret = { [weak self] in self?.geste.arretDemande ?? true }
        duplication.jeton = dependances.actions.jetonPremierPlan
        let nom = etatGroupes.nomCopie(de: groupe.nom)
        geste.arretDemande = false
        geste.arretDur = false
        geste.messageArret = Self.arretDuplication
        geste.ecranOperation = identifiant
        geste.operation = Task { [weak self] in
            let message = await self?.executerDuplication(
                groupe,
                duplication: duplication,
                nom: nom,
                ecran: identifiant,
                bureau: destination
            )
            self?.groupesBarres.duplication = nil
            self?.finOperation(message)
        }
        surveiller()
    }

    private func executerDuplication(
        _ groupe: GroupeFenetres,
        duplication: DuplicationGroupe,
        nom: String,
        ecran: String,
        bureau: UInt64
    ) async -> Message? {
        guard await attendreArrivee(bureau, ecran: ecran) else {
            // Barres masquées, Échap ou écran retiré pendant l'attente : c'est un arrêt, pas un échec.
            let arretee = Task.isCancelled || !actif || geste.arretDemande
            let texte = arretee ? DuplicationGroupe.duplicationArretee : Self.duplicationSansArrivee
            return Message(texte: texte, bulle: true)
        }
        guard !Task.isCancelled, actif else { return nil }
        let bilan = await duplication.dupliquer(appsADupliquer(groupe, ecran: ecran, bureau: bureau))
        var cree: String?
        if actif, bilan.nouvelles.count >= EtatGroupes.minimumMembres,
           let copie = dependances.groupes?.creer(bilan.nouvelles, nom: nom)
        {
            // La copie reprend la couleur du groupe (celle qu'il a encore à la fin, s'il existe).
            let couleur = etatGroupes.groupe(id: groupe.id)?.couleur ?? groupe.couleur
            if couleur != .automatique {
                dependances.groupes?.colorer(copie.id, en: couleur)
            }
            cree = copie.nom
        }
        return DuplicationGroupe.message(bilan, nom: cree)
    }

    /// Une app par processus du groupe, avec son nom, et si l'une de ses fenêtres du groupe est sur le
    /// bureau affiché de cet écran.
    func appsADupliquer(_ groupe: GroupeFenetres, ecran: String, bureau: UInt64) -> [AppADupliquer] {
        let localisees = localiser(groupe, ecran: ecran)
        let fenetres = localisees.map(\.fenetre)
        return DuplicationGroupe.uneParApp(fenetres).map { fenetre in
            let surBureau = localisees
                .first { $0.fenetre.pid == fenetre.pid && $0.ecran == ecran && $0.bureau == bureau }
            return AppADupliquer(
                fenetre: surBureau?.fenetre ?? fenetre,
                nom: dependances.actions.nomApp(fenetre.pid) ?? fenetre.bundle,
                surBureauAffiche: surBureau != nil
            )
        }
    }
}
