import Carbon.HIToolbox

/// Raccourcis clavier globaux (module Actions).
@MainActor
protocol RaccourcisGlobaux: AnyObject {
    /// Actions dont le raccourci a été refusé par macOS (déjà pris par une autre app).
    var refuses: Set<String> { get }
    /// Enregistre ces raccourcis, par action (`Reglages.ActionRaccourci.rawValue`), à la place des
    /// précédents ; `action` est appelée sur le fil principal quand l'un d'eux est tapé.
    func enregistrer(_ raccourcis: [String: Reglages.Raccourci], action: @escaping @MainActor (String) -> Void)
}

/// Par `RegisterEventHotKey` de Carbon : ni tap ni autorisation de plus, et macOS refuse un raccourci
/// déjà pris (il est alors signalé dans les Réglages). Rien n'est enregistré sans raccourci.
@MainActor
final class RaccourcisCarbon: RaccourcisGlobaux {
    private(set) var refuses: Set<String> = []
    private var references: [EventHotKeyRef] = []
    private var actions: [UInt32: String] = [:]
    private var enregistres: [String: Reglages.Raccourci] = [:]
    private var gestionnaire: EventHandlerRef?
    private var rappel: (@MainActor (String) -> Void)?
    /// « TDok » : signature des raccourcis de Top Dock.
    private static let signature: OSType = 0x5444_6F6B

    func enregistrer(_ raccourcis: [String: Reglages.Raccourci], action: @escaping @MainActor (String) -> Void) {
        rappel = action
        guard raccourcis != enregistres else { return }
        references.forEach { UnregisterEventHotKey($0) }
        references = []
        actions = [:]
        refuses = []
        enregistres = raccourcis
        guard !raccourcis.isEmpty else { return }
        installerGestionnaire()
        for (rang, (nom, raccourci)) in raccourcis.sorted(by: { $0.key < $1.key }).enumerated() {
            let numero = UInt32(rang + 1)
            var reference: EventHotKeyRef?
            let statut = RegisterEventHotKey(
                raccourci.code,
                raccourci.modificateurs,
                EventHotKeyID(signature: Self.signature, id: numero),
                GetApplicationEventTarget(),
                0,
                &reference
            )
            if statut == noErr, let reference {
                references.append(reference)
                actions[numero] = nom
            } else {
                refuses.insert(nom)
            }
        }
    }

    private func installerGestionnaire() {
        guard gestionnaire == nil else { return }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let moi = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, evenement, donnees in
            guard let evenement, let donnees else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            GetEventParameter(
                evenement,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &id
            )
            let raccourcis = Unmanaged<RaccourcisCarbon>.fromOpaque(donnees).takeUnretainedValue()
            // Gestionnaire de la cible de l'app : appelé sur le fil principal.
            MainActor.assumeIsolated { raccourcis.declencher(id.id) }
            return noErr
        }, 1, &type, moi, &gestionnaire)
    }

    private func declencher(_ numero: UInt32) {
        guard let nom = actions[numero] else { return }
        rappel?(nom)
    }
}
