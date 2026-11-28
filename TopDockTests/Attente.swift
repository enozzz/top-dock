import XCTest

@MainActor
extension XCTestCase {
    /// Remplit `attente` dès que `condition` est vraie, vérifiée à chaque tour de boucle (plutôt
    /// qu'après une durée fixe).
    func attendre(_ attente: XCTestExpectation, _ condition: @escaping @MainActor () -> Bool) {
        func verifier() {
            if condition() {
                attente.fulfill()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { verifier() }
            }
        }
        verifier()
    }

    /// Attend, fil principal libre, que `condition` soit vraie : vérifiée toutes les 5 ms, pendant
    /// `limite` au plus. La limite est large (un Mac chargé ne fait pas échouer le test) et ne coûte
    /// rien quand tout va bien : on repart dès que la condition est remplie, après avoir laissé tourner
    /// les tâches déjà prêtes (une égalité exacte vérifiée ensuite voit aussi ce qui suit aussitôt).
    /// Pour vérifier que rien ne se passe pendant un délai, piloter ce délai (`AttenteFactice`).
    func attendreQue(
        _ description: String,
        limite: Duration = .seconds(5),
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: () -> Bool
    ) async {
        let fin = ContinuousClock.now + limite
        while !condition() {
            guard ContinuousClock.now < fin else {
                XCTFail("\(description) : toujours faux après \(limite)", file: file, line: line)
                return
            }
            try? await Task.sleep(for: .milliseconds(5))
        }
        for _ in 0 ..< 20 {
            await Task.yield()
        }
    }
}
