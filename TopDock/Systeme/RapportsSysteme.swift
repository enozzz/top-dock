import AppKit
import OSLog

/// Ce que le rapport d'un problème lit de macOS (système, journal de macOS) et l'endroit où il est gardé.
enum RapportsSysteme {
    /// Sous-système des `Logger` de Top Dock.
    static let sousSysteme = "io.github.enozzz.topdock"
    /// Lignes du journal de macOS gardées au plus (les plus récentes).
    static let lignesJournalMax = 200

    /// Version, macOS, Mac, langue et écrans (noms donnés par macOS, tailles en points).
    @MainActor
    static func lignesSysteme() -> [String] {
        let infos = Bundle.main.infoDictionary ?? [:]
        let version = infos["CFBundleShortVersionString"] as? String ?? "?"
        let build = infos["CFBundleVersion"] as? String ?? "?"
        #if DEBUG
            let configuration = "Debug"
        #else
            let configuration = "Release"
        #endif
        var lignes = [
            "Top Dock \(version) (\(build), \(configuration))",
            "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "Mac \(modeleMac()), langue \(Locale.preferredLanguages.first ?? "?")",
        ]
        for ecran in NSScreen.screens {
            let cadre = ecran.frame
            lignes.append(
                "Écran \(ecran.localizedName) : \(Int(cadre.width)) × \(Int(cadre.height)) pt en (\(Int(cadre.minX)), "
                    + "\(Int(cadre.minY))), échelle \(ecran.backingScaleFactor)"
            )
        }
        return lignes
    }

    /// « Mac16,1 » (sysctl `hw.model`).
    static func modeleMac() -> String {
        var taille = 0
        guard sysctlbyname("hw.model", nil, &taille, nil, 0) == 0, taille > 0 else { return "?" }
        var octets = [CChar](repeating: 0, count: taille)
        guard sysctlbyname("hw.model", &octets, &taille, nil, 0) == 0 else { return "?" }
        return String(bytes: octets.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, encoding: .utf8) ?? "?"
    }

    /// Messages des `Logger` de Top Dock depuis `debut`, lus dans le journal de macOS (ce processus
    /// seulement, sans autorisation). Lent (jusqu'à quelques dixièmes de seconde) : hors du fil principal.
    static func lireJournal(depuis debut: Date, jusqua instant: Date) -> [String] {
        do {
            let magasin = try OSLogStore(scope: .currentProcessIdentifier)
            let filtre = NSPredicate(format: "subsystem == %@", sousSysteme)
            let lignes = try magasin.getEntries(at: magasin.position(date: debut), matching: filtre)
                .compactMap { $0 as? OSLogEntryLog }
                .filter { $0.date >= debut && $0.date <= instant }
                .map { entree in
                    "-" + RapportActivite.secondes(instant.timeIntervalSince(entree.date))
                        + " s  [\(entree.category)] \(niveau(entree.level)) \(entree.composedMessage)"
                }
            return Array(lignes.suffix(lignesJournalMax))
        } catch {
            return ["journal de macOS illisible : \(error.localizedDescription)"]
        }
    }

    private static func niveau(_ niveau: OSLogEntryLog.Level) -> String {
        switch niveau {
        case .debug: "debug"
        case .error: "ERREUR"
        case .fault: "FAUTE"
        case .info: "info"
        case .notice: "note"
        case .undefined: "?"
        @unknown default: "?"
        }
    }
}

/// Dossier des rapports enregistrés (`~/Library/Logs/Top Dock`) : les 20 plus récents sont gardés.
struct ArchiveRapports: Sendable {
    let dossier: URL
    var garder = 20

    static var systeme: ArchiveRapports {
        let bibliotheque = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library")
        return ArchiveRapports(dossier: bibliotheque.appendingPathComponent("Logs/Top Dock", isDirectory: true))
    }

    /// Écrit le rapport (remplace un fichier du même nom), puis efface les plus anciens. `nil` si l'écriture
    /// échoue.
    @discardableResult
    func enregistrer(_ texte: String, nom: String) -> URL? {
        let fichiers = FileManager.default
        let fichier = dossier.appendingPathComponent(nom)
        do {
            try fichiers.createDirectory(at: dossier, withIntermediateDirectories: true)
            try Data(texte.utf8).write(to: fichier, options: .atomic)
        } catch {
            return nil
        }
        let noms = (try? fichiers.contentsOfDirectory(atPath: dossier.path)) ?? []
        for ancien in RapportActivite.rapportsEnTrop(noms, garder: garder) {
            try? fichiers.removeItem(at: dossier.appendingPathComponent(ancien))
        }
        return fichier
    }
}
