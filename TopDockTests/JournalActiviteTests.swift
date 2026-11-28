import os
import XCTest
@testable import TopDock

/// Journal d'activité des 30 dernières secondes : durée, répétitions, tampon de taille fixe.
final class JournalActiviteTests: XCTestCase {
    /// Horloge réglée à la main.
    private final class Horloge: Sendable {
        private let instant = OSAllocatedUnfairLock(initialState: Date(timeIntervalSinceReferenceDate: 1000))

        var maintenant: Date {
            instant.withLock { $0 }
        }

        func avancer(_ secondes: TimeInterval) {
            instant.withLock { $0 = $0.addingTimeInterval(secondes) }
        }
    }

    private func journal(capacite: Int = 1000) -> (JournalActivite, Horloge) {
        let horloge = Horloge()
        return (JournalActivite(capacite: capacite, horloge: { horloge.maintenant }), horloge)
    }

    func testGardeSeulementLesTrenteDernieresSecondes() {
        let (journal, horloge) = journal()
        journal.noter(.survol, "ancienne")
        horloge.avancer(20)
        journal.noter(.clic, "récente")
        horloge.avancer(15)
        XCTAssertEqual(journal.entrees().map(\.texte), ["récente"], "35 s après, la première est partie")
        horloge.avancer(16)
        XCTAssertTrue(journal.entrees().isEmpty)
    }

    func testRepetitionsCompteesSurLaPrecedente() {
        let (journal, horloge) = journal()
        journal.noter(.fenetres, "événement fenetres")
        horloge.avancer(1)
        journal.noter(.fenetres, "événement fenetres")
        horloge.avancer(1)
        journal.noter(.fenetres, "événement fenetres")
        let entrees = journal.entrees()
        XCTAssertEqual(entrees.count, 1)
        XCTAssertEqual(entrees.first?.repetitions, 3)
        XCTAssertEqual(entrees.first.map { $0.fin.timeIntervalSince($0.debut) }, 2)
        // Une autre étape entre deux, ou plus de 2 s d'écart : une nouvelle ligne.
        journal.noter(.clic, "pastille 0")
        journal.noter(.fenetres, "événement fenetres")
        horloge.avancer(3)
        journal.noter(.fenetres, "événement fenetres")
        XCTAssertEqual(journal.entrees().map(\.repetitions), [3, 1, 1, 1])
    }

    func testTamponDeTailleFixe_lesPlusAnciennesPartentDAbord() {
        let (journal, _) = journal(capacite: 3)
        for numero in 1 ... 5 {
            journal.noter(.clic, "clic \(numero)")
        }
        XCTAssertEqual(journal.entrees().map(\.texte), ["clic 3", "clic 4", "clic 5"])
    }

    func testTexteCoupe() {
        let (journal, _) = journal()
        journal.noter(.message, String(repeating: "a", count: 1000))
        XCTAssertEqual(journal.entrees().first?.texte.count, JournalActivite.longueurMax + 1)
        XCTAssertEqual(journal.entrees().first?.texte.last, "…")
    }

    func testNoterDepuisPlusieursFils() async {
        let (journal, _) = journal(capacite: 10000)
        await withTaskGroup(of: Void.self) { groupe in
            for fil in 0 ..< 8 {
                groupe.addTask {
                    for numero in 0 ..< 200 {
                        journal.noter(.fenetres, "fil \(fil) étape \(numero)")
                    }
                }
            }
        }
        XCTAssertEqual(journal.entrees().count, 1600)
    }
}
