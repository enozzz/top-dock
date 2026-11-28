import ApplicationServices
import CoreGraphics
import ISS

/// Ce qui s'est passé lors d'une demande de changement de bureau.
enum ResultatBascule: Equatable, Sendable {
    /// Les balayages sont partis.
    case envoye
    /// Déjà sur ce bureau : rien n'a été envoyé.
    case dejaLa
    /// Index hors bornes : rien n'a été envoyé.
    case horsBornes
    /// Lecture des bureaux ou envoi impossible.
    case echec
}

/// Envoi des changements de bureau à macOS.
@MainActor
protocol Commutateur {
    /// Prépare le changement instantané ; faux s'il est indisponible (sans Accessibilité,
    /// macOS filtre les événements envoyés).
    func preparer() -> Bool
    /// Va sans animation au bureau d'index donné (parmi tous ceux de l'écran), sur l'écran `ecran`,
    /// même si la souris est sur un autre écran.
    func allerA(index: Int, ecran: Ecran) -> ResultatBascule
    /// Oublie la position mémorisée (macOS a ignoré un balayage).
    func oublierPredictions()
    /// Le bureau a changé par ailleurs.
    func reinitialiserPredictions()
    /// Repli : les raccourcis « bureau à gauche / à droite » de l'utilisateur (Ctrl + flèche par
    /// défaut, rien s'ils sont désactivés), avec l'animation de macOS, sur l'écran sous la souris.
    func fleches(de depart: Int, vers arrivee: Int)
}

/// Changement instantané par ISS (balayage de trackpad imité), repli sur Ctrl + flèche.
struct CommutateurISS: Commutateur {
    /// Raccourcis de l'utilisateur pour le repli.
    var clavier: ClavierBureaux = ClavierSysteme()

    func preparer() -> Bool {
        iss_init_sans_tap() && CGPreflightPostEventAccess()
    }

    func allerA(index: Int, ecran: Ecran) -> ResultatBascule {
        guard let index = UInt32(exactly: index) else { return .horsBornes }
        // Un point dans la barre de menus de l'écran visé, en coordonnées du haut.
        let point = CGPoint(x: ecran.cadreHaut.midX, y: ecran.cadreHaut.minY + 5)
        return switch iss_switch_to_index_at_point(index, point) {
        case ISSResultatEnvoye: .envoye
        case ISSResultatDejaLa: .dejaLa
        case ISSResultatHorsBornes: .horsBornes
        default: .echec
        }
    }

    func oublierPredictions() {
        iss_oublier_predictions()
    }

    func reinitialiserPredictions() {
        iss_reset_predictions()
    }

    func fleches(de depart: Int, vers arrivee: Int) {
        guard depart != arrivee else { return }
        // Une relecture sur disque par changement de bureau, pas par touche envoyée.
        clavier.relire()
        let raccourcis = clavier.raccourcis()
        guard let raccourci = arrivee > depart ? raccourcis.droite : raccourcis.gauche else { return }
        for _ in 0 ..< abs(arrivee - depart) {
            clavier.envoyer(raccourci)
        }
    }
}
