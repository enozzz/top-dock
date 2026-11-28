import CoreGraphics
import Foundation

/// Ce qui a changé dans les groupes. `dissous` : groupes dissous en route faute de deux fenêtres
/// (leur nom, pour l'annonce).
enum EvenementGroupes: Equatable, Sendable {
    case cree(UUID, dissous: [String] = [])
    case agrandi(UUID, dissous: [String] = [])
    case renomme(UUID)
    /// Couleur du fond commun changée.
    case colore(UUID)
    case dissous(UUID)
    /// Fenêtres retirées (fermées, disparues ou retirées à la main).
    case retirees(dissous: [String])
    /// Fenêtres parties sur un autre bureau (glisser natif, Mission Control, raccourci, app) : sorties de
    /// leur groupe (`BureauxGroupes`). `parLaBarre` : déposées sur une pastille par le glisser natif, que
    /// la barre a vu.
    case partiesAilleurs([SortieGroupe], parLaBarre: Bool)

    var dissousEnRoute: [String] {
        switch self {
        case let .agrandi(_, dissous), let .cree(_, dissous), let .retirees(dissous): dissous
        case .colore, .dissous, .partiesAilleurs, .renomme: []
        }
    }
}

/// Ce qu'un groupe a perdu en une lecture : les fenêtres parties (avec le bureau où elles sont), et s'il
/// est dissous (moins de deux fenêtres restaient).
struct SortieGroupe: Equatable, Sendable {
    let nom: String
    let parties: [MembreGroupe]
    let bureaux: [CGWindowID: UInt64]
    let dissous: Bool
}

/// Service des groupes de fenêtres : l'état pur (`EtatGroupes`), lu au démarrage et écrit après chaque
/// changement par la mémoire des réglages (`MemoireGroupes`, sans elle rien n'est gardé), et un
/// événement par changement. L'heure de lancement de chaque processus (`Processus`) est notée à
/// l'entrée d'une fenêtre et comparée au chargement. Aucune minuterie : rien ne tourne au repos.
@MainActor
final class Groupes: ServiceGroupes {
    private(set) var etat: EtatGroupes
    var changement: ((EvenementGroupes) -> Void)?
    private let memoire: MemoireGroupes?
    private let processus: Processus?
    /// Bureau de chaque groupe et fenêtres vues ailleurs (pas gardé : relu en deux lectures au lancement).
    private var bureaux = BureauxGroupes()

    /// Bureaux d'une fenêtre selon macOS (`SLSCopySpacesForWindows`), demandés pour confirmer un
    /// déplacement seulement ; `nil` : non demandés.
    private let bureauxDe: ((CGWindowID) -> [UInt64])?
    /// Horloge monotone (s), la même que celle des lectures de l'index.
    private let horloge: () -> Double

    init(
        memoire: MemoireGroupes?,
        processus: Processus? = nil,
        bureauxDe: ((CGWindowID) -> [UInt64])? = nil,
        horloge: @escaping () -> Double = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.memoire = memoire
        self.processus = processus
        self.bureauxDe = bureauxDe
        self.horloge = horloge
        etat = memoire?.lire().flatMap { donnees in
            EtatGroupes.decoder(donnees) { membre in Self.memeProcessus(membre, processus: processus) }
        } ?? EtatGroupes()
    }

    /// Même processus qu'à l'entrée dans le groupe : il existe encore et, si l'heure de lancement a été
    /// notée, il a la même.
    private static func memeProcessus(_ membre: MembreGroupe, processus: Processus?) -> Bool {
        guard let processus else { return true }
        guard let actuel = processus.lancement(membre.pid) else { return false }
        return membre.lancement.map { $0 == actuel } ?? true
    }

    private func membres(_ fenetres: [Fenetre]) -> [MembreGroupe] {
        fenetres.map { MembreGroupe($0, lancement: processus?.lancement($0.pid)) }
    }

    @discardableResult
    func creer(_ fenetres: [Fenetre], nom: String? = nil) -> GroupeFenetres? {
        var dissous: [String] = []
        guard let groupe = etat.creer(membres(fenetres), nom: nom, dissous: &dissous) else { return nil }
        publier(.cree(groupe.id, dissous: dissous))
        return groupe
    }

    @discardableResult
    func grouper(_ fenetres: [Fenetre]) -> Groupement? {
        var dissous: [String] = []
        guard let resultat = etat.grouper(membres(fenetres), dissous: &dissous) else { return nil }
        switch resultat {
        case let .cree(groupe): publier(.cree(groupe.id, dissous: dissous))
        case let .agrandi(groupe, ajoutees) where ajoutees > 0: publier(.agrandi(groupe.id, dissous: dissous))
        case .agrandi: break
        }
        return resultat
    }

    @discardableResult
    func ajouter(_ fenetres: [Fenetre], a id: UUID) -> Int {
        var dissous: [String] = []
        let ajoutees = etat.ajouter(membres(fenetres), a: id, dissous: &dissous)
        if ajoutees > 0 {
            publier(.agrandi(id, dissous: dissous))
        }
        return ajoutees
    }

    @discardableResult
    func renommer(_ id: UUID, en nom: String) -> Bool {
        guard etat.renommer(id, en: nom) else { return false }
        publier(.renomme(id))
        return true
    }

    @discardableResult
    func colorer(_ id: UUID, en couleur: CouleurGroupe) -> Bool {
        guard etat.colorer(id, en: couleur) else { return false }
        publier(.colore(id))
        return true
    }

    @discardableResult
    func dissoudre(_ id: UUID) -> GroupeFenetres? {
        guard let groupe = etat.dissoudre(id) else { return nil }
        publier(.dissous(id))
        return groupe
    }

    func retirer(_ fenetres: Set<CGWindowID>) {
        let avant = etat
        let dissous = etat.retirer(fenetres)
        guard etat != avant else { return }
        publier(.retirees(dissous: dissous))
    }

    func nettoyer(existe: (MembreGroupe) -> Bool) {
        let avant = etat
        let dissous = etat.nettoyer(existe: existe)
        guard etat != avant else { return }
        publier(.retirees(dissous: dissous))
    }

    /// Une lecture de l'index (`IndexFenetres.apresLecture`) : une fenêtre partie de façon sûre sur un
    /// autre bureau que son groupe en sort (`BureauxGroupes`) ; un groupe réduit à une fenêtre est dissous.
    func suivreBureaux(_ lecture: LectureBureauxGroupes) {
        guard !etat.estVide else {
            bureaux = BureauxGroupes()
            return
        }
        let bureauxDe = bureauxDe
        let sorties = bureaux.lire(lecture, groupes: etat.groupes) { id in bureauxDe?(id) }
        guard !sorties.estVide else { return }
        let ids = Set(sorties.bureaux.keys)
        let touches = etat.groupes.filter { groupe in groupe.ids.contains(where: ids.contains) }
        etat.retirer(ids)
        let resume = touches.map { groupe in
            SortieGroupe(
                nom: groupe.nom,
                parties: groupe.membres.filter { ids.contains($0.id) },
                bureaux: sorties.bureaux.filter { groupe.contient($0.key) },
                dissous: etat.groupe(id: groupe.id) == nil
            )
        }
        publier(.partiesAilleurs(resume, parLaBarre: !sorties.parLaBarre.isEmpty))
    }

    /// La barre a vu cette fenêtre déposée sur ce bureau par le glisser natif sur une pastille : elle
    /// sort de son groupe dès la lecture suivante qui l'y voit.
    func noterDepot(_ fenetre: CGWindowID, sur bureau: UInt64) {
        guard etat.groupe(de: fenetre) != nil else { return }
        bureaux.noterDepot(fenetre, sur: bureau, instant: horloge())
    }

    /// Rien n'est compté pendant `duree` (réveil, écrans en cours de reconstruction).
    func suspendreSuiviBureaux(pendant duree: Double) {
        bureaux.suspendre(jusqua: horloge() + duree)
    }

    private func publier(_ evenement: EvenementGroupes) {
        // Trop gros pour les réglages (ne devrait pas arriver, l'état est borné) : l'ancienne valeur reste.
        if etat.estVide {
            memoire?.ecrire(nil)
        } else if let donnees = etat.encoder() {
            memoire?.ecrire(donnees)
        }
        changement?(evenement)
    }
}
