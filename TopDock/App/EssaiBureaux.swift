import AppKit
import ApplicationServices

/// `TopDock --essai-bureaux` : essai de la création et de la fermeture d'un
/// bureau par Mission Control, sur l'écran de la souris. Crée un bureau à la fin, vérifie qu'il est là,
/// le ferme, vérifie qu'il est parti, et affiche les durées (temps pendant lequel Mission Control est
/// visible). L'état de départ est remis même sur ^C : un bureau créé par l'essai est toujours refermé
/// (un second ^C quitte sans attendre). `--arbre` : ouvre Mission Control une fois, affiche son arbre
/// d'accessibilité sous WindowManager et dans le groupe `mc` du Dock (identifiants, rôles, actions) et
/// ce qui est lu avant l'ouverture et après la fermeture, referme et quitte, sans rien créer.
@MainActor
enum EssaiBureaux {
    static var demande: Bool {
        CommandLine.arguments.contains("--essai-bureaux")
    }

    /// Interruptions reçues (^C) : dès la première, plus d'attente pour voir, on remet l'état de départ.
    private final class Interruptions {
        var nombre = 0
    }

    static func executer() {
        if CommandLine.arguments.contains("--arbre") {
            Task { @MainActor in
                await afficherArbre()
                NSApp.terminate(nil)
            }
            return
        }
        let interruptions = Interruptions()
        let sources = [SIGINT, SIGTERM].map { numero in
            signal(numero, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: numero, queue: .main)
            source.setEventHandler {
                MainActor.assumeIsolated {
                    interruptions.nombre += 1
                    guard interruptions.nombre == 1 else { exit(130) }
                    print("Interruption : l'essai remet l'état de départ (encore ^C pour quitter sans attendre).")
                }
            }
            source.resume()
            return source
        }
        Task { @MainActor in
            let reussi = await derouler { interruptions.nombre > 0 }
            withExtendedLifetime(sources) {}
            print(reussi ? "Essai réussi." : "Essai ÉCHOUÉ.")
            exit(reussi ? 0 : 1)
        }
    }

    private static func derouler(interrompu: () -> Bool) async -> Bool {
        let espaces = EspacesSkyLight()
        // Vrai essai à chaque fois : le constat gardé par l'app n'est ni lu ni écrit.
        let gestion = GestionMissionControl(memoire: .aucune)
        gestion.pilote.journal = { print("  \($0)") }
        guard AXIsProcessTrusted() else {
            print("✗ Le terminal doit avoir l'Accessibilité (Réglages Système › Confidentialité et sécurité).")
            return false
        }
        let souris = NSEvent.mouseLocation
        let ecranSouris = NSScreen.screens.first { NSMouseInRect(souris, $0.frame, false) } ?? NSScreen.main
        let lus = espaces.lire()
        guard let depart = (ecranSouris?.identifiantEspaces).flatMap({ lus.pour($0) }) ?? lus.first else {
            print("✗ Bureaux illisibles.")
            return false
        }
        let ecran = depart.identifiant
        let avant = Set(depart.tous.map(\.id))
        print("Écran \(ecran) : \(depart.numerotes.count) bureaux, affiché \(depart.actif).")

        guard !interrompu() else { return false }
        // 1. Création.
        let debut = ContinuousClock.now
        do {
            try await gestion.creer(ecran: ecran)
        } catch {
            print("✗ Création : \(error.detail)")
            return false
        }
        guard let cree = await attendre(espaces, { bureaux in
            bureaux.flatMap { Set($0.tous.map(\.id)).subtracting(avant).first }
        }, ecran: ecran) else {
            print("✗ Aucun nouveau bureau vu en 2 s.")
            return false
        }
        print("✓ Bureau \(cree) créé, vu \(ContinuousClock.now - debut) après la demande.")
        let actif = espaces.lire().pour(ecran)?.actif
        print(actif == depart
            .actif ? "✓ Le bureau affiché n'a pas changé." : "✗ Bureau affiché changé : \(actif ?? 0).")
        if !interrompu() {
            try? await Task.sleep(for: .seconds(1))
        }

        // 2. Fermeture (toujours, même après ^C).
        return await fermer(cree, ecran: ecran, gestion: gestion, espaces: espaces)
    }

    private static func fermer(
        _ bureau: UInt64,
        ecran: String,
        gestion: GestionMissionControl,
        espaces: EspacesSkyLight
    ) async -> Bool {
        let debut = ContinuousClock.now
        guard let bureaux = espaces.lire().pour(ecran), let rang = bureaux.index(de: bureau) else {
            print("✗ Le bureau créé a disparu avant d'être fermé.")
            return false
        }
        do {
            try await gestion.fermer(rang: rang, nombre: bureaux.tous.count, ecran: ecran)
        } catch {
            let numero = (bureaux.numerotes.firstIndex { $0.id == bureau } ?? rang) + 1
            print("✗ Fermeture : \(error.detail). Fermez le bureau \(numero) à la main dans Mission Control.")
            return false
        }
        let parti = await attendre(espaces, { lus in lus?.index(de: bureau) == nil ? true : nil }, ecran: ecran)
        guard parti == true else {
            print("✗ Le bureau \(bureau) est encore là après 2 s : fermez-le à la main dans Mission Control.")
            return false
        }
        print("✓ Bureau \(bureau) fermé, vu \(ContinuousClock.now - debut) après la demande.")
        return true
    }

    /// Lit les bureaux de l'écran toutes les 20 ms (2 s au plus) jusqu'à une valeur non nulle.
    private static func attendre<T>(
        _ espaces: EspacesSkyLight,
        _ lire: (BureauxEcran?) -> T?,
        ecran: String
    ) async -> T? {
        let debut = ContinuousClock.now
        while ContinuousClock.now - debut < .seconds(2) {
            if let valeur = lire(espaces.lire().pour(ecran)) {
                return valeur
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return nil
    }

    // MARK: - Arbre

    private static func afficherArbre() async {
        guard AXIsProcessTrusted() else {
            print("Le terminal doit avoir l'Accessibilité.")
            return
        }
        // Même ouverture et même fermeture que le pilotage : Mission Control n'est jamais laissé ouvert.
        let arbre = ArbreMissionControlAX()
        var pilote = PiloteMissionControl(arbre: arbre)
        pilote.journal = { print("  \($0)") }
        let dejaOuvert = pilote.estOuvert
        // Fermé, aucun processus ne doit montrer d'écran (sinon « ouvert » se tromperait).
        print("Avant l'ouverture : \(etat(arbre))")
        if !dejaOuvert {
            arbre.basculer()
        }
        // Les éléments n'existent qu'une fois Mission Control affiché.
        await PiloteMissionControl.dormir(.milliseconds(900))
        if let windowManager = ArbreMissionControlAX.application(.windowManager) {
            print("WindowManager :")
            decrire(windowManager, profondeur: 0)
        } else {
            print("WindowManager ne tourne pas.")
        }
        let groupe = ArbreMissionControlAX.application(.dock).flatMap { dock in
            ArbreMissionControlAX.enfants(dock).first { ArbreMissionControlAX.identifiant($0) == "mc" }
        }
        if let groupe {
            print("Groupe « mc » du Dock :")
            decrire(groupe, profondeur: 0)
        } else {
            print("Pas de groupe « mc » dans le Dock.")
        }
        print("Ouvert : \(etat(arbre)), arbre lu dans \(arbre.source?.nom ?? "aucun processus")")
        if !dejaOuvert {
            await pilote.refermer()
            print("Après la fermeture : \(etat(arbre))")
        }
    }

    /// Écrans lus dans l'arbre (attendu : aucun quand Mission Control est fermé) et règle des couches.
    private static func etat(_ arbre: ArbreMissionControlAX) -> String {
        let ecrans = arbre.ecrans().map { "\($0)" } ?? "aucun"
        return "écrans lus \(ecrans), affiché selon CGWindowList \(arbre.ouvert)"
    }

    private static func decrire(_ element: AXUIElement, profondeur: Int) {
        let role: String = ElementsAX.attribut(element, kAXRoleAttribute) ?? "?"
        let identifiant = ArbreMissionControlAX.identifiant(element) ?? ""
        let description: String = ElementsAX.attribut(element, kAXDescriptionAttribute) ?? ""
        let titre: String = ElementsAX.attribut(element, kAXTitleAttribute) ?? ""
        let ecran: NSNumber? = ElementsAX.attribut(element, "AXDisplayID")
        var noms: CFArray?
        AXUIElementCopyAttributeNames(element, &noms)
        let attributs = (noms as? [String] ?? []).joined(separator: ",")
        let texte = "\(role) id=\(identifiant) titre=\(titre) desc=\(description) ecran=\(ecran?.stringValue ?? "-")"
        print(String(repeating: "  ", count: profondeur) + texte
            + " actions=\(ArbreMissionControlAX.actions(element)) attributs=\(attributs)")
        guard profondeur < 6 else { return }
        let enfants: [AXUIElement] = ElementsAX.attribut(element, kAXChildrenAttribute) ?? []
        for enfant in enfants.prefix(20) {
            decrire(enfant, profondeur: profondeur + 1)
        }
    }
}
