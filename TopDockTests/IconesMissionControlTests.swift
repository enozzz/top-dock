import XCTest
@testable import TopDock

@MainActor
final class SignauxFactices: SignauxMissionControl {
    var signal: (@MainActor (SignalMC) -> Void)?
    var demarrages = 0
    var enPlace = false

    func demarrer(_ signal: @escaping @MainActor (SignalMC) -> Void) {
        self.signal = signal
        demarrages += 1
        enPlace = true
    }

    func arreter() {
        signal = nil
        enPlace = false
    }

    func envoyer(_ signal: SignalMC) {
        self.signal?(signal)
    }
}

/// Module « Mission Control » : l'icône de son app, en grand, sur chaque fenêtre de Mission Control.
@MainActor
final class IconesMissionControlTests: XCTestCase {
    let signaux = SignauxFactices()
    /// Lectures demandées, dont le résultat n'est pas encore rendu.
    var lectures: [@MainActor (LectureMC) -> Void] = []
    private var differes: [() -> Void] = []
    /// Lecture complète (vrai) ou de présence seule, pour chaque lecture demandée.
    var complets: [Bool] = []
    /// Délais demandés entre deux lectures.
    private var delais: [TimeInterval] = []
    var affichages: [(icones: [IconeMC], anime: Bool)] = []
    private var effacements: [Bool] = []
    private var journal: [String] = []
    var maintenant = Date(timeIntervalSince1970: 1000)
    /// Le module monté, retenu le temps du test (les signaux ne le retiennent pas).
    private var module: IconesMissionControl?

    let safari = VignetteMC(
        bundle: "com.apple.Safari",
        bureau: 3,
        cadre: CGRect(x: 100, y: 200, width: 400, height: 300)
    )
    private let notes = VignetteMC(
        bundle: "com.apple.Notes",
        bureau: 3,
        cadre: CGRect(x: 600, y: 200, width: 200, height: 100)
    )
    let ailleurs = VignetteMC(
        bundle: "com.apple.Mail",
        bureau: 9,
        cadre: CGRect(x: 40, y: 20, width: 80, height: 50)
    )

    /// `transitions` : transitions annoncées par le serveur de fenêtres ; aucune par défaut (le témoin seul).
    func monter(transitions: SignauxMissionControl? = nil) -> IconesMissionControl {
        let module = IconesMissionControl(.init(
            signaux: signaux,
            transitions: transitions,
            lire: { _ in .fermee },
            lireEnArrierePlan: { [unowned self] complet, _, fin in
                complets.append(complet)
                lectures.append(fin)
            },
            afficher: { [unowned self] in affichages.append(($0, $1)) },
            effacer: { [unowned self] in effacements.append($0) },
            noter: { [unowned self] in journal.append($0) },
            horloge: { [unowned self] in maintenant },
            apres: { [unowned self] delai, action in
                delais.append(delai)
                differes.append(action)
            }
        ))
        module.activer(true)
        self.module = module
        return module
    }

    /// Rend le résultat de la lecture en attente, puis lance la suivante si le module l'a demandée.
    func rendre(_ lue: LectureMC) {
        rendreSansSuite(lue)
        lancerSuites()
    }

    /// Rend le résultat de la lecture en attente ; la suivante attend `lancerSuites`.
    func rendreSansSuite(_ lue: LectureMC) {
        guard !lectures.isEmpty else { return XCTFail("aucune lecture en attente") }
        lectures.removeFirst()(lue)
    }

    private func lancerSuites() {
        let suites = differes
        differes = []
        suites.forEach { $0() }
    }

    func ouverte(_ vignettes: [VignetteMC], bureaux: Set<UInt64> = [3]) -> LectureMC {
        .ouverte(vignettes, bureauxAffiches: bureaux)
    }

    // MARK: - Suivi de Mission Control

    /// Rien n'est lu avant que le témoin signale Mission Control.
    func testRepos_aucuneLecture() {
        _ = monter()
        XCTAssertEqual(signaux.demarrages, 1)
        XCTAssertTrue(lectures.isEmpty)
        XCTAssertTrue(differes.isEmpty)
    }

    /// Ouvert : les icônes grandissent une fois ; une lecture identique ne redessine rien, des vignettes qui
    /// changent sont reposées telles quelles ; fermé selon le témoin, elles rapetissent, l'arbre d'avant encore là
    /// ne les fait pas revenir, et les lectures s'arrêtent une fois la veille passée.
    func testOuverture_suiviPuisFermeture() {
        let module = monter()
        module.tailleMax = 128
        signaux.envoyer(.ouverture)
        rendre(ouverte([safari]))
        XCTAssertEqual(affichages.count, 1)
        XCTAssertEqual(affichages.last?.anime, true)
        XCTAssertEqual(lectures.count, 1, "lecture suivante demandée")
        rendre(ouverte([safari]))
        XCTAssertEqual(affichages.count, 1, "rien de changé")
        rendre(ouverte([safari, notes]))
        XCTAssertEqual(affichages.count, 2)
        XCTAssertEqual(affichages.last?.anime, false)
        XCTAssertEqual(affichages.last?.icones.count, 2)
        signaux.envoyer(.fermeture)
        XCTAssertEqual(effacements, [true])
        rendre(ouverte([safari]))
        XCTAssertEqual(affichages.count, 2, "une lecture partie avant la fermeture ne repose rien")
        rendre(ouverte([safari]))
        XCTAssertEqual(affichages.count, 2, "l'arbre d'avant, pas encore parti")
        rendre(.fermee)
        maintenant += IconesMissionControl.veilleApresFermeture
        rendre(.fermee)
        XCTAssertTrue(lectures.isEmpty, "plus de lecture")
        XCTAssertEqual(
            journal, ["Mission Control ouvert : 1 icônes, 1 apps", "Mission Control refermé : icônes retirées"]
        )
    }

    /// Refermé sans signal du témoin : la lecture qui ne trouve plus Mission Control retire les icônes, puis le
    /// cherche encore 1,5 s (un bureau choisi dans Mission Control refait son arbre un instant).
    func testFermetureVueALaLecture() {
        _ = monter()
        signaux.envoyer(.ouverture)
        rendre(ouverte([safari]))
        maintenant += 10
        rendre(.fermee)
        XCTAssertEqual(effacements, [true])
        XCTAssertEqual(lectures.count, 1, "cherché encore")
        rendre(ouverte([safari]))
        XCTAssertEqual(affichages.map(\.anime), [true, true], "revenu : les icônes grandissent de nouveau")
        XCTAssertEqual(journal.count(where: { $0.hasPrefix("Mission Control ouvert") }), 1, "noté une fois")
        rendre(.fermee)
        maintenant += 2
        rendre(.fermee)
        XCTAssertTrue(lectures.isEmpty)
    }

    /// L'arbre peut tarder après le signal : on le cherche jusqu'à 1,5 s, puis on s'arrête.
    func testArbreEnRetard_chercheUnTemps() {
        _ = monter()
        signaux.envoyer(.ouverture)
        rendre(.fermee)
        XCTAssertEqual(lectures.count, 1, "encore cherché")
        maintenant += 1
        rendre(.fermee)
        rendre(ouverte([safari]))
        XCTAssertEqual(affichages.count, 1)
        XCTAssertEqual(affichages.last?.anime, true)
        // Ouvert sur un bureau vide (aucune vignette) : lu tant qu'il est affiché, sans limite.
        signaux.envoyer(.fermeture)
        signaux.envoyer(.ouverture)
        rendre(ouverte([notes]))
        XCTAssertEqual(affichages.count, 1, "lecture d'avant la fermeture : sans effet")
        maintenant += 1
        rendre(ouverte([]))
        maintenant += 5
        rendre(ouverte([]))
        XCTAssertEqual(lectures.count, 1)
        // L'attente compte depuis la dernière lecture qui a trouvé l'arbre, pas depuis l'ouverture.
        maintenant += 0.1
        rendre(.fermee)
        XCTAssertEqual(lectures.count, 1, "arbre vu il y a 0,1 s : cherché encore")
        maintenant += 2
        rendre(.fermee)
        XCTAssertTrue(lectures.isEmpty, "1,5 s passées sans Mission Control")
    }

    /// Mission Control longtemps sur un bureau dont aucune fenêtre n'a d'icône, puis un autre bureau choisi :
    /// l'arbre refait un instant ne fait pas arrêter les lectures, et les icônes du nouveau bureau paraissent.
    func testLongtempsSansIcone_autreBureauChoisi() {
        _ = monter()
        signaux.envoyer(.ouverture)
        rendre(ouverte([safari], bureaux: [9]))
        maintenant += 5
        rendre(ouverte([safari], bureaux: [9]))
        rendre(.fermee)
        XCTAssertEqual(lectures.count, 1)
        rendre(ouverte([ailleurs], bureaux: [9]))
        XCTAssertEqual(affichages.map(\.icones.count), [1])
    }

    /// macOS qui ne répond pas ne fait rien partir.
    func testMuette_gardeLesIcones() {
        _ = monter()
        signaux.envoyer(.ouverture)
        rendre(ouverte([safari]))
        rendre(.muette)
        XCTAssertTrue(effacements.isEmpty)
        XCTAssertEqual(lectures.count, 1)
        // Muet plus de 1,5 s : les lectures s'arrêtent, les icônes restent jusqu'au signal de fermeture.
        maintenant += 2
        rendre(.muette)
        XCTAssertTrue(lectures.isEmpty)
        XCTAssertTrue(effacements.isEmpty)
        signaux.envoyer(.fermeture)
        XCTAssertEqual(effacements, [true])
    }

    /// Témoin occulté sans Mission Control (écran verrouillé) et macOS muet : les lectures s'arrêtent vite au lieu
    /// de tourner toute la nuit.
    func testMuetteDesLOuverture_bornee() {
        _ = monter()
        signaux.envoyer(.ouverture)
        rendre(.muette)
        maintenant += 1
        rendre(.muette)
        XCTAssertEqual(lectures.count, 1)
        maintenant += 1
        rendre(.muette)
        XCTAssertTrue(lectures.isEmpty)
        XCTAssertTrue(affichages.isEmpty)
    }

    /// Vignettes immobiles : le rythme se calme après dix lectures identiques, et reprend au premier changement.
    func testRythme_calmeQuandRienNeBouge() {
        _ = monter()
        signaux.envoyer(.ouverture)
        rendre(ouverte([safari]))
        for _ in 0 ..< IconesMissionControl.lecturesAvantCalme {
            rendre(ouverte([safari]))
        }
        XCTAssertEqual(delais.first, IconesMissionControl.intervalle)
        XCTAssertEqual(delais.last, IconesMissionControl.intervalleCalme)
        XCTAssertEqual(delais.count(where: { $0 == IconesMissionControl.intervalleCalme }), 1)
        rendre(ouverte([safari, notes]))
        XCTAssertEqual(delais.last, IconesMissionControl.intervalle, "changement : rythme vif")
    }

    /// Fermé puis rouvert entre la fin d'une lecture et la suivante : une seule suite de lectures.
    func testFermeRouvertEntreDeuxLectures_uneSeuleSuite() {
        _ = monter()
        signaux.envoyer(.ouverture)
        rendreSansSuite(ouverte([safari]))
        signaux.envoyer(.fermeture)
        signaux.envoyer(.ouverture)
        XCTAssertEqual(lectures.count, 1, "la nouvelle ouverture lit")
        lancerSuites()
        XCTAssertEqual(lectures.count, 1, "la suite de l'ancienne ne lit pas")
    }

    /// Taille changée Mission Control ouvert : les icônes sont reposées à la nouvelle taille, sans grandir.
    func testTailleChangeeOuvert_reposeesSansAnimation() {
        let module = monter()
        signaux.envoyer(.ouverture)
        rendre(ouverte([safari]))
        module.tailleMax = 64
        rendre(ouverte([safari]))
        XCTAssertEqual(affichages.map(\.anime), [true, false])
        XCTAssertEqual(affichages.last?.icones.first?.cadre.width, 64)
    }

    /// Un second signal d'ouverture pendant les lectures n'en lance pas d'autres.
    func testDoubleOuverture_uneSeuleSuiteDeLectures() {
        _ = monter()
        signaux.envoyer(.ouverture)
        signaux.envoyer(.ouverture)
        XCTAssertEqual(lectures.count, 1)
    }

    /// Mission Control passé sur un autre bureau : plus aucune vignette du bureau affiché, les icônes partent d'un
    /// coup ; celles du nouveau bureau grandissent.
    func testAutreBureau_iconesRemplacees() {
        _ = monter()
        signaux.envoyer(.ouverture)
        rendre(ouverte([safari]))
        rendre(ouverte([safari], bureaux: [9]))
        XCTAssertEqual(effacements, [false])
        rendre(ouverte([ailleurs], bureaux: [9]))
        XCTAssertEqual(affichages.last?.anime, true)
    }

    /// Coupé : l'écoute s'arrête, les icônes partent d'un coup, et une lecture en route ne repose rien.
    func testCoupe_toutSArrete() {
        let module = monter()
        signaux.envoyer(.ouverture)
        rendre(ouverte([safari]))
        module.activer(false)
        XCTAssertFalse(signaux.enPlace)
        XCTAssertEqual(effacements, [false])
        rendre(ouverte([safari, notes]))
        XCTAssertEqual(affichages.count, 1)
        XCTAssertEqual(module.ligne(), "Icônes de Mission Control : coupées")
    }

    /// Écoute absente : réappliquer les réglages la reprend.
    func testEcouteAbsente_repriseALaPremiereOccasion() {
        let module = monter()
        signaux.enPlace = false
        module.activer(true)
        XCTAssertEqual(signaux.demarrages, 2)
        module.activer(true)
        XCTAssertEqual(signaux.demarrages, 2, "en place : rien à reprendre")
    }

    func testLigneDiagnostic() {
        let module = monter()
        XCTAssertEqual(
            module.ligne(),
            "Icônes de Mission Control : actives, témoin en place, sans transitions, Mission Control fermé, "
                + "0 ouvertures vues, 0 transitions"
        )
        signaux.envoyer(.ouverture)
        rendre(ouverte([safari, notes]))
        XCTAssertEqual(
            module.ligne(),
            "Icônes de Mission Control : actives, témoin en place, sans transitions, Mission Control affiché, "
                + "2 icônes, 1 ouvertures vues, 0 transitions"
        )
    }
}

// MARK: - Transitions

extension IconesMissionControlTests {
    /// Une transition annoncée lance la recherche aussitôt, à un rythme vif : les icônes paraissent dès que l'arbre
    /// est là, et le signal tardif du témoin ne lance pas une seconde suite de lectures.
    func testTransition_iconesDesQueLArbreParait() {
        let transitions = SignauxFactices()
        let module = monter(transitions: transitions)
        XCTAssertEqual(transitions.demarrages, 1)
        XCTAssertTrue(lectures.isEmpty, "rien au repos")
        XCTAssertTrue(differes.isEmpty)
        transitions.envoyer(.transition)
        XCTAssertEqual(lectures.count, 1, "lu aussitôt")
        rendre(.fermee)
        XCTAssertEqual(delais.last, IconesMissionControl.intervalleRecherche)
        rendre(ouverte([safari]))
        XCTAssertEqual(affichages.map(\.anime), [true])
        XCTAssertEqual(module.ouvertures, 1)
        signaux.envoyer(.ouverture)
        XCTAssertEqual(lectures.count, 1, "pas de seconde suite")
        XCTAssertEqual(
            module.ligne(),
            "Icônes de Mission Control : actives, témoin en place, transitions écoutées, Mission Control affiché, "
                + "1 icônes, 1 ouvertures vues, 1 transitions"
        )
    }

    /// Changement de bureau (transition sans Mission Control) : cherché 0,3 s, puis plus rien, sans ouverture
    /// comptée.
    func testTransition_sansArbre_rechercheCourte() {
        let transitions = SignauxFactices()
        let module = monter(transitions: transitions)
        transitions.envoyer(.transition)
        XCTAssertTrue(module.ligne().contains("Mission Control cherché"))
        rendre(.fermee)
        maintenant += 0.2
        rendre(.fermee)
        XCTAssertEqual(lectures.count, 1)
        maintenant += 0.2
        rendre(.fermee)
        XCTAssertTrue(lectures.isEmpty)
        XCTAssertEqual(module.ouvertures, 0)
    }

    /// Une transition juste après le signal de fermeture ne fait pas revenir les icônes : l'arbre d'avant, encore
    /// là, est ignoré. Rouvert ensuite sans transition ni témoin (pendant l'animation de fermeture), il est trouvé
    /// par la veille et ses icônes grandissent. Coupé, l'écoute des transitions s'arrête.
    func testFermeture_veillePuisRouvertSansSignal() {
        let transitions = SignauxFactices()
        let module = monter(transitions: transitions)
        transitions.envoyer(.transition)
        rendre(ouverte([safari]))
        signaux.envoyer(.fermeture)
        transitions.envoyer(.transition)
        while lectures.count > 1 {
            rendreSansSuite(ouverte([safari]))
        }
        rendre(ouverte([safari]))
        XCTAssertEqual(affichages.count, 1, "arbre d'avant : rien ne revient")
        XCTAssertEqual(complets.suffix(2), [false, false], "sa présence seule est lue")
        rendre(.fermee)
        XCTAssertEqual(complets.last, true, "parti : de nouveau lu en entier")
        XCTAssertEqual(delais.last, IconesMissionControl.intervalleRecherche)
        maintenant += 0.3
        rendre(ouverte([notes]))
        XCTAssertEqual(affichages.last?.icones.map(\.bundle), ["com.apple.Notes"])
        XCTAssertEqual(affichages.last?.anime, true)
        XCTAssertEqual(module.ouvertures, 2)
        XCTAssertEqual(journal.filter { $0.hasPrefix("Mission Control ouvert") }.count, 2)
        module.activer(false)
        XCTAssertFalse(transitions.enPlace)
    }

    /// Autre bureau choisi dans Mission Control : la transition fait relire l'arbre aussitôt, sans attendre la
    /// lecture prévue au rythme calme, qui reste sans effet ; le rythme redevient vif.
    func testTransitionPendantMissionControl_relueAussitot() {
        let transitions = SignauxFactices()
        _ = monter(transitions: transitions)
        signaux.envoyer(.ouverture)
        for _ in 0 ..< IconesMissionControl.lecturesAvantCalme {
            rendre(ouverte([safari]))
        }
        rendreSansSuite(ouverte([safari]))
        XCTAssertEqual(delais.last, IconesMissionControl.intervalleCalme)
        XCTAssertEqual(differes.count, 1, "lecture calme prévue")
        transitions.envoyer(.transition)
        XCTAssertEqual(lectures.count, 1, "relue aussitôt")
        rendreSansSuite(ouverte([ailleurs], bureaux: [9]))
        XCTAssertEqual(affichages.last?.icones.map(\.bundle), ["com.apple.Mail"])
        XCTAssertEqual(affichages.last?.anime, false)
        XCTAssertEqual(delais.last, IconesMissionControl.intervalle)
        let suites = differes
        differes = []
        suites.first?()
        XCTAssertEqual(lectures.count, 0, "l'ancienne lecture prévue ne lit pas")
        suites.last?()
        XCTAssertEqual(lectures.count, 1)
    }
}
