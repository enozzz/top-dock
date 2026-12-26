import CoreGraphics
import Foundation

/// Mouvement de la loupe entre deux mouvements de la souris : le point suivi rejoint la souris en douceur
/// et l'agrandissement monte de zéro à l'entrée. Sans lui, chaque à-coup de la souris (un point entier,
/// plusieurs dizaines de points d'une image à l'autre) se voit tel quel sur des logos qui doublent de taille
/// en quelques dizaines de points, et un logo passe d'un coup du repos à sa taille agrandie.
///
/// La montée suit la courbe des glissements de la barre (`GlissementAdditif`), à compter de l'entrée : ce que
/// l'entrée fait glisser en même temps (bureaux révélés, « + », étagère poussée) et ce que la loupe étire forment
/// un seul mouvement. Montée en ligne droite et plus courte, la loupe filait d'abord puis s'arrêtait net, et le
/// glissement, parti plus doucement, finissait seul : la barre paraissait réagir en deux fois. Comptée sur
/// l'horloge et non image par image, elle reste à la même place de sa course que ces glissements, même quand le
/// fil principal saute des images. Pur.
struct LissageLoupe: Equatable {
    /// Constante de temps du point suivi : 90 % du chemin en moins de 80 ms.
    static let tempsPointeur: TimeInterval = 0.035
    /// Durée de la montée de l'agrandissement à l'entrée : celle des glissements de la barre.
    static let dureeEntree: TimeInterval = GlissementAdditif.dureeRessort
    /// Pulsation du ressort critique des glissements (`CASpringAnimation` de durée perçue `dureePercue`).
    static let pulsation: Double = 2 * .pi / GlissementAdditif.dureePercue
    /// Une image : l'agrandissement posé maintenant s'affiche à l'image suivante, comme les glissements validés
    /// avec lui.
    static let image: TimeInterval = 1.0 / 60
    /// Plus grand pas de temps : après une pause de la souris, le mouvement repart d'une image, pas d'un saut.
    static let pasMax: TimeInterval = 1.0 / 30
    /// En deçà, le point suivi est arrivé (moins d'un quart de point : invisible).
    static let ecartPose: CGFloat = 0.25

    /// Abscisse suivie (repère de la vue) ; `nil` avant le premier mouvement.
    private(set) var pointeur: CGFloat?
    /// Part de l'agrandissement atteinte, de 0 à 1.
    private(set) var force: CGFloat = 0
    private var cible: CGFloat?
    private var instant: TimeInterval?
    /// Instant de l'entrée : la montée en part.
    private var debut: TimeInterval?

    /// Avance jusqu'à `maintenant` en visant `nouvelleCible`. Le premier mouvement part de la souris même.
    mutating func avancer(vers nouvelleCible: CGFloat, a maintenant: TimeInterval) {
        cible = nouvelleCible
        guard let depart = pointeur, let precedent = instant, let debut else {
            pointeur = nouvelleCible
            instant = maintenant
            debut = maintenant
            force = Self.montee(Self.image)
            return
        }
        let ecart = max(0, maintenant - precedent)
        let pas = min(ecart, Self.pasMax)
        instant = maintenant
        let part = CGFloat(1 - exp(-pas / Self.tempsPointeur))
        pointeur = depart + (nouvelleCible - depart) * part
        // Plus long que toute la montée, c'est une pause (menu ouvert, loupe retenue après lui), pas un fil retenu
        // à rattraper : la montée reprend d'une seule image, sans sauter au bout.
        if ecart > Self.dureeEntree {
            self.debut = debut + ecart - pas
        }
        force = max(force, Self.montee(maintenant - (self.debut ?? debut) + Self.image))
    }

    /// La montée part de `maintenant` si la loupe n'en est qu'à sa première image : l'entrée qui l'a ouverte a pu
    /// lire macOS et redisposer la barre avant que les glissements partent, à la fin de ce même tour.
    mutating func recaler(a maintenant: TimeInterval) {
        guard debut != nil, debut == instant else { return }
        debut = maintenant
        instant = maintenant
    }

    /// Part de la montée au bout de `duree` : celle d'un glissement de la barre, 1 − (1 + ωt)·e^(−ωt) (ressort
    /// critique parti du repos), entière à la fin de sa durée.
    static func montee(_ duree: TimeInterval) -> CGFloat {
        guard duree < dureeEntree else { return 1 }
        let phase = pulsation * max(0, duree)
        return CGFloat(1 - (1 + phase) * exp(-phase))
    }

    /// Plus rien à animer : l'agrandissement est complet et le point suivi a rejoint la souris.
    var arrive: Bool {
        guard let pointeur, let cible else { return true }
        return force >= 1 && abs(cible - pointeur) < Self.ecartPose
    }

    /// Agrandissement à appliquer pour un maximum `maximum`.
    func agrandissement(_ maximum: CGFloat) -> CGFloat {
        1 + (maximum - 1) * force
    }

    /// La vue s'est décalée sous la souris immobile à l'écran.
    mutating func decaler(_ dx: CGFloat) {
        pointeur = pointeur.map { $0 + dx }
        cible = cible.map { $0 + dx }
    }

    /// Nouvelle pastille : l'agrandissement y remonte depuis le repos, le point suivi repart de la souris.
    mutating func recommencer() {
        self = LissageLoupe()
    }
}

/// Images de la montée de la loupe et leur plus long écart : la loupe avance sur le fil principal, les glissements
/// validés avec elle sur celui de Core Animation. Un long écart, c'est un fil principal retenu pendant que ces
/// glissements continuaient : la loupe, arrêtée, reprend ensuite d'un coup. Le bilan va au journal. Pur.
struct ImagesMontee: Equatable {
    /// En deçà, deux appels de la même image (la loupe peut être posée deux fois pour un même mouvement).
    static let memeImage: TimeInterval = 0.001

    let debut: TimeInterval
    private(set) var derniere: TimeInterval
    private(set) var images = 1
    private(set) var ecartMax: TimeInterval = 0
    /// Début du plus long écart, depuis l'entrée.
    private(set) var instantEcartMax: TimeInterval = 0

    init(debut: TimeInterval) {
        self.debut = debut
        derniere = debut
    }

    mutating func noter(_ instant: TimeInterval) {
        let ecart = instant - derniere
        guard ecart > Self.memeImage else { return }
        images += 1
        if ecart > ecartMax {
            ecartMax = ecart
            instantEcartMax = derniere - debut
        }
        derniere = instant
    }

    /// « montée en 283 ms, 17 images, plus long écart 17 ms (à 50 ms) ».
    var bilan: String {
        let millisecondes = { (duree: TimeInterval) in Int((duree * 1000).rounded()) }
        return "montée en \(millisecondes(derniere - debut)) ms, \(images) images, plus long écart "
            + "\(millisecondes(ecartMax)) ms (à \(millisecondes(instantEcartMax)) ms)"
    }
}
