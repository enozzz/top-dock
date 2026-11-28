import CoreGraphics
import Foundation

/// Derniers déplacements demandés à la rangée des aperçus côte à côte, avec leur cause : une rangée qui glisse
/// toute seule se lit dans `--diagnostic` (`Rangée des aperçus`) et dans le rapport. Les pas qui se suivent
/// d'une même cause (suivi du curseur, défilement) sont réunis en un seul. Tampon fixe, sans minuterie. Pur.
struct MouvementsRangee {
    enum Cause: Equatable {
        case ouverture
        /// La souris bouge sur la barre ; `curseur` : son abscisse à l'écran.
        case suivi(curseur: CGFloat)
        /// Mêmes bureaux côte à côte, la souris passe sur la pastille de ce bureau.
        case pastille(UInt64)
        case defilement
        case apercuCoupe
        case languette
        case elargissement

        /// Même genre de cause : ses pas se réunissent.
        func memeGenre(que autre: Cause) -> Bool {
            switch (self, autre) {
            case (.defilement, .defilement), (.suivi, .suivi): true
            default: false
            }
        }
    }

    struct Mouvement: Equatable {
        var cause: Cause
        /// Abscisse du curseur au premier pas d'un suivi réuni.
        var curseurDepart: CGFloat?
        var de: CGFloat
        var vers: CGFloat
        var pas: Int
        var fin: Date
    }

    static let capacite = 8
    /// Au-delà, deux pas de même genre ne sont plus réunis : ce sont deux gestes.
    static let ecartReunion: TimeInterval = 0.5

    private(set) var mouvements: [Mouvement] = []

    mutating func noter(_ cause: Cause, de depart: CGFloat, vers arrivee: CGFloat, quand: Date) {
        if enCours(cause, quand: quand), var dernier = mouvements.last {
            dernier.cause = cause
            dernier.vers = arrivee
            dernier.pas += 1
            dernier.fin = quand
            mouvements[mouvements.count - 1] = dernier
            return
        }
        let curseur: CGFloat? = if case let .suivi(x) = cause {
            x
        } else {
            nil
        }
        mouvements.append(Mouvement(
            cause: cause,
            curseurDepart: curseur,
            de: depart,
            vers: arrivee,
            pas: 1,
            fin: quand
        ))
        if mouvements.count > Self.capacite {
            mouvements.removeFirst(mouvements.count - Self.capacite)
        }
    }

    /// Un pas de cette cause, à `quand`, se réunirait au dernier : le même geste continue.
    func enCours(_ cause: Cause, quand: Date) -> Bool {
        mouvements.last.map {
            $0.cause.memeGenre(que: cause) && quand.timeIntervalSince($0.fin) <= Self.ecartReunion
        } ?? false
    }

    mutating func oublier() {
        mouvements.removeAll()
    }

    /// « suivi du curseur x -984 → -760 (12 pas) : -2100 → -2650, il y a 0.4 s », le plus récent d'abord.
    func textes(maintenant: Date) -> [String] {
        mouvements.reversed().map { mouvement in
            let ecoule = String(format: "%.1f", max(0, maintenant.timeIntervalSince(mouvement.fin)))
            let pas = mouvement.pas > 1 ? " (\(mouvement.pas) pas)" : ""
            return "\(Self.texte(mouvement))\(pas) : \(Int(mouvement.de)) → \(Int(mouvement.vers)), il y a \(ecoule) s"
        }
    }

    /// La cause du dernier mouvement, pour le journal.
    var derniere: String? {
        mouvements.last.map(Self.texte)
    }

    private static func texte(_ mouvement: Mouvement) -> String {
        switch mouvement.cause {
        case .ouverture: "ouverture"
        case let .suivi(curseur):
            "suivi du curseur x \(Int(mouvement.curseurDepart ?? curseur)) → \(Int(curseur))"
        case let .pastille(bureau): "pastille du bureau \(bureau)"
        case .defilement: "défilement"
        case .apercuCoupe: "aperçu coupé sous la souris"
        case .languette: "languette"
        case .elargissement: "aperçus entrés"
        }
    }
}
