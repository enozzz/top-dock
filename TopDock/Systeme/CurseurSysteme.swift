import CoreFoundation
import SkyLightPrive

/// Curseur d'une app en arrière-plan. Top Dock ne passe jamais au premier plan (barre non activante) : sans la
/// propriété `SetsCursorInBackground`, macOS ignore `NSCursor.set()` et le bord de la barre ne montre jamais sa
/// double flèche. Constaté sur macOS 27 (`NSCursor.currentSystem` et compteur du curseur) : sans
/// elle, aucun changement ; avec elle, le curseur change aussitôt, une autre app étant devant.
enum CurseurSysteme {
    /// Autorise le changement de curseur en arrière-plan, pour toute la vie du processus. Faux si macOS le refuse :
    /// la poignée du bord reste visible, seul le curseur ne change pas.
    static func autoriserEnArrierePlan() -> Bool {
        guard SLSProprieteConnexionDisponible() else { return false }
        let connexion = SLSMainConnectionID()
        return SLSSetConnectionProperty(
            connexion,
            connexion,
            "SetsCursorInBackground" as CFString,
            kCFBooleanTrue
        ) == .success
    }
}
