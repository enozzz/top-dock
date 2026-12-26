import AppKit
import os

/// Animations des calques de la barre : ressort amorti sans rebond, qui repart toujours
/// de l'état affiché quand une animation est interrompue.
///
/// - Couleurs et opacités : réponse 0,35 s.
/// - Taille et position : ressort plus vif, terminé en 0,3 s, en animations additives. Chaque
///   changement ajoute l'écart entre l'ancienne et la nouvelle valeur, qui revient à zéro : une
///   animation interrompue continue depuis l'état affiché, et un décalage sans animation
///   (`BarreVue.decaler`, quand la fenêtre change de taille autour de la rangée) déplace aussi
///   ce qui est en cours d'animation, sans saut.
/// - Rayon d'un calque marqué `rayonGlissant` (une forme qui grandit, et ce qui la suit) : glissé avec son
///   cadre, même ressort additif, pour que l'arrondi et la taille arrivent ensemble.
/// - Dans une transaction qui porte une durée sous `cleGlissementCourt` (`glisserCalques`) : les cadres glissent
///   avec cette durée et une courbe amortie, toujours en additif, comme les pastilles d'un rangement qu'ils suivent.
/// - « Réduire les animations » : fondus courts, aucun glissement.
/// - Mode performance : aucune animation de calque (restent les brefs fondus de fenêtres).
///
/// Un par contrôleur de barres (pas d'état global) ; le réglage « Réduire les animations » vient
/// de `ServiceApparence`, recopié par le contrôleur.
final class Ressorts: NSObject, CALayerDelegate, Sendable {
    private static let clesCadre: Set<String> = ["position", "bounds", "bounds.size", "position.x"]
    /// Clé (valeur `true`) d'un calque dont le rayon glisse avec son cadre (`marquerRayonGlissant`).
    static let cleRayonGlissant = "rayonGlissant"
    /// Clé de transaction (durée en secondes) : les cadres y glissent avec cette durée, courbe amortie.
    static let cleGlissementCourt = "glissementCourt"
    private static let clesCouleur: Set<String> = [
        "backgroundColor", "opacity", "foregroundColor", "contents", "cornerRadius",
    ]

    private let reduites = OSAllocatedUnfairLock(initialState: false)
    private let econome = OSAllocatedUnfairLock(initialState: false)

    /// « Réduire les animations » de macOS (lu par `ServiceApparence`).
    var animationsReduites: Bool {
        get { reduites.withLock { $0 } }
        set { reduites.withLock { $0 = newValue } }
    }

    /// Mode performance (recopié par le contrôleur) : plus aucune animation ni ombre de logo.
    var modePerformance: Bool {
        get { econome.withLock { $0 } }
        set { econome.withLock { $0 = newValue } }
    }

    func action(for layer: CALayer, forKey cle: String) -> CAAction? {
        guard !modePerformance else { return NSNull() }
        let estCadre = Self.clesCadre.contains(cle)
            || (cle == "cornerRadius" && layer.value(forKey: Self.cleRayonGlissant) as? Bool == true)
        guard estCadre || Self.clesCouleur.contains(cle), CATransaction.animationDuration() > 0,
              !CATransaction.disableActions() else { return NSNull() }

        if animationsReduites {
            guard !estCadre else { return NSNull() }
            let fondu = CABasicAnimation(keyPath: cle)
            fondu.fromValue = (layer.presentation() ?? layer).value(forKeyPath: cle)
            fondu.duration = 0.15
            return fondu
        }
        if estCadre {
            // Appelé avant le changement : la valeur du modèle est encore l'ancienne.
            let duree = CATransaction.value(forKey: Self.cleGlissementCourt) as? TimeInterval
            return GlissementAdditif(depart: layer.value(forKeyPath: cle), duree: duree)
        }
        let ressort = CASpringAnimation(perceptualDuration: 0.35, bounce: 0)
        ressort.keyPath = cle
        ressort.fromValue = (layer.presentation() ?? layer).value(forKeyPath: cle)
        ressort.duration = ressort.settlingDuration
        return ressort
    }
}

/// Glissement additif : l'écart entre l'ancienne et la nouvelle valeur revient à zéro avec le
/// ressort vif, ou en `duree` secondes avec une courbe amortie. Les glissements en cours s'additionnent :
/// l'état affiché reste continu.
final class GlissementAdditif: NSObject, CAAction {
    /// Ressort vif : durée perçue et durée de l'animation (la loupe monte sur la même courbe, `LissageLoupe`).
    static let dureePercue: TimeInterval = 0.2
    static let dureeRessort: TimeInterval = 0.3

    private let depart: Any?
    private let duree: TimeInterval?

    init(depart: Any?, duree: TimeInterval? = nil) {
        self.depart = depart
        self.duree = duree
    }

    func run(forKey cle: String, object: Any, arguments _: [AnyHashable: Any]?) {
        guard let calque = object as? CALayer else { return }
        for glissement in Self.glissements(cle, de: depart, a: calque.value(forKeyPath: cle)) {
            let animation: CABasicAnimation
            if let duree {
                animation = CABasicAnimation()
                animation.duration = duree
                animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            } else {
                animation = CASpringAnimation(perceptualDuration: Self.dureePercue, bounce: 0)
                animation.duration = Self.dureeRessort
            }
            animation.keyPath = glissement.chemin
            animation.isAdditive = true
            animation.fromValue = glissement.valeurs.ecart
            animation.toValue = glissement.valeurs.zero
            // Clé unique : un nouveau glissement s'ajoute à ceux en cours au lieu de les remplacer.
            calque.add(animation, forKey: "glissement.\(glissement.chemin).\(UUID().uuidString)")
        }
    }

    /// Glissements additifs pour un changement de `cle` : chemin animé, écart `depart - arrivee` et
    /// valeur nulle ; aucun s'il n'y a rien à animer.
    ///
    /// Un rectangle (`bounds`) n'est jamais animé d'un bloc : quand le calque s'élargit, l'écart a une
    /// largeur négative, que le rendu de Core Animation normalise (origine reculée d'autant, largeur
    /// positive) alors que `presentation()` ne le fait pas. Tous les sous-calques étaient dessinés plus
    /// loin à droite, puis revenaient avec le ressort : la saccade de la rangée à l'apparition du « + »,
    /// invisible pour toute mesure lue sur la présentation (`RessortsTests`, rendu par `CARenderer`).
    /// La taille (`bounds.size`) et l'origine (`bounds.origin`, si elle change) sont animées à part (un
    /// `frame` posé demande `position` puis `bounds` : jamais `frame` lui-même).
    private static func glissements(
        _ cle: String,
        de depart: Any?,
        a arrivee: Any?
    ) -> [(chemin: String, valeurs: (ecart: Any, zero: Any))] {
        guard cle == "bounds" else {
            return ecart(cle, de: depart, a: arrivee).map { [(cle, $0)] } ?? []
        }
        guard let depart = (depart as? NSValue)?.rectValue, let arrivee = (arrivee as? NSValue)?.rectValue else {
            return []
        }
        var glissements: [(chemin: String, valeurs: (ecart: Any, zero: Any))] = []
        if let taille = ecart("bounds.size", de: NSValue(size: depart.size), a: NSValue(size: arrivee.size)) {
            glissements.append(("bounds.size", taille))
        }
        if depart.origin != arrivee.origin {
            let ecart = NSPoint(x: depart.minX - arrivee.minX, y: depart.minY - arrivee.minY)
            glissements.append(("bounds.origin", (NSValue(point: ecart), NSValue(point: .zero))))
        }
        return glissements
    }

    /// Écart `depart - arrivee` et sa valeur nulle, ou `nil` s'il n'y a rien à animer.
    private static func ecart(_ cle: String, de depart: Any?, a arrivee: Any?) -> (ecart: Any, zero: Any)? {
        switch cle {
        case "position":
            guard let depart = (depart as? NSValue)?.pointValue, let arrivee = (arrivee as? NSValue)?.pointValue,
                  depart != arrivee else { return nil }
            let ecart = NSPoint(x: depart.x - arrivee.x, y: depart.y - arrivee.y)
            return (NSValue(point: ecart), NSValue(point: .zero))
        case "cornerRadius", "position.x":
            guard let depart = (depart as? NSNumber)?.doubleValue, let arrivee = (arrivee as? NSNumber)?.doubleValue,
                  depart != arrivee else { return nil }
            return (NSNumber(value: depart - arrivee), NSNumber(value: 0))
        case "bounds.size":
            guard let depart = (depart as? NSValue)?.sizeValue, let arrivee = (arrivee as? NSValue)?.sizeValue,
                  depart != arrivee else { return nil }
            let ecart = NSSize(width: depart.width - arrivee.width, height: depart.height - arrivee.height)
            return (NSValue(size: ecart), NSValue(size: .zero))
        default:
            return nil
        }
    }
}

extension GlissementAdditif {
    /// Les glissements additifs en cours de `calque`, ramenés à l'écart horizontal qu'ils donnent à l'un de ses bords :
    /// celui de sa position, plus `largeur` fois celui de sa largeur (-0,5 : bord gauche, 0,5 : bord droit ; point
    /// d'ancrage au milieu, celui des calques de la barre). Chacun est copié avec son instant de départ, sa durée et sa
    /// courbe, en glissement additif de `position` : posé sur un calque du même repère que ce bord, il le fait glisser
    /// exactement comme lui, sans rien changer à son modèle.
    static func horizontaux(_ calque: CALayer, largeur facteur: CGFloat) -> [CABasicAnimation] {
        (calque.animationKeys() ?? []).compactMap { cle in
            guard let animation = calque.animation(forKey: cle) as? CABasicAnimation, animation.isAdditive,
                  let depart = ecartHorizontal(animation.fromValue, chemin: animation.keyPath, largeur: facteur),
                  let arrivee = ecartHorizontal(animation.toValue, chemin: animation.keyPath, largeur: facteur),
                  depart != 0 || arrivee != 0,
                  let copie = animation.copy() as? CABasicAnimation
            else {
                return nil
            }
            copie.keyPath = "position"
            copie.fromValue = NSValue(point: NSPoint(x: depart, y: 0))
            copie.toValue = NSValue(point: NSPoint(x: arrivee, y: 0))
            return copie
        }
    }

    /// Écart horizontal du bord porté par `valeur`, d'un glissement de `chemin` ; `nil` pour un autre chemin.
    private static func ecartHorizontal(_ valeur: Any?, chemin: String?, largeur facteur: CGFloat) -> CGFloat? {
        switch chemin {
        case "position": (valeur as? NSValue)?.pointValue.x
        case "position.x": (valeur as? NSNumber).map { CGFloat($0.doubleValue) }
        case "bounds.size": (valeur as? NSValue).map { $0.sizeValue.width * facteur }
        default: nil
        }
    }
}

extension CALayer {
    /// Calque animé par les ressorts de la barre.
    static func barre(_ ressorts: Ressorts) -> CALayer {
        let calque = CALayer()
        calque.delegate = ressorts
        return calque
    }

    /// Le rayon de ce calque glisse avec son cadre (ressort additif des cadres), pas comme une couleur.
    func marquerRayonGlissant() {
        setValue(true, forKey: Ressorts.cleRayonGlissant)
    }
}

/// Applique des changements de calques, animés ou non.
@MainActor
func changerCalques(anime: Bool, _ changements: () -> Void) {
    CATransaction.begin()
    CATransaction.setDisableActions(!anime)
    CATransaction.setAnimationDuration(anime ? 0.35 : 0)
    changements()
    CATransaction.commit()
}

/// Applique des changements de calques dont les cadres glissent en `duree` secondes, courbe amortie (additif) ;
/// `nil` : sans animation.
@MainActor
func glisserCalques(duree: TimeInterval?, _ changements: () -> Void) {
    CATransaction.begin()
    CATransaction.setDisableActions(duree == nil)
    CATransaction.setAnimationDuration(duree ?? 0)
    if let duree {
        CATransaction.setValue(duree, forKey: Ressorts.cleGlissementCourt)
    }
    changements()
    CATransaction.commit()
}
