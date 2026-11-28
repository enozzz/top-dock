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
/// - « Réduire les animations » : fondus courts, aucun glissement.
/// - Mode performance : aucune animation de calque (restent les brefs fondus de fenêtres).
///
/// Un par contrôleur de barres (pas d'état global) ; le réglage « Réduire les animations » vient
/// de `ServiceApparence`, recopié par le contrôleur.
final class Ressorts: NSObject, CALayerDelegate, Sendable {
    private static let clesCadre: Set<String> = ["position", "bounds", "bounds.size", "position.x"]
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
            return GlissementAdditif(depart: layer.value(forKeyPath: cle))
        }
        let ressort = CASpringAnimation(perceptualDuration: 0.35, bounce: 0)
        ressort.keyPath = cle
        ressort.fromValue = (layer.presentation() ?? layer).value(forKeyPath: cle)
        ressort.duration = ressort.settlingDuration
        return ressort
    }
}

/// Glissement additif : l'écart entre l'ancienne et la nouvelle valeur revient à zéro avec le
/// ressort vif. Les glissements en cours s'additionnent : l'état affiché reste continu.
final class GlissementAdditif: NSObject, CAAction {
    private let depart: Any?

    init(depart: Any?) {
        self.depart = depart
    }

    func run(forKey cle: String, object: Any, arguments _: [AnyHashable: Any]?) {
        guard let calque = object as? CALayer else { return }
        for glissement in Self.glissements(cle, de: depart, a: calque.value(forKeyPath: cle)) {
            let ressort = CASpringAnimation(perceptualDuration: 0.2, bounce: 0)
            ressort.keyPath = glissement.chemin
            ressort.isAdditive = true
            ressort.fromValue = glissement.valeurs.ecart
            ressort.toValue = glissement.valeurs.zero
            ressort.duration = 0.3
            // Clé unique : un nouveau glissement s'ajoute à ceux en cours au lieu de les remplacer.
            calque.add(ressort, forKey: "glissement.\(glissement.chemin).\(UUID().uuidString)")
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
        case "position.x":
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

extension CALayer {
    /// Calque animé par les ressorts de la barre.
    static func barre(_ ressorts: Ressorts) -> CALayer {
        let calque = CALayer()
        calque.delegate = ressorts
        return calque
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
