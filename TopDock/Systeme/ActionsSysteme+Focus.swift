import AppKit
import ApplicationServices

// MARK: - Focus lu, fenêtre réduite rouverte

extension ActionsSysteme {
    func lireFocus() async -> FenetreAvecFocus? {
        await withCheckedContinuation { suite in
            file.ajouter { suite.resume(returning: OperationsAX.fenetreAvecFocus()) }
        }
    }

    func rouvrirSurPlace(_ fenetre: Fenetre) {
        guard !Self.estDeTopDock(fenetre) else {
            let id = fenetre.id
            Self.surLeFilPrincipal {
                Self.fenetreDeTopDock(id, parmi: NSApp.windows)?.deminiaturize(nil)
            }
            return
        }
        file.ajouter {
            guard let element = ElementsAX.fenetre(fenetre.id, pid: fenetre.pid, delai: OperationsAX.delai)
            else { return }
            AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
    }
}
