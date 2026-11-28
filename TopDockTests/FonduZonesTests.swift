import CoreGraphics
import XCTest
@testable import TopDock

@MainActor
private final class SourisFonduFactice: SourisMouvements {
    var rappel: (@MainActor (CGPoint) -> Void)?
    var boutonsEnfonces = false
    func demarrer(_ deplacee: @escaping @MainActor (CGPoint) -> Void) {
        rappel = deplacee
    }

    func arreter() {
        rappel = nil
    }
}

/// Mode « fondu » : Top Dock garde sa place quels que soient les menus, sa fenêtre s'arrête à la zone libre (clics
/// rendus à macOS), et le survol le montre en entier. Écran de 1920 pt à l'abscisse 50000.
@MainActor
final class FonduZonesTests: XCTestCase {
    private let attente = AttenteFactice()
    private let souris = SourisFonduFactice()

    private func monter(finMenus: CGFloat = 900, debutIcones: CGFloat = 500) -> Montage {
        let mt = Montage(attente: attente, sourisZones: souris)
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: finMenus, debutIcones: debutIcones)
        mt.index.fenetresParBureau = [1: (0 ..< 40).map { Fenetre(id: CGWindowID(100 + $0), pid: 1, bundle: "a") }]
        mt.miseEnPage.parametres.largeurMaxPastille = 1000
        mt.barres.reglages.zones.chevauchement = .fondu
        mt.barres.rafraichir()
        addTeardownBlock { @MainActor in mt.barres.masquer() }
        return mt
    }

    private func relatif(_ cadre: NSRect?, _ mt: Montage) -> ClosedRange<CGFloat> {
        let origine = mt.ecranA.cadre.minX
        return ((cadre?.minX ?? 0) - origine) ... ((cadre?.maxX ?? 0) - origine)
    }

    // MARK: Barre

    func testLaBarreNeBougePasQuandLesMenusChangent() {
        let mt = monter(finMenus: 300)
        let avant = mt.barres.barres["A"]?.cadre
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 900, debutIcones: 500)
        mt.barres.rafraichir()
        XCTAssertEqual(mt.barres.barres["A"]?.cadre, avant)
    }

    func testLaFenetreSArreteALaZoneLibre_etLesClicsAussi() throws {
        let mt = monter()
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        XCTAssertLessThan(relatif(barre.cadre, mt).lowerBound, 906, "la barre passe sous les menus")
        let fenetre = relatif(barre.panel.frame, mt)
        XCTAssertEqual(fenetre.lowerBound, 906)
        XCTAssertLessThanOrEqual(fenetre.upperBound, 1400)
        let origine = mt.ecranA.cadre.minX
        for zone in mt.barres.zonesClic(barre) {
            XCTAssertGreaterThanOrEqual(zone.minX - origine, 906)
            XCTAssertLessThanOrEqual(zone.maxX - origine, 1400)
        }
        XCTAssertEqual(mt.barres.zonesBords(barre).count, 0, "les deux bords sont coupés")
        XCTAssertNotNil(barre.panel.vue.layer?.mask)
    }

    func testRienDeRecouvert_pasDeDegagement() {
        let mt = monter()
        let recouverts = mt.barres.etatZones.recouverts["A"]
        XCTAssertEqual(recouverts?.gauche, 0)
        XCTAssertEqual(recouverts?.droite, 0)
        XCTAssertFalse(mt.barres.recouvreIcones("A"))
    }

    func testLaSondeVoitLaFenetreCoupee() throws {
        let mt = monter()
        let origine = mt.ecranA.cadre.minX
        // Deux écrans, sans ordre : celui de la barre A.
        let surA = (origine ..< origine + 1920)
        let cadre = try XCTUnwrap(mt.barres.cadresHorsSurvol()?.first { surA.contains($0.minX) })
        XCTAssertEqual(cadre.maxX - origine, 1400, "fin de la zone")
        XCTAssertEqual(cadre.width, ZoneFondu.boutSonde, "une icône qui touche ne vide pas la zone")
    }

    func testLaSonde_gardeLaZonePendantLeRetour() async throws {
        let mt = monter()
        mt.barres.survol = BarresController.Survol(origine: 1, ecran: "A", vu: 1, bascule: false)
        await attente.avancer(.milliseconds(200))
        mt.barres.survol = nil
        XCTAssertEqual(mt.barres.etatZones.phasesFondu["A"], .retour)
        let origine = mt.ecranA.cadre.minX
        let surA = (origine ..< origine + 1920)
        let cadre = try XCTUnwrap(mt.barres.cadresHorsSurvol()?.first { surA.contains($0.minX) })
        XCTAssertEqual(cadre.maxX - origine, 1400, "la fenêtre entière n'est pas donnée à la sonde")
    }

    func testBarreLevee_puisOubliee_leDegradeRevient() async throws {
        let mt = monter()
        mt.barres.survol = BarresController.Survol(origine: 1, ecran: "A", vu: 1, bascule: false)
        await attente.avancer(.milliseconds(200))
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        XCTAssertTrue(vue.fondu.releve)
        mt.barres.survol = nil
        mt.barres.oublierZones()
        mt.barres.rafraichir()
        XCTAssertFalse(vue.fondu.releve, "le fond plein ne reste pas sur le dégradé")
        XCTAssertTrue(vue.fondu.masque)
    }

    func testDefilementSansSurvol_leveLeFondu() {
        let mt = monter()
        mt.barres.barreDefilee = "B"
        mt.barres.actualiserFondus()
        XCTAssertNil(mt.barres.etatZones.phasesFondu["A"], "une autre barre ne compte pas")
        mt.barres.barreDefilee = "A"
        mt.barres.actualiserFondus()
        XCTAssertEqual(mt.barres.etatZones.phasesFondu["A"], .montee)
    }

    func testLeSurvolMontreTouteLaBarre_laSortieLaRecoupe() async throws {
        let mt = monter()
        let entiere = try relatif(XCTUnwrap(mt.barres.barres["A"]?.cadre), mt)
        mt.barres.survol = BarresController.Survol(origine: 1, ecran: "A", vu: 1, bascule: false)
        XCTAssertEqual(relatif(mt.barres.barres["A"]?.panel.frame, mt), entiere, "ouverte dès le début du survol")
        await attente.avancer(.milliseconds(200))
        XCTAssertNil(mt.barres.barres["A"]?.panel.vue.layer?.mask, "plus de masque une fois levée")
        mt.barres.survol = nil
        XCTAssertEqual(relatif(mt.barres.barres["A"]?.panel.frame, mt), entiere, "elle s'efface avant d'être coupée")
        XCTAssertNotNil(mt.barres.barres["A"]?.panel.vue.layer?.mask)
        await attente.avancer(.milliseconds(200))
        XCTAssertEqual(relatif(mt.barres.barres["A"]?.panel.frame, mt).lowerBound, 906)
    }

    func testReduireLesAnimations_sansAttente() {
        let mt = monter()
        mt.apparence.animationsReduites = true
        mt.barres.survol = BarresController.Survol(origine: 1, ecran: "A", vu: 1, bascule: false)
        XCTAssertNil(mt.barres.barres["A"]?.panel.vue.layer?.mask)
        mt.barres.survol = nil
        XCTAssertEqual(relatif(mt.barres.barres["A"]?.panel.frame, mt).lowerBound, 906)
    }

    func testRevenirAuDecalage_rendTouteLaFenetre() {
        let mt = monter()
        mt.barres.reglages.zones.chevauchement = .decaler
        mt.barres.rafraichir()
        let barre = mt.barres.barres["A"]
        XCTAssertLessThanOrEqual(barre?.panel.frame.minX ?? .infinity, barre?.cadre.minX ?? 0, "plus coupée")
        XCTAssertNil(barre?.panel.vue.layer?.mask)
        XCTAssertNil(mt.barres.etatZones.zonesFondu["A"])
    }

    // MARK: Frontières

    func testZoneChangee_laFenetreCouvreLesDeuxPuisSeCoupe() async {
        let mt = monter(finMenus: 900)
        mt.barres.finirGlissement("A")
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 600, debutIcones: 500)
        mt.barres.rafraichir()
        XCTAssertEqual(relatif(mt.barres.barres["A"]?.panel.frame, mt).lowerBound, 606, "l'ancienne et la nouvelle")
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 800, debutIcones: 500)
        mt.barres.rafraichir()
        XCTAssertEqual(mt.barres.etatZones.zonesFondu["A"]?.debut, 806)
        XCTAssertEqual(relatif(mt.barres.barres["A"]?.panel.frame, mt).lowerBound, 606, "le trajet s'ajoute")
        await attente.avancer(.milliseconds(300))
        XCTAssertEqual(relatif(mt.barres.barres["A"]?.panel.frame, mt).lowerBound, 806, "coupée à l'arrivée")
        XCTAssertNil(mt.barres.etatZones.bordsOuverts["A"])
    }

    func testReduireLesAnimations_lesBordsNeGlissentPas() {
        let mt = monter(finMenus: 900)
        mt.barres.finirGlissement("A")
        mt.apparence.animationsReduites = true
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 800, debutIcones: 500)
        mt.barres.rafraichir()
        XCTAssertEqual(relatif(mt.barres.barres["A"]?.panel.frame, mt).lowerBound, 806)
    }

    // MARK: Top Dock devant

    private func devant(_ mt: Montage, limite: CGFloat = 200) {
        mt.barres.reglages.zones.recouvrirMenus = true
        mt.barres.reglages.zones.limiteMenus = limite
        mt.barres.rafraichir()
    }

    func testDevant_laBarreCouvreLesMenus_jusquALaLimite() async {
        let mt = monter()
        devant(mt)
        await attente.avancer(.milliseconds(300))
        let fenetre = relatif(mt.barres.barres["A"]?.panel.frame, mt)
        let barre = relatif(mt.barres.barres["A"]?.cadre, mt)
        XCTAssertEqual(fenetre.lowerBound, max(200, barre.lowerBound))
        XCTAssertGreaterThan(mt.barres.etatZones.recouverts["A"]?.gauche ?? 0, 0)
        XCTAssertNotNil(souris.rappel, "survoler les menus les fera ressortir")
    }

    func testDevant_survolDesMenus_leFonduApparait_puisPart() async {
        let mt = monter()
        devant(mt)
        await attente.avancer(.milliseconds(300))
        let cadre = mt.barres.barres["A"]?.cadre
        souris.rappel?(CGPoint(x: 50000 + 50, y: 10))
        await attente.avancer(.milliseconds(200))
        XCTAssertEqual(mt.barres.etatZones.degagees["A"], .gauche)
        XCTAssertEqual(mt.barres.etatZones.zonesFondu["A"]?.debut, 906, "fondu à la fin des menus")
        XCTAssertEqual(mt.barres.barres["A"]?.cadre, cadre, "Top Dock ne bouge pas")
        await attente.avancer(.milliseconds(300))
        XCTAssertEqual(relatif(mt.barres.barres["A"]?.panel.frame, mt).lowerBound, 906)

        souris.rappel?(CGPoint(x: 50000 + 50, y: 400))
        await attente.avancer(.milliseconds(500))
        XCTAssertNil(mt.barres.etatZones.degagees["A"], "la priorité reprend")
        XCTAssertEqual(mt.barres.etatZones.zonesFondu["A"]?.debut, 200)
    }

    func testDevant_sansPlacePourDegager_TopDockNeSautePas() async {
        let mt = monter(finMenus: 1400, debutIcones: 500)
        mt.barres.finirGlissement("A")
        devant(mt)
        await attente.avancer(.milliseconds(300))
        let cadre = mt.barres.barres["A"]?.cadre
        souris.rappel?(CGPoint(x: 50000 + 50, y: 10))
        await attente.avancer(.milliseconds(200))
        XCTAssertEqual(mt.barres.etatZones.degagees["A"], .gauche)
        XCTAssertEqual(mt.barres.etatZones.zonesFondu["A"]?.debut, 200, "ce côté ne peut pas se dégager")
        XCTAssertEqual(mt.barres.barres["A"]?.cadre, cadre)
        XCTAssertTrue(mt.barres.barres["A"]?.visible == true)
    }

    func testZoneChangee_loinDesBords_aucunMasque() throws {
        let mt = monter(finMenus: 100, debutIcones: 100)
        mt.barres.finirGlissement("A")
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        XCTAssertFalse(vue.fondu.masque)
        mt.miseEnPage.placeFixe = PlaceBarre(largeurEcran: 1920, finMenus: 120, debutIcones: 100)
        mt.barres.rafraichir()
        XCTAssertFalse(vue.fondu.masque, "rien à fondre : pas de rendu hors écran pendant le glissement")
    }

    func testFenetreSansAirAvantLesIcones_compteCommeRecouvrante() {
        let mt = monter(finMenus: 100, debutIcones: 100)
        mt.barres.finirGlissement("A")
        XCTAssertFalse(mt.barres.recouvreIcones("A"), "assez d'air : la sonde voit le trou")
        mt.barres.reglages.zones.recouvrirIcones = true
        mt.barres.reglages.zones.limiteIcones = 90
        let cadre = mt.barres.barres["A"]?.cadre ?? .zero
        mt.barres.rafraichir()
        mt.barres.noterRecouvertsFondu("A", cadre: cadre.insetBy(dx: -700, dy: 0), ecran: mt.ecranA)
        XCTAssertTrue(mt.barres.recouvreIcones("A"), "fenêtre collée aux icônes")
    }

    func testDevant_leSurvolDesIcones_lesDegage() async {
        let mt = monter()
        mt.barres.finirGlissement("A")
        mt.barres.reglages.zones.recouvrirIcones = true
        mt.barres.reglages.zones.limiteIcones = 100
        mt.barres.rafraichir()
        await attente.avancer(.milliseconds(300))
        XCTAssertEqual(mt.barres.etatZones.zonesFondu["A"]?.fin, 1820)
        XCTAssertGreaterThan(mt.barres.etatZones.recouverts["A"]?.droite ?? 0, 0, "la souris est écoutée")
        souris.rappel?(CGPoint(x: 50000 + 1880, y: 10))
        await attente.avancer(.milliseconds(200))
        XCTAssertEqual(mt.barres.etatZones.degagees["A"], .droite)
        XCTAssertEqual(mt.barres.etatZones.zonesFondu["A"]?.fin, 1400, "le fondu vient aux icônes")
    }

    func testFondFlouAuChevauchement_coupeAuRepos() throws {
        let mt = monter()
        mt.barres.reglages.fondFlou = .chevauchement
        XCTAssertFalse(try mt.barres.fondFlou(XCTUnwrap(mt.barres.barres["A"])))
    }

    // MARK: Numéros et séparateurs

    func testNumeros_suiventLeFondu_etRevientAuSurvol() throws {
        let mt = monter()
        mt.apparence.animationsReduites = true
        let barre = try XCTUnwrap(mt.barres.barres["A"])
        mt.barres.rafraichir()
        let calques = try XCTUnwrap(barre.contenus.first.flatMap { barre.panel.vue.calques(du: $0.bureau) })
        XCTAssertLessThan(relatif(barre.cadre, mt).lowerBound + 13, 906, "numéro sous les menus")
        XCTAssertEqual(calques.numero.opacity, 0)
        mt.barres.survol = BarresController.Survol(origine: 1, ecran: "A", vu: 1, bascule: false)
        XCTAssertEqual(calques.numero.opacity, 1, "barre levée : numéro entier")
        mt.barres.survol = nil
        XCTAssertEqual(calques.numero.opacity, 0)
        mt.barres.reglages.zones.chevauchement = .decaler
        mt.barres.rafraichir()
        XCTAssertEqual(calques.numero.opacity, 1, "plus de fondu")
    }

    // MARK: Réactivité

    func testDevant_leSurvolDegageVite_etTouteProcheDuBord() async {
        let mt = monter()
        devant(mt)
        await attente.avancer(.milliseconds(300))
        souris.rappel?(CGPoint(x: 50000 + 195, y: 10))
        XCTAssertEqual(mt.barres.etatZones.survolee?.cote, .gauche, "aussitôt à côté de la fenêtre coupée")
        await attente.avancer(EtatZones.delaiEntreeFondu)
        XCTAssertEqual(mt.barres.etatZones.degagees["A"], .gauche)
    }

    func testDegagement_uneSourisQuiContinueVersLesMenus_neLesRecouvrePas() async throws {
        let mt = monter()
        devant(mt)
        mt.barres.finirGlissement("A")
        await attente.avancer(.milliseconds(300))
        souris.rappel?(CGPoint(x: 50000 + 150, y: 10))
        await attente.avancer(EtatZones.delaiEntreeFondu)
        XCTAssertEqual(mt.barres.etatZones.degagees["A"], .gauche)
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let point = try NSPoint(x: XCTUnwrap(vue.zones.first).lowerBound + 5, y: 10)
        let ecran = try XCTUnwrap(vue.window?.frame.minX) + point.x
        XCTAssertLessThan(ecran - 50000, 906, "fenêtre encore ouverte sur les menus pendant le glissement")
        XCTAssertTrue(vue.horsDuFondu(point), "ce qui s'efface ne se survole pas")
        souris.rappel?(CGPoint(x: ecran, y: 10))
        await attente.avancer(.milliseconds(500))
        XCTAssertEqual(mt.barres.etatZones.degagees["A"], .gauche, "le menu visé reste dégagé")
    }

    func testDevant_uneSourisRapide_neDegagePasEnPassant() async {
        let mt = monter()
        var maintenant = Date()
        mt.barres.horloge = { maintenant }
        devant(mt)
        await attente.avancer(.milliseconds(300))
        souris.rappel?(CGPoint(x: 50000 + 180, y: 10))
        maintenant.addTimeInterval(0.01)
        souris.rappel?(CGPoint(x: 50000 + 100, y: 10)) // 8000 pt/s
        await attente.avancer(EtatZones.delaiEntreeFondu)
        XCTAssertNil(mt.barres.etatZones.degagees["A"], "encore en route")
        maintenant.addTimeInterval(0.1)
        await attente.avancer(EtatZones.delaiEntreeFondu)
        XCTAssertEqual(mt.barres.etatZones.degagees["A"], .gauche)
    }

    // MARK: Réglages

    func testBlocDeRecouvrement_porteLeChoix() {
        var zones = ReglagesZones()
        var bloc = zones.recouvrement
        bloc.chevauchement = .fondu
        zones.recouvrement = bloc
        XCTAssertEqual(zones.chevauchement, .fondu)
    }

    func testEnFondu_lesMenusVisiblesNeSArbitrentPlus() {
        var bloc = RecouvrementZones()
        bloc.recouvrirMenus = true
        XCTAssertTrue(bloc.recouvreMenus)
        bloc.chevauchement = .fondu
        XCTAssertFalse(bloc.recouvreMenus)
    }
}

/// La zone libre et la place du mode « fondu » (calcul pur).
final class ZoneFonduTests: XCTestCase {
    func testZone_suitLesMenusEtLesIcones() throws {
        let zone = try XCTUnwrap(ZoneFondu(stricte: PlaceBarre(largeurEcran: 1920, finMenus: 300, debutIcones: 400)))
        XCTAssertEqual(zone.debut, 306)
        XCTAssertEqual(zone.fin, 1500)
    }

    func testZone_menusNonMesures_pasFondus() throws {
        var stricte = PlaceBarre(largeurEcran: 1920, finMenus: 300, debutIcones: 400)
        stricte.menusMesures = false
        let zone = try XCTUnwrap(ZoneFondu(stricte: stricte))
        XCTAssertEqual(zone.opacite(a: 0), 1)
    }

    /// Après un lancement, Top Dock posé sur les icônes : la sonde les trouve « masquées » tant qu'il y reste. La
    /// place prudente doit suffire à le faire reculer, sinon rien ne les montre jamais.
    func testZone_iconesNonMesurees_finALaPlacePrudente() {
        var stricte = PlaceBarre(largeurEcran: 2560, finMenus: 489, debutIcones: 1024)
        stricte.iconesMesurees = false
        XCTAssertEqual(ZoneFondu(stricte: stricte)?.fin, 1516)
        XCTAssertEqual(ZoneFondu(stricte: stricte, devant: (nil, 160))?.fin, 2400, "Top Dock devant, jusqu'à la limite")
    }

    func testPlace_neCompteJamaisLesIcones() {
        var stricte = PlaceBarre(largeurEcran: 2560, finMenus: 489, debutIcones: 1024)
        stricte.iconesMesurees = false
        XCTAssertEqual(stricte.sansMenusNiIcones.debutIcones, 0, "Top Dock ne bouge pas à la première mesure")
    }

    func testZone_tropEtroite_pasDeFondu() {
        XCTAssertNil(ZoneFondu(stricte: PlaceBarre(largeurEcran: 1000, finMenus: 500, debutIcones: 400)))
    }

    func testOpacite_monteDoucementDuBordAuMilieu() throws {
        let zone = try XCTUnwrap(ZoneFondu(stricte: PlaceBarre(largeurEcran: 1920, finMenus: 300, debutIcones: 400)))
        XCTAssertEqual(zone.opacite(a: zone.debut - 1), 0)
        XCTAssertEqual(zone.opacite(a: zone.debut + ZoneFondu.longueur / 2), 0.5, accuracy: 0.001)
        XCTAssertEqual(zone.opacite(a: zone.debut + ZoneFondu.longueur), 1)
        XCTAssertEqual(zone.opacite(a: zone.fin), 0)
    }

    func testMasque_seulementPresDesBords() throws {
        let zone = try XCTUnwrap(ZoneFondu(stricte: PlaceBarre(largeurEcran: 1920, finMenus: 300, debutIcones: 400)))
        XCTAssertFalse(zone.fond(fenetre: 500 ... 900))
        XCTAssertTrue(zone.fond(fenetre: 306 ... 900))
        XCTAssertTrue(zone.fond(fenetre: 500 ... 1490))
    }

    func testDevant_laZoneVaJusquALaLimite() throws {
        let stricte = PlaceBarre(largeurEcran: 1920, finMenus: 900, debutIcones: 500)
        let zone = try XCTUnwrap(ZoneFondu(stricte: stricte, devant: (200, 100)))
        XCTAssertEqual(zone.debut, 200)
        XCTAssertEqual(zone.fin, 1820)
    }

    func testDevant_limiteAuDelaDesMenus_commeSansPriorite() throws {
        let stricte = PlaceBarre(largeurEcran: 1920, finMenus: 100, debutIcones: 100)
        let zone = try XCTUnwrap(ZoneFondu(stricte: stricte, devant: (200, 200)))
        XCTAssertEqual(zone.debut, 106)
        XCTAssertEqual(zone.fin, 1800)
    }

    func testCoupe_barreEntierementSousLesMenus_gardeUnPoint() throws {
        let zone = try XCTUnwrap(ZoneFondu(stricte: PlaceBarre(largeurEcran: 1920, finMenus: 800, debutIcones: 400)))
        XCTAssertEqual(zone.coupe(100 ... 300), 806 ... 807)
    }
}

// MARK: - Loupe

extension FonduZonesTests {
    /// Fondu levé par le survol, la loupe élargit la fenêtre autour de la place entière de la barre (dans
    /// l'écran), la rangée gardant sa place à l'écran ; refermée, la fenêtre revient à la place entière après
    /// le retour au repos, puis à la zone libre à la sortie du survol.
    func testLoupe_autourDeLaPlaceEntiere_puisFenetreCoupee() async throws {
        let mt = monter()
        let entiere = try relatif(XCTUnwrap(mt.barres.barres["A"]?.cadre), mt)
        mt.barres.survol = BarresController.Survol(origine: 1, ecran: "A", vu: 1, bascule: false)
        await attente.avancer(.milliseconds(200))
        let vue = try XCTUnwrap(mt.barres.barres["A"]?.panel.vue)
        let rangee = { (mt.barres.barres["A"]?.panel.frame.minX ?? 0) + vue.cadreRangee.minX }
        let avant = rangee()
        mt.barres.agrandir(identifiant: "A", true)
        let ouverte = relatif(mt.barres.barres["A"]?.panel.frame, mt)
        XCTAssertLessThanOrEqual(ouverte.lowerBound, entiere.lowerBound)
        XCTAssertGreaterThanOrEqual(ouverte.upperBound, entiere.upperBound)
        XCTAssertGreaterThan(ouverte.upperBound - ouverte.lowerBound, entiere.upperBound - entiere.lowerBound)
        XCTAssertGreaterThanOrEqual(ouverte.lowerBound, 0, "dans l'écran")
        XCTAssertLessThanOrEqual(ouverte.upperBound, 1920)
        XCTAssertEqual(rangee(), avant, "la rangée garde sa place à l'écran")
        mt.barres.agrandir(identifiant: "A", false)
        mt.barres.finirRetrait("A")
        XCTAssertEqual(relatif(mt.barres.barres["A"]?.panel.frame, mt), entiere)
        XCTAssertEqual(rangee(), avant)
        mt.barres.survol = nil
        await attente.avancer(.milliseconds(200))
        XCTAssertEqual(relatif(mt.barres.barres["A"]?.panel.frame, mt).lowerBound, 906, "coupée de nouveau")
    }
}
