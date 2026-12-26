import CoreGraphics
import Foundation

/// Ce qu'un clic a demandé de fermer sans le fermer encore : fenêtres et bureaux restent en place, estompés, et un
/// autre clic dessus annule. Tout est fermé quand la souris a quitté la barre et les aperçus
/// (`BarresController+FermeturesEnAttente`). Logique pure.
struct FermeturesEnAttente: Equatable {
    /// Fenêtres à fermer, dans l'ordre des clics.
    private(set) var fenetres: [FenetreLocalisee] = []
    /// Bureaux à fermer, une fois ces fenêtres parties.
    private(set) var bureaux: [CaseBureau] = []
    /// Apps à quitter (identifiants de bundle), depuis leur icône de l'étagère : elle n'est pas une fenêtre.
    private(set) var apps: [String] = []
    /// Leurs fenêtres au moment du clic (celles d'une app qui garde sa place dans l'étagère), sans les réduites : une
    /// nouvelle, ou une réduite rouverte, dit que l'app sert de nouveau.
    private var fenetresAuClic: [String: Set<CGWindowID>] = [:]
    /// Fenêtres dont la fermeture est lancée, encore là : estompées jusqu'à leur départ.
    private(set) var lancees: [CGWindowID: Date] = [:]
    /// Bureau dont la fermeture est lancée.
    private(set) var bureauLance: CaseBureau?
    /// Apps à qui l'on vient de demander de quitter, encore là : estompées jusqu'à leur départ.
    private(set) var appsEnDepart: [String: Date] = [:]
    /// Fenêtres parties pendant ce survol alors que les aperçus les montraient : leur icône reste estompée, comme leur
    /// miniature, jusqu'à la fin du survol.
    private(set) var parties: Set<CGWindowID> = []
    /// Dernier clic qui met une fenêtre devant : les fermetures lui laissent le temps d'aboutir.
    var dernierClic: Date?

    /// Opacité de ce qui va se fermer, ou qui est fermé.
    static let opacite: Float = 0.35
    /// Opacité d'une icône réunie dont une partie des fenêtres seulement va se fermer.
    static let opacitePartielle: Float = 0.65
    /// Une fenêtre ou une app toujours là après ce délai a refusé (elle demande par exemple d'enregistrer) : elle
    /// redevient pleine.
    static let delaiDepart: TimeInterval = 3
    static let attenteApresClic: TimeInterval = 1

    /// Quelque chose reste à fermer, ou à voir partir.
    var aSuivre: Bool {
        !fenetres.isEmpty || !bureaux.isEmpty || !apps.isEmpty || !lancees.isEmpty || bureauLance != nil
            || !appsEnDepart.isEmpty
    }

    /// Ce qu'un clic peut encore annuler.
    var annulables: Set<CGWindowID> {
        Set(fenetres.map(\.fenetre.id))
    }

    /// Fenêtres montrées estompées.
    var estompees: Set<CGWindowID> {
        annulables.union(lancees.keys).union(parties)
    }

    /// Bureaux montrés estompés.
    var bureauxEstompes: Set<UInt64> {
        Set((bureaux + [bureauLance].compactMap(\.self)).map(\.bureau))
    }

    /// Apps de l'étagère montrées estompées.
    var appsEstompees: Set<String> {
        Set(apps).union(appsEnDepart.keys)
    }

    /// Opacité de l'icône de `fenetres`, `nil` pleine.
    func opacite(de fenetres: [CGWindowID]) -> Float? {
        let estompees = estompees
        let nombre = fenetres.count(where: estompees.contains)
        guard nombre > 0 else { return nil }
        return nombre == fenetres.count ? Self.opacite : Self.opacitePartielle
    }

    // MARK: Demandes

    mutating func demander(_ fenetre: FenetreLocalisee) {
        guard !estompees.contains(fenetre.fenetre.id) else { return }
        fenetres.append(fenetre)
    }

    mutating func demander(_ bureau: CaseBureau) {
        guard !bureauxEstompes.contains(bureau.bureau) else { return }
        bureaux.append(bureau)
    }

    /// `fenetres` : celles que l'app a déjà, sans les réduites.
    mutating func demander(app bundle: String, fenetres: Set<CGWindowID> = []) {
        guard !appsEstompees.contains(bundle) else { return }
        apps.append(bundle)
        fenetresAuClic[bundle] = fenetres
    }

    @discardableResult
    mutating func annuler(app bundle: String) -> Bool {
        guard apps.contains(bundle) else { return false }
        apps.removeAll { $0 == bundle }
        fenetresAuClic[bundle] = nil
        return true
    }

    /// Les fenêtres `ids` ne se ferment plus, ni le bureau de l'une d'elles, qui ne serait plus vide. Vrai si l'une
    /// attendait.
    @discardableResult
    mutating func annuler(_ ids: Set<CGWindowID>) -> Bool {
        let gardees = fenetres.filter { ids.contains($0.fenetre.id) }
        guard !gardees.isEmpty else { return false }
        fenetres.removeAll { ids.contains($0.fenetre.id) }
        let siens = Set(gardees.map(\.bureau))
        bureaux.removeAll { siens.contains($0.bureau) }
        return true
    }

    @discardableResult
    mutating func annuler(bureau: UInt64) -> Bool {
        guard bureaux.contains(where: { $0.bureau == bureau }) else { return false }
        bureaux.removeAll { $0.bureau == bureau }
        return true
    }

    // MARK: Suivi

    /// Seules les fenêtres `ouvertes` existent encore : les autres n'ont plus à être fermées. `montrees` : celles que
    /// les aperçus montrent, dont l'icône reste estompée jusqu'à la fin du survol (une fenêtre revenue ne l'est plus).
    mutating func relire(ouvertes: Set<CGWindowID>, montrees: Set<CGWindowID> = []) {
        fenetres.removeAll { !ouvertes.contains($0.fenetre.id) }
        lancees = lancees.filter { ouvertes.contains($0.key) }
        parties = parties.union(montrees).subtracting(ouvertes)
    }

    /// Seules les apps dont `tourne` est vrai restent à quitter, ou à voir partir. Une app qui a ouvert une fenêtre
    /// depuis le clic (`fenetres` : les siennes à présent) sert de nouveau : elle n'est plus à quitter.
    mutating func relireApps(tourne: (String) -> Bool, fenetres: (String) -> Set<CGWindowID> = { _ in [] }) {
        apps = apps.filter { tourne($0) && fenetres($0).isSubset(of: fenetresAuClic[$0] ?? []) }
        fenetresAuClic = fenetresAuClic.filter { apps.contains($0.key) }
        appsEnDepart = appsEnDepart.filter { tourne($0.key) }
    }

    /// Fin du survol : ce qui est parti n'est plus montré.
    mutating func oublierParties() {
        parties = []
    }

    /// Les fenêtres en attente, dont la fermeture part à `maintenant`.
    mutating func lancer(maintenant: Date) -> [FenetreLocalisee] {
        defer { fenetres = [] }
        fenetres.forEach { lancees[$0.fenetre.id] = maintenant }
        return fenetres
    }

    /// Les apps en attente, à qui l'on demande de quitter à `maintenant`.
    mutating func lancerApps(maintenant: Date) -> [String] {
        defer {
            apps = []
            fenetresAuClic = [:]
        }
        apps.forEach { appsEnDepart[$0] = maintenant }
        return apps
    }

    /// Des fermetures passent encore d'un bureau à l'autre : leur délai repart.
    mutating func patienter(maintenant: Date) {
        lancees = lancees.mapValues { _ in maintenant }
    }

    /// Celles qui ne sont toujours pas parties ont refusé.
    mutating func oublierRefus(maintenant: Date) {
        lancees = lancees.filter { maintenant.timeIntervalSince($0.value) < Self.delaiDepart }
        appsEnDepart = appsEnDepart.filter { maintenant.timeIntervalSince($0.value) < Self.delaiDepart }
    }

    /// Prochain bureau à fermer, l'un après l'autre.
    mutating func prochainBureau() -> CaseBureau? {
        bureauLance = bureaux.isEmpty ? nil : bureaux.removeFirst()
        return bureauLance
    }

    mutating func bureauFini() {
        bureauLance = nil
    }

    /// Arrêté par Échap ou par un clic ailleurs : ce qui n'est pas encore lancé reste.
    mutating func abandonner() {
        fenetres = []
        bureaux = []
        apps = []
        fenetresAuClic = [:]
    }

    /// Barres cachées : plus rien ne se ferme.
    mutating func oublier() {
        self = FermeturesEnAttente()
    }
}
