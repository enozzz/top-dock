import XCTest
@testable import TopDock

/// Nom d'une app lu dans son paquet, quand macOS ne donne pas `localizedName`.
@MainActor
final class NomDuPaquetTests: XCTestCase {
    private func paquet(_ infos: [String: String]) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("Essai.app")
        let contenu = url.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contenu, withIntermediateDirectories: true)
        let donnees = try PropertyListSerialization.data(fromPropertyList: infos, format: .xml, options: 0)
        try donnees.write(to: contenu.appendingPathComponent("Info.plist"))
        addTeardownBlock { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        return url
    }

    func testNomDuPaquet_nomAfficheDAbordPuisNom() throws {
        let affiche = try paquet(["CFBundleName": "exemple", "CFBundleDisplayName": "Mon exemple"])
        XCTAssertEqual(ActionsSysteme.nomDuPaquet(affiche), "Mon exemple")
        let simple = try paquet(["CFBundleName": "mon-app", "CFBundleIdentifier": "com.exemple.app"])
        XCTAssertEqual(ActionsSysteme.nomDuPaquet(simple), "mon-app")
        XCTAssertNil(try ActionsSysteme.nomDuPaquet(paquet(["CFBundleIdentifier": "com.exemple.essai"])))
        let afficheVide = try paquet(["CFBundleDisplayName": "", "CFBundleName": "essai"])
        XCTAssertEqual(ActionsSysteme.nomDuPaquet(afficheVide), "essai", "un nom affiché vide ne compte pas")
    }

    func testNomApp_processusDisparu_nil() {
        // Un numéro de processus qui n'existe pas : nil (BarresController+Groupes s'en sert pour une app quittée).
        XCTAssertNil(ActionsSysteme().nomApp(pid_t(Int32.max - 7)))
    }

    func testNomApp_processusCourant_unNom() {
        XCTAssertNotNil(ActionsSysteme().nomApp(ProcessInfo.processInfo.processIdentifier))
    }
}
