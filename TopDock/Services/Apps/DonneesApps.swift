import CoreGraphics
import Foundation

/// Une app épinglée sur un bureau (par son numéro sur son écran, qui survit aux redémarrages ; l'écran
/// par son identifiant stable) ou dans un groupe de fenêtres (« Icônes placées »).
struct IconePlacee: Codable, Hashable, Sendable {
    enum Lieu: Codable, Hashable, Sendable {
        case bureau(ecran: String, numero: Int)
        case groupe(UUID)
    }

    let bundle: String
    let lieu: Lieu
}

/// Données sur les apps gardées d'un lancement à l'autre : l'ordre personnalisé des icônes et les apps
/// gardées dans l'étagère. Ce ne sont pas des réglages : un rétablissement ne les touche jamais ; chacune
/// a son propre bouton « Oublier… », confirmé.
@MainActor
final class DonneesApps {
    /// Où elles sont gardées (les réglages de l'app, une clé chacune).
    struct Memoire {
        var lire: (String) -> [String]?
        var ecrire: (String, [String]?) -> Void
        var lireDonnees: (String) -> Data? = { _ in nil }
        var ecrireDonnees: (String, Data?) -> Void = { _, _ in }

        static var reglages: Memoire {
            Memoire(
                lire: { UserDefaults.standard.stringArray(forKey: $0) },
                ecrire: { cle, valeur in
                    if let valeur {
                        UserDefaults.standard.set(valeur, forKey: cle)
                    } else {
                        UserDefaults.standard.removeObject(forKey: cle)
                    }
                },
                lireDonnees: { UserDefaults.standard.data(forKey: $0) },
                ecrireDonnees: { cle, valeur in
                    if let valeur {
                        UserDefaults.standard.set(valeur, forKey: cle)
                    } else {
                        UserDefaults.standard.removeObject(forKey: cle)
                    }
                }
            )
        }

        /// Ne garde rien (tests).
        static var aucune: Memoire {
            Memoire(lire: { _ in nil }, ecrire: { _, _ in })
        }
    }

    static let cleOrdre = "ordreApps"
    static let cleGardees = "appsGardees"
    static let clePlacees = "iconesPlacees"
    /// Au-delà, les plus anciennes ne sont pas gardées.
    static let maximum = 500

    /// Apps (identifiants de bundle) dans l'ordre personnalisé ; une app absente vient après elles.
    private(set) var ordre: [String]
    /// Fenêtres posées à la main, dans l'ordre (`OrdreApps.trier`), pour ce lancement : le numéro d'une
    /// fenêtre ne survit pas à sa fermeture ; l'ordre des apps, lui, est gardé.
    private(set) var ordreFenetres: [CGWindowID] = []
    /// Apps gardées dans l'étagère, dans l'ordre où elles ont été gardées.
    private(set) var gardees: [String]
    /// Icônes placées, dans l'ordre où elles l'ont été (une app peut l'être en plusieurs lieux).
    private(set) var placees: [IconePlacee]

    private let memoire: Memoire
    private var observateurs: [UUID: @MainActor () -> Void] = [:]

    init(memoire: Memoire = .aucune) {
        self.memoire = memoire
        ordre = Self.propre(memoire.lire(Self.cleOrdre) ?? [])
        gardees = Self.propre(memoire.lire(Self.cleGardees) ?? [])
        let lues = memoire.lireDonnees(Self.clePlacees)
            .flatMap { try? JSONDecoder().decode([IconePlacee].self, from: $0) }
        placees = Array(Self.sansDoublon(lues ?? []).prefix(Self.maximum))
    }

    /// Appelé à chaque changement (barres, fenêtre Réglages) ; rend un jeton pour `oublier(observateur:)`.
    @discardableResult
    func observer(_ changement: @escaping @MainActor () -> Void) -> UUID {
        let jeton = UUID()
        observateurs[jeton] = changement
        return jeton
    }

    func oublier(observateur jeton: UUID) {
        observateurs[jeton] = nil
    }

    // MARK: Ordre personnalisé

    func ranger(_ nouvel: [String]) {
        let propre = Self.propre(nouvel)
        guard propre != ordre else { return }
        ordre = propre
        memoire.ecrire(Self.cleOrdre, ordre)
        publier()
    }

    /// Retient à la suite les apps encore jamais rangées : l'ordre est figé dès qu'elles sont vues, une
    /// nouvelle app se place après les autres. Rien n'est publié (appelé pendant le calcul des pastilles).
    func completerOrdre(_ bundles: [String]) {
        let connues = Set(ordre)
        guard bundles.contains(where: { !$0.isEmpty && !connues.contains($0) }) else { return }
        let propre = Self.propre(ordre + bundles)
        guard propre != ordre else { return }
        ordre = propre
        memoire.ecrire(Self.cleOrdre, ordre)
    }

    /// Ces fenêtres, toutes d'une pastille, sont désormais dans cet ordre. Les barres relisent l'ordre au
    /// prochain rafraîchissement : rien n'est publié (le geste qui l'appelle redispose lui-même).
    func rangerFenetres(_ fenetres: [CGWindowID]) {
        let posees = Set(fenetres)
        ordreFenetres = Array((ordreFenetres.filter { !posees.contains($0) } + fenetres).suffix(Self.maximum))
    }

    func oublierOrdre() {
        ordreFenetres = []
        guard !ordre.isEmpty else { return }
        ordre = []
        memoire.ecrire(Self.cleOrdre, nil)
        publier()
    }

    // MARK: Apps gardées

    func garder(_ bundle: String) {
        guard !gardees.contains(bundle) else { return }
        gardees = Self.propre(gardees + [bundle])
        memoire.ecrire(Self.cleGardees, gardees)
        publier()
    }

    func neplusGarder(_ bundle: String) {
        guard gardees.contains(bundle) else { return }
        gardees.removeAll { $0 == bundle }
        memoire.ecrire(Self.cleGardees, gardees.isEmpty ? nil : gardees)
        publier()
    }

    /// Ajoute des apps aux gardées (celles du Dock), sans doublon ; rend le nombre d'apps ajoutées.
    @discardableResult
    func importer(_ bundles: [String]) -> Int {
        let nouvelles = Self.propre(bundles).filter { !gardees.contains($0) }
        guard !nouvelles.isEmpty else { return 0 }
        gardees = Self.propre(gardees + nouvelles)
        memoire.ecrire(Self.cleGardees, gardees)
        publier()
        return nouvelles.count
    }

    func oublierGardees() {
        guard !gardees.isEmpty else { return }
        gardees = []
        memoire.ecrire(Self.cleGardees, nil)
        publier()
    }

    // MARK: Icônes placées

    func placer(_ icone: IconePlacee) {
        guard !placees.contains(icone), placees.count < Self.maximum else { return }
        placees.append(icone)
        ecrirePlacees()
    }

    func retirer(_ icone: IconePlacee) {
        guard placees.contains(icone) else { return }
        placees.removeAll { $0 == icone }
        ecrirePlacees()
    }

    func oublierPlacees() {
        guard !placees.isEmpty else { return }
        placees = []
        ecrirePlacees()
    }

    private func ecrirePlacees() {
        memoire.ecrireDonnees(Self.clePlacees, placees.isEmpty ? nil : try? JSONEncoder().encode(placees))
        publier()
    }

    private static func sansDoublon(_ icones: [IconePlacee]) -> [IconePlacee] {
        var vues = Set<IconePlacee>()
        return icones.filter { !$0.bundle.isEmpty && vues.insert($0).inserted }
    }

    private func publier() {
        for observateur in observateurs.values {
            observateur()
        }
    }

    /// Sans vide ni doublon, `maximum` au plus.
    private static func propre(_ bundles: [String]) -> [String] {
        var vus = Set<String>()
        return Array(bundles.filter { !$0.isEmpty && vus.insert($0).inserted }.prefix(maximum))
    }
}

/// Ordre personnalisé des icônes. Logique pure.
enum OrdreApps {
    /// Fenêtres triées par app dans l'ordre personnalisé : les apps jamais rangées après les autres, dans
    /// l'ordre de leur première fenêtre ; les fenêtres d'une même app côte à côte, de la plus ancienne à la
    /// plus récente (macOS les numérote dans l'ordre de création) : l'usage ne les déplace pas. Les fenêtres de
    /// `rangees`, posées à la main, se répartissent ensuite entre les
    /// places qu'elles occupent, dans cet ordre ; les autres (une nouvelle fenêtre) gardent la leur.
    static func trier(_ fenetres: [Fenetre], ordre: [String], rangees: [CGWindowID] = []) -> [Fenetre] {
        var rang = Dictionary(ordre.enumerated().map { ($0.element, $0.offset) }) { premier, _ in premier }
        for fenetre in fenetres where rang[fenetre.bundle] == nil {
            rang[fenetre.bundle] = ordre.count + rang.count
        }
        let triees = fenetres.enumerated().sorted { gauche, droite in
            let rangGauche = rang[gauche.element.bundle] ?? .max
            let rangDroite = rang[droite.element.bundle] ?? .max
            return rangGauche != rangDroite ? rangGauche < rangDroite : gauche.element.id < droite.element.id
        }.map(\.element)
        return reparties(triees, rangees: rangees)
    }

    /// Les fenêtres de `rangees` remises dans cet ordre, sur les seules places qu'elles occupaient.
    private static func reparties(_ fenetres: [Fenetre], rangees: [CGWindowID]) -> [Fenetre] {
        let rangs = Dictionary(rangees.enumerated().map { ($0.element, $0.offset) }) { _, dernier in dernier }
        let places = fenetres.indices.filter { rangs[fenetres[$0].id] != nil }
        guard places.count > 1 else { return fenetres }
        var resultat = fenetres
        let enOrdre = places.map { fenetres[$0] }.sorted { (rangs[$0.id] ?? 0) < (rangs[$1.id] ?? 0) }
        for (place, fenetre) in zip(places, enOrdre) {
            resultat[place] = fenetre
        }
        return resultat
    }

    /// Nouvel ordre global quand une pastille montre ses apps dans l'ordre `local` : elles y sont posées
    /// d'un bloc, à la place de la première d'entre elles (à la fin si aucune n'était rangée) ; les
    /// autres apps gardent leur ordre.
    static func fusionner(local: [String], dans ordre: [String]) -> [String] {
        var vues = Set<String>()
        let bloc = local.filter { vues.insert($0).inserted }
        let place = ordre.firstIndex { vues.contains($0) }
        var reste = ordre.filter { !vues.contains($0) }
        let debut = place.map { indice in ordre[..<indice].count { !vues.contains($0) } } ?? reste.count
        reste.insert(contentsOf: bloc, at: debut)
        return reste
    }

    /// Ordre des logos après avoir déplacé celui de rang `depart` au rang `arrivee`.
    static func deplacer<T>(_ logos: [T], de depart: Int, a arrivee: Int) -> [T] {
        guard logos.indices.contains(depart), logos.indices.contains(arrivee), depart != arrivee else { return logos }
        var resultat = logos
        resultat.insert(resultat.remove(at: depart), at: arrivee)
        return resultat
    }
}
