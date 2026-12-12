import Foundation

/// Bureaux de chaque écran lus une fois pour le survol des logos et des pastilles, puis gardés jusqu'à la
/// redisposition suivante (bureaux, fenêtres, mesures : elle pose ceux qu'elle lit), la sortie de la souris des
/// pastilles, ou au plus `duree`.
/// Pendant la loupe, une lecture de SkyLight attend le serveur de fenêtres occupé à dessiner la barre (plusieurs
/// millisecondes) : les aperçus qui montrent d'autres bureaux la refaisaient à chaque logo traversé, et la loupe
/// perdait des images. Logique pure : l'horloge et la lecture sont données.
struct EspacesSurvol {
    /// Âge maximal d'une lecture gardée : un changement qu'aucune redisposition ne signale est vu au plus tard
    /// au logo suivant passé ce délai.
    static let duree: TimeInterval = 2

    private var lus: (espaces: [BureauxEcran], instant: Date)?

    /// Les bureaux gardés s'ils sont assez récents, sinon `lecture()`, gardée à son tour.
    mutating func lire(maintenant: Date, lecture: () -> [BureauxEcran]) -> [BureauxEcran] {
        if let lus, maintenant >= lus.instant, maintenant.timeIntervalSince(lus.instant) < Self.duree {
            return lus.espaces
        }
        let espaces = lecture()
        // Une lecture vide (SkyLight sans réponse) n'est pas gardée : la suivante réessaie.
        lus = espaces.isEmpty ? nil : (espaces, maintenant)
        return espaces
    }

    /// Des bureaux tout juste lus ailleurs (redisposition) : gardés à leur tour, sans nouvelle lecture.
    mutating func poser(_ espaces: [BureauxEcran], maintenant: Date) {
        lus = espaces.isEmpty ? nil : (espaces, maintenant)
    }

    /// La prochaine demande relit les bureaux.
    mutating func oublier() {
        lus = nil
    }
}
