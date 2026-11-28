import AppKit

/// Ce dont le glisser-déposer dans la barre a besoin. Sans lui, un clic est traité dès l'appui, comme
/// avant, et rien ne se glisse.
@MainActor
struct DependancesDepot {
    var rangement: ServiceRangementFenetres
    var echap: SurveillanceEchap

    static func systeme(
        espaces: SourceEspaces,
        bascule: ServiceBascule,
        actions: ActionsFenetres
    ) -> DependancesDepot {
        DependancesDepot(
            rangement: RangementFenetresAX.systeme(espaces: espaces, bascule: bascule, actions: actions),
            echap: EchapCGEventTap()
        )
    }
}
