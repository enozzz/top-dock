import Foundation

/// Groupes de fenêtres : un groupe vit sur un seul bureau (`BureauxGroupes`).
extension Coordinateur {
    /// Les groupes ne comptent rien pendant l'attente des écrans stables (réveil, écrans changés), ni 2 s
    /// après.
    static let suiviSuspenduApresReconstruction: Double = 2

    /// Le service des groupes, branché sur l'index : chaque lecture en fait sortir les fenêtres parties
    /// ailleurs ; un déplacement est confirmé par les bureaux de la fenêtre selon macOS.
    static func groupes(adaptateurs: AdaptateursSysteme, index: IndexFenetres) -> Groupes {
        let espaces = adaptateurs.espaces
        let groupes = Groupes(
            memoire: adaptateurs.memoireGroupes,
            processus: ProcessusSysteme(),
            bureauxDe: { espaces.bureaux(deLaFenetre: $0) }
        )
        brancher(groupes, sur: index)
        return groupes
    }

    static func brancher(_ groupes: ServiceGroupes, sur index: IndexFenetres) {
        index.apresLecture = { [weak groupes] lecture in groupes?.suivreBureaux(lecture) }
    }
}
