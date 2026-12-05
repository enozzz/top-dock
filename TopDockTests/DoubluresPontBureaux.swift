import XCTest
@testable import TopDock

/// Pont des bureaux factice : chaque demande est notée ; `creation` et `fermeture` disent ce que fait macOS.
final class PontBureauxFactice: PontBureaux, @unchecked Sendable {
    private let verrou = NSLock()
    private var _creations: [String] = []
    private var _fermetures: [UInt64] = []
    private var _rangements: [DemandeRangement] = []
    let disponible: Bool
    var creationRendLeBureau = true
    /// Ce que fait macOS d'une création : le bureau rendu (`nil` : aucun).
    var creation: @Sendable (String) -> UInt64? = { _ in nil }
    /// Ce que fait macOS d'une fermeture : faux si la demande n'a pas pu être faite.
    var fermeture: @Sendable (UInt64) -> Bool = { _ in true }

    init(disponible: Bool = true) {
        self.disponible = disponible
    }

    var indisponibilite: String? {
        disponible ? nil : RaisonPont.classe.rawValue
    }

    var creations: [String] {
        verrou.withLock { _creations }
    }

    var fermetures: [UInt64] {
        verrou.withLock { _fermetures }
    }

    func creer(ecran: String) -> UInt64? {
        verrou.withLock { _creations.append(ecran) }
        return creation(ecran)
    }

    func fermer(_ bureau: UInt64) -> Bool {
        verrou.withLock { _fermetures.append(bureau) }
        return fermeture(bureau)
    }

    var rangementDisponible = true
    /// Ce que fait macOS d'un rangement : faux si la demande n'a pas pu être faite.
    var rangement: @Sendable (UInt64, String, Int) -> Bool = { _, _, _ in false }

    /// Une demande de rangement telle qu'elle part au pont : le bureau, l'écran de SkyLight (« Main » pour des
    /// bureaux partagés entre écrans) et le rang parmi tous ses bureaux.
    struct DemandeRangement: Equatable {
        let bureau: UInt64
        let ecran: String
        let rang: Int
    }

    /// Bureaux dont le rangement a été demandé.
    var rangements: [UInt64] {
        verrou.withLock { _rangements.map(\.bureau) }
    }

    var demandesRangement: [DemandeRangement] {
        verrou.withLock { _rangements }
    }

    func deplacer(_ bureau: UInt64, ecran: String, rang: Int) -> Bool {
        verrou.withLock { _rangements.append(DemandeRangement(bureau: bureau, ecran: ecran, rang: rang)) }
        return rangement(bureau, ecran, rang)
    }
}

extension EspacesFactices {
    /// Range un bureau d'un écran au rang `rang` de tous ses bureaux.
    func rangerBureau(_ id: UInt64, rang: Int, ecran: String) {
        ecrans = ecrans.map { bureaux in
            guard bureaux.identifiant == ecran, let bureau = bureaux.tous.first(where: { $0.id == id }) else {
                return bureaux
            }
            var tous = bureaux.tous.filter { $0.id != id }
            tous.insert(bureau, at: min(rang, tous.count))
            return BureauxEcran(identifiant: ecran, tous: tous, actif: bureaux.actif)
        }
    }
}

/// Compte les appels d'une attente (partagé entre fils).
final class CompteurAppels: @unchecked Sendable {
    private let verrou = NSLock()
    private var _nombre = 0

    var nombre: Int {
        verrou.withLock { _nombre }
    }

    /// Compte un appel ; rend le nombre d'appels, celui-ci compris.
    func compter() -> Int {
        verrou.withLock {
            _nombre += 1
            return _nombre
        }
    }
}

/// Banc commun des essais de `GestionParPont` : bureaux, pont et Mission Control factices, journal.
@MainActor
class BancGestionParPont: XCTestCase {
    let espaces = EspacesFactices()
    var pont = PontBureauxFactice()
    var secours = GestionBureauxFactice()
    var journal: [String] = []

    /// Écran A : bureaux 1 (affiché), 2, 3 ; écran B : 7 seul.
    func monter(pont: PontBureauxFactice = PontBureauxFactice()) -> GestionParPont {
        espaces.ecrans = [Fabrique.bureaux("A", [1, 2, 3], actif: 1), Fabrique.bureaux("B", [7], actif: 7)]
        self.pont = pont
        secours = GestionBureauxFactice()
        secours.espaces = espaces
        journal = []
        let gestion = GestionParPont(pont: pont, espaces: espaces, secours: secours)
        gestion.attendre = { _ in }
        gestion.journal = { [weak self] in self?.journal.append($0) }
        return gestion
    }

    /// Le pont crée vraiment (le bureau `id` arrive à la fin de l'écran) et le rend.
    func pontQuiCree(_ id: UInt64 = 50, rendu: Bool = true) -> PontBureauxFactice {
        let pont = PontBureauxFactice()
        pont.creation = { [espaces] ecran in
            espaces.ajouterBureau(id, ecran: ecran)
            return rendu ? id : nil
        }
        return pont
    }

    /// Le pont range vraiment (`rangement` faux : la demande est faite, macOS ne range rien).
    func pontQuiRange(rangement: Bool = true) -> PontBureauxFactice {
        let pont = PontBureauxFactice()
        pont.rangement = { [espaces] bureau, ecran, rang in
            if rangement {
                espaces.rangerBureau(bureau, rang: rang, ecran: ecran)
            }
            return true
        }
        return pont
    }

    /// Le pont ferme vraiment.
    func pontQuiFerme() -> PontBureauxFactice {
        let pont = PontBureauxFactice()
        pont.fermeture = { [espaces] bureau in
            espaces.retirerBureau(bureau, ecran: "A")
            return true
        }
        return pont
    }

    func creer(_ gestion: GestionParPont, ecran: String = "A") async -> ErreurBureaux? {
        do throws(ErreurBureaux) {
            try await gestion.creer(ecran: ecran)
            return nil
        } catch {
            return error
        }
    }

    func fermer(_ gestion: GestionParPont, rang: Int, nombre: Int = 3) async -> ErreurBureaux? {
        do throws(ErreurBureaux) {
            try await gestion.fermer(rang: rang, nombre: nombre, ecran: "A")
            return nil
        } catch {
            return error
        }
    }
}
