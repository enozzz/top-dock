import CoreGraphics
import Foundation

/// « Regrouper les fenêtres d'une même app » : des clics répétés sur une icône réunie passent d'une
/// fenêtre de l'app à la suivante, en boucle. Premier clic (l'app n'est pas au premier plan) : sa
/// fenêtre la plus récente ; clics suivants : la fenêtre qui suit celle qui est en tête.
///
/// L'ordre du cycle est retenu d'un clic à l'autre : l'usage récent change à chaque fenêtre amenée
/// devant, et le suivre ferait aller et venir entre les deux mêmes fenêtres. Logique pure.
enum CycleReunies {
    /// Une icône réunie : son écran, son bureau (sa pastille) et son app.
    struct Cle: Hashable {
        let ecran: String
        let bureau: UInt64
        let pid: pid_t
    }

    /// Un clic plus proche que ça du précédent part de la fenêtre demandée par celui-ci : elle n'est
    /// peut-être pas encore devant.
    static let delaiDemande: TimeInterval = 1

    /// Ordre retenu du dernier cycle, et la dernière fenêtre demandée.
    struct Memoire: Equatable {
        let cle: Cle
        var ordre: [CGWindowID]
        var demandee: CGWindowID?
        var quand: Date?
    }

    /// L'icône est celle de l'app au premier plan : son app est devant, et la fenêtre la plus en avant
    /// de cette app (`premiereDeLApp`) est l'une des siennes, pas une fenêtre d'un autre écran.
    static func iconeDevant(
        _ membres: [CGWindowID],
        pid: pid_t,
        pidDevant: pid_t?,
        premiereDeLApp: CGWindowID?
    ) -> Bool {
        guard pid == pidDevant, let premiereDeLApp else { return false }
        return membres.contains(premiereDeLApp)
    }

    /// `membres` : fenêtres de l'icône, la plus récente d'abord (`ContenuPastille.reunies`) ;
    /// `appDevant` : son app est au premier plan ; `ordreAffichees` : fenêtres affichées, de la plus en
    /// avant à la plus en arrière (CGWindowList). Rend la fenêtre à amener devant et la mémoire à garder.
    static func suivante(
        _ membres: [CGWindowID],
        cle: Cle,
        appDevant: Bool,
        ordreAffichees: [CGWindowID],
        memoire: Memoire?,
        maintenant: Date = Date()
    ) -> (fenetre: CGWindowID, memoire: Memoire)? {
        guard let plusRecente = membres.first else { return nil }
        let meme = memoire?.cle == cle ? memoire : nil
        let enCours = meme.flatMap { connue -> CGWindowID? in
            guard let demandee = connue.demandee, let quand = connue.quand, membres.contains(demandee),
                  maintenant.timeIntervalSince(quand) < delaiDemande
            else {
                return nil
            }
            return demandee
        }
        let garder = { (fenetre: CGWindowID, ordre: [CGWindowID]) in
            (fenetre, Memoire(cle: cle, ordre: ordre, demandee: fenetre, quand: maintenant))
        }
        guard appDevant || enCours != nil else {
            return garder(plusRecente, membres)
        }
        // Ordre retenu : les fenêtres encore là, dans leur ordre, puis les nouvelles.
        let retenu = meme?.ordre.filter { membres.contains($0) } ?? []
        let ordre = retenu + membres.filter { !retenu.contains($0) }
        let enTete = enCours ?? ordreAffichees.first { membres.contains($0) }
        guard let enTete, let rang = ordre.firstIndex(of: enTete) else {
            return garder(plusRecente, ordre)
        }
        return garder(ordre[(rang + 1) % ordre.count], ordre)
    }
}
