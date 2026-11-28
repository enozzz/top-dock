import CoreGraphics
import Foundation

/// Fenêtre d'un groupe, gardée par sa clé stable : son numéro de fenêtre CG, plus le processus et le
/// bundle de son app pour vérifier, au relancement, que c'est bien la même fenêtre ; et l'heure de
/// lancement du processus (µs depuis 1970), qui distingue un processus relancé sous le même numéro.
struct MembreGroupe: Hashable, Sendable {
    let id: CGWindowID
    let pid: pid_t
    let bundle: String
    var lancement: UInt64?

    init(id: CGWindowID, pid: pid_t, bundle: String, lancement: UInt64? = nil) {
        self.id = id
        self.pid = pid
        self.bundle = bundle
        self.lancement = lancement
    }

    init(_ fenetre: Fenetre, lancement: UInt64? = nil) {
        self.init(id: fenetre.id, pid: fenetre.pid, bundle: fenetre.bundle, lancement: lancement)
    }

    var fenetre: Fenetre {
        Fenetre(id: id, pid: pid, bundle: bundle)
    }
}

/// Couleur du fond commun d'un groupe dans la barre : « automatique » (un gris neutre, blanc sur le
/// verre sombre, noir sur le clair) ou une couleur système. Gardée par son nom dans les réglages : un nom
/// inconnu (version plus récente) redevient « automatique ».
enum CouleurGroupe: String, CaseIterable, Sendable {
    case automatique
    case rouge
    case orange
    case jaune
    case vert
    case bleu
    case violet
    case rose
    case gris

    /// Nom montré (palette, VoiceOver) ; `--diagnostic` lit `rawValue`.
    var nom: String {
        switch self {
        case .automatique: String(localized: "Automatique", comment: "Group color: automatic choice")
        case .rouge: String(localized: "Rouge", comment: "Group color name")
        case .orange: String(localized: "Orange", comment: "Group color name")
        case .jaune: String(localized: "Jaune", comment: "Group color name")
        case .vert: String(localized: "Vert", comment: "Group color name")
        case .bleu: String(localized: "Bleu", comment: "Group color name")
        case .violet: String(localized: "Violet", comment: "Group color name")
        case .rose: String(localized: "Rose", comment: "Group color name")
        case .gris: String(localized: "Gris", comment: "Group color name")
        }
    }
}

/// Un groupe : un ensemble nommé d'au moins deux fenêtres (d'une ou plusieurs apps) traité comme une
/// seule chose dans la barre. Les membres sont dans l'ordre où ils ont été groupés.
struct GroupeFenetres: Equatable, Sendable, Identifiable {
    let id: UUID
    var nom: String
    var membres: [MembreGroupe]
    /// Couleur du fond commun de ses logos.
    var couleur: CouleurGroupe = .automatique

    var ids: [CGWindowID] {
        membres.map(\.id)
    }

    func contient(_ fenetre: CGWindowID) -> Bool {
        membres.contains { $0.id == fenetre }
    }

    /// « 3 fenêtres ».
    var texteNombre: String {
        EtatGroupes.fenetres(membres.count)
    }
}

/// Résultat de « Grouper » : un nouveau groupe, ou un groupe existant qui absorbe les autres fenêtres.
enum Groupement: Equatable, Sendable {
    case cree(GroupeFenetres)
    case agrandi(GroupeFenetres, ajoutees: Int)

    var groupe: GroupeFenetres {
        switch self {
        case let .agrandi(groupe, _), let .cree(groupe): groupe
        }
    }
}

/// Groupes de fenêtres. Logique pure, testée directement.
///
/// - Une fenêtre appartient au plus à un groupe : la grouper de nouveau la retire de l'ancien.
/// - Un groupe a au moins deux fenêtres : réduit à une seule, il est dissous (son nom est rendu, pour
///   l'annonce) ; vide, il disparaît.
/// - Le nom par défaut est « Groupe 1 », puis « Groupe 2 »… (le plus petit numéro libre).
/// - Taille bornée (stockée dans les réglages) : `maximumGroupes` groupes de `maximumMembres` fenêtres,
///   noms de `longueurNom` caractères au plus.
struct EtatGroupes: Equatable, Sendable {
    static let maximumGroupes = 32
    static let minimumMembres = 2
    static let maximumMembres = 32
    static let longueurNom = 60
    /// Au-delà, des données ne sont ni lues ni écrites (réglages abîmés, ou trop de groupes).
    static let tailleMaximale = 128 * 1024

    var groupes: [GroupeFenetres] = [] {
        didSet {
            groupeDe = Self.table(groupes)
            couleurs = Self.couleurs(groupes)
        }
    }

    /// Groupe de chaque fenêtre groupée : tenu à jour à chaque changement des groupes, et non
    /// recalculé à chaque lecture (lu à chaque coloration et à chaque survol d'un logo).
    private(set) var groupeDe: [CGWindowID: UUID] = [:]
    /// Couleur de chaque groupe, tenue à jour de même (lue à chaque coloration).
    private(set) var couleurs: [UUID: CouleurGroupe] = [:]

    init(groupes: [GroupeFenetres] = []) {
        self.groupes = groupes
        groupeDe = Self.table(groupes)
        couleurs = Self.couleurs(groupes)
    }

    private static func couleurs(_ groupes: [GroupeFenetres]) -> [UUID: CouleurGroupe] {
        Dictionary(groupes.map { ($0.id, $0.couleur) }) { premier, _ in premier }
    }

    var estVide: Bool {
        groupes.isEmpty
    }

    func groupe(de fenetre: CGWindowID) -> GroupeFenetres? {
        groupeDe[fenetre].flatMap(groupe(id:))
    }

    func groupe(id: UUID) -> GroupeFenetres? {
        groupes.first { $0.id == id }
    }

    private static func table(_ groupes: [GroupeFenetres]) -> [CGWindowID: UUID] {
        var table: [CGWindowID: UUID] = [:]
        for groupe in groupes {
            for membre in groupe.membres where table[membre.id] == nil {
                table[membre.id] = groupe.id
            }
        }
        return table
    }

    /// Toutes les fenêtres groupées.
    var membres: [MembreGroupe] {
        groupes.flatMap(\.membres)
    }

    /// « Groupe k », avec le plus petit k ≥ 1 qu'aucun groupe ne porte.
    var nomParDefaut: String {
        let pris = Set(groupes.map(\.nom))
        var numero = 1
        while pris.contains(Self.nomNumerote(numero)) {
            numero += 1
        }
        return Self.nomNumerote(numero)
    }

    /// « Groupe k », dans la langue de l'utilisateur.
    private static func nomNumerote(_ numero: Int) -> String {
        String(localized: "Groupe \(numero)", comment: "Default name of a new window group")
    }

    /// Nom de la copie d'un groupe : « Travail copie », puis « Travail copie 2 »…
    func nomCopie(de nom: String) -> String {
        let pris = Set(groupes.map(\.nom))
        let debut = String(nom.prefix(Self.longueurNom - 9))
        let base = String(
            localized: "\(debut) copie",
            comment: "Name of a duplicated window group; the argument is the original name"
        )
        guard pris.contains(base) else { return base }
        var numero = 2
        while pris.contains("\(base) \(numero)") {
            numero += 1
        }
        return "\(base) \(numero)"
    }

    // MARK: - Changements

    /// Crée un groupe avec ces fenêtres (sans doublon, dans l'ordre donné, `maximumMembres` au plus),
    /// retirées de leur ancien groupe. `nil` sous deux fenêtres ou si `maximumGroupes` est atteint (rien
    /// ne change alors). `dissous` reçoit les noms des groupes réduits à une fenêtre en route.
    @discardableResult
    mutating func creer(
        _ membres: [MembreGroupe],
        nom: String? = nil,
        id: UUID = UUID(),
        couleur: CouleurGroupe = .automatique,
        dissous: inout [String]
    ) -> GroupeFenetres? {
        let membres = Self.sansDoublon(membres)
        guard membres.count >= Self.minimumMembres else { return nil }
        var reste = self
        let perdus = reste.retirer(Set(membres.map(\.id)))
        guard reste.groupes.count < Self.maximumGroupes else { return nil }
        self = reste
        dissous += perdus
        let groupe = GroupeFenetres(
            id: id,
            nom: nom.flatMap(Self.nomValide) ?? nomParDefaut,
            membres: membres,
            couleur: couleur
        )
        groupes.append(groupe)
        return groupe
    }

    @discardableResult
    mutating func creer(
        _ membres: [MembreGroupe],
        nom: String? = nil,
        id: UUID = UUID(),
        couleur: CouleurGroupe = .automatique
    ) -> GroupeFenetres? {
        var dissous: [String] = []
        return creer(membres, nom: nom, id: id, couleur: couleur, dissous: &dissous)
    }

    @discardableResult
    mutating func creer(_ fenetres: [Fenetre], nom: String? = nil) -> GroupeFenetres? {
        creer(fenetres.map { MembreGroupe($0) }, nom: nom)
    }

    /// « Grouper » : si les fenêtres contiennent toutes celles d'un groupe (le plus ancien s'il y en a
    /// plusieurs), ce groupe absorbe les autres (même identifiant, même nom) ; sinon un nouveau groupe.
    mutating func grouper(_ membres: [MembreGroupe], dissous: inout [String]) -> Groupement? {
        let membres = Self.sansDoublon(membres)
        let ids = Set(membres.map(\.id))
        guard let absorbant = groupes.first(where: { Set($0.ids).isSubset(of: ids) }) else {
            return creer(membres, dissous: &dissous).map(Groupement.cree)
        }
        let nouveaux = membres.filter { !absorbant.contient($0.id) }
        let ajoutees = ajouter(nouveaux, a: absorbant.id, dissous: &dissous)
        return groupe(id: absorbant.id).map { .agrandi($0, ajoutees: ajoutees) }
    }

    /// Ajoute ces fenêtres au groupe (retirées de leur ancien groupe), `maximumMembres` au plus ; rend
    /// le nombre de fenêtres ajoutées.
    @discardableResult
    mutating func ajouter(_ membres: [MembreGroupe], a id: UUID, dissous: inout [String]) -> Int {
        guard let cible = groupe(id: id) else { return 0 }
        let place = max(0, Self.maximumMembres - cible.membres.count)
        let nouveaux = Array(Self.sansDoublon(membres).filter { !cible.contient($0.id) }.prefix(place))
        guard !nouveaux.isEmpty else { return 0 }
        dissous += retirer(Set(nouveaux.map(\.id)))
        guard let rang = groupes.firstIndex(where: { $0.id == id }) else { return 0 }
        groupes[rang].membres += nouveaux
        return nouveaux.count
    }

    /// Renomme un groupe ; faux si le nom est vide (espaces seuls) ou si le groupe n'existe plus.
    @discardableResult
    mutating func renommer(_ id: UUID, en nom: String) -> Bool {
        guard let rang = groupes.firstIndex(where: { $0.id == id }), let valide = Self.nomValide(nom) else {
            return false
        }
        groupes[rang].nom = valide
        return true
    }

    /// Change la couleur du fond d'un groupe ; faux si le groupe n'existe plus ou l'a déjà.
    @discardableResult
    mutating func colorer(_ id: UUID, en couleur: CouleurGroupe) -> Bool {
        guard let rang = groupes.firstIndex(where: { $0.id == id }), groupes[rang].couleur != couleur else {
            return false
        }
        groupes[rang].couleur = couleur
        return true
    }

    /// Dissout un groupe : ses fenêtres ne sont plus groupées (rien d'autre ne change).
    @discardableResult
    mutating func dissoudre(_ id: UUID) -> GroupeFenetres? {
        guard let rang = groupes.firstIndex(where: { $0.id == id }) else { return nil }
        return groupes.remove(at: rang)
    }

    /// Retire ces fenêtres de leur groupe. Un groupe réduit à une fenêtre est dissous (son nom est
    /// rendu), un groupe vide disparaît sans un mot.
    @discardableResult
    mutating func retirer(_ fenetres: Set<CGWindowID>) -> [String] {
        guard !fenetres.isEmpty else { return [] }
        var dissous: [String] = []
        groupes = groupes.compactMap { groupe in
            var reste = groupe
            reste.membres.removeAll { fenetres.contains($0.id) }
            guard reste.membres.count >= Self.minimumMembres else {
                if reste.membres.count == 1, groupe.membres.count >= Self.minimumMembres {
                    dissous.append(groupe.nom)
                }
                return nil
            }
            return reste
        }
        return dissous
    }

    /// Garde les fenêtres qui existent encore (`existe` : même numéro, même processus, même bundle) ;
    /// rend les noms des groupes dissous faute de deux fenêtres.
    @discardableResult
    mutating func nettoyer(existe: (MembreGroupe) -> Bool) -> [String] {
        retirer(Set(membres.filter { !existe($0) }.map(\.id)))
    }

    /// Nom sans espaces autour ni retour à la ligne, `longueurNom` caractères au plus ; `nil` s'il est vide.
    static func nomValide(_ nom: String) -> String? {
        let propre = nom.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !propre.isEmpty else { return nil }
        return String(propre.prefix(longueurNom))
    }

    /// « 1 fenêtre », « 3 fenêtres ».
    static func fenetres(_ nombre: Int) -> String {
        nombre == 1
            ? String(localized: "1 fenêtre", comment: "Window count, singular")
            : String(localized: "\(nombre) fenêtres", comment: "Window count, plural")
    }

    private static func sansDoublon(_ membres: [MembreGroupe]) -> [MembreGroupe] {
        var vus = Set<CGWindowID>()
        return Array(membres.filter { vus.insert($0.id).inserted }.prefix(maximumMembres))
    }
}

// MARK: - Disposition et premier plan

/// Ce que les groupes changent à l'ordre des logos et des fenêtres. Logique pure.
enum OrdreGroupes {
    /// Logos d'une pastille avec ceux d'un même groupe côte à côte : chaque groupe prend la place de
    /// son premier logo (le plus récent dans l'ordre du réglage), ses autres logos le suivent dans cet
    /// ordre ; le reste ne bouge pas.
    static func regrouper(_ fenetres: [Fenetre], groupeDe: [CGWindowID: UUID]) -> [Fenetre] {
        guard fenetres.count > 1, !groupeDe.isEmpty else { return fenetres }
        var places: Set<UUID> = []
        var resultat: [Fenetre] = []
        resultat.reserveCapacity(fenetres.count)
        for fenetre in fenetres {
            guard let groupe = groupeDe[fenetre.id] else {
                resultat.append(fenetre)
                continue
            }
            guard places.insert(groupe).inserted else { continue }
            resultat += fenetres.filter { groupeDe[$0.id] == groupe }
        }
        return resultat
    }

    /// Fenêtres d'un groupe dans l'ordre de leurs logos, de gauche à droite (`logos` : les logos des
    /// barres, celle de l'écran du clic d'abord). Celles qui n'y sont pas suivent, dans l'ordre du groupe.
    static func gaucheADroite(_ fenetres: [Fenetre], logos: [CGWindowID]) -> [Fenetre] {
        var rangs: [CGWindowID: Int] = [:]
        for (rang, id) in logos.enumerated() where rangs[id] == nil {
            rangs[id] = rang
        }
        return fenetres.enumerated().sorted { gauche, droite in
            let rangGauche = rangs[gauche.element.id] ?? logos.count + gauche.offset
            let rangDroite = rangs[droite.element.id] ?? logos.count + droite.offset
            return rangGauche < rangDroite
        }.map(\.element)
    }

    /// Étapes de la mise au premier plan d'un groupe (`fenetres` : de gauche à droite), toutes faites
    /// d'un coup dans la file des actions : les fenêtres levées de droite à gauche (la plus à gauche finit
    /// tout devant), chacune pendant que son app est au premier plan (une activation à chaque changement
    /// d'app dans cette suite, la fenêtre faite principale juste avant : l'activation ne ramène qu'elle),
    /// puis le focus à la plus à gauche. Lever la fenêtre d'une app qui n'est pas au premier plan ne la
    /// passe pas toujours devant celles de l'app active (constaté à deux apps : rangs faux).
    static func etapesPremierPlan(_ fenetres: [Fenetre]) -> [EtapePremierPlan] {
        guard let gauche = fenetres.first else { return [] }
        var etapes: [EtapePremierPlan] = []
        var appDevant: pid_t?
        for fenetre in fenetres.reversed() {
            if fenetre.pid != appDevant {
                etapes.append(.activer(fenetre.pid, principale: fenetre.id))
                appDevant = fenetre.pid
            }
            etapes.append(.lever(fenetre.id, pid: fenetre.pid))
        }
        return etapes + [.focus(gauche.id, pid: gauche.pid)]
    }
}

/// Une étape de la mise au premier plan d'un groupe (`OrdreGroupes.etapesPremierPlan`).
enum EtapePremierPlan: Equatable, Sendable {
    /// La fenêtre devient la principale de son app, puis l'app passe au premier plan (à chaque changement
    /// d'app dans la suite des levées).
    case activer(pid_t, principale: CGWindowID)
    /// La fenêtre passe devant les autres, sans changer l'app au premier plan.
    case lever(CGWindowID, pid: pid_t)
    /// La fenêtre devient la fenêtre principale de son app, qui est au premier plan : elle a le focus.
    case focus(CGWindowID, pid: pid_t)
}

/// Ce que fait un clic sur un logo groupé (`OrdreGroupes.clicSurLogoGroupe`).
enum ClicLogoGroupe: Equatable {
    /// Le groupe n'est pas devant : tout le groupe passe au premier plan.
    case groupe
    /// Le groupe est devant : seule la fenêtre de ce logo passe en tête, les autres ne bougent pas.
    case fenetre
    /// Le groupe est devant et cette fenêtre y est déjà en tête : rien ne bouge.
    case rien
}

extension OrdreGroupes {
    /// Le groupe est au premier plan sur ce bureau : toutes ses fenêtres présentes dans `ordre` (fenêtres
    /// de ce bureau, couche 0, de la plus en avant à la plus en arrière, comme CGWindowList) sont au-dessus
    /// de toute fenêtre hors du groupe. Aucune de ses fenêtres présente : faux.
    static func groupeDevant(_ groupe: Set<CGWindowID>, ordre: [CGWindowID]) -> Bool {
        let presentes = ordre.filter(groupe.contains).count
        return presentes > 0 && ordre.prefix(presentes).allSatisfy(groupe.contains)
    }

    /// Clic sur le logo de `fenetre`, membre de `groupe` : tout le groupe s'il n'est pas devant ; sinon
    /// cette fenêtre seule, ou rien si elle est déjà en tête.
    static func clicSurLogoGroupe(
        _ fenetre: CGWindowID,
        groupe: Set<CGWindowID>,
        ordre: [CGWindowID]
    ) -> ClicLogoGroupe {
        guard groupeDevant(groupe, ordre: ordre) else { return .groupe }
        return ordre.first == fenetre ? .rien : .fenetre
    }
}
