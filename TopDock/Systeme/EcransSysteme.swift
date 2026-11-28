import AppKit

/// Écrans et position de la souris.
@MainActor
protocol EcransSysteme {
    var ecrans: [Ecran] { get }
    /// Position de la souris, en coordonnées d'AppKit.
    var souris: CGPoint { get }
}

final class EcransAppKit: EcransSysteme {
    /// Vraie hauteur de la barre de menus par écran (30 pt sur macOS 27), vue quand elle réserve sa place
    /// ou lue dans sa fenêtre : masquée automatiquement, elle ne réserve rien, et `NSStatusBar.thickness` dit
    /// 22 pt (constaté : barre trop basse, pastilles rognées).
    private var hauteursBarreMenus: [String: CGFloat] = [:]
    private let lireFenetresBarreMenus: () -> [CGRect]

    init(lireFenetresBarreMenus: @escaping () -> [CGRect] = { BarreMenusServeur.cadresDesFenetres([.optionAll]) }) {
        self.lireFenetresBarreMenus = lireFenetresBarreMenus
    }

    /// Largeur d'une encoche simulée au milieu de chaque écran qui n'en a pas (préférence cachée
    /// `simulerEncoche`, lue au lancement) : pour essayer le placement de la barre sur un Mac sans encoche.
    private static let encocheSimulee = UserDefaults.standard.double(forKey: "simulerEncoche")

    var ecrans: [Ecran] {
        let tous = NSScreen.screens
        let hauteurPrincipal = tous.first?.frame.height ?? 0
        return Self.avecBarreMenus(tous, bureauxSepares: NSScreen.screensHaveSeparateSpaces).compactMap { ecran in
            guard let identifiant = ecran.identifiantEspaces else { return nil }
            let cadre = ecran.frame
            let reservee = cadre.maxY - ecran.visibleFrame.maxY
            return Ecran(
                identifiant: identifiant,
                cadre: cadre,
                cadreHaut: CGRect(
                    x: cadre.minX,
                    y: hauteurPrincipal - cadre.maxY,
                    width: cadre.width,
                    height: cadre.height
                ),
                hauteurBarreMenus: hauteurBarreMenus(
                    identifiant,
                    reservee: reservee,
                    cadre: cadre,
                    repli: max(NSStatusBar.system.thickness, ecran.safeAreaInsets.top)
                ),
                encoche: ecran.encoche ?? Self.simulee(largeurEcran: cadre.width)
            )
        }
    }

    /// La hauteur réservée quand il y en a une, sinon celle déjà connue, sinon celle de la fenêtre de la barre
    /// de menus de cet écran (lue une seule fois), sinon le repli.
    private func hauteurBarreMenus(
        _ identifiant: String,
        reservee: CGFloat,
        cadre: CGRect,
        repli: CGFloat
    ) -> CGFloat {
        if reservee >= 10 {
            hauteursBarreMenus[identifiant] = reservee
            return reservee
        }
        if let connue = hauteursBarreMenus[identifiant] {
            return connue
        }
        // Gardée même sans fenêtre trouvée : `ecrans` est lu souvent, CGWindowList une seule fois.
        let hauteur = Self.hauteur(dans: lireFenetresBarreMenus(), cadre: cadre) ?? repli
        hauteursBarreMenus[identifiant] = hauteur
        return hauteur
    }

    /// Hauteur de la fenêtre de barre de menus qui couvre toute la largeur de l'écran. Pur.
    static func hauteur(dans fenetres: [CGRect], cadre: CGRect) -> CGFloat? {
        fenetres.first { $0.width == cadre.width && $0.minX == cadre.minX && $0.height >= 10 }?.height
    }

    /// Écrans qui ont une barre de menus : tous, sauf quand ils partagent leurs bureaux (réglage « Les
    /// écrans disposent de Spaces distincts » coupé) : seul le principal en a une, une barre de Top Dock
    /// ailleurs recouvrirait les fenêtres.
    static func avecBarreMenus<Element>(_ ecrans: [Element], bureauxSepares: Bool) -> [Element] {
        bureauxSepares ? ecrans : Array(ecrans.prefix(1))
    }

    private static func simulee(largeurEcran: CGFloat) -> Encoche? {
        guard encocheSimulee > 0 else { return nil }
        let debut = ((largeurEcran - encocheSimulee) / 2).rounded(.down)
        return Encoche(debut: debut, fin: debut + encocheSimulee)
    }

    var souris: CGPoint {
        NSEvent.mouseLocation
    }
}

extension NSScreen {
    /// UUID de l'écran, au format de `SLSCopyManagedDisplaySpaces`.
    var identifiantEspaces: String? {
        guard let numero = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let uuid = CGDisplayCreateUUIDFromDisplayID(numero.uint32Value)?.takeRetainedValue()
        else {
            return nil
        }
        return CFUUIDCreateString(nil, uuid) as String
    }

    /// Encoche de la caméra, d'après les deux parties de la barre de menus qui l'entourent. Seules leurs
    /// largeurs comptent. Pas d'encoche dans une définition d'écran qui la laisse au-dessus de l'image.
    var encoche: Encoche? {
        guard safeAreaInsets.top > 0, let gauche = auxiliaryTopLeftArea, let droite = auxiliaryTopRightArea else {
            return nil
        }
        let debut = gauche.width
        let fin = frame.width - droite.width
        guard debut > 0, droite.width > 0, fin > debut else { return nil }
        return Encoche(debut: debut, fin: fin)
    }
}
