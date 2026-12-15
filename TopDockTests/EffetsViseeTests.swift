import XCTest
@testable import TopDock

/// Ce que la visée fait aux bureaux en miniature : la fenêtre visée grossit et les autres se resserrent autour
/// d'elle, ce qui n'est pas visé s'assombrit selon le réglage (logique pure).
final class EffetsViseeTests: XCTestCase {
    /// Bureau 2 : fenêtres 0, 1, 2 ; bureau 3 : fenêtre 3 ; fenêtre 4 libre (dans aucun bureau).
    private let bureaux: [UInt64: [Int]] = [2: [0, 1, 2], 3: [3]]

    private func options(
        loupe: CGFloat? = nil,
        assombrir: ReglagesApercus.Assombrir = .jamais,
        voile: CGFloat = 0.4
    ) -> OptionsVisee {
        OptionsVisee(loupeFenetres: loupe, assombrir: assombrir, assombrissement: voile)
    }

    // MARK: Loupe des fenêtres

    func testLoupe_laFenetreViseeGrossit_seulementSurLesApercus() {
        let surLesApercus = EffetsVisee.calculer(
            ViseeApercus(bureau: 2, fenetre: 1, directe: true, grossie: 1),
            options: options(loupe: 1.4),
            bureaux: bureaux
        )
        XCTAssertEqual(surLesApercus.loupe, EffetsVisee.Loupe(bureau: 2, rang: 1, facteur: 1.4))
        XCTAssertTrue(surLesApercus.voiles.isEmpty, "sans assombrissement, rien ne s'assombrit")
        let pasEncorePosee = EffetsVisee.calculer(
            ViseeApercus(bureau: 2, fenetre: 1, directe: true),
            options: options(loupe: 1.4),
            bureaux: bureaux
        )
        XCTAssertNil(pasEncorePosee.loupe, "la souris pas encore posée sur la fenêtre")
        let parLaBarre = EffetsVisee.calculer(
            ViseeApercus(bureau: 2, fenetre: 1, directe: false, grossie: 1),
            options: options(loupe: 1.4),
            bureaux: bureaux
        )
        XCTAssertNil(parLaBarre.loupe, "l'icône survolée dans la barre ne grossit pas sa fenêtre")
    }

    func testLoupe_coupee_ouFenetreLibre_ouSansFenetre_rien() {
        XCTAssertNil(EffetsVisee.calculer(
            ViseeApercus(bureau: 2, fenetre: 1, directe: true, grossie: 1), options: options(), bureaux: bureaux
        ).loupe)
        XCTAssertNil(EffetsVisee.calculer(
            ViseeApercus(bureau: 2, fenetre: 4, directe: true, grossie: 4), options: options(loupe: 1.4),
            bureaux: bureaux
        ).loupe, "une fenêtre hors des bureaux en miniature ne grossit pas")
        XCTAssertNil(EffetsVisee.calculer(
            ViseeApercus(bureau: 2, fenetre: nil, directe: false), options: options(loupe: 1.4), bureaux: bureaux
        ).loupe, "par la barre, il faut l'icône d'une fenêtre")
        XCTAssertNil(EffetsVisee.calculer(
            ViseeApercus(bureau: 2, fenetre: 1, directe: true, grossie: 1), options: options(loupe: 1), bureaux: bureaux
        ).loupe)
    }

    func testLoupe_sourisSurLeFondDUnBureau_rienNeGrossit() {
        let effets = EffetsVisee.calculer(
            ViseeApercus(bureau: 2, fenetre: nil, directe: true),
            options: options(loupe: 1.4),
            bureaux: bureaux
        )
        XCTAssertNil(effets.loupe)
    }

    // MARK: Assombrissement

    func testAssombrir_seulementLesAutresBureaux_leBureauViseResteClair() {
        var reglage = options(assombrir: .toujours)
        reglage.portee = .autresBureaux
        let effets = EffetsVisee.calculer(
            ViseeApercus(bureau: 2, fenetre: 1, directe: true),
            options: reglage,
            bureaux: bureaux
        )
        XCTAssertEqual(effets.voilesBureaux, [3: 0.4])
        XCTAssertEqual(Set(effets.voiles.keys), [3])
        let seul = EffetsVisee.calculer(
            ViseeApercus(bureau: 2, fenetre: 0, directe: true),
            options: reglage,
            bureaux: [2: [0, 1, 2]]
        )
        XCTAssertEqual(seul, .aucun, "un bureau seul reste clair")
    }

    func testAssombrir_jamais_rien() {
        let effets = EffetsVisee.calculer(
            ViseeApercus(bureau: 2, fenetre: 1, directe: true), options: options(), bureaux: bureaux
        )
        XCTAssertEqual(effets, .aucun)
    }

    func testAssombrir_surLaBarre_lesAutresBureauxEtLesAutresFenetres() {
        let effets = EffetsVisee.calculer(
            ViseeApercus(bureau: 2, fenetre: 1, directe: false),
            options: options(assombrir: .barre, voile: 0.5),
            bureaux: bureaux
        )
        XCTAssertEqual(effets.voilesBureaux, [2: 0.5, 3: 0.5], "tout le bureau visé, sauf sa fenêtre visée")
        XCTAssertEqual(effets.voiles, [0: 0.5, 2: 0.5, 3: 0.5], "la fenêtre visée reste claire")
    }

    func testAssombrir_surLaBarre_rienSurLesApercus() {
        let effets = EffetsVisee.calculer(
            ViseeApercus(bureau: 2, fenetre: 1, directe: true),
            options: options(assombrir: .barre),
            bureaux: bureaux
        )
        XCTAssertTrue(effets.voiles.isEmpty)
        XCTAssertTrue(effets.voilesBureaux.isEmpty)
    }

    func testAssombrir_surLesApercus_rienSurLaBarre() {
        let surLaBarre = EffetsVisee.calculer(
            ViseeApercus(bureau: 2, fenetre: 1, directe: false),
            options: options(assombrir: .apercus),
            bureaux: bureaux
        )
        XCTAssertEqual(surLaBarre, .aucun)
        let dessus = EffetsVisee.calculer(
            ViseeApercus(bureau: 2, fenetre: 1, directe: true),
            options: options(assombrir: .apercus),
            bureaux: bureaux
        )
        XCTAssertEqual(Set(dessus.voiles.keys), [0, 2, 3])
    }

    func testAssombrir_toujours_lesDeuxCas() {
        for directe in [false, true] {
            let effets = EffetsVisee.calculer(
                ViseeApercus(bureau: 3, fenetre: nil, directe: directe),
                options: options(assombrir: .toujours),
                bureaux: bureaux
            )
            XCTAssertEqual(effets.voilesBureaux, [2: 0.4], "seul le bureau visé reste clair")
            XCTAssertEqual(Set(effets.voiles.keys), [0, 1, 2], "pas de fenêtre visée : tout son bureau reste clair")
        }
    }

    func testAssombrir_bureauSeul_toutSaufLaFenetreVisee() {
        let effets = EffetsVisee.calculer(
            ViseeApercus(bureau: 2, fenetre: 0, directe: true),
            options: options(assombrir: .toujours),
            bureaux: [2: [0, 1, 2]]
        )
        XCTAssertEqual(effets.voilesBureaux, [2: 0.4], "son fond aussi")
        XCTAssertEqual(Set(effets.voiles.keys), [1, 2])
    }

    func testAssombrir_bureauViseSansFenetre_resteClair() {
        let seul = EffetsVisee.calculer(
            ViseeApercus(bureau: 2, fenetre: nil, directe: true),
            options: options(assombrir: .toujours),
            bureaux: [2: [0, 1, 2]]
        )
        XCTAssertEqual(seul, .aucun)
        let cotes = EffetsVisee.calculer(
            ViseeApercus(bureau: 2, fenetre: nil, directe: false),
            options: options(assombrir: .toujours),
            bureaux: bureaux
        )
        XCTAssertEqual(cotes.voilesBureaux, [3: 0.4], "seulement les autres bureaux")
        XCTAssertEqual(Set(cotes.voiles.keys), [3])
    }

    func testAssombrir_fenetreLibre_lesBureauxEnMiniatureSAssombrissent() {
        // Le bureau de la pastille n'a que la fenêtre libre (celle de l'icône) : les bureaux d'ailleurs sont
        // assombris, la fenêtre libre non.
        let effets = EffetsVisee.calculer(
            ViseeApercus(bureau: 1, fenetre: 4, directe: false),
            options: options(assombrir: .barre),
            bureaux: bureaux
        )
        XCTAssertEqual(Set(effets.voilesBureaux.keys), [2, 3])
        XCTAssertNil(effets.voiles[4])
    }

    func testAssombrir_bureauDeduitDeLaFenetre() {
        let effets = EffetsVisee.calculer(
            ViseeApercus(bureau: nil, fenetre: 3, directe: true),
            options: options(assombrir: .apercus),
            bureaux: bureaux
        )
        XCTAssertEqual(effets.voilesBureaux, [2: 0.4, 3: 0.4])
        XCTAssertNil(effets.voiles[3])
    }

    func testAssombrir_sansBureauVise_rienDeBureau() {
        let effets = EffetsVisee.calculer(
            ViseeApercus(bureau: nil, fenetre: nil, directe: true),
            options: options(assombrir: .toujours),
            bureaux: bureaux
        )
        XCTAssertEqual(effets, .aucun)
    }

    // MARK: Fenêtre grossie, souris passée vite ailleurs

    func testAssombrir_laFenetreGrossieResteClaire_sourisPasseeSurUneAutre() {
        let effets = EffetsVisee.calculer(
            ViseeApercus(bureau: 2, fenetre: 2, directe: true, grossie: 1),
            options: OptionsVisee(loupeFenetres: 1.4, assombrir: .apercus, assombrissement: 0.4, portee: .horsFenetre),
            bureaux: bureaux
        )
        XCTAssertEqual(effets.loupe?.rang, 1, "la fenêtre grossie le reste jusqu'à l'arrêt de la souris")
        XCTAssertNil(effets.voiles[1], "elle ne s'assombrit pas")
        XCTAssertNil(effets.voiles[2], "la fenêtre sous la souris non plus")
        XCTAssertEqual(effets.voiles[0], 0.4)
        XCTAssertEqual(effets.voiles[3], 0.4)
    }

    func testAssombrir_leBureauDeLaFenetreGrossieResteClair_sourisPasseeSurUnAutreBureau() {
        let effets = EffetsVisee.calculer(
            ViseeApercus(bureau: 3, fenetre: 3, directe: true, grossie: 1),
            options: options(loupe: 1.4, assombrir: .apercus),
            bureaux: bureaux
        )
        XCTAssertEqual(effets.loupe?.bureau, 2)
        XCTAssertNil(effets.voilesBureaux[2], "son bureau reste clair")
        XCTAssertTrue([0, 1, 2].allSatisfy { effets.voiles[$0] == nil }, "ses fenêtres aussi : \(effets.voiles)")
    }
}
