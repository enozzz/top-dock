import XCTest
@testable import TopDock

/// Rapport d'un problème : lignes du journal, fichier, réglages modifiés.
@MainActor
final class RapportActiviteTests: XCTestCase {
    private let instant = Date(timeIntervalSinceReferenceDate: 1000)

    private func rapport(lignes: Int = 2) -> RapportActivite {
        let entrees = (0 ..< lignes).map { numero in
            JournalActivite.Entree(
                debut: instant.addingTimeInterval(-12.34 + Double(numero)),
                fin: instant.addingTimeInterval(-12.34 + Double(numero)),
                categorie: .survol,
                texte: "pastille \(numero) de ecran-1 : bureau 4"
            )
        }
        var rapport = RapportActivite(instant: instant, activite: entrees)
        rapport.systeme = ["Top Dock 0.1.0 (1, Debug)"]
        return rapport
    }

    func testLigne_tempsAvantLaDemandeEtRepetitions() {
        let rapport = rapport()
        var entree = JournalActivite.Entree(
            debut: instant.addingTimeInterval(-3),
            fin: instant.addingTimeInterval(-1.8),
            categorie: .fenetres,
            texte: "événement fenetres"
        )
        entree.repetitions = 4
        XCTAssertEqual(rapport.ligne(entree), "-3.0 s  [fenetres] événement fenetres (×4 en 1.2 s)")
        XCTAssertTrue(rapport.texteJoint.contains("-12.3 s  [survol] pastille 0 de ecran-1 : bureau 4"))
        XCTAssertTrue(rapport.texteJoint.contains("## Activité des 30 dernières secondes"))
        XCTAssertTrue(rapport.texteJoint.contains("## Réglages modifiés\n(rien)"))
    }

    func testFichier_nomTriableEtGarderLesPlusRecents() throws {
        let paris = try XCTUnwrap(TimeZone(identifier: "Europe/Paris"))
        let date = Date(timeIntervalSince1970: 1_793_500_000) // date fixe, 02:26:40 UTC
        XCTAssertEqual(RapportActivite.nomFichier(date, fuseau: paris), "rapport-2026-11-01-032640.txt")
        let noms = [
            "rapport-2026-10-01-000000.txt",
            "autre.txt",
            "rapport-2026-11-01-000000.txt",
            "rapport-2026-10-15-000000.txt",
        ]
        XCTAssertEqual(RapportActivite.rapportsEnTrop(noms, garder: 2), ["rapport-2026-10-01-000000.txt"])
        let texte = rapport().texteFichier()
        XCTAssertTrue(texte.hasPrefix("# Rapport Top Dock du "))
        XCTAssertTrue(texte.contains("\n\n## Système\nTop Dock 0.1.0 (1, Debug)"))
    }

    func testArchive_enregistreEtEfface() throws {
        let dossier = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dossier) }
        let archive = ArchiveRapports(dossier: dossier, garder: 2)
        for jour in 1 ... 3 {
            XCTAssertNotNil(archive.enregistrer("rapport \(jour)", nom: "rapport-2026-11-0\(jour)-000000.txt"))
        }
        let noms = try FileManager.default.contentsOfDirectory(atPath: dossier.path).sorted()
        XCTAssertEqual(noms, ["rapport-2026-11-02-000000.txt", "rapport-2026-11-03-000000.txt"])
    }

    func testReglagesModifies_seulementCeQuiDiffere() {
        XCTAssertTrue(RapportActivite.reglagesModifies(.standard).isEmpty)
        var reglages = Reglages.standard
        reglages.actionClicMilieuLogo = .fermerFenetre
        XCTAssertEqual(RapportActivite.reglagesModifies(reglages), ["actionClicMilieuLogo = \"fermerFenetre\""])
        XCTAssertEqual(RapportActivite.clesChangees(.standard, reglages), ["actionClicMilieuLogo"])
    }
}
