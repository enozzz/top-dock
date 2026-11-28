import Foundation
import os

/// Journal d'activité permanent : ce que Top Dock a vu et fait pendant les 30 dernières secondes, pour un
/// rapport de problème (`RapportActivite`). Gardé en mémoire seulement : rien n'est écrit sur le disque
/// tant qu'on ne demande pas de rapport.
///
/// Tampon circulaire de taille fixe : noter une étape coûte une prise de verrou et une écriture, sans
/// minuterie ni mémoire qui grandisse (au plus `capacite` entrées de `longueurMax` caractères). Les entrées
/// plus vieilles que `duree` sont écartées à la lecture, pas par une tâche de fond. La même étape reçue
/// plusieurs fois de suite (fenêtres relues, mesures) est comptée sur la précédente (« ×n »). Utilisable
/// depuis n'importe quel fil.
///
/// Ce qu'on y note reste factuel et sans contenu personnel : identifiants des écrans, bureaux et fenêtres,
/// identifiants des apps (`com.apple.Safari`), jamais un titre de fenêtre ni un texte saisi.
final class JournalActivite: Sendable {
    enum Categorie: String, CaseIterable, Sendable {
        case app, reglages, ecrans, bureaux, fenetres, mesures, apps
        case survol, clic, menu, geste, glissement, operation, message, raccourci, rapport
    }

    struct Entree: Equatable, Sendable {
        let debut: Date
        /// Dernière répétition (égale à `debut` sans répétition).
        var fin: Date
        let categorie: Categorie
        let texte: String
        /// Nombre de fois où l'étape a été notée de suite (1 sans répétition).
        var repetitions = 1
    }

    /// Ce que garde le journal : les 30 dernières secondes.
    static let dureeParDefaut: TimeInterval = 30
    /// Plafond du tampon : de quoi tenir 30 s d'activité chargée (une entrée tous les 30 ms).
    static let capaciteParDefaut = 1000
    /// Au-delà, le texte d'une entrée est coupé (« … »).
    static let longueurMax = 300
    /// Une étape identique à la précédente, notée moins de 2 s après elle, s'y ajoute (« ×n »).
    static let ecartRepetition: TimeInterval = 2

    private struct Tampon {
        var cases: [Entree?]
        /// Case de la prochaine entrée (la plus ancienne, une fois le tampon plein).
        var prochaine = 0
        /// Case de la dernière entrée notée.
        var derniere: Int?
    }

    let duree: TimeInterval
    private let horloge: @Sendable () -> Date
    private let tampon: OSAllocatedUnfairLock<Tampon>

    init(
        duree: TimeInterval = JournalActivite.dureeParDefaut,
        capacite: Int = JournalActivite.capaciteParDefaut,
        horloge: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.duree = duree
        self.horloge = horloge
        tampon = OSAllocatedUnfairLock(initialState: Tampon(cases: Array(repeating: nil, count: max(1, capacite))))
    }

    /// Note une étape. Le texte est coupé à `longueurMax` caractères.
    func noter(_ categorie: Categorie, _ texte: String) {
        let coupe = texte.prefix(Self.longueurMax)
        let texte = coupe.endIndex == texte.endIndex ? texte : String(coupe) + "…"
        let maintenant = horloge()
        tampon.withLock { tampon in
            if let derniere = tampon.derniere, var entree = tampon.cases[derniere], entree.categorie == categorie,
               entree.texte == texte, maintenant.timeIntervalSince(entree.fin) < Self.ecartRepetition
            {
                entree.fin = maintenant
                entree.repetitions += 1
                tampon.cases[derniere] = entree
                return
            }
            tampon.cases[tampon.prochaine] = Entree(
                debut: maintenant,
                fin: maintenant,
                categorie: categorie,
                texte: texte
            )
            tampon.derniere = tampon.prochaine
            tampon.prochaine = (tampon.prochaine + 1) % tampon.cases.count
        }
    }

    /// Entrées des `duree` dernières secondes (dernière répétition comprise), des plus anciennes aux plus
    /// récentes.
    func entrees() -> [Entree] {
        let limite = horloge().addingTimeInterval(-duree)
        let toutes = tampon.withLock { tampon in
            let nombre = tampon.cases.count
            return (0 ..< nombre).compactMap { tampon.cases[(tampon.prochaine + $0) % nombre] }
        }
        return toutes.filter { $0.fin >= limite }
    }

    /// Instant présent selon l'horloge du journal (celle des tests).
    var maintenant: Date {
        horloge()
    }
}
