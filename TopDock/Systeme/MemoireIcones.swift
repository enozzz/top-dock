import Foundation

/// Dernière largeur des icônes de droite trouvée par une mesure complète, par écran, gardée dans les
/// réglages de l'app : au lancement, tant qu'aucune mesure n'est allée au bout, elle s'ajoute à la place
/// prudente (`MiseEnPage.place`). Sur l'écran de 1920 pt, la place prudente (768 pt) laissait la barre
/// passer 2 s sur des icônes de 1006 pt (constaté).
struct MemoireIcones {
    static let cle = "largeursIcones"
    /// Clé d'avant : elle gardait aussi des largeurs supposées (icônes sur tout l'écran, bord inconnu), qui
    /// bloquaient le dégagement des icônes en mode fondu au lancement suivant. Plus lue, effacée à la première
    /// écriture.
    static let ancienneCle = "dernieresIcones"
    var lire: () -> [String: CGFloat]
    var ecrire: ([String: CGFloat]) -> Void

    static var reglages: MemoireIcones {
        MemoireIcones(
            lire: {
                let brut = UserDefaults.standard.dictionary(forKey: cle) as? [String: Double] ?? [:]
                return brut.mapValues { CGFloat($0) }
            },
            ecrire: {
                UserDefaults.standard.set($0.mapValues { Double($0) }, forKey: cle)
                UserDefaults.standard.removeObject(forKey: ancienneCle)
            }
        )
    }

    /// Ne garde rien (tests).
    static var aucune: MemoireIcones {
        MemoireIcones(lire: { [:] }, ecrire: { _ in })
    }
}
