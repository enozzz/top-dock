import Darwin
import QuartzCore
import XCTest
@testable import TopDock

/// Budget des chemins de chaque survol, sur un Mac chargé : 4 écrans, 16 bureaux, 30 fenêtres.
/// Temps processeur du fil (pas le temps écoulé : une préemption par une autre app ne compte pas), en
/// médiane de 200 appels après un tour de chauffe, sous 2 ms ; le 99e centile reste sous les 8 ms d'une
/// image (le maximum seul dépendrait d'une interruption du système).
@MainActor
final class PerformanceBarresTests: XCTestCase {
    private static let budgetMedian = 2.0
    private static let budgetCentile = 8.0

    private let parametres = ParametresMiseEnPage.standard
    private let ecrans = (0 ..< 4).map { Fabrique.ecran("E\($0)", x: 50000 + CGFloat($0) * 3000, largeur: 2560) }
    /// Quatre bureaux par écran (1 à 16).
    private var bureaux: [BureauxEcran] {
        ecrans.enumerated().map { rang, ecran in
            let ids = (1 ... 4).map { UInt64(rang * 4 + $0) }
            return Fabrique.bureaux(ecran.identifiant, ids, actif: ids[0])
        }
    }

    /// 30 fenêtres de 10 apps, réparties inégalement sur les 16 bureaux.
    private var fenetresParBureau: [UInt64: [Fenetre]] {
        var table: [UInt64: [Fenetre]] = [:]
        for numero in 0 ..< 30 {
            let bureau = UInt64([1, 1, 1, 2, 3, 5, 5, 6, 9, 9, 10, 13, 14, 16, 16][numero % 15])
            let pid = pid_t(10 + numero % 10)
            table[bureau, default: []].append(Fenetre(id: CGWindowID(100 + numero), pid: pid, bundle: "app.\(pid)"))
        }
        return table
    }

    /// Temps processeur du fil courant, en millisecondes.
    private static func tempsProcesseur() -> Double {
        var temps = timespec()
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &temps)
        return Double(temps.tv_sec) * 1000 + Double(temps.tv_nsec) / 1e6
    }

    /// Médiane et 99e centile du temps processeur de `calcul`, en millisecondes, après un tour de chauffe
    /// de cinq appels (caches, allocations et premier envoi des calques).
    private func mesurer(_ repetitions: Int, _ calcul: () -> Void) -> (mediane: Double, centile: Double) {
        for _ in 0 ..< 5 {
            calcul()
        }
        let durees = (0 ..< repetitions).map { _ in
            let debut = Self.tempsProcesseur()
            calcul()
            return Self.tempsProcesseur() - debut
        }.sorted()
        return (durees[durees.count / 2], durees[(durees.count - 1) * 99 / 100])
    }

    private func verifier(_ nom: String, _ calcul: () -> Void) {
        let mesure = mesurer(200, calcul)
        print("Performance \(nom) : médiane \(mesure.mediane) ms, 99e centile \(mesure.centile) ms")
        XCTAssertLessThan(mesure.mediane, Self.budgetMedian, "\(nom) : médiane \(mesure.mediane) ms")
        XCTAssertLessThan(mesure.centile, Self.budgetCentile, "\(nom) : 99e centile \(mesure.centile) ms")
    }

    private func logos(_ bureaux: BureauxEcran) -> [Int] {
        let table = fenetresParBureau
        return bureaux.tous.map { table[$0.id]?.count ?? 0 }
    }

    func testDisposerQuatreEcrans_sousDeuxMillisecondes() {
        let place = PlaceBarre(largeurEcran: 2560, finMenus: 900, debutIcones: 700)
        let tous = bureaux
        verifier("disposer, 4 écrans") {
            for ecran in tous {
                _ = parametres.disposer(logos: logos(ecran), place: place)
            }
        }
    }

    func testEtendreQuatreEcrans_sousDeuxMillisecondes() throws {
        let place = PlaceBarre(largeurEcran: 2560, finMenus: 900, debutIcones: 700)
        let dispositions = try bureaux.map { ecran in
            try (logos(ecran), XCTUnwrap(parametres.disposer(logos: logos(ecran), place: place)))
        }
        verifier("étendre, 4 écrans") {
            for (logos, disposition) in dispositions {
                _ = parametres.etendre(disposition, logos: logos, ancre: 1, largeurEcran: 2560)
            }
        }
    }

    func testColorerQuatreBarres_sousDeuxMillisecondes() {
        let groupes = Groupes(memoire: nil)
        let mt = Montage(autresEcrans: ecrans, bureaux: bureaux, groupes: groupes)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.index.fenetresParBureau = fenetresParBureau
        _ = groupes.creer(Array((fenetresParBureau[1] ?? []).prefix(3)))
        mt.barres.rafraichir(force: true)
        XCTAssertEqual(mt.barres.barres.values.filter(\.visible).count, 4, "une barre par écran")
        XCTAssertEqual(mt.barres.barres.values.map { $0.contenus.flatMap(\.fenetres).count }.reduce(0, +), 30)
        XCTAssertFalse(groupes.etat.estVide)
        // L'écran actif change à chaque appel : toutes les couleurs sont vraiment réappliquées. L'envoi
        // des calques au serveur de rendu (commit de la transaction, forcé par `CATransaction.flush`) est
        // compté ; le rendu, fait par WindowServer, ne l'est pas. Avant que `colorer` ouvre une seule
        // transaction pour toutes les barres, chaque barre en envoyait plusieurs (≈ 0,2 ms chacun).
        var rang = 0
        verifier("colorer, 4 barres") {
            rang += 1
            mt.miseEnPage.ecranActif = ecrans[rang % ecrans.count].identifiant
            mt.barres.colorer()
            CATransaction.flush()
        }
        verifier("rafraîchir (filet), 4 barres") {
            mt.barres.rafraichir()
            CATransaction.flush()
        }
    }

    /// Glisser-déposer d'un logo groupé (son groupe emporté) : seuil franchi (cibles ouvertes), puis
    /// 100 glissements à travers sa pastille, ses cibles et ses voisins, chacun mesuré.
    func testGlisserUnGroupe_chaqueGlissementSousDeuxMillisecondes() throws {
        let groupes = Groupes(memoire: nil)
        let interception = InterceptionFactice()
        let depot = DependancesDepot(rangement: RangementFactice(), echap: EchapFactice())
        let mt = Montage(
            autresEcrans: ecrans,
            bureaux: bureaux,
            interception: interception,
            depot: depot,
            groupes: groupes
        )
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        mt.barres.geste.boutonEnfonce = { true }
        mt.index.fenetresParBureau = fenetresParBureau
        let fenetres = fenetresParBureau[1] ?? []
        _ = groupes.creer(Array(fenetres.prefix(2)))
        mt.barres.rafraichir(force: true)
        mt.barres.publierZones()
        let barre = try XCTUnwrap(mt.barres.barres["E0"])
        let premiere = try XCTUnwrap(fenetres.first)
        let cadre = try XCTUnwrap(barre.panel.vue.cadreLogo(premiere.id, bureau: 1))
        let origine = mt.barres.origineHaut(barre)
        let depart = CGPoint(x: origine.x + cadre.midX, y: origine.y + cadre.midY)
        XCTAssertTrue(interception.simuler(.appui(.gauche), en: depart))
        _ = interception.simuler(.glisse, en: CGPoint(x: depart.x, y: depart.y + 6))
        XCTAssertTrue(mt.barres.gesteEnCours)
        let pastille = try XCTUnwrap(mt.barres.geste.geometrie?.pastille)
        var durees: [Double] = []
        for rang in 0 ..< 100 {
            let part = CGFloat(rang % 25) / 24
            let point = CGPoint(
                x: pastille.minX - 40 + part * (pastille.width + 80),
                y: pastille.midY + CGFloat(rang % 3) * 20
            )
            let debut = Self.tempsProcesseur()
            _ = interception.simuler(.glisse, en: point)
            CATransaction.flush()
            durees.append(Self.tempsProcesseur() - debut)
        }
        durees.sort()
        let mediane = durees[durees.count / 2]
        let centile = durees[(durees.count - 1) * 99 / 100]
        print("Performance glisser un groupe : médiane \(mediane) ms, 99e centile \(centile) ms")
        XCTAssertLessThan(mediane, Self.budgetMedian)
        XCTAssertLessThan(centile, Self.budgetCentile)
        _ = interception.simuler(.relache(.gauche), en: CGPoint(x: depart.x, y: depart.y + 80))
    }

    /// Un mouvement de souris complet sur une pastille pleine de 12 logos (pastille sous la souris, loupe
    /// contenue dans sa pastille, bulle du titre, envoi des calques).
    func testMouvementDeLaLoupeSurUnePastillePleine_sousDeuxMillisecondes() throws {
        let mt = Montage(autresEcrans: ecrans, bureaux: bureaux)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        var table = fenetresParBureau
        table[1] = (0 ..< 12).map { Fenetre(id: CGWindowID(700 + $0), pid: pid_t(50 + $0), bundle: "app.\($0)") }
        mt.index.fenetresParBureau = table
        mt.barres.rafraichir(force: true)
        let vue = try XCTUnwrap(mt.barres.barres["E0"]?.panel.vue)
        let calques = try XCTUnwrap(vue.calques(du: 1))
        let couche = try XCTUnwrap(vue.contenu.layer)
        try mt.sourisSurLaBarre("E0")
        let largeur = calques.fond.bounds.width
        var pas = 0
        verifier("mouvement de la loupe, pastille pleine") {
            pas += 1
            let x = 24 + CGFloat(pas % 60) * (largeur - 30) / 60
            vue.suivre(point: couche.convert(CGPoint(x: x, y: 12), from: calques.fond))
            CATransaction.flush()
        }
        XCTAssertTrue(vue.loupeActive)
    }

    /// Loupe sur une pastille de 9 logos dont un groupe de 4 (fond commun recalé et bloc soudé à chaque
    /// pas, envoi des calques compris).
    func testLoupeSurUnGroupe_chaquePasSousDeuxMillisecondes() throws {
        let groupes = Groupes(memoire: nil)
        let mt = Montage(autresEcrans: ecrans, bureaux: bureaux, groupes: groupes)
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        var table = fenetresParBureau
        table[1] = (0 ..< 9).map { Fenetre(id: CGWindowID(500 + $0), pid: pid_t(30 + $0 % 3), bundle: "app.\($0 % 3)") }
        mt.index.fenetresParBureau = table
        _ = groupes.creer(Array((table[1] ?? []).dropFirst(2).prefix(4)), nom: "Travail")
        mt.barres.rafraichir(force: true)
        let calques = try XCTUnwrap(mt.barres.barres["E0"]?.panel.vue.calques(du: 1))
        XCTAssertEqual(calques.fondsGroupes.count, 1)
        let largeur = calques.fond.bounds.width
        var pas = 0
        verifier("loupe sur un groupe") {
            pas += 1
            calques.loupe(Loupe(), pointeur: 20 + CGFloat(pas % 40) * (largeur - 30) / 40)
            CATransaction.flush()
        }
    }
}
