import Foundation

/// Rapport d'un problème ou d'une idée : l'activité des 30 dernières secondes (`JournalActivite`), le
/// journal de macOS pour Top Dock, l'état des barres, le système et les réglages modifiés, figés à
/// l'instant de la demande, enregistrés dans `~/Library/Logs/Top Dock`. Fonctions pures : le texte, le nom
/// du fichier. Le texte joint n'est pas traduit (comme `--diagnostic`) : il est lu par les développeurs.
struct RapportActivite: Equatable, Sendable {
    /// Instant de la demande : les temps du journal sont comptés à rebours depuis lui.
    let instant: Date
    let activite: [JournalActivite.Entree]
    /// Lignes du journal de macOS (`Logger` de Top Dock) sur la même durée.
    var journalSysteme: [String] = []
    /// Lignes de `--diagnostic` de l'app en marche (pastilles, logos, gestes, dépôts…).
    var etat: [String] = []
    /// Version, macOS, Mac, écrans, autorisations.
    var systeme: [String] = []
    var reglagesModifies: [String] = []

    // MARK: - Texte joint

    /// Le contenu joint, en sections.
    var texteJoint: String {
        var sections = [
            section("Système", systeme),
            section("Activité des \(Int(dureeActivite)) dernières secondes", activite.map(ligne)),
        ]
        sections.append(section("Journal de macOS (Top Dock)", journalSysteme))
        sections.append(section("État des barres", etat))
        sections.append(section("Réglages modifiés", reglagesModifies))
        return sections.joined(separator: "\n\n")
    }

    /// Durée couverte par l'activité (celle du journal).
    var dureeActivite: TimeInterval = JournalActivite.dureeParDefaut

    private func section(_ titre: String, _ lignes: [String]) -> String {
        "## \(titre)\n" + (lignes.isEmpty ? "(rien)" : lignes.joined(separator: "\n"))
    }

    /// « -12.3 s  [survol] pastille 2… (×4 en 1.2 s) » : le temps avant la demande, la catégorie, l'étape.
    func ligne(_ entree: JournalActivite.Entree) -> String {
        let avant = max(0, instant.timeIntervalSince(entree.debut))
        var texte = "-" + Self.secondes(avant) + " s  [\(entree.categorie.rawValue)] \(entree.texte)"
        if entree.repetitions > 1 {
            let duree = entree.fin.timeIntervalSince(entree.debut)
            texte += " (×\(entree.repetitions) en \(Self.secondes(duree)) s)"
        }
        return texte
    }

    /// Secondes à un chiffre après la virgule, avec un point (indépendant de la langue).
    static func secondes(_ valeur: TimeInterval) -> String {
        String(format: "%.1f", valeur)
    }

    // MARK: - Fichier

    /// Texte du fichier enregistré : l'en-tête daté, puis le texte joint.
    func texteFichier() -> String {
        "# Rapport Top Dock du \(Self.horodatage(instant))\n\n" + texteJoint + "\n"
    }

    /// « rapport-2026-11-01-024413.txt » (heure locale) : triable, sans caractère interdit dans un nom.
    static func nomFichier(_ instant: Date, fuseau: TimeZone = .current) -> String {
        "rapport-\(format("yyyy-MM-dd-HHmmss", fuseau).string(from: instant)).txt"
    }

    static func horodatage(_ instant: Date, fuseau: TimeZone = .current) -> String {
        format("yyyy-MM-dd HH:mm:ss", fuseau).string(from: instant)
    }

    private static func format(_ motif: String, _ fuseau: TimeZone) -> DateFormatter {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = fuseau
        format.dateFormat = motif
        return format
    }

    /// Les plus anciens rapports à effacer pour n'en garder que `garder` (noms triés par date).
    static func rapportsEnTrop(_ noms: [String], garder: Int) -> [String] {
        let rapports = noms.filter { $0.hasPrefix("rapport-") && $0.hasSuffix(".txt") }.sorted()
        return Array(rapports.dropLast(garder))
    }

    // MARK: - Réglages modifiés

    /// « clé = valeur » de chaque réglage qui diffère de `reference` (valeurs coupées à 200 caractères),
    /// triées par clé.
    static func reglagesModifies(_ reglages: Reglages, reference: Reglages = .standard) -> [String] {
        let actuels = dictionnaire(reglages)
        let defauts = dictionnaire(reference)
        return actuels.keys.sorted().compactMap { cle in
            guard let valeur = actuels[cle], valeur != defauts[cle] else { return nil }
            let coupe = valeur.count > 200 ? String(valeur.prefix(200)) + "…" : valeur
            return "\(cle) = \(coupe)"
        }
    }

    /// Clés des réglages qui diffèrent entre deux versions (journal d'activité).
    static func clesChangees(_ anciens: Reglages, _ nouveaux: Reglages) -> [String] {
        let premiers = dictionnaire(anciens)
        let seconds = dictionnaire(nouveaux)
        return Set(premiers.keys).union(seconds.keys).sorted().filter { premiers[$0] != seconds[$0] }
    }

    /// Chaque réglage encodé en JSON (clés triées : un même réglage donne toujours le même texte).
    private static func dictionnaire(_ reglages: Reglages) -> [String: String] {
        let encodeur = JSONEncoder()
        encodeur.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let donnees = try? encodeur.encode(reglages),
              let objet = try? JSONSerialization.jsonObject(with: donnees) as? [String: Any]
        else {
            return [:]
        }
        var resultat: [String: String] = [:]
        for (cle, valeur) in objet {
            let texte = (try? JSONSerialization.data(
                withJSONObject: valeur,
                options: [.sortedKeys, .fragmentsAllowed, .withoutEscapingSlashes]
            )).flatMap { String(data: $0, encoding: .utf8) }
            resultat[cle] = texte ?? "\(valeur)"
        }
        return resultat
    }
}
