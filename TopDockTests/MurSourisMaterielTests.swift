import XCTest
@testable import TopDock

/// Le mur face à une souris telle que macOS la compte : chaque mouvement s'ajoute à la position qu'il garde, et un
/// curseur rendu ne la change que s'il n'est pas rendu au même point que le précédent.
final class MurSourisMaterielTests: XCTestCase {
    private let corps = CGRect(x: 0, y: 40, width: 900, height: 220)

    /// Poussée longtemps contre le mur à hauteur constante, la souris y reste, sans paraître plus vive ; repartie,
    /// elle quitte le bord aussitôt, de ce qu'elle bouge.
    func testPousseeLongue_resteAuBordEtEnRepartAussitot() {
        for retard in [0, 1, 6] {
            let souris = SourisSimulee(mur: MurSouris(corps: corps, gauche: 13000, droite: nil), x: 60, retard: retard)
            souris.bouger(dx: -12, fois: 400)
            XCTAssertEqual(souris.x, 1, accuracy: 0.5, "retard \(retard)")
            XCTAssertEqual(souris.bilan.passees, 0, "retard \(retard)")
            XCTAssertEqual(souris.bilan.vitesseRetenue, 12000, accuracy: 700, "retard \(retard)")
            souris.reposer()
            souris.bouger(dx: 6, fois: 30)
            souris.reposer()
            XCTAssertEqual(souris.x, 181, accuracy: 7, "retard \(retard)")
        }
    }

    /// Contre un mur complet aussi, même après bien plus que la largeur d'un écran.
    func testMurComplet_jamaisPasse() {
        let souris = SourisSimulee(mur: MurSouris(corps: corps, gauche: .infinity, droite: .infinity), x: 60)
        souris.bouger(dx: -40, fois: 500)
        XCTAssertEqual(souris.x, 1, accuracy: 0.5)
        souris.bouger(dx: 40, fois: 500)
        XCTAssertEqual(souris.x, 898, accuracy: 0.5)
        XCTAssertEqual(souris.bilan.passees, 0)
    }

    /// macOS occupé réunit des dizaines de mouvements en un seul, et l'annonce faussée par les retours du curseur :
    /// contre
    /// le mur, un tel pas reste un mouvement de la main, pas une souris posée ailleurs par une autre app.
    func testMouvementsReunis_restentRetenus() {
        for retard in [1, 6, 12] {
            let mur = MurSouris(corps: corps, gauche: .infinity, droite: nil)
            let souris = SourisSimulee(mur: mur, x: 60, retard: retard)
            souris.bouger(dx: -30, fois: 20)
            souris.bouger(dx: -700, fois: 3)
            souris.bouger(dx: -30, fois: 20)
            XCTAssertEqual(souris.x, 1, accuracy: 0.5, "retard \(retard)")
        }
    }

    /// macOS occupé bien plus longtemps que la fenêtre de la vitesse : le mouvement réuni qui suit a duré tout ce
    /// temps,
    /// et la souris ne paraît pas plus vive.
    func testGelDeMacOS_nAccelerePasLaSouris() {
        for (seuil, pas) in [(4899, 2.5), (2125, 1), (46700, 30)] as [(CGFloat, CGFloat)] {
            for gel in [20, 50, 100, 200] {
                let mur = MurSouris(corps: corps, gauche: seuil, droite: nil)
                let souris = SourisSimulee(mur: mur, x: 60, retard: 1)
                souris.bouger(dx: -pas, fois: 80)
                souris.bouger(dx: -pas * CGFloat(gel), fois: 1, duree: gel)
                souris.bouger(dx: -pas, fois: 20)
                XCTAssertEqual(souris.bilan.passees, 0, "mur à \(seuil), gel de \(gel) ms")
                XCTAssertEqual(souris.x, 1, accuracy: pas + 0.5, "mur à \(seuil), gel de \(gel) ms")
            }
        }
    }

    /// Au repos contre le mur, puis posée sur l'autre écran par une autre app, sans que l'événement suivant l'annonce :
    /// elle y reste.
    func testPoseeAilleursApresLaPoussee_yReste() {
        let souris = SourisSimulee(mur: MurSouris(corps: corps, gauche: .infinity, droite: nil), x: 60)
        souris.bouger(dx: -12, fois: 20)
        souris.reposer()
        souris.poserAilleurs(CGPoint(x: -900, y: 100))
        souris.bouger(dx: -3, fois: 1)
        XCTAssertEqual(souris.x, -903)
    }

    /// Lancée d'un peu avant le mur, trop près pour avoir déjà sa vitesse, elle passe sans sauter : chaque mouvement vu
    /// à l'écran est celui de la main, jamais plus.
    func testPasseeEnForce_aucunSaut() {
        for retard in [0, 1, 6] {
            let souris = SourisSimulee(mur: MurSouris(corps: corps, gauche: 4899, droite: nil), x: 1, retard: retard)
            souris.bouger(dx: -12, fois: 60)
            souris.reposer()
            XCTAssertEqual(souris.bilan.passees, 1, "retard \(retard)")
            // 13 mouvements pour atteindre 4899 pt/s ; les suivants la mènent de 12 pt chacun.
            XCTAssertEqual(souris.x, 1 - 48 * 12, accuracy: 1, "retard \(retard)")
            XCTAssertLessThanOrEqual(souris.plusGrandPas, 12.5, "retard \(retard)")
        }
    }

    /// Poussée en biais, elle descend le long du bord d'autant que la main.
    func testEnBiais_descendAutantQueLaMain() {
        let souris = SourisSimulee(mur: MurSouris(corps: corps, gauche: .infinity, droite: nil), x: 60, retard: 4)
        souris.bouger(dx: -6, dy: 1, fois: 90)
        souris.reposer()
        XCTAssertEqual(souris.y, 190, accuracy: 1)
    }

    func testPointsRendus_jamaisDeuxFoisLeMeme() {
        var points = PointsRendus()
        let bord = CGPoint(x: 1, y: 120)
        let rendus = (0 ..< 4).map { _ in points.suivant(bord) }
        for (precedent, rendu) in zip(rendus, rendus.dropFirst()) {
            XCTAssertNotEqual(precedent, rendu)
        }
        XCTAssertEqual(Set(rendus.map { $0.x.rounded() }), [1])
        XCTAssertEqual(points.suivant(CGPoint(x: 1, y: 121)), CGPoint(x: 1, y: 121), "ailleurs : tel quel")
    }
}

/// Souris à 1000 Hz et macOS imités autour du mur, sans tap. `retard` : mouvements que macOS compte encore avant de
/// prendre un curseur rendu.
private final class SourisSimulee: @unchecked Sendable {
    private var systeme: MurSourisSysteme?
    private var points = PointsRendus()
    /// Position gardée par macOS, que les mouvements de la souris déplacent.
    private var materiel: CGPoint
    private var dernierRendu: CGPoint?
    /// Position du dernier mouvement de la main : l'annonce du suivant est comptée depuis elle, retours compris.
    private var dernierMouvement: CGPoint
    private var rendus: [(echeance: Int, point: CGPoint)] = []
    private var coup = 0
    private let retard: Int
    /// Le curseur à l'écran.
    private(set) var affiche: CGPoint
    /// Le plus grand déplacement du curseur à l'écran d'un mouvement de la main au suivant.
    private(set) var plusGrandPas: CGFloat = 0

    var x: CGFloat {
        affiche.x
    }

    var y: CGFloat {
        affiche.y
    }

    var bilan: BilanMur {
        systeme?.bilan ?? BilanMur()
    }

    init(mur: MurSouris, x: CGFloat, retard: Int = 0) {
        self.retard = retard
        materiel = CGPoint(x: x, y: 100)
        affiche = materiel
        dernierMouvement = materiel
        let systeme = MurSourisSysteme { [weak self] in self?.poster($0) }
        systeme.armer(mur, souris: materiel)
        self.systeme = systeme
    }

    /// `duree` : millisecondes d'un mouvement à l'autre, macOS occupé entre les deux.
    func bouger(dx: CGFloat, dy: CGFloat = 0, fois: Int, duree: Int = 1) {
        for _ in 0 ..< fois {
            coup += duree
            let avant = affiche
            prendreRendus()
            materiel.x += dx
            materiel.y += dy
            let annonce = CGVector(dx: materiel.x - dernierMouvement.x, dy: materiel.y - dernierMouvement.y)
            dernierMouvement = materiel
            affiche = recevoir(materiel, annonce: annonce, propre: false)
            plusGrandPas = max(plusGrandPas, abs(affiche.x - avant.x))
        }
    }

    /// La main s'arrête : les derniers curseurs rendus arrivent.
    func reposer() {
        coup += retard + 200
        prendreRendus()
    }

    /// Une autre app déplace le curseur : aucun mouvement vu, et le suivant, supposé ici, ne l'annonce pas.
    func poserAilleurs(_ point: CGPoint) {
        materiel = point
        dernierMouvement = point
    }

    private func poster(_ point: CGPoint) {
        rendus.append((coup + retard, points.suivant(point)))
    }

    private func prendreRendus() {
        while let premier = rendus.first, premier.echeance < coup {
            rendus.removeFirst()
            if premier.point != dernierRendu {
                materiel = premier.point
            }
            dernierRendu = premier.point
            affiche = recevoir(premier.point, annonce: .zero, propre: true)
        }
    }

    private func recevoir(_ point: CGPoint, annonce: CGVector, propre: Bool) -> CGPoint {
        systeme?.recevoir(.mouseMoved, point, instant: 10 + Double(coup) * 0.001, annonce: annonce, propre: propre)
            ?? point
    }
}
