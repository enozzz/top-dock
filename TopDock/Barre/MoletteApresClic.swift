import Foundation

/// Coups de molette involontaires autour d'un clic du milieu : la molette est le bouton, et l'enfoncer la fait
/// souvent tourner d'un cran, qui ferait défiler les aperçus ou la barre. Ce qu'elle envoie pendant `duree` après
/// l'appui est ignoré ; un défilement adouci, qui étale ce cran sur plusieurs événements rapprochés, l'est jusqu'à
/// ce qu'il s'arrête, `dureeMax` au plus. Partagé par les barres et leurs aperçus.
@MainActor
final class MoletteApresClic {
    static let duree: TimeInterval = 0.5
    /// Deux événements plus rapprochés que cela sont le même coup de molette.
    static let suite: TimeInterval = 0.12
    static let dureeMax: TimeInterval = 1

    private var appui: Date?
    private var dernierIgnore: Date?

    func noterClic(a date: Date) {
        appui = date
        dernierIgnore = nil
    }

    /// Le défilement reçu à `date` vient de ce clic : à ignorer.
    func ignore(a date: Date) -> Bool {
        guard let appui else { return false }
        let depuis = date.timeIntervalSince(appui)
        let memeCoup = dernierIgnore.map { date.timeIntervalSince($0) <= Self.suite } ?? false
        guard depuis >= 0, depuis <= Self.duree || memeCoup && depuis <= Self.dureeMax else {
            self.appui = nil
            dernierIgnore = nil
            return false
        }
        dernierIgnore = date
        return true
    }
}
