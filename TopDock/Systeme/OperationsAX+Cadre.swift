import AppKit
import ApplicationServices

extension OperationsAX {
    /// Dans la file des actions : ramène la fenêtre dans la zone utile de `cible` (coordonnées du haut). Sa
    /// place vient du serveur de fenêtres, ses changements passent par son app (`FenetrePosable`). Quatre à
    /// sept requêtes, bornées chacune par `delai`.
    static func ramener(_ fenetre: Fenetre, vers cible: EcranCible) -> AjustementFenetre {
        let delai = OperationsAX.delai
        guard let element = ElementsAX.fenetre(fenetre.id, pid: fenetre.pid, delai: delai) else { return .inaccessible }
        AXUIElementSetMessagingTimeout(element, delai)
        return FenetrePosable(
            place: { place(fenetre.id) },
            crue: { ElementsAX.cadre(element) },
            poserPosition: { poser(element, position: $0) },
            poserTaille: { poser(element, taille: $0) }
        ).ramener(vers: cible)
    }

    /// Cadre d'une fenêtre d'après le serveur de fenêtres, `nil` s'il ne la connaît plus.
    static func place(_ id: CGWindowID) -> CGRect? {
        guard let cadre = FenetresCGWindowList().decrire([id]).first(where: { $0.id == id })?.cadre else { return nil }
        return cadre.isEmpty ? nil : cadre
    }

    private static func poser(_ element: AXUIElement, position: CGPoint) {
        var point = position
        guard let valeur = AXValueCreate(.cgPoint, &point) else { return }
        AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, valeur)
    }

    private static func poser(_ element: AXUIElement, taille: CGSize) {
        var dimensions = taille
        guard let valeur = AXValueCreate(.cgSize, &dimensions) else { return }
        AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, valeur)
    }
}

extension ActionsFenetres {
    func ramener(_: Fenetre, vers _: EcranCible) async -> AjustementFenetre {
        .inaccessible
    }
}

extension ActionsSysteme {
    func ramener(_ fenetre: Fenetre, vers cible: EcranCible) async -> AjustementFenetre {
        guard !Self.estDeTopDock(fenetre) else { return Self.ajusterFenetreDeTopDock(fenetre.id, vers: cible) }
        return await withCheckedContinuation { suite in
            file.ajouter { suite.resume(returning: OperationsAX.ramener(fenetre, vers: cible)) }
        }
    }

    /// Une fenêtre de Top Dock (Préférences) : par AppKit, sur le fil principal, jamais par l'accessibilité.
    @MainActor
    static func ajusterFenetreDeTopDock(_ id: CGWindowID, vers cible: EcranCible) -> AjustementFenetre {
        guard let fenetre = fenetreDeTopDock(id, parmi: NSApp.windows),
              let hauteur = NSScreen.screens.first?.frame.height
        else {
            return .inaccessible
        }
        // Coordonnées d'AppKit (origine en bas à gauche de l'écran principal) et du haut : symétriques.
        let retourne = { (cadre: CGRect) in
            CGRect(x: cadre.minX, y: hauteur - cadre.maxY, width: cadre.width, height: cadre.height)
        }
        return FenetrePosable(
            place: { OperationsAX.place(id) },
            crue: { retourne(fenetre.frame) },
            poserPosition: { position in
                fenetre.setFrame(retourne(CGRect(origin: position, size: fenetre.frame.size)), display: true)
            },
            poserTaille: { taille in
                fenetre.setFrame(retourne(CGRect(origin: retourne(fenetre.frame).origin, size: taille)), display: true)
            }
        ).ramener(vers: cible)
    }
}
