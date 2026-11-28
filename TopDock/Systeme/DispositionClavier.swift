import Carbon.HIToolbox

/// Disposition du clavier en cours : ce qu'écrit une touche, pour montrer un raccourci tel qu'il est gravé (la même
/// touche donne A sur un clavier QWERTY, Q sur un clavier AZERTY).
enum DispositionClavier {
    /// Caractère de la touche `code` sans modificateur ; `nil` si la disposition ne le dit pas.
    static func caractere(_ code: UInt32) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let propriete = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData),
              let code = UInt16(exactly: code)
        else {
            return nil
        }
        // Copiées tant que la source les retient.
        let donnees = withExtendedLifetime(source) {
            Unmanaged<CFData>.fromOpaque(propriete).takeUnretainedValue() as Data
        }
        var etatMort: UInt32 = 0
        var caracteres = [UniChar](repeating: 0, count: 4)
        var longueur = 0
        let statut = donnees.withUnsafeBytes { octets -> OSStatus in
            guard let disposition = octets.bindMemory(to: UCKeyboardLayout.self).baseAddress else {
                return OSStatus(paramErr)
            }
            return UCKeyTranslate(
                disposition,
                code,
                UInt16(kUCKeyActionDisplay),
                0,
                UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysMask),
                &etatMort,
                caracteres.count,
                &longueur,
                &caracteres
            )
        }
        guard statut == noErr, longueur > 0 else { return nil }
        return String(utf16CodeUnits: caracteres, count: longueur)
    }
}
