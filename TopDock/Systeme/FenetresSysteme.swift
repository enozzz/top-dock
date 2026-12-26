import AppKit

/// Descriptions des fenêtres par le serveur de fenêtres (CGWindowList) et apps qui les possèdent.
protocol FenetresSysteme: Sendable {
    /// Descriptions des fenêtres données, même sur des bureaux non affichés.
    func decrire(_ ids: [CGWindowID]) -> [DescriptionFenetre]
    /// Fenêtres des bureaux affichés, de la plus en avant à la plus en arrière.
    func affichees() -> [DescriptionFenetre]
    /// Titres des fenêtres (vides sans l'autorisation Enregistrement de l'écran).
    func titres(_ ids: [CGWindowID]) -> [CGWindowID: String]
    /// Identifiant de bundle de l'app d'un processus.
    func bundle(de pid: pid_t) -> String?
    /// Processus de l'app au premier plan.
    var pidAppDevant: pid_t? { get }
    /// Cadre (coordonnées du haut) et titre de chaque fenêtre, en une seule lecture (aperçus).
    func descriptionsEtTitres(_ ids: [CGWindowID]) -> [CGWindowID: (cadre: CGRect, titre: String?)]
    /// Toutes les fenêtres d'un processus, sur tous les bureaux, réduites comprises (duplication d'un groupe).
    func toutes(de pid: pid_t) -> [DescriptionFenetre]
    /// Fenêtres affichées et Mission Control (ou App Exposé) affiché, en une seule lecture de
    /// CGWindowList (mesure de la place libre).
    func lireAffichage() -> AffichageFenetres
    /// Mission Control ou App Exposé affiché, sans décrire les fenêtres (arrivée de la souris sur une barre).
    func missionControlAffiche() -> Bool
    /// Fenêtres d'app hors de l'écran (couche 0), sur tous les bureaux : les réduites en sont.
    func horsEcran() -> [DescriptionFenetre]
    /// La fenêtre est-elle réduite dans le Dock (accessibilité) ?
    func reduction(de fenetre: CGWindowID, pid: pid_t) -> ReductionFenetre
    /// Ce qu'est l'app d'un processus (`ClasseurFenetres`).
    func nature(de pid: pid_t) -> NatureApp
    /// L'autorisation Accessibilité est accordée (lu une fois par lecture de l'index).
    var accessibiliteAccordee: Bool { get }
    /// Sous-rôle (et titre si `titres`) des fenêtres `voulues` de l'app que l'accessibilité voit (celles
    /// des bureaux affichés) ; `nil` si l'app ne répond pas (délai court), vide si elle répond sans elles.
    func lireAX(pid: pid_t, voulues: Set<CGWindowID>, titres: Bool) -> [CGWindowID: LectureAX]?
}

/// Réponse à « cette fenêtre est-elle réduite dans le Dock ? ».
enum ReductionFenetre: Sendable {
    case reduite
    /// L'app a répondu : la fenêtre n'est pas réduite, ou elle ne la connaît pas (gardée hors de l'écran).
    case pasReduite
    /// Pas de réponse possible pour l'instant : app masquée, ou Accessibilité pas accordée.
    case inconnue
    /// L'app n'a pas répondu dans le délai court.
    case muette

    /// Réponse d'après l'échec d'une demande à l'app ; `nil` si elle a réussi.
    init?(echec erreur: AXError) {
        switch erreur {
        case .success: return nil
        case .cannotComplete: self = .muette
        case .apiDisabled: self = .inconnue
        default: self = .pasReduite
        }
    }
}

/// Une lecture des fenêtres affichées pour la mesure de la place libre.
struct AffichageFenetres: Equatable, Sendable {
    /// Fenêtres des bureaux affichés, de la plus en avant à la plus en arrière (sans le bureau du Finder).
    var fenetres: [DescriptionFenetre]
    /// Mission Control ou App Exposé affiché (`PortCGEventTap.vueDEnsembleAffichee`).
    var missionControl: Bool
}

extension FenetresSysteme {
    func missionControlAffiche() -> Bool {
        lireAffichage().missionControl
    }

    func horsEcran() -> [DescriptionFenetre] {
        []
    }

    func reduction(de _: CGWindowID, pid _: pid_t) -> ReductionFenetre {
        .pasReduite
    }

    func nature(de _: pid_t) -> NatureApp {
        .reguliere
    }

    var accessibiliteAccordee: Bool {
        false
    }

    func lireAX(pid _: pid_t, voulues _: Set<CGWindowID>, titres _: Bool) -> [CGWindowID: LectureAX]? {
        nil
    }

    func descriptionsEtTitres(_ ids: [CGWindowID]) -> [CGWindowID: (cadre: CGRect, titre: String?)] {
        let titres = titres(ids)
        return Dictionary(
            decrire(ids).map { ($0.id, (cadre: $0.cadre, titre: titres[$0.id])) },
            uniquingKeysWith: { premier, _ in premier }
        )
    }
}

struct FenetresCGWindowList: FenetresSysteme {
    func decrire(_ ids: [CGWindowID]) -> [DescriptionFenetre] {
        infos(ids).compactMap(Self.description)
    }

    func affichees() -> [DescriptionFenetre] {
        let infos = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        return (infos as? [[String: Any]] ?? []).compactMap(Self.description)
    }

    func titres(_ ids: [CGWindowID]) -> [CGWindowID: String] {
        var titres: [CGWindowID: String] = [:]
        for info in infos(ids) {
            guard let id = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  let titre = info[kCGWindowName as String] as? String
            else {
                continue
            }
            titres[id] = titre
        }
        return titres
    }

    func descriptionsEtTitres(_ ids: [CGWindowID]) -> [CGWindowID: (cadre: CGRect, titre: String?)] {
        var resultat: [CGWindowID: (cadre: CGRect, titre: String?)] = [:]
        for info in infos(ids) {
            guard let description = Self.description(info) else { continue }
            resultat[description.id] = (description.cadre, info[kCGWindowName as String] as? String)
        }
        return resultat
    }

    func bundle(de pid: pid_t) -> String? {
        NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
    }

    func toutes(de pid: pid_t) -> [DescriptionFenetre] {
        let infos = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        return infos.compactMap(Self.description).filter { $0.pid == pid }
    }

    /// Lue avec les seules options de `PortCGEventTap` (fenêtres affichées, bureau compris) : la règle
    /// de Mission Control y a été relevée. Les fenêtres du bureau (couches du fond et des icônes du
    /// bureau, ce qu'ôte `.excludeDesktopElements`) sont retirées de la liste rendue.
    func lireAffichage() -> AffichageFenetres {
        let infos = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        let fondDuBureau = Int(CGWindowLevelForKey(.desktopIconWindow))
        return AffichageFenetres(
            fenetres: infos.compactMap(Self.description).filter { $0.couche > fondDuBureau },
            missionControl: PortCGEventTap.vueDEnsembleAffichee(
                infos.compactMap(FenetreVisible.init),
                ecrans: PortCGEventTap.bornesEcrans()
            )
        )
    }

    /// La même règle que `lireAffichage`, sans décrire chaque fenêtre.
    func missionControlAffiche() -> Bool {
        let infos = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        return PortCGEventTap.vueDEnsembleAffichee(
            infos.compactMap(FenetreVisible.init),
            ecrans: PortCGEventTap.bornesEcrans()
        )
    }

    var pidAppDevant: pid_t? {
        NSWorkspace.shared.frontmostApplication?.processIdentifier
    }

    func horsEcran() -> [DescriptionFenetre] {
        let infos = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
        return (infos as? [[String: Any]] ?? []).compactMap { info in
            guard (info[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue != true else { return nil }
            return Self.description(info).flatMap { $0.couche == 0 ? $0 : nil }
        }
    }

    func reduction(de fenetre: CGWindowID, pid: pid_t) -> ReductionFenetre {
        guard NSRunningApplication(processIdentifier: pid)?.isHidden == false else { return .inconnue }
        let delai: Float = 0.2
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, delai)
        var valeur: CFTypeRef?
        let liste = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &valeur)
        if let echec = ReductionFenetre(echec: liste) {
            return echec
        }
        guard NumeroFenetreAX.disponible else { return .pasReduite }
        for element in valeur as? [AXUIElement] ?? [] {
            AXUIElementSetMessagingTimeout(element, delai)
            switch NumeroFenetreAX.demander(element) {
            case .success(fenetre):
                var reduite: CFTypeRef?
                let lecture = AXUIElementCopyAttributeValue(element, kAXMinimizedAttribute as CFString, &reduite)
                return ReductionFenetre(echec: lecture) ?? (reduite as? Bool == true ? .reduite : .pasReduite)
            case let .failure(erreur) where erreur.code == .cannotComplete:
                // L'app s'est figée en route : la fenêtre cherchée est peut-être la suivante.
                return .muette
            default:
                continue
            }
        }
        return .pasReduite
    }

    func nature(de pid: pid_t) -> NatureApp {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return .reguliere }
        if app.bundleIdentifier?.hasPrefix(ClasseurFenetres.prefixeCoupDOeil) == true {
            return .coupDOeil
        }
        return app.activationPolicy == .regular ? .reguliere : .barreDeMenus
    }

    var accessibiliteAccordee: Bool {
        AXIsProcessTrusted()
    }

    /// Une requête pour la liste des fenêtres, puis une par fenêtre voulue (sous-rôle et titre ensemble),
    /// chacune avec le délai court : une app qui cesse de répondre en cours de route rend `nil`.
    func lireAX(pid: pid_t, voulues: Set<CGWindowID>, titres: Bool) -> [CGWindowID: LectureAX]? {
        let delai: Float = 0.2
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, delai)
        var valeur: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &valeur) == .success,
              let elements = valeur as? [AXUIElement]
        else {
            return nil
        }
        let noms = (titres ? [kAXSubroleAttribute, kAXTitleAttribute] : [kAXSubroleAttribute]) as CFArray
        var lues: [CGWindowID: LectureAX] = [:]
        for element in elements {
            guard let numero = NumeroFenetreAX.lire(element), voulues.contains(numero), lues[numero] == nil else {
                continue
            }
            AXUIElementSetMessagingTimeout(element, delai)
            var valeurs: CFArray?
            switch AXUIElementCopyMultipleAttributeValues(element, noms, [], &valeurs) {
            case .success:
                let attributs = valeurs as? [CFTypeRef] ?? []
                lues[numero] = LectureAX(
                    sousRole: attributs.first as? String,
                    titre: titres ? attributs.dropFirst().first as? String : nil
                )
            case .cannotComplete:
                return nil
            default:
                continue
            }
        }
        return lues
    }

    private func infos(_ ids: [CGWindowID]) -> [[String: Any]] {
        guard !ids.isEmpty else { return [] }
        let pointeurs = ids.map { UnsafeRawPointer(bitPattern: UInt($0)) }
        let tableau = pointeurs.withUnsafeBufferPointer { tampon in
            CFArrayCreate(nil, UnsafeMutablePointer(mutating: tampon.baseAddress), ids.count, nil)
        }
        guard let tableau else { return [] }
        return CGWindowListCreateDescriptionFromArray(tableau) as? [[String: Any]] ?? []
    }

    /// Lit un dictionnaire de CGWindowList.
    static func description(_ info: [String: Any]) -> DescriptionFenetre? {
        guard let id = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
              let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value
        else {
            return nil
        }
        var cadre = CGRect.zero
        if let bornes = info[kCGWindowBounds as String] as? NSDictionary {
            cadre = CGRect(dictionaryRepresentation: bornes) ?? .zero
        }
        return DescriptionFenetre(
            id: id,
            pid: pid,
            couche: (info[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0,
            cadre: cadre,
            opacite: CGFloat((info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1)
        )
    }
}
