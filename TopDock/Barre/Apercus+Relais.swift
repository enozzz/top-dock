import AppKit

/// De l'aperçu en taille réelle à la vraie fenêtre, une fois celle-ci choisie. Logique pure et durées.
enum RelaisReel {
    /// Entre deux lectures des fenêtres affichées : une image.
    static let pas: Duration = .milliseconds(16)
    /// Attente au plus, tant que l'app n'a pas répondu.
    static let limite: Duration = .milliseconds(1500)
    /// Attente au plus une fois la demande faite. Un dialogue de la même app peut rester devant sa fenêtre, qui
    /// est pourtant bien arrivée.
    static let apresDemande: Duration = .milliseconds(100)
    /// Avant ce délai, une demande de premier plan peut être celle d'un autre (le focus qui suit la souris d'un
    /// écran à l'autre) : celle de la fenêtre choisie part au plus 350 ms après le choix, son bureau à rejoindre
    /// d'abord.
    static let demandeDUnAutre: Duration = .milliseconds(400)
    /// L'aperçu s'efface sur la vraie fenêtre, dessous à la même place : l'ombre et la barre de titre, seules
    /// différences, ne sautent pas.
    static let fondu: Duration = .milliseconds(100)

    /// La fenêtre est affichée et aucune autre fenêtre d'app ne passe devant elle (`affichees` : de la plus en
    /// avant à la plus en arrière). Une fenêtre d'un autre écran, ou à côté d'elle, ne compte pas.
    static func estDevant(_ fenetre: CGWindowID, parmi affichees: [DescriptionFenetre]) -> Bool {
        guard let rang = affichees.firstIndex(where: { $0.id == fenetre }) else { return false }
        let cadre = affichees[rang].cadre
        return !affichees[..<rang].contains { $0.estFenetreDApp && $0.cadre.intersects(cadre) }
    }
}

// MARK: - De l'aperçu à la vraie fenêtre

/// Une fenêtre choisie (clic, mode sans clic) pendant qu'elle est montrée en taille réelle reste où elle est : les
/// aperçus se ferment, mais son image attend que la vraie fenêtre passe devant, dessous et à la même place, puis
/// s'efface sur elle. Retirée avec les aperçus, elle laissait voir ce qu'il y avait derrière le temps que le
/// bureau et l'app répondent (0,2 à 0,5 s) : la fenêtre disparaissait, puis revenait.
///
/// L'image passe à un second panneau (`reelRelais`) : les aperçus rouverts entre-temps ont le leur, et rien de ce
/// qui les ferme ne la retire. Une seule attente, finie dès que la fenêtre est là, 1,5 s au plus ; un clic dans une
/// barre, un survol qui mène à un autre bureau ou les barres cachées l'arrêtent (`arreterRelais`). Un clic sur
/// l'image ne va pas à la fenêtre qu'elle cache encore.
extension Apercus {
    /// À appeler avant de fermer les aperçus ; rien si cette fenêtre n'est pas celle montrée en taille réelle.
    func relayerReel(_ fenetre: CGWindowID) {
        guard reel.isVisible, reel.fenetre == fenetre else { return }
        arreterRelais()
        (reel, reelRelais) = (reelRelais, reel)
        reelRelais.ignoresMouseEvents = false
        let debut = dependances.maintenant()
        let demandes = dependances.actions.demandesPremierPlan
        let attendre = dependances.attendre
        tacheRelais = Task { [weak self] in
            let venue = await self?.attendreDevant(fenetre, demandes: demandes)
            guard let self, let venue, !Task.isCancelled else { return }
            let duree = Int(dependances.maintenant().timeIntervalSince(debut) * 1000)
            journal?("aperçus : fenêtre \(fenetre) gardée en taille réelle \(duree) ms, "
                + (venue ? "puis devant" : "pas vue devant"))
            reelRelais.effacer(RelaisReel.fondu)
            try? await attendre(RelaisReel.fondu)
            guard !Task.isCancelled else { return }
            tacheRelais = nil
            reelRelais.cacher()
        }
    }

    /// Plus rien à attendre : autre action, barres cachées, ou fenêtre qui ne viendra pas.
    func arreterRelais() {
        guard let tache = tacheRelais else { return }
        tache.cancel()
        tacheRelais = nil
        reelRelais.cacher()
    }

    /// Vrai dès que la fenêtre est devant ; faux si elle n'y est toujours pas une fois la demande faite, ou à la fin
    /// de l'attente. Les fenêtres sont lues hors du fil principal.
    private func attendreDevant(_ fenetre: CGWindowID, demandes: UInt64) async -> Bool {
        let fenetres = dependances.fenetres
        let actions = dependances.actions
        let debut = ContinuousClock.now
        let demande = DemandeFaite()
        var attenteDemande: Task<Void, Never>?
        while !Task.isCancelled {
            let devant = await Task.detached(priority: .userInitiated) {
                RelaisReel.estDevant(fenetre, parmi: fenetres.affichees())
            }.value
            if devant {
                return true
            }
            let maintenant = ContinuousClock.now
            if attenteDemande == nil, actions.demandesPremierPlan != demandes,
               maintenant >= debut + RelaisReel.demandeDUnAutre
            {
                attenteDemande = Task {
                    await actions.terminerActions()
                    demande.faite = .now
                }
            }
            let finDemande = demande.faite.map { $0 + RelaisReel.apresDemande }
            guard maintenant < min(debut + RelaisReel.limite, finDemande ?? debut + RelaisReel.limite) else {
                return false
            }
            do {
                try await dependances.attendre(RelaisReel.pas)
            } catch {
                break
            }
        }
        return false
    }

    /// La file des actions a fini la mise au premier plan demandée.
    @MainActor
    private final class DemandeFaite {
        var faite: ContinuousClock.Instant?
    }
}
