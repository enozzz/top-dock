import AppKit

/// Fin d'un changement de bureau qui emporte la fenêtre tenue.
enum FinEmportee: Equatable, Sendable {
    /// Arrivé sur le bureau voulu.
    case arrivee(bureau: UInt64, ecran: String)
    /// Abandonné (raccourci sans effet ou désactivé, souris partie, bouton relâché, demande annulée).
    case abandon
}

/// Changement de bureau qui emporte la fenêtre tenue (glissement d'une fenêtre sur une pastille).
@MainActor
protocol ServiceBasculeEmportee: AnyObject {
    /// Faux si les raccourcis « bureau à gauche / à droite » de macOS sont désactivés : rien ne
    /// pourrait partir.
    var disponible: Bool { get }
    /// Ligne de `--diagnostic` sur les raccourcis utilisés.
    var ligneDiagnostic: String { get }
    /// Ce qu'a fait la dernière demande (pas envoyés, arrivée ou raison de l'abandon), pour `--diagnostic`.
    var dernierConstat: String? { get }
    /// Appelé à la fin d'un changement (arrivée ou abandon).
    var fin: ((FinEmportee) -> Void)? { get set }
    /// Va au bureau `cible` de l'écran `ecran` (la souris doit être sur cet écran) ; la dernière
    /// demande l'emporte.
    func aller(vers cible: UInt64, ecran: String)
    /// Abandonne le changement en cours ; le glissement suivant repart de zéro.
    func arreter()
}

extension ServiceBasculeEmportee {
    var dernierConstat: String? {
        nil
    }
}

/// Raccourci « bureau à gauche / à droite » de l'utilisateur, un bureau à la fois. Mesuré sur macOS 27
/// (fenêtre de test tenue par des événements simulés, puis `iss_switch_to_index_at_point`
/// ou Ctrl + flèche) : pendant qu'une fenêtre est tenue, le balayage imité d'ISS est ignoré (rien ne
/// part, même au relâchement), alors que Ctrl + flèche change de bureau en emportant la fenêtre, en
/// 275 ms environ par bureau. Un second appui envoyé pendant l'animation est perdu : on attend
/// l'arrivée avant le suivant.
///
/// Avant chaque pas, `peutContinuer` vérifie que la souris est sur l'écran visé et le bouton gauche
/// enfoncé : un raccourci n'est jamais envoyé à l'app tenue après coup. Raccourcis désactivés : rien
/// n'est envoyé. Un appui resté sans effet arrête tout jusqu'au glissement suivant.
@MainActor
final class BasculeEmportee: ServiceBasculeEmportee {
    private let clavier: ClavierBureaux
    private let espaces: SourceEspaces
    private let peutContinuer: @MainActor (String) -> Bool
    /// Pourquoi `peutContinuer` a refusé (pour `--diagnostic`), lu seulement dans ce cas.
    private let motifArret: @MainActor (String) -> String
    /// Attend que le bureau affiché de l'écran ne soit plus celui donné ; faux après le délai.
    private let attendreArrivee: @MainActor (String, UInt64) async -> Bool
    private var cible: (bureau: UInt64, ecran: String)?
    private var tache: Task<Void, Never>?
    /// Numéro de la boucle en cours : une boucle annulée qui se termine n'efface pas la suivante.
    private var generation = 0
    /// Un appui est resté sans effet pendant ce glissement : plus rien jusqu'à `arreter`.
    private var epuise = false
    private(set) var dernierConstat: String?

    var fin: ((FinEmportee) -> Void)?

    init(
        clavier: ClavierBureaux,
        espaces: SourceEspaces,
        peutContinuer: @escaping @MainActor (String) -> Bool,
        motifArret: @escaping @MainActor (String) -> String = { _ in "bouton relâché ou souris hors de l'écran" },
        attendreArrivee: @escaping @MainActor (String, UInt64) async -> Bool
    ) {
        self.clavier = clavier
        self.espaces = espaces
        self.peutContinuer = peutContinuer
        self.motifArret = motifArret
        self.attendreArrivee = attendreArrivee
    }

    /// Version branchée sur macOS : la souris sur l'écran visé et le bouton gauche enfoncé, l'arrivée
    /// signalée par `activeSpaceDidChange` (avec une lecture de secours toutes les 100 ms).
    static func systeme(espaces: SourceEspaces, ecrans: EcransSysteme) -> BasculeEmportee {
        let attente = AttenteBureau(espaces: espaces)
        return BasculeEmportee(
            clavier: ClavierSysteme(),
            espaces: espaces,
            peutContinuer: { identifiant in
                empechement(identifiant, bouton: NSEvent.pressedMouseButtons & 1 != 0, ecrans: ecrans) == nil
            },
            motifArret: { identifiant in
                empechement(identifiant, bouton: NSEvent.pressedMouseButtons & 1 != 0, ecrans: ecrans) ?? "aucun"
            },
            attendreArrivee: { ecran, actif in await attente.attendre(ecran: ecran, depuis: actif) }
        )
    }

    /// Ce qui empêche un pas vers l'écran `identifiant` : bouton gauche relâché (selon
    /// `NSEvent.pressedMouseButtons`), écran disparu ou souris ailleurs ; `nil` si rien.
    static func empechement(_ identifiant: String, bouton: Bool, ecrans: EcransSysteme) -> String? {
        guard bouton else { return "bouton gauche relâché selon NSEvent.pressedMouseButtons" }
        guard let ecran = ecrans.ecrans.first(where: { $0.identifiant == identifiant }) else {
            return "écran \(identifiant) introuvable"
        }
        let souris = ecrans.souris
        guard BarresController.contient(ecran.cadre, souris) else {
            return String(format: "souris hors de l'écran (x %.1f y %.1f, repère d'AppKit)", souris.x, souris.y)
        }
        return nil
    }

    var disponible: Bool {
        clavier.raccourcis().utilisables
    }

    var ligneDiagnostic: String {
        clavier.raccourcis().ligneDiagnostic
    }

    /// Changement en cours (pour les tests).
    var enCours: Bool {
        tache != nil
    }

    func aller(vers cible: UInt64, ecran: String) {
        guard !epuise else {
            dernierConstat = "bureau \(cible) refusé : un raccourci est resté sans effet pendant ce glissement"
            fin?(.abandon)
            return
        }
        self.cible = (cible, ecran)
        dernierConstat = "vers le bureau \(cible) de \(ecran)"
        // La boucle en cours lit toujours la dernière cible.
        guard tache == nil else { return }
        // Une seule relecture des raccourcis sur disque pour tout l'emport.
        clavier.relire()
        generation += 1
        let numero = generation
        tache = Task { [weak self] in
            let resultat = await self?.avancer() ?? .abandon
            guard let self, generation == numero else { return }
            tache = nil
            fin?(resultat)
        }
    }

    func arreter() {
        // La boucle annulée ne signale plus rien.
        generation += 1
        tache?.cancel()
        tache = nil
        cible = nil
        epuise = false
    }

    /// Un pas vers la cible, puis l'attente de l'arrivée, jusqu'à la cible.
    private func avancer() async -> FinEmportee {
        while !Task.isCancelled, let (bureau, ecran) = cible {
            guard let bureaux = espaces.lire().pour(ecran), let arrivee = bureaux.index(de: bureau),
                  let depart = bureaux.index(de: bureaux.actif)
            else {
                return abandonner("bureau \(bureau) ou bureau affiché introuvable sur \(ecran)")
            }
            guard depart != arrivee else {
                cible = nil
                noter("arrivé sur le bureau \(bureau)")
                return .arrivee(bureau: bureau, ecran: ecran)
            }
            let raccourcis = clavier.raccourcis()
            guard let raccourci = arrivee > depart ? raccourcis.droite : raccourcis.gauche else {
                return abandonner("raccourci désactivé")
            }
            guard peutContinuer(ecran) else {
                return abandonner("\(motifArret(ecran)), avant \(raccourci.description)")
            }
            clavier.envoyer(raccourci)
            noter("\(raccourci.description) envoyé depuis le bureau \(bureaux.actif)")
            let arrive = await attendreArrivee(ecran, bureaux.actif)
            guard !Task.isCancelled else { return .abandon }
            guard arrive else {
                epuise = true
                return abandonner("\(raccourci.description) sans effet : toujours sur le bureau \(bureaux.actif)")
            }
        }
        return .abandon
    }

    private func abandonner(_ raison: String) -> FinEmportee {
        cible = nil
        noter("abandon : \(raison)")
        return .abandon
    }

    /// Ajoute une étape au constat de la demande en cours (quelques pas au plus).
    private func noter(_ etape: String) {
        dernierConstat = [dernierConstat, etape].compactMap(\.self).joined(separator: " → ")
    }
}

/// Attente de l'arrivée sur un autre bureau : réveillée par `activeSpaceDidChange`, avec une lecture
/// de secours toutes les 100 ms, au plus `attenteMax`. Chaque attente a son propre réveil ; une
/// annulation réveille tout de suite.
@MainActor
final class AttenteBureau {
    private let espaces: SourceEspaces
    private let attenteMax: Duration
    private let secours: Duration

    init(espaces: SourceEspaces, attenteMax: Duration = .milliseconds(800), secours: Duration = .milliseconds(100)) {
        self.espaces = espaces
        self.attenteMax = attenteMax
        self.secours = secours
    }

    func attendre(ecran: String, depuis actif: UInt64) async -> Bool {
        // Réveil de l'étape en cours de cette attente, remplacé à chaque étape.
        let courant = ReveilCourant()
        let observateur = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { _ in
            courant.reveiller()
        }
        defer { NSWorkspace.shared.notificationCenter.removeObserver(observateur) }
        let limite = ContinuousClock.now + attenteMax
        while ContinuousClock.now < limite {
            if let lu = espaces.lire().pour(ecran)?.actif, lu != actif {
                return true
            }
            await dormir(min(secours, limite - ContinuousClock.now), courant: courant)
            guard !Task.isCancelled else { return false }
        }
        guard let lu = espaces.lire().pour(ecran)?.actif else { return false }
        return lu != actif
    }

    /// Jusqu'à la notification, la fin de `duree` ou l'annulation de la tâche.
    private func dormir(_ duree: Duration, courant: ReveilCourant) async {
        let reveil = Reveil()
        courant.remplacer(par: reveil)
        let minuterie = Task {
            try? await Task.sleep(for: duree)
            // Minuterie annulée (réveil déjà fait) : rien de plus.
            guard !Task.isCancelled else { return }
            reveil.reveiller()
        }
        await withTaskCancellationHandler {
            await reveil.attendre()
        } onCancel: {
            reveil.reveiller()
        }
        minuterie.cancel()
    }
}

/// Un réveil à usage unique, déclenchable depuis n'importe quel fil, une seule fois ; déclenché avant
/// l'attente, celle-ci ne dort pas.
final class Reveil: @unchecked Sendable {
    private let verrou = NSLock()
    private var continuation: CheckedContinuation<Void, Never>?
    private var fait = false

    func attendre() async {
        await withCheckedContinuation { (suite: CheckedContinuation<Void, Never>) in
            let deja = verrou.withLock {
                if fait {
                    return true
                }
                continuation = suite
                return false
            }
            if deja {
                suite.resume()
            }
        }
    }

    func reveiller() {
        let suite = verrou.withLock { () -> CheckedContinuation<Void, Never>? in
            guard !fait else { return nil }
            fait = true
            let suite = continuation
            continuation = nil
            return suite
        }
        suite?.resume()
    }
}

/// Réveil de l'étape en cours d'une attente (pour la notification de macOS).
final class ReveilCourant: @unchecked Sendable {
    private let verrou = NSLock()
    private var reveil: Reveil?

    func remplacer(par reveil: Reveil) {
        verrou.withLock { self.reveil = reveil }
    }

    func reveiller() {
        verrou.withLock { reveil }?.reveiller()
    }
}
