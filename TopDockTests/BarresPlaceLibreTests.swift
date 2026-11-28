import XCTest
@testable import TopDock

/// Règle 7 : hors survol, une barre affichée est toujours dans la place libre mesurée (sans recouvrir les
/// vrais menus ni les vraies icônes de son écran), ou cachée. Propriété vérifiée sur 20 graines de
/// scénarios tirés au hasard : menus et icônes propres à chaque écran qui changent (vus de l'écran sans
/// focus comme le fond d'autres apps, ou illisibles), icône de Top Dock à gauche des icônes, au milieu,
/// absente ou hors écran, barres réelles vues par la sonde (glissement compris), survols, clics qui
/// changent l'app, changements de bureau, plein écran, Accessibilité retirée, rattachement cassé.
@MainActor
final class BarresPlaceLibreTests: XCTestCase {
    /// Écrans placés loin de l'écran réel (rien ne s'affiche), en 2560 × 1440 et 1920 × 1080.
    private let grand = Fabrique.ecran("GRAND", x: 50000, largeur: 2560)
    private let petit = Fabrique.ecran("PETIT", x: 60000, largeur: 1920)

    /// Ce qui est vraiment affiché dans les barres de menus (la doublure le montre à la sonde).
    private struct Verite {
        var menusGrand: CGFloat = 500
        var menusPetit: CGFloat = 400
        var iconesGrand: CGFloat = 700
        var iconesPetit: CGFloat = 700
        var appPetit: pid_t = 2
        var appDevant: pid_t = 1
        var rienPetit = false
        var borne = Borne.gauche
        var autorise = true
        /// Bug vu en vrai : VS Code (cadres de menus faux) au premier plan du grand écran, Firefox au premier plan
        /// sur le petit écran ; les menus ne sont pas encore remesurés.
        var vsCode = false
    }

    private struct Survol {
        var survole = false
        var etendue = false
        var iconesChangees = false
    }

    private enum Borne: CaseIterable {
        case gauche, milieu, absente, horsEcran
    }

    private struct Montage {
        let accessibilite: AccessibiliteFactice
        let fenetres: FenetresFactices
        let ecrans: EcransFactices
        let espaces: EspacesFactices
        let index: IndexFactice
        let miseEnPage: MiseEnPage
        let barres: BarresController
    }

    private var maintenant = Date(timeIntervalSinceReferenceDate: 1000)

    private func monter() -> Montage {
        let accessibilite = AccessibiliteFactice()
        accessibilite.pidFond = 1
        let fenetres = FenetresFactices()
        let ecrans = EcransFactices(ecrans: [grand, petit])
        let espaces = EspacesFactices(ecrans: [
            Fabrique.bureaux("GRAND", [1, 2, 3, 4], actif: 1),
            Fabrique.bureaux("PETIT", [7, 8], actif: 7),
        ])
        let index = IndexFactice()
        let miseEnPage = MiseEnPage(
            accessibilite: accessibilite,
            fenetres: fenetres,
            ecrans: ecrans,
            evenements: Evenements(),
            // Horloge figée : le plafond de 15 ms ne dépend pas de la vitesse de la machine (graines reproductibles).
            horloge: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        let actions = ActionsFactices()
        let barres = BarresController(dependances: DependancesBarres(
            miseEnPage: miseEnPage,
            bascule: BasculeFactice(),
            index: index,
            apparence: ApparenceFactice(),
            espaces: espaces,
            ecrans: ecrans,
            fenetres: fenetres,
            actions: actions,
            focaliseur: Focaliseur(
                espaces: espaces,
                fenetres: fenetres,
                actions: actions,
                accessibilite: accessibilite,
                monPid: 99
            ),
            rattachement: RattachementFactice()
        ))
        barres.horloge = { [unowned self] in maintenant }
        // Comme le coordinateur.
        miseEnPage.cadresBarres = { [weak barres] in barres?.cadresHorsSurvol() }
        // La sonde voit les fenêtres réellement affichées des barres (glissement et loupe compris).
        accessibilite.nosFenetres = { [weak barres] in
            barres?.barres.values.filter(\.visible).map { $0.panel.frame.minX ... $0.panel.frame.maxX } ?? []
        }
        addTeardownBlock { @MainActor in barres.masquer() }
        return Montage(
            accessibilite: accessibilite,
            fenetres: fenetres,
            ecrans: ecrans,
            espaces: espaces,
            index: index,
            miseEnPage: miseEnPage,
            barres: barres
        )
    }

    private func menus(_ ecran: Ecran, largeur: CGFloat) -> [CGRect] {
        let x = ecran.cadreHaut.minX
        return [
            CGRect(x: x + 10, y: 0, width: 34, height: 24),
            CGRect(x: x + 44, y: 0, width: largeur - 44, height: 24),
        ]
    }

    /// Ce que fait le coordinateur à un événement : mesures (reprises jusqu'au bout si elles s'arrêtent
    /// au plafond), puis rafraîchissement des barres.
    private func evenement(_ mt: Montage) {
        // Les mesures arrivent après la fin des glissements (350 ms ; calmes de 250 à 500 ms, et la seconde
        // mesure d'une activation à 400 ms) : la fenêtre a repris la place de la barre.
        for identifiant in ["GRAND", "PETIT"] where mt.barres.barres[identifiant]?.glissement != nil {
            mt.barres.finirGlissement(identifiant)
        }
        mt.miseEnPage.mesurerTout()
        for _ in 0 ..< 5 where mt.miseEnPage.icones.incomplete {
            mt.miseEnPage.mesurerIcones()
        }
        mt.barres.rafraichir()
        confirmerMasquage(mt)
    }

    /// Manque de place mesuré une fois (la barre garde sa dernière disposition) : la seconde mesure, 0,5 s
    /// plus tard dans l'app, est faite tout de suite.
    private func confirmerMasquage(_ mt: Montage) {
        guard mt.barres.gardeMasquage.confirmation != nil else { return }
        mt.barres.gardeMasquage.confirmation?.cancel()
        mt.barres.gardeMasquage.confirmation = nil
        mt.barres.rafraichir(force: true)
    }

    /// Hors survol : chaque barre visible est dans la place mesurée et, avec l'Accessibilité, ne recouvre
    /// ni les vrais menus ni les vraies icônes de son écran. `iconesSures` : faux juste après un survol
    /// où les icônes ont pu grandir sous la barre étendue (la mesure attend la fin du survol).
    private func verifier(
        _ mt: Montage,
        _ verite: Verite,
        _ contexte: String,
        iconesSures: Bool = true,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard !mt.barres.enSurvol else { return }
        confirmerMasquage(mt)
        for ecran in [grand, petit] {
            let iconesVraies = ecran == grand ? verite.iconesGrand : verite.iconesPetit
            if verite.autorise, iconesSures, iconesVraies > ecran.cadre.width / 2 + 16,
               let barre = mt.barres.barres[ecran.identifiant], barre.visible
            {
                // Icônes au-delà du milieu : bord inconnu, la barre se cache ; ou, juste après qu'une icône
                // l'a touchée, elle a reculé à gauche du milieu (la mesure suivante la cache).
                XCTAssertLessThanOrEqual(
                    barre.cadre.maxX,
                    ecran.cadre.midX,
                    "\(contexte) : icônes au-delà du milieu sur \(ecran.identifiant), barre ni cachée ni à gauche",
                    file: file,
                    line: line
                )
            }
            guard let barre = mt.barres.barres[ecran.identifiant], barre.visible else { continue }
            XCTAssertTrue(
                mt.barres.dansLaPlaceLibre(barre),
                "\(contexte) : \(ecran.identifiant) hors de la place",
                file: file,
                line: line
            )
            guard verite.autorise else { continue }
            // Scénario VS Code : seules les icônes sont vérifiées (les vrais menus de VS Code sont inconnus).
            if !verite.vsCode {
                let menus = ecran == grand
                    ? (verite.appDevant == 1 ? verite.menusGrand : verite.menusGrand + 120)
                    : (verite.appPetit == 2 ? verite.menusPetit : verite.menusPetit + 200)
                XCTAssertGreaterThanOrEqual(
                    barre.cadre.minX,
                    ecran.cadreHaut.minX + menus,
                    "\(contexte) : menus recouverts sur \(ecran.identifiant)",
                    file: file,
                    line: line
                )
            }
            let icones = ecran == grand ? verite.iconesGrand : verite.iconesPetit
            // Icônes au-delà du milieu : bord inconnu, vérifié plus haut.
            guard iconesSures, icones <= ecran.cadre.width / 2 + 16 else { continue }
            XCTAssertLessThanOrEqual(
                barre.cadre.maxX,
                ecran.cadreHaut.maxX - icones,
                "\(contexte) : icônes recouvertes sur \(ecran.identifiant)",
                file: file,
                line: line
            )
        }
    }

    func testHorsSurvol_barreDansLaPlaceLibreOuCachee() throws {
        var survols = 0
        var extensions = 0
        for graine in UInt64(1) ... 20 {
            let bilan = try scenario(graine: graine)
            survols += bilan.survols
            extensions += bilan.extensions
        }
        XCTAssertGreaterThan(survols, 100, "des survols ont bien eu lieu")
        XCTAssertGreaterThan(extensions, 20, "et des extensions")
    }

    // swiftlint:disable:next function_body_length cyclomatic_complexity
    private func scenario(graine: UInt64) throws -> (survols: Int, extensions: Int) {
        var generateur = GenerateurReproductible(graine: graine)
        let mt = monter()
        var verite = Verite()
        verite.borne = Borne.allCases.randomElement(using: &generateur) ?? .gauche
        appliquer(verite, mt)
        mt.miseEnPage.mesurerTout()
        mt.barres.afficher()
        evenement(mt)
        verifier(mt, verite, "graine \(graine), départ")
        var survols = 0
        var extensions = 0

        for etape in 0 ..< 150 {
            let contexte = "graine \(graine), étape \(etape)"
            switch Int.random(in: 0 ..< 13, using: &generateur) {
            case 0:
                verite.menusGrand = CGFloat(Int.random(in: 60 ... 1300, using: &generateur))
                appliquer(verite, mt)
                evenement(mt)
            case 1:
                verite.iconesGrand = CGFloat(Int.random(in: 100 ... 1100, using: &generateur))
                verite.iconesPetit = Bool.random(using: &generateur) ? verite.iconesGrand
                    : CGFloat(Int.random(in: 100 ... 1100, using: &generateur))
                verite.rienPetit = Bool.random(using: &generateur)
                verite.borne = Borne.allCases.randomElement(using: &generateur) ?? .gauche
                appliquer(verite, mt)
                evenement(mt)
            case 2:
                verite.appPetit = Bool.random(using: &generateur) ? 2 : 4
                verite.menusPetit = CGFloat(Int.random(in: 60 ... 1000, using: &generateur))
                appliquer(verite, mt)
                evenement(mt)
            case 3:
                let nombre = Int.random(in: 0 ... 30, using: &generateur)
                let bureau = UInt64.random(in: 1 ... 4, using: &generateur)
                mt.index.fenetresParBureau[bureau] = (0 ..< nombre).map {
                    Fenetre(id: CGWindowID(100 + $0), pid: 1, bundle: "app\($0)")
                }
                mt.barres.rafraichir()
            case 4:
                let survol = survolerPuisSortir(mt, &verite, &generateur)
                survols += survol.survole ? 1 : 0
                extensions += survol.etendue ? 1 : 0
                let changees = survol.iconesChangees
                // Juste après la sortie : les icônes ont pu grandir sous la barre étendue ; sûres seulement
                // si l'icône de Top Dock est la plus à gauche des icônes.
                verifier(
                    mt,
                    verite,
                    contexte + " (sortie du survol)",
                    iconesSures: !changees || verite.borne == .gauche
                )
                // Fin du survol : le coordinateur mesure les icônes et les menus.
                evenement(mt)
            case 5:
                // Clic sur une pastille : l'app du bureau passe au premier plan.
                guard mt.barres.barres["GRAND"]?.visible == true else { continue }
                mt.barres.cliquer(identifiant: "GRAND", index: 0, focus: false)
                verite.appDevant = verite.appDevant == 1 ? 3 : 1
                appliquer(verite, mt)
                mt.ecrans.souris = CGPoint(x: -10000, y: -10000)
                mt.barres.verifierSouris()
                evenement(mt)
                mt.barres.rafraichir(force: true)
            case 6:
                // Changement de bureau : menus mesurés dès l'événement.
                mt.espaces.afficher(UInt64.random(in: 1 ... 4, using: &generateur), ecran: "GRAND")
                evenement(mt)
            case 7:
                // Plein écran puis retour.
                let avant = mt.espaces.ecrans
                mt.espaces.ecrans = [
                    BureauxEcran(
                        identifiant: "GRAND",
                        tous: [1, 2, 3, 4].map { Bureau(id: $0, genre: .utilisateur) }
                            + [Bureau(id: 9, genre: .pleinEcran)],
                        actif: 9
                    ),
                    Fabrique.bureaux("PETIT", [7, 8], actif: 7),
                ]
                mt.barres.rafraichir()
                XCTAssertNotEqual(mt.barres.barres["GRAND"]?.visible, true, "\(contexte) : barre en plein écran")
                mt.espaces.ecrans = avant
                mt.barres.rafraichir()
            case 8:
                verite.autorise.toggle()
                appliquer(verite, mt)
                evenement(mt)
                mt.barres.rafraichir(force: true)
            case 9:
                // Rattachement cassé : réparé (doublure) ou recréé, la place ne change pas.
                if let panel = mt.barres.barres["PETIT"]?.panel {
                    mt.espaces.placer(fenetre: panel.windowNumber, sur: [7])
                }
                maintenant += 3
                mt.barres.rafraichir()
                mt.barres.rafraichir()
            case 12:
                // VS Code puis Firefox : les icônes sont mesurées avant les menus (lancement d'app).
                verite.vsCode.toggle()
                appliquer(verite, mt)
                for _ in 0 ..< 5 {
                    mt.miseEnPage.mesurerIcones()
                    if !mt.miseEnPage.icones.incomplete {
                        break
                    }
                }
                mt.barres.rafraichir()
                // Menus pas encore remesurés : seules les icônes sont sûres à ce moment.
                var avantLesMenus = verite
                avantLesMenus.vsCode = true
                verifier(mt, avantLesMenus, contexte + " (icônes avant les menus)")
                evenement(mt)
            case 10:
                mt.barres.rafraichir(force: true)
            default:
                // L'horloge avance (fin d'un glissement non simulée : la fenêtre garde son union).
                maintenant += 1
                evenement(mt)
            }
            verifier(mt, verite, contexte)
        }
        return (survols, extensions)
    }
}

extension BarresPlaceLibreTests {
    /// Donne la vérité à la doublure.
    private func appliquer(_ verite: Verite, _ mt: Montage) {
        let ax = mt.accessibilite
        ax.autorise = verite.autorise
        ax.appDevant = AppInfo(pid: verite.appDevant, nom: "App \(verite.appDevant)")
        ax.pidFond = nil
        ax.menus = [
            1: menus(grand, largeur: verite.menusGrand),
            3: menus(grand, largeur: verite.menusGrand + 120),
            2: menus(petit, largeur: verite.menusPetit),
            4: menus(petit, largeur: verite.menusPetit + 200),
            6: [CGRect(x: grand.cadreHaut.minX + 10, y: 0, width: 34, height: 24)]
                + Array(repeating: CGRect(x: -1920, y: 342, width: -1, height: 0), count: 4),
            8: menus(petit, largeur: 750),
        ]
        ax.titres[6] = ["Apple", "Code", "File", "Window", "Help"]
        ax.apps = [
            2: AppInfo(pid: 2, nom: "Notes"),
            4: AppInfo(pid: 4, nom: "Obsidian"),
            6: AppInfo(pid: 6, nom: "Code"),
        ]
        let petitFenetre = CGRect(x: petit.cadreHaut.minX + 100, y: 100, width: 800, height: 600)
        let grandFenetre = CGRect(x: grand.cadreHaut.minX + 100, y: 100, width: 800, height: 600)
        // Ce qui est vraiment affiché au fond de chaque barre de menus.
        let grandZone = grand.cadreHaut.minX ... grand.cadreHaut.maxX
        let petitZone = petit.cadreHaut.minX ... petit.cadreHaut.maxX
        if verite.vsCode {
            ax.appDevant = AppInfo(pid: 8, nom: "Firefox")
            mt.fenetres.affichage = [
                Fabrique.description(30, pid: 8, cadre: petitFenetre),
                Fabrique.description(31, pid: 6, cadre: grandFenetre),
            ]
            ax.fondsParZone = [(grandZone, 6), (petitZone, 8)]
        } else {
            mt.fenetres.affichage = [Fabrique.description(20, pid: verite.appPetit, cadre: petitFenetre)]
            ax.fondsParZone = [(grandZone, verite.appDevant), (petitZone, verite.appPetit)]
        }
        let bordGrand = grand.cadreHaut.maxX - verite.iconesGrand
        ax.icones = bordGrand ... grand.cadreHaut.maxX
        // Sur le petit écran, sans focus : les icônes sont le fond d'autres apps, une partie ne répond pas.
        let bordPetit = petit.cadreHaut.maxX - verite.iconesPetit
        ax.iconesCommeFond = bordPetit ... petit.cadreHaut.maxX
        ax.rien = verite.rienPetit ? bordPetit ... bordPetit + verite.iconesPetit / 3 : nil
        let x: CGFloat? = switch verite.borne {
        case .gauche: bordGrand
        case .milieu: bordGrand + verite.iconesGrand / 2
        case .absente: nil
        case .horsEcran: 9000
        }
        mt.miseEnPage.cadreIconeTopDock = { x.map { CGRect(x: $0, y: 1056, width: 24, height: 24) } }
    }

    /// Survol d'une pastille : la barre s'étend, peut-être devant les icônes (la sonde la voit alors),
    /// les icônes changent, les mesures attendent ; à la sortie, retour dans la place libre.
    private func survolerPuisSortir(
        _ mt: Montage,
        _ verite: inout Verite,
        _ generateur: inout GenerateurReproductible
    ) -> Survol {
        guard let barre = mt.barres.barres["GRAND"], barre.visible else { return Survol() }
        let cadre = barre.panel.frame
        mt.ecrans.souris = CGPoint(x: cadre.midX, y: cadre.midY)
        mt.barres.entrer(identifiant: "GRAND", index: Int.random(in: 0 ..< barre.contenus.count, using: &generateur))
        let survole = mt.barres.enSurvol
        let etendue = mt.barres.barres["GRAND"]?.cadre != barre.cadre
        let changees = Bool.random(using: &generateur)
        if changees {
            verite.iconesGrand = CGFloat(Int.random(in: 100 ... 1100, using: &generateur))
            appliquer(verite, mt)
            mt.miseEnPage.mesurerIcones()
            mt.barres.rafraichir()
        }
        mt.ecrans.souris = CGPoint(x: -10000, y: -10000)
        mt.barres.sortir()
        return Survol(survole: survole, etendue: etendue, iconesChangees: changees)
    }
}
