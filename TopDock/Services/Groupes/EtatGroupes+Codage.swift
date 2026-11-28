import CoreGraphics
import Foundation

// MARK: - Format gardé dans les réglages

/// Format versionné (`version`), aux champs facultatifs : un champ inconnu est ignoré, un champ absent
/// prend sa valeur par défaut (une fenêtre sans numéro, processus ou bundle est écartée).
extension EtatGroupes: Codable {
    static let version = 1

    private enum Cles: String, CodingKey {
        case version
        case groupes
    }

    init(from decoder: Decoder) throws {
        let conteneur = try decoder.container(keyedBy: Cles.self)
        try self.init(groupes: conteneur.decodeIfPresent([GroupeFenetres].self, forKey: .groupes) ?? [])
    }

    func encode(to encoder: Encoder) throws {
        var conteneur = encoder.container(keyedBy: Cles.self)
        try conteneur.encode(Self.version, forKey: .version)
        try conteneur.encode(groupes, forKey: .groupes)
    }

    func encoder() -> Data? {
        guard let donnees = try? JSONEncoder().encode(self), donnees.count <= Self.tailleMaximale else { return nil }
        return donnees
    }

    /// État lu dans les réglages, borné : trop gros ou illisible, rien. Sont écartés : les identifiants de
    /// groupe en double, les fenêtres déjà dans un groupe précédent ou dont `existe` dit qu'elles ne sont
    /// plus les mêmes (processus relancé), les groupes de moins de deux fenêtres, au-delà de
    /// `maximumGroupes` ; les noms vides sont remplacés par le nom par défaut.
    static func decoder(_ donnees: Data, existe: (MembreGroupe) -> Bool = { _ in true }) -> EtatGroupes? {
        guard donnees.count <= tailleMaximale,
              let lu = try? JSONDecoder().decode(EtatGroupes.self, from: donnees)
        else {
            return nil
        }
        var etat = EtatGroupes()
        var vus = Set<UUID>()
        for groupe in lu.groupes where etat.groupes.count < maximumGroupes && vus.insert(groupe.id).inserted {
            let libres = groupe.membres.filter { etat.groupe(de: $0.id) == nil && existe($0) }
            etat.creer(libres, nom: groupe.nom, id: groupe.id, couleur: groupe.couleur)
        }
        return etat
    }
}

extension GroupeFenetres: Codable {
    private enum Cles: String, CodingKey {
        case id
        case nom
        case membres
        case couleur
    }

    init(from decoder: Decoder) throws {
        let conteneur = try decoder.container(keyedBy: Cles.self)
        id = try conteneur.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        nom = try conteneur.decodeIfPresent(String.self, forKey: .nom) ?? ""
        // Une fenêtre illisible est écartée sans perdre les autres.
        membres = try (conteneur.decodeIfPresent([MembreLu].self, forKey: .membres) ?? []).compactMap(\.membre)
        // Absente (anciens réglages), d'un autre type ou inconnue (version plus récente) : automatique.
        let nomCouleur: String? = try? conteneur.decodeIfPresent(String.self, forKey: .couleur)
        couleur = nomCouleur.flatMap(CouleurGroupe.init(rawValue:)) ?? .automatique
    }

    func encode(to encoder: Encoder) throws {
        var conteneur = encoder.container(keyedBy: Cles.self)
        try conteneur.encode(id, forKey: .id)
        try conteneur.encode(nom, forKey: .nom)
        try conteneur.encode(membres, forKey: .membres)
        // « Automatique » n'est pas écrit : le format reste celui d'avant tant qu'aucune couleur n'est choisie.
        if couleur != .automatique {
            try conteneur.encode(couleur.rawValue, forKey: .couleur)
        }
    }
}

extension MembreGroupe: Codable {
    private enum Cles: String, CodingKey {
        case id
        case pid
        case bundle
        case lancement
    }

    init(from decoder: Decoder) throws {
        let conteneur = try decoder.container(keyedBy: Cles.self)
        try self.init(
            id: conteneur.decode(CGWindowID.self, forKey: .id),
            pid: conteneur.decode(pid_t.self, forKey: .pid),
            bundle: conteneur.decode(String.self, forKey: .bundle),
            lancement: conteneur.decodeIfPresent(UInt64.self, forKey: .lancement)
        )
    }

    func encode(to encoder: Encoder) throws {
        var conteneur = encoder.container(keyedBy: Cles.self)
        try conteneur.encode(id, forKey: .id)
        try conteneur.encode(pid, forKey: .pid)
        try conteneur.encode(bundle, forKey: .bundle)
        try conteneur.encodeIfPresent(lancement, forKey: .lancement)
    }
}

/// Une fenêtre lue, ou rien si elle est illisible (champ manquant ou d'un autre type).
private struct MembreLu: Decodable {
    let membre: MembreGroupe?

    init(from decoder: Decoder) {
        membre = try? MembreGroupe(from: decoder)
    }
}
