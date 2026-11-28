import CoreGraphics
import Foundation

/// Ce qu'un appui sur une barre a pris : une pastille (un bureau) ou un logo (une fenêtre).
enum PriseGeste: Equatable {
    case pastille(ecran: String, index: Int, bureau: UInt64)
    case logo(ecran: String, index: Int, bureau: UInt64, fenetre: Fenetre)

    var ecran: String {
        switch self {
        case let .logo(ecran, _, _, _), let .pastille(ecran, _, _): ecran
        }
    }

    /// Rang de la pastille prise (ou de celle du logo).
    var index: Int {
        switch self {
        case let .logo(_, index, _, _), let .pastille(_, index, _): index
        }
    }

    var bureau: UInt64 {
        switch self {
        case let .logo(_, _, bureau, _), let .pastille(_, _, bureau): bureau
        }
    }

    var fenetre: Fenetre? {
        if case let .logo(_, _, _, fenetre) = self {
            return fenetre
        }
        return nil
    }
}

/// Décide si un appui sur un logo reste un clic ou devient un glisser-déposer : le geste ne démarre
/// qu'après un déplacement de `seuil` points. Un appui relâché avant reste un clic, au point de l'appui.
/// Une pastille ne se glisse jamais : relâchée sur elle-même, c'est un clic, ailleurs rien ; emmenée de
/// côté au-delà de `seuilBarre`, c'est toute la barre qui la suit (`BarresController+Deplacement`). Échap
/// annule (aucun clic au relâchement). Logique pure.
struct DecideurGeste: Equatable {
    /// Distance (pt) à partir de laquelle un appui devient un glissement.
    static let seuil: CGFloat = 4
    /// Déplacement de côté (pt) à partir duquel une pastille tenue emmène toute la barre : au-delà d'un clic
    /// tremblé (moins de 10 pt, qui reste un clic sur elle-même), plus loin encore dans les `dureeRapide`
    /// premières secondes (un clic vif ne déplace pas la barre).
    static let seuilBarre: CGFloat = 10
    static let seuilBarreRapide: CGFloat = 16
    static let dureeRapide: TimeInterval = 0.3

    enum Etat: Equatable {
        case repos
        /// Appui en attente : clic ou début d'un glissement.
        case appui(PriseGeste, CGPoint)
        /// Pastille tenue qui a bougé de plus de `seuil` : une pastille ne se glisse pas ; relâchée sur
        /// elle-même, c'est encore un clic.
        case pastilleBougee(PriseGeste, CGPoint)
        /// Glissement en cours, depuis le point de l'appui.
        case glisse(PriseGeste, depart: CGPoint)
        /// Pastille tenue emmenée de côté : la barre entière suit la souris, depuis le point de l'appui.
        case barre(PriseGeste, depart: CGPoint)
        /// Annulé (Échap) : le relâchement ne fait rien.
        case annule
    }

    enum Decision: Equatable {
        case rien
        /// Le seuil est franchi : le geste commence (le fantôme suit la souris).
        case commencer(PriseGeste, depart: CGPoint)
        /// Le geste continue : la souris est en `point`.
        case suivre(CGPoint)
        /// Une pastille tenue part de côté : la barre commence à suivre la souris.
        case deplacerBarre(PriseGeste, depart: CGPoint)
        /// La barre suit la souris, en `point`.
        case suivreBarre(CGPoint)
    }

    enum Fin: Equatable {
        case rien
        /// Relâché avant le seuil : un clic au point de l'appui.
        case clic(CGPoint)
        /// Pastille relâchée en `point` après avoir bougé : un clic au point de l'appui seulement si
        /// `point` est sur elle (le contrôleur en juge).
        case clicSiSurPlace(PriseGeste, depart: CGPoint, point: CGPoint)
        /// Relâché après le seuil : dépôt en `point`.
        case deposer(PriseGeste, CGPoint)
        /// Barre emmenée relâchée en `point` : elle reste où on l'a lâchée.
        case poserBarre(PriseGeste, depart: CGPoint, point: CGPoint)
    }

    private(set) var etat = Etat.repos
    /// La pastille de l'appui peut emmener la barre (le contrôleur en juge à l'appui).
    private(set) var barreMobile = false

    /// Un glissement est en cours (seuil franchi, pas encore relâché ni annulé).
    var enGlissement: Bool {
        if case .glisse = etat {
            return true
        }
        return false
    }

    /// Une pastille tenue a bougé au-delà du seuil (elle reste en place).
    var pastilleBougee: Bool {
        if case .pastilleBougee = etat {
            return true
        }
        return false
    }

    /// La barre suit la souris (pastille tenue emmenée de côté, pas encore relâchée ni annulée).
    var deplaceBarre: Bool {
        if case .barre = etat {
            return true
        }
        return false
    }

    /// Un appui ou un glissement attend son relâchement.
    var attendRelachement: Bool {
        etat != .repos
    }

    var prise: PriseGeste? {
        switch etat {
        case let .appui(prise, _), let .barre(prise, _), let .glisse(prise, _), let .pastilleBougee(prise, _): prise
        case .annule, .repos: nil
        }
    }

    /// Appui sur `prise` en `point` (coordonnées du haut). Un appui précédent sans relâchement vu est oublié.
    /// `barreMobile` : une pastille emmenée de côté emmène la barre.
    mutating func appuyer(_ prise: PriseGeste, en point: CGPoint, barreMobile: Bool = false) {
        etat = .appui(prise, point)
        self.barreMobile = barreMobile && prise.fenetre == nil
    }

    /// Souris en `point` ; `rapide` : encore dans les `dureeRapide` premières secondes de l'appui.
    mutating func bouger(en point: CGPoint, rapide: Bool = false) -> Decision {
        switch etat {
        case let .appui(prise, depart):
            if emmene(point, depart: depart, rapide: rapide) {
                etat = .barre(prise, depart: depart)
                return .deplacerBarre(prise, depart: depart)
            }
            guard hypot(point.x - depart.x, point.y - depart.y) >= Self.seuil else { return .rien }
            guard prise.fenetre != nil else {
                // Une pastille ne se glisse pas (on ne peut pas déplacer un bureau) : elle reste en place.
                etat = .pastilleBougee(prise, depart)
                return .rien
            }
            etat = .glisse(prise, depart: depart)
            return .commencer(prise, depart: depart)
        case let .pastilleBougee(prise, depart):
            guard emmene(point, depart: depart, rapide: rapide) else { return .rien }
            etat = .barre(prise, depart: depart)
            return .deplacerBarre(prise, depart: depart)
        case .glisse:
            return .suivre(point)
        case .barre:
            return .suivreBarre(point)
        case .annule, .repos:
            return .rien
        }
    }

    /// La pastille tenue est emmenée assez loin de côté pour emmener la barre.
    private func emmene(_ point: CGPoint, depart: CGPoint, rapide: Bool) -> Bool {
        barreMobile && abs(point.x - depart.x) >= (rapide ? Self.seuilBarreRapide : Self.seuilBarre)
    }

    mutating func relacher(en point: CGPoint) -> Fin {
        defer { etat = .repos }
        switch etat {
        case let .appui(_, depart): return .clic(depart)
        case let .pastilleBougee(prise, depart): return .clicSiSurPlace(prise, depart: depart, point: point)
        case let .glisse(prise, _): return .deposer(prise, point)
        case let .barre(prise, depart): return .poserBarre(prise, depart: depart, point: point)
        case .annule, .repos: return .rien
        }
    }

    /// Échap : vrai si un glissement était en cours (il faut défaire ce qu'il montrait).
    @discardableResult
    mutating func annuler() -> Bool {
        let glissait = enGlissement
        if etat != .repos {
            etat = .annule
        }
        return glissait
    }

    /// Oublie tout (barres masquées, bouton relâché sans relâchement vu).
    mutating func oublier() {
        etat = .repos
    }
}
