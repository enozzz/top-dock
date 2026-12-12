import XCTest
@testable import TopDock

/// Bureau choisi pendant Mission Control, réouverture pendant la veille qui suit la fermeture, échos d'un envoi.
extension IconesMissionControlTests {
    /// Un bureau choisi pendant Mission Control montre aussitôt ses icônes, sans lecture ; les lectures qui disent
    /// encore les bureaux d'avant ne les font pas revenir, celle qui dit le nouveau ne change rien.
    func testBureauChoisi_iconesAussitot() {
        let module = monter()
        signaux.envoyer(.ouverture)
        rendre(ouverte([safari, ailleurs], bureaux: [3, 5]))
        XCTAssertEqual(affichages.last?.icones.map(\.bundle), ["com.apple.Safari"])
        module.bureauChoisi(9, parmi: [3, 9])
        XCTAssertEqual(affichages.count, 2, "sans attendre une lecture")
        XCTAssertEqual(affichages.last?.icones.map(\.bundle), ["com.apple.Mail"])
        XCTAssertEqual(affichages.last?.anime, false)
        rendre(ouverte([safari, ailleurs], bureaux: [3, 5]))
        XCTAssertEqual(affichages.count, 2, "macOS pas encore à jour : le choix tient")
        rendre(ouverte([safari, ailleurs], bureaux: [9, 5]))
        XCTAssertEqual(affichages.count, 2)
    }

    /// Changement refusé par macOS : passé `attenteBureauChoisi`, les bureaux lus l'emportent. Hors de Mission
    /// Control, un choix est ignoré.
    func testBureauChoisi_refuse_puisHorsMissionControl() {
        let module = monter()
        module.bureauChoisi(9, parmi: [3, 9])
        XCTAssertTrue(affichages.isEmpty)
        signaux.envoyer(.ouverture)
        rendre(ouverte([safari, ailleurs], bureaux: [3]))
        module.bureauChoisi(9, parmi: [3, 9])
        maintenant += IconesMissionControl.attenteBureauChoisi
        rendre(ouverte([safari, ailleurs], bureaux: [3]))
        XCTAssertEqual(affichages.map { $0.icones.map(\.bundle) }, [
            ["com.apple.Safari"], ["com.apple.Mail"], ["com.apple.Safari"],
        ])
    }

    /// Deux choix de suite sur le même écran : le second remplace le premier, même quand macOS affiche le premier
    /// entre-temps, et tient jusqu'à ce que macOS l'affiche.
    func testBureauChoisi_deuxChoixDeSuite_memeEcran() {
        let module = monter()
        let cinq = VignetteMC(
            bundle: "com.apple.Notes",
            bureau: 5,
            cadre: CGRect(x: 600, y: 200, width: 200, height: 100)
        )
        let toutes = [safari, ailleurs, cinq]
        signaux.envoyer(.ouverture)
        rendre(ouverte(toutes, bureaux: [3]))
        module.bureauChoisi(9, parmi: [3, 5, 9])
        module.bureauChoisi(5, parmi: [3, 5, 9])
        rendre(ouverte(toutes, bureaux: [9]))
        rendre(ouverte(toutes, bureaux: [5]))
        XCTAssertEqual(affichages.map { $0.icones.map(\.bundle) }, [
            ["com.apple.Safari"], ["com.apple.Mail"], ["com.apple.Notes"],
        ])
    }

    /// Un choix sur chaque écran : le second garde le premier, et chacun tient jusqu'à ce que macOS l'affiche.
    func testBureauChoisi_deuxEcrans() {
        let module = monter()
        let toutes: [VignetteMC] = [("a", 3), ("b", 9), ("c", 7), ("d", 8)].map { bundle, bureau in
            VignetteMC(
                bundle: bundle,
                bureau: bureau,
                cadre: CGRect(x: 100 * Double(bureau), y: 200, width: 80, height: 60)
            )
        }
        signaux.envoyer(.ouverture)
        rendre(ouverte(toutes, bureaux: [3, 7]))
        module.bureauChoisi(9, parmi: [3, 9])
        module.bureauChoisi(8, parmi: [7, 8])
        rendre(ouverte(toutes, bureaux: [9, 7]))
        rendre(ouverte(toutes, bureaux: [9, 8]))
        XCTAssertEqual(affichages.map { Set($0.icones.map(\.bundle)) }, [["a", "c"], ["b", "c"], ["b", "d"]])
    }

    /// Après la fermeture, un choix est ignoré : l'arbre encore lu est celui d'avant.
    func testBureauChoisi_apresFermeture_ignore() {
        let module = monter()
        signaux.envoyer(.ouverture)
        rendre(ouverte([safari, ailleurs], bureaux: [3]))
        signaux.envoyer(.fermeture)
        module.bureauChoisi(9, parmi: [3, 9])
        XCTAssertEqual(affichages.count, 1)
    }

    // MARK: - Veille après la fermeture

    /// Rouvert pendant la veille sans que l'arbre d'avant ait été vu parti : le signal du témoin suffit, la
    /// lecture suivante est complète et montre les icônes.
    func testRouvertPendantLaVeille_arbreJamaisParti() {
        let module = monter()
        signaux.envoyer(.ouverture)
        rendre(ouverte([safari]))
        signaux.envoyer(.fermeture)
        while lectures.count > 1 {
            rendreSansSuite(ouverte([safari]))
        }
        rendre(ouverte([safari]))
        XCTAssertEqual(complets.last, false, "arbre d'avant : présence seule")
        signaux.envoyer(.ouverture)
        rendre(ouverte([safari]))
        XCTAssertEqual(complets.last, true)
        rendre(ouverte([safari]))
        XCTAssertEqual(affichages.map(\.anime), [true, true])
        XCTAssertEqual(module.ouvertures, 2)
    }

    // MARK: - Échos d'un envoi

    /// Mission Control fermé, la transition qui suit de près un changement de bureau envoyé par Top Dock en est
    /// l'écho : ignorée, mais comptée ; plus tard, une transition relance la recherche.
    func testTransition_echoDUnEnvoi_ignoree() {
        let transitions = SignauxFactices()
        let module = monter(transitions: transitions)
        module.bureauChoisi(9, parmi: [3, 9])
        maintenant += 0.05
        transitions.envoyer(.transition)
        XCTAssertTrue(lectures.isEmpty)
        maintenant += IconesMissionControl.echoEnvoi
        transitions.envoyer(.transition)
        XCTAssertEqual(lectures.count, 1)
        XCTAssertEqual(module.transitionsRecues, 2)
    }
}
