import AppKit

/// Lecture des vignettes de Mission Control dans l'arbre d'accessibilité de WindowManager (macOS 27) :
/// application › `mc.display` › … › boutons d'identifiant « <bundle>.space.<bureau> ». Une lecture à la fois
/// (`IconesMissionControl.fileLectures`) ; l'application est gardée tant qu'elle répond.
final class VignettesMissionControlAX: @unchecked Sendable {
    private let verrou = NSLock()
    private var application: AXUIElement?
    private let bureaux: @Sendable () -> Set<UInt64>

    /// `bureaux` : bureau affiché de chaque écran.
    init(bureaux: @escaping @Sendable () -> Set<UInt64>) {
        self.bureaux = bureaux
    }

    /// `complet` faux : seule la présence d'un `mc.display` est lue, rendue `.ouverte` sans vignettes.
    func lire(complet: Bool = true) -> LectureMC {
        verrou.withLock {
            if application == nil {
                application = ArbreMissionControlAX.application(.windowManager)
            }
            guard let app = application else { return .fermee }
            guard let enfants = ArbreMissionControlAX.enfantsLus(app) else {
                // WindowManager relancé (nouveau processus) ou occupé : cherché de nouveau la prochaine fois.
                application = nil
                return .muette
            }
            // Seul l'identifiant de chaque enfant est lu d'abord (une requête légère par fenêtre de WindowManager,
            // Mission Control fermé) ; les `mc.display` sont ensuite décrits en entier. Un enfant qui ne répond pas à
            // temps rend la lecture muette : un `mc.display` écarté ferait croire Mission Control fermé.
            var ecrans: [AXUIElement] = []
            for enfant in enfants {
                switch Self.identifiant(enfant) {
                case .lu("mc.display"?): ecrans.append(enfant)
                case .lu: continue
                case .muet: return .muette
                }
            }
            guard complet || ecrans.isEmpty else { return .ouverte([], bureauxAffiches: []) }
            return IconesMissionControl.parcourir(ecrans, bureaux: bureaux, decrire: Self.decrire)
        }
    }

    private enum IdentifiantLu {
        /// Lu, ou absent (élément sans identifiant, ou parti entre-temps).
        case lu(String?)
        /// macOS n'a pas répondu à temps.
        case muet
    }

    private static func identifiant(_ element: AXUIElement) -> IdentifiantLu {
        AXUIElementSetMessagingTimeout(element, ArbreMissionControlAX.delai)
        var valeur: CFTypeRef?
        switch AXUIElementCopyAttributeValue(element, kAXIdentifierAttribute as CFString, &valeur) {
        case .success: return .lu(valeur as? String)
        // Délai dépassé (WindowManager occupé) : on ne sait pas. Une autre erreur, propre à l'élément, ne doit pas
        // rendre toutes les lectures muettes tant qu'il existe : il est écarté.
        case .cannotComplete: return .muet
        default: return .lu(nil)
        }
    }

    /// Identifiant, rôle, cadre (coordonnées du haut) et enfants d'un élément, en une seule requête ; `nil` si
    /// macOS n'a pas répondu (délai dépassé, élément détruit).
    private static func decrire(_ element: AXUIElement) -> ElementLuMC<AXUIElement>? {
        AXUIElementSetMessagingTimeout(element, ArbreMissionControlAX.delai)
        var valeurs: CFArray?
        let noms = [
            kAXIdentifierAttribute, kAXRoleAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXChildrenAttribute,
        ] as CFArray
        guard AXUIElementCopyMultipleAttributeValues(element, noms, [], &valeurs) == .success,
              let lues = valeurs as? [CFTypeRef], lues.count == 5
        else {
            return nil
        }
        var point = CGPoint.zero
        var taille = CGSize.zero
        // Un attribut absent est rendu comme une valeur d'erreur : types vérifiés avant de lire.
        let cadre: CGRect? = if CFGetTypeID(lues[2]) == AXValueGetTypeID(), CFGetTypeID(lues[3]) == AXValueGetTypeID(),
                                AXValueGetValue(unsafeDowncast(lues[2], to: AXValue.self), .cgPoint, &point),
                                AXValueGetValue(unsafeDowncast(lues[3], to: AXValue.self), .cgSize, &taille)
        {
            CGRect(origin: point, size: taille)
        } else {
            nil
        }
        return ElementLuMC(
            identifiant: lues[0] as? String,
            role: lues[1] as? String,
            cadre: cadre,
            enfants: lues[4] as? [AXUIElement] ?? []
        )
    }
}
