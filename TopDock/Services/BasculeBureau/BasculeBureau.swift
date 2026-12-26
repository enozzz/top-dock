import AppKit

/// Change de bureau instantanément en envoyant un balayage de trackpad imité vers l'écran voulu,
/// vérifie l'arrivée et renvoie si besoin ; repli sur Ctrl + flèche.
///
/// Changement instantané par ISS (d'après InstantSpaceSwitcher, licence MIT).
@MainActor
final class BasculeBureau: ServiceBascule {
    struct Reglages: Sendable {
        /// Au plus un changement par intervalle ; les bureaux seulement traversés sont sautés.
        var intervalleMin: Duration = .milliseconds(100)
        /// Délai avant de vérifier qu'un changement est arrivé.
        var delaiVerification: Duration = .milliseconds(300)
        /// Écart entre deux lectures qui doivent concorder avant un renvoi : pendant une rafale,
        /// macOS signale des bureaux intermédiaires, et renvoyer depuis l'un d'eux dépasserait la cible.
        var delaiStabilite: Duration = .milliseconds(50)
        var essaisMax = 3
        /// Durée pendant laquelle la position prévue du repli Ctrl + flèche reste valable
        /// (l'animation de macOS n'a pas encore mis à jour le bureau affiché).
        var dureePrevisionFleches: Duration = .seconds(1)
    }

    private struct Prevision {
        let index: Int
        let date: ContinuousClock.Instant
    }

    private let commutateur: Commutateur
    private let espaces: SourceEspaces
    private let ecrans: EcransSysteme
    private let reglages: Reglages
    /// Attente et horloge : en temps réel, pilotées à la main dans les tests.
    private let dormir: @MainActor (Duration) async throws -> Void
    private let horloge: @MainActor () -> ContinuousClock.Instant

    /// Changement instantané disponible (sinon repli sur Ctrl + flèche).
    private(set) var instantane = false
    /// Prévenu de chaque changement envoyé, avant que macOS l'affiche : bureau visé et tous les bureaux de son écran.
    var envoye: ((_ cible: UInt64, _ bureauxEcran: Set<UInt64>) -> Void)?
    /// Renvois et replis, pour le journal d'activité.
    var journal: ((String) -> Void)?
    private var demandes: [String: UInt64] = [:]
    private var dernierEnvoi: [String: ContinuousClock.Instant] = [:]
    private var reports: [String: Task<Void, Never>] = [:]
    private var verifications: [String: Task<Void, Never>] = [:]
    private var previsionsFleches: [String: Prevision] = [:]
    private var observateur: NSObjectProtocol?

    init(
        commutateur: Commutateur,
        espaces: SourceEspaces,
        ecrans: EcransSysteme,
        reglages: Reglages = Reglages(),
        dormir: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        maintenant: @escaping @MainActor () -> ContinuousClock.Instant = { ContinuousClock.now }
    ) {
        self.commutateur = commutateur
        self.espaces = espaces
        self.ecrans = ecrans
        self.reglages = reglages
        self.dormir = dormir
        horloge = maintenant
    }

    func demarrer() {
        arreter()
        instantane = commutateur.preparer()
        observateur = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.commutateur.reinitialiserPredictions() }
        }
    }

    func arreter() {
        (Array(reports.values) + Array(verifications.values)).forEach { $0.cancel() }
        reports.removeAll()
        verifications.removeAll()
        demandes.removeAll()
        dernierEnvoi.removeAll()
        previsionsFleches.removeAll()
        if let observateur {
            NSWorkspace.shared.notificationCenter.removeObserver(observateur)
        }
        observateur = nil
    }

    func aller(vers cible: UInt64, ecran identifiant: String) {
        // La dernière demande l'emporte, même invalide : un envoi différé ne part pas vers l'ancienne cible.
        demandes[identifiant] = cible
        guard let ecran = ecrans.ecrans.first(where: { $0.identifiant == identifiant }),
              let bureaux = espaces.lire().pour(identifiant), let index = bureaux.index(de: cible)
        else {
            return
        }

        let maintenant = horloge()
        if let dernier = dernierEnvoi[identifiant], maintenant - dernier < reglages.intervalleMin {
            reporter(ecran: identifiant, attente: reglages.intervalleMin - (maintenant - dernier))
            return
        }

        // L'Accessibilité peut être accordée en cours de route : on retente la préparation (peu
        // coûteuse) tant que le changement instantané n'est pas disponible.
        if !instantane {
            instantane = commutateur.preparer()
        }
        guard instantane else {
            if replier(bureaux: bureaux, vers: index, ecran: identifiant) {
                envoye?(cible, Set(bureaux.tous.map(\.id)))
            }
            return
        }
        switch commutateur.allerA(index: index, ecran: ecran) {
        case .envoye:
            dernierEnvoi[identifiant] = maintenant
            verifier(cible: cible, ecran: ecran, essai: 1)
        case .dejaLa, .horsBornes:
            // Rien n'est parti : la demande suivante n'a pas à attendre.
            return
        case .echec:
            guard replier(bureaux: bureaux, vers: index, ecran: identifiant) else { return }
        }
        envoye?(cible, Set(bureaux.tous.map(\.id)))
    }

    func abandonner(ecran identifiant: String) {
        demandes[identifiant] = nil
        reports.removeValue(forKey: identifiant)?.cancel()
        verifications.removeValue(forKey: identifiant)?.cancel()
    }

    /// Survol très rapide : on va directement à la dernière demande quand l'intervalle est écoulé.
    private func reporter(ecran: String, attente: Duration) {
        guard reports[ecran] == nil else { return }
        let dormir = dormir
        reports[ecran] = Task { [weak self] in
            try? await dormir(attente)
            guard let self, !Task.isCancelled else { return }
            reports[ecran] = nil
            if let demande = demandes[ecran] {
                aller(vers: demande, ecran: ecran)
            }
        }
    }

    /// macOS ignore parfois un balayage envoyé pendant qu'un autre se termine : on vérifie et on renvoie
    /// tant que c'est toujours la dernière demande, une fois le bureau affiché stable ; après le dernier
    /// essai, repli sur Ctrl + flèche.
    private func verifier(cible: UInt64, ecran: Ecran, essai: Int) {
        let identifiant = ecran.identifiant
        verifications[identifiant]?.cancel()
        verifications[identifiant] = Task { [weak self] in
            guard let self else { return }
            try? await dormir(reglages.delaiVerification)
            guard !Task.isCancelled, demandes[identifiant] == cible,
                  let affiche = await bureauStable(ecran: identifiant), !Task.isCancelled, affiche.actif != cible,
                  let index = affiche.index(de: cible) else { return }
            // Chaque renvoi est annoncé comme le premier envoi : le bureau visé reste celui qu'on attend.
            guard essai < reglages.essaisMax else {
                if replier(bureaux: affiche, vers: index, ecran: identifiant) {
                    envoye?(cible, Set(affiche.tous.map(\.id)))
                }
                return
            }
            journal?("bureau \(cible) pas affiché : envoi \(essai + 1) sur \(reglages.essaisMax)")
            commutateur.oublierPredictions()
            if commutateur.allerA(index: index, ecran: ecran) == .envoye {
                envoye?(cible, Set(affiche.tous.map(\.id)))
                verifier(cible: cible, ecran: ecran, essai: essai + 1)
            }
        }
    }

    /// Bureaux de l'écran une fois deux lectures concordantes (le Dock a fini sa rafale).
    private func bureauStable(ecran: String) async -> BureauxEcran? {
        var precedent = espaces.lire().pour(ecran)
        for _ in 0 ..< 10 {
            try? await dormir(reglages.delaiStabilite)
            guard !Task.isCancelled else { return nil }
            let lu = espaces.lire().pour(ecran)
            if lu?.actif == precedent?.actif {
                return lu
            }
            precedent = lu
        }
        return precedent
    }

    /// Ctrl + flèche, en partant de la position prévue tant que l'animation de macOS n'a pas mis à jour
    /// le bureau affiché (sinon un survol rapide dépasserait la cible). macOS applique ce raccourci à
    /// l'écran sous la souris : partie sur un autre écran, c'est lui qui changerait de bureau. Rien n'est
    /// alors envoyé (faux).
    private func replier(bureaux: BureauxEcran, vers index: Int, ecran: String) -> Bool {
        let souris = ecrans.souris
        if let autre = ecrans.ecrans.first(where: {
            // Bord haut compris, bord bas exclu : deux écrans empilés ont la même ordonnée à leur frontière.
            $0.identifiant != ecran && NSMouseInRect(souris, $0.cadre, false)
        }) {
            journal?("repli Ctrl + flèche abandonné : souris sur l'écran \(autre.identifiant), pas sur \(ecran)")
            return false
        }
        let maintenant = horloge()
        let prevue = previsionsFleches[ecran]
            .flatMap { maintenant - $0.date < reglages.dureePrevisionFleches ? $0 : nil }
        guard let depart = prevue?.index ?? bureaux.index(de: bureaux.actif), depart != index else { return true }
        journal?("repli Ctrl + flèche : écran \(ecran), du rang \(depart) au rang \(index)")
        commutateur.fleches(de: depart, vers: index)
        previsionsFleches[ecran] = Prevision(index: index, date: maintenant)
        dernierEnvoi[ecran] = maintenant
        return true
    }
}
