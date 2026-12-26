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
    private var references: [String: EventHotKeyRef] = [:]
    private var enregistres: [String: Reglages.Raccourci] = [:]
    private var gestionnaire: EventHandlerRef?
    private var rappel: (@MainActor (String) -> Void)?
    /// « TDok » : signature des raccourcis de Top Dock.
    private static let signature: OSType = 0x5444_6F6B

    func enregistrer(_ raccourcis: [String: Reglages.Raccourci], action: @escaping @MainActor (String) -> Void) {
        rappel = action
        guard raccourcis != enregistres else { return }
        // Seulement ce qui change : le raccourci tapé, qui met en pause ou reprend, reste en place.
        for (nom, reference) in references where raccourcis[nom] != enregistres[nom] {
            UnregisterEventHotKey(reference)
            references[nom] = nil
        }
        refuses = []
        enregistres = raccourcis
        guard !raccourcis.isEmpty else { return }
        installerGestionnaire()
        for (nom, raccourci) in raccourcis.sorted(by: { $0.key < $1.key }) where references[nom] == nil {
            guard let numero = Self.numero(nom) else { continue }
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
                references[nom] = reference
            } else {
                refuses.insert(nom)
            }
        }
    }

    /// Numéro d'une action, le même quels que soient les autres raccourcis : un appui encore en file quand ils
    /// changent ne vaut jamais une autre action.
    nonisolated static func numero(_ nom: String) -> UInt32? {
        Reglages.ActionRaccourci.allCases.firstIndex { $0.rawValue == nom }.map { UInt32($0 + 1) }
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
        guard let nom = references.keys.first(where: { Self.numero($0) == numero }) else { return }
        rappel?(nom)
    }
}
