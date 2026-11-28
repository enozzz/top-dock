import AppKit

/// Couleurs, thème clair ou sombre, atténuation de l'écran sans focus et préférence « Réduire les animations ».
///
/// Le fond flou est le vrai flou de macOS, sans capture
/// d'écran : Liquid Glass depuis macOS 26, `NSVisualEffectView` avant (voir `VarianteFond` et
/// `FondFlou`). Les réglages « Réduire la transparence » et « Augmenter le contraste » voyagent avec
/// les couleurs (`Couleurs.accessibilite`) ; leur changement publie `.apparence`.
///
/// Thème : la palette donnée ici est celle de l'app (`NSApp.effectiveAppearance`). Chaque barre la
/// recale sur l'apparence réelle de son fond (`FondFlou.sombre`, observée par KVO), qui est celle à
/// laquelle le verre s'adapte. Mesuré sur macOS 27.0.1 : `NSGlassEffectView` garde l'apparence de
/// l'app, même posé sur un fond blanc (son adaptation au contenu ne passe pas par `NSAppearance`).
/// En mode clair, macOS écrit pourtant la barre de menus en blanc sur un écran dont le fond d'écran
/// est sombre, et aucune API publique ne donne cette apparence écran par écran. Pistes à mesurer avant
/// d'en dépendre : l'`effectiveAppearance` du bouton d'un `NSStatusItem` (barre de menus de l'écran
/// actif seulement), ou la luminance moyenne de la bande haute du fond d'écran
/// (`NSWorkspace.desktopImageURL(for:)`, sans capture d'écran), relue au changement de fond d'écran.
@MainActor
final class Apparence: ServiceApparence {
    private let evenements: Evenements
    private let espace: NSWorkspace
    private var observation: NSKeyValueObservation?
    private var observationAccessibilite: NSObjectProtocol?
    /// Réglages d'accessibilité de l'affichage, relus seulement quand macOS signale un changement.
    private(set) var accessibilite: AccessibiliteAffichage

    /// Lecture des réglages d'accessibilité de l'affichage (remplacée dans les tests).
    private let lire: @MainActor () -> AccessibiliteAffichage

    init(
        evenements: Evenements,
        espace: NSWorkspace = .shared,
        lire: (@MainActor () -> AccessibiliteAffichage)? = nil
    ) {
        self.evenements = evenements
        self.espace = espace
        let lecture = lire ?? { Self.lire(espace) }
        self.lire = lecture
        accessibilite = lecture()
    }

    /// Idempotente : un second appel ne double pas les observations.
    func demarrer() {
        guard observation == nil else { return }
        observation = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.evenements.publier(.apparence) }
        }
        // Changé pendant l'arrêt (veille, pause) : relu au redémarrage.
        accessibilite = lire()
        observationAccessibilite = espace.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.accessibiliteChangee() }
        }
    }

    func arreter() {
        observation = nil
        if let observationAccessibilite {
            espace.notificationCenter.removeObserver(observationAccessibilite)
        }
        observationAccessibilite = nil
    }

    /// Relit les réglages et publie `.apparence` s'ils ont changé.
    func accessibiliteChangee() {
        let nouvelle = lire()
        guard nouvelle != accessibilite else { return }
        accessibilite = nouvelle
        evenements.publier(.apparence)
    }

    /// Palette du thème de l'app ; chaque barre la recale sur l'apparence réelle de son fond
    /// (`Couleurs.adaptees(sombre:)`).
    var couleurs: Couleurs {
        let sombre = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return Couleurs.palette(sombre: sombre, accessibilite: accessibilite)
    }

    var animationsReduites: Bool {
        espace.accessibilityDisplayShouldReduceMotion
    }

    private static func lire(_ espace: NSWorkspace) -> AccessibiliteAffichage {
        AccessibiliteAffichage(
            transparenceReduite: espace.accessibilityDisplayShouldReduceTransparency,
            contrasteAugmente: espace.accessibilityDisplayShouldIncreaseContrast,
            animationsReduites: espace.accessibilityDisplayShouldReduceMotion
        )
    }
}

/// Couleurs des pastilles (blanc ou noir avec une opacité).
struct Couleurs: Equatable, Sendable {
    var blanc: Bool
    var fond: CGFloat
    var survol: CGFloat
    var retenu: CGFloat
    var texte: CGFloat
    var texteActif: CGFloat
    /// Opacité de la bordure de 1 pt des pastilles (0 : aucune bordure).
    var bordure: CGFloat = 0
    /// Atténuation de l'écran sans focus bornée à cette intensité (0 : aucune borne).
    var attenuationMinimale: CGFloat = 0
    /// « Réduire la transparence » et « Augmenter le contraste » : changent le fond et la palette.
    var accessibilite: AccessibiliteAffichage = .standard

    /// Opacité des logos par défaut : bureau affiché ou visité, et autres bureaux. Réglables dans les
    /// Réglages (`Reglages.opaciteLogoActif`, `opaciteLogoAutre`), avec ces valeurs par défaut.
    static let logoActif: CGFloat = Reglages.standard.opaciteLogoActif
    static let logoAutre: CGFloat = Reglages.standard.opaciteLogoAutre
    /// Intensité sur l'écran sans focus, comme la barre de menus.
    static let ecranInactif: CGFloat = 0.55

    static let sombre = Couleurs(blanc: true, fond: 0.08, survol: 0.18, retenu: 0.30, texte: 0.60, texteActif: 0.95)
    static let clair = Couleurs(blanc: false, fond: 0.06, survol: 0.15, retenu: 0.25, texte: 0.55, texteActif: 0.90)

    /// « Augmenter le contraste » : textes presque pleins, pastilles plus marquées, bordure, bureau
    /// retenu nettement plus foncé, écran sans focus peu atténué.
    static func contrasteEleve(sombre: Bool) -> Couleurs {
        Couleurs(
            blanc: sombre,
            fond: 0.15,
            survol: 0.30,
            retenu: 0.50,
            texte: 0.90,
            texteActif: 1.0,
            bordure: 0.5,
            attenuationMinimale: 0.8
        )
    }

    /// Palette d'un thème, selon les réglages d'accessibilité (gardés dans le résultat).
    static func palette(sombre: Bool, accessibilite: AccessibiliteAffichage = .standard) -> Couleurs {
        var palette = accessibilite.contrasteAugmente ? contrasteEleve(sombre: sombre) : sombre ? .sombre : .clair
        palette.accessibilite = accessibilite
        return palette
    }

    /// Même palette pour un fond clair ou sombre (apparence réelle du fond d'une barre).
    func adaptees(sombre: Bool) -> Couleurs {
        sombre == blanc ? self : Self.palette(sombre: sombre, accessibilite: accessibilite)
    }

    /// Atténuation de l'écran sans focus, bornée par la palette.
    func attenuation(_ attenuation: CGFloat) -> CGFloat {
        max(attenuation, attenuationMinimale)
    }

    func couleur(_ opacite: CGFloat, attenuation: CGFloat = 1) -> CGColor {
        CGColor(gray: blanc ? 1 : 0, alpha: opacite * attenuation)
    }
}
