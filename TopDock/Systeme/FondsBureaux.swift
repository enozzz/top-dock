import Foundation

/// Fond d'écran de chaque bureau, pas seulement celui du bureau affiché (`NSWorkspace` ne connaît que
/// lui). macOS 14 et plus le gardent dans `~/Library/Application Support/com.apple.wallpaper/Store/
/// Index.plist` : sous `Spaces/<uuid du bureau>/Displays/<UUID de l'écran>`, puis `Spaces/<uuid>/Default`,
/// `Displays/<UUID de l'écran>` et `SystemDefault`, du plus précis au plus général. L'uuid d'un bureau se
/// lit dans les préférences `com.apple.spaces` (`SpacesDisplayConfiguration`), avec son `ManagedSpaceID`,
/// le numéro de bureau de Top Dock ; le bureau d'origine de l'écran principal y a l'uuid vide, comme sa
/// clé dans `Index.plist`. Une entrée désigne l'image par `Linked.Content.Choices[0]` (fond partagé avec
/// l'économiseur d'écran, `Type` « linked ») ou `Desktop.Content.Choices[0]` (économiseur réglé à part, `Type`
/// « individual », à côté d'`Idle`) : `Configuration` (une plist binaire avec `url.relative`) ou
/// `Files[0].relative`. Lecture seule, rien n'est écrit ;
/// décodage pur et testé, lectures de fichiers à part.
enum FondsBureaux {
    /// URL de l'image choisie pour ce bureau sur cet écran, `nil` si rien ne se lit (format inconnu,
    /// fond animé sans fichier, macOS plus ancien).
    static func url(ecran: String, bureau: UInt64) -> URL? {
        guard let uuid = uuids(configuration: configurationEspaces())[bureau],
              let index = NSDictionary(contentsOf: cheminIndex) as? [String: Any]
        else {
            return nil
        }
        return url(index: index, bureau: uuid, ecran: ecran)
    }

    static let cheminIndex = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/com.apple.wallpaper/Store/Index.plist")

    private static func configurationEspaces() -> [String: Any] {
        CFPreferencesCopyAppValue("SpacesDisplayConfiguration" as CFString, "com.apple.spaces" as CFString)
            as? [String: Any] ?? [:]
    }

    /// uuid de chaque bureau (`ManagedSpaceID`), d'après `SpacesDisplayConfiguration`.
    static func uuids(configuration: [String: Any]) -> [UInt64: String] {
        let donnees = configuration["Management Data"] as? [String: Any]
        let ecrans = donnees?["Monitors"] as? [[String: Any]] ?? []
        var uuids: [UInt64: String] = [:]
        for ecran in ecrans {
            for bureau in ecran["Spaces"] as? [[String: Any]] ?? [] {
                guard let uuid = bureau["uuid"] as? String,
                      let id = (bureau["ManagedSpaceID"] as? NSNumber ?? bureau["id64"] as? NSNumber)?.uint64Value
                else {
                    continue
                }
                uuids[id] = uuid
            }
        }
        return uuids
    }

    /// URL de l'image de l'entrée la plus précise pour ce bureau sur cet écran.
    static func url(index: [String: Any], bureau: String, ecran: String) -> URL? {
        let espace = (index["Spaces"] as? [String: Any])?[bureau] as? [String: Any]
        let candidates: [Any?] = [
            (espace?["Displays"] as? [String: Any])?[ecran],
            espace?["Default"],
            (index["Displays"] as? [String: Any])?[ecran],
            index["SystemDefault"],
        ]
        // La première entrée qui désigne un fond décide, même si son image ne se lit pas (fond animé) : un
        // fond plus général serait faux. Une entrée sans fond (économiseur seul, `Type` « idle ») est passée.
        guard let entree = candidates.lazy.compactMap({ $0 as? [String: Any] }).first(where: { fond(de: $0) != nil })
        else {
            return nil
        }
        return url(entree: entree)
    }

    /// Partie « fond d'écran » d'une entrée, d'après son `Type` : `Linked` (« linked », fond partagé avec
    /// l'économiseur) ou `Desktop` (« individual », économiseur à part) ; `Type` absent ou inconnu : `Linked`,
    /// sinon `Desktop`. Jamais `Idle`, l'économiseur.
    static func fond(de entree: [String: Any]) -> [String: Any]? {
        let lie = entree["Linked"] as? [String: Any]
        let seul = entree["Desktop"] as? [String: Any]
        switch entree["Type"] as? String {
        case "linked": return lie
        case "individual": return seul
        default: return lie ?? seul
        }
    }

    /// Image désignée par une `Configuration` décodée : `url.relative`, ou la vignette d'un fond animé
    /// (`assetID`, vidéo des aerials : `aerials/thumbnails/<assetID>.png`).
    static func url(configuration: [String: Any]) -> URL? {
        if let relative = (configuration["url"] as? [String: Any])?["relative"] as? String {
            return URL(string: relative)
        }
        if let asset = configuration["assetID"] as? String, !asset.isEmpty {
            return dossierWallpaper.appendingPathComponent("aerials/thumbnails/\(asset).png")
        }
        return nil
    }

    static let dossierWallpaper = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/com.apple.wallpaper")
    static let dossierImagesDynamiques = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/com.apple.mobileAssetDesktop")

    /// Fichier image d'un fond : un `.madesktop` (fond dynamique) ne contient pas d'image mais son
    /// `mobileAssetID`, l'image téléchargée dans `com.apple.mobileAssetDesktop/<id>.heic`, ou à défaut sa
    /// petite vignette (`thumbnailPath`). `nil` : l'URL est déjà une image.
    static func image(de url: URL) -> URL? {
        guard url.pathExtension.lowercased() == "madesktop",
              let description = NSDictionary(contentsOf: url) as? [String: Any]
        else {
            return nil
        }
        return image(madesktop: description) { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Image d'un `.madesktop` décodé, la première qui `existe`.
    static func image(madesktop description: [String: Any], existe: (URL) -> Bool) -> URL? {
        if let asset = description["mobileAssetID"] as? String, !asset.isEmpty {
            let complete = dossierImagesDynamiques.appendingPathComponent("\(asset).heic")
            if existe(complete) {
                return complete
            }
        }
        if let vignette = description["thumbnailPath"] as? String {
            let url = URL(fileURLWithPath: vignette)
            if existe(url) {
                return url
            }
        }
        return nil
    }

    /// URL de l'image d'une entrée (sa partie fond d'écran, `fond(de:)`) : `Configuration` (plist binaire),
    /// sinon `Files`.
    static func url(entree: [String: Any]) -> URL? {
        let contenu = fond(de: entree)?["Content"] as? [String: Any]
        guard let choix = (contenu?["Choices"] as? [[String: Any]])?.first else { return nil }
        if let donnees = choix["Configuration"] as? Data, !donnees.isEmpty,
           let configuration = try? PropertyListSerialization.propertyList(from: donnees, format: nil)
           as? [String: Any],
           let url = url(configuration: configuration)
        {
            return url
        }
        if let fichier = (choix["Files"] as? [[String: Any]])?.first,
           let relative = fichier["relative"] as? String
        {
            return URL(string: relative)
        }
        return nil
    }
}
