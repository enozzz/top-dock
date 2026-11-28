import Foundation

/// Suit la barre de menus quand macOS la masque automatiquement. macOS ne prévient pas quand elle bouge :
/// elle est lue, seulement dans ce cas (masquage automatique, au moins un écran qui la suit), à un rythme qui
/// dépend de la souris, seule à la faire descendre (`tour`). Les barres de Top Dock reçoivent sa position à
/// chaque lecture : elles glissent avec elle, à la même vitesse (un fondu séparé était en
/// décalage). Le masquage lui-même est vérifié au filet de 2 s. Ailleurs, rien ne tourne.
@MainActor
final class SuiviBarreMenus {
    /// Barre en mouvement, ou sur le point de l'être : à peu près chaque image.
    static let attenteRapide: Duration = .milliseconds(10)
    /// Souris sur une barre de menus descendue : elle ne bouge pas, seule la souris est lue.
    static let attenteProche: Duration = .milliseconds(30)
    /// Souris ailleurs.
    static let attenteLente: Duration = .milliseconds(100)
    /// Souris ailleurs, selon le rythme des réglages (`RythmeObservation`) ; le tour en cours finit d'attendre.
    var attenteLoin = attenteLente
    /// Après le départ de la souris, durée où la barre de menus peut remonter à tout moment.
    static let dureeRapide: TimeInterval = 1
    /// Distance au bord haut où la barre de menus cachée descend. Souris posée là : lecture à chaque image
    /// `dureeRapide` au plus, puis comme ailleurs (une barre d'onglets en haut de l'écran).
    static let bordHaut: CGFloat = 2
    /// Tours sans lecture, souris sur la bande d'une barre de menus (environ 0,2 s).
    static let toursProches = 7

    private let systeme: BarreMenusSysteme?
    private let ecrans: EcransSysteme
    private let suivi: (String) -> Bool
    private let changement: (_ cachees: Set<String>, _ revenues: Bool) -> Void
    private let deplacement: ([String: CGFloat]) -> Void
    private let horloge: () -> Date
    private let dormir: @MainActor (Duration) async throws -> Void
    private var lecture: Task<Void, Never>?
    private var sourisProche = false
    private var rapideJusqua = Date.distantPast
    private var auBordDepuis: Date?
    private var toursSansLecture = 0

    /// Remontée de la barre de menus des écrans où elle est à l'écran (`BarreMenusSysteme.decalage`).
    private(set) var decalages: [String: CGFloat] = [:]
    /// Écrans dont la barre de menus est cachée en ce moment.
    private(set) var cachees: Set<String> = []
    private(set) var masquageAuto = false

    init(
        systeme: BarreMenusSysteme?,
        ecrans: EcransSysteme,
        suivi: @escaping (String) -> Bool,
        changement: @escaping (_ cachees: Set<String>, _ revenues: Bool) -> Void,
        deplacement: @escaping ([String: CGFloat]) -> Void = { _ in },
        horloge: @escaping () -> Date = Date.init,
        dormir: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.systeme = systeme
        self.ecrans = ecrans
        self.suivi = suivi
        self.changement = changement
        self.deplacement = deplacement
        self.horloge = horloge
        self.dormir = dormir
    }

    var enLecture: Bool {
        lecture != nil
    }

    /// `Barre de menus : toujours affichée | masquée automatiquement ; cachée sur N écrans`.
    var ligneDiagnostic: String {
        masquageAuto
            ? "Barre de menus : masquée automatiquement ; cachée sur \(cachees.count) écrans"
            : "Barre de menus : toujours affichée"
    }

    /// Démarre ou arrête la lecture selon le réglage de macOS et ceux des écrans.
    func verifier() {
        masquageAuto = systeme?.masquageAuto ?? false
        let utile = masquageAuto && ecrans.ecrans.contains { suivi($0.identifiant) }
        guard utile else {
            arreter()
            return
        }
        lire()
        guard lecture == nil else { return }
        lecture = Task { [weak self, dormir] in
            var attente = Self.attenteRapide
            while !Task.isCancelled {
                try? await dormir(attente)
                guard !Task.isCancelled, let tour = self?.tour() else { return }
                attente = tour
            }
        }
    }

    /// Oublie tout : plus rien n'est caché pour Top Dock.
    func arreter() {
        lecture?.cancel()
        lecture = nil
        noter(decalages: [:])
        noter([])
    }

    /// Un tour de suivi ; rend l'attente avant le suivant. La barre de menus descend environ 0,2 s après
    /// l'arrivée de la souris au bord haut, et remonte peu après son départ : la souris, lue à chaque tour
    /// sans rien coûter, dit quand lire la barre à chaque image. CGWindowList n'est lu vite que là.
    func tour() -> Duration {
        let instant = horloge()
        let tous = ecrans.ecrans
        let souris = ecrans.souris
        let sous = tous.first { ecran in
            souris.x >= ecran.cadre.minX && souris.x < ecran.cadre.maxX
                && souris.y <= ecran.cadre.maxY && souris.y >= ecran.cadre.maxY - ecran.hauteurBarreMenus - 4
        }
        if sourisProche, sous == nil {
            rapideJusqua = instant.addingTimeInterval(Self.dureeRapide)
        }
        sourisProche = sous != nil
        let auBord = sous.map { cachees.contains($0.identifiant) && souris.y >= $0.cadre.maxY - Self.bordHaut } ?? false
        auBordDepuis = auBord ? auBordDepuis ?? instant : nil
        let attendue = auBordDepuis.map { instant.timeIntervalSince($0) < Self.dureeRapide } ?? false
        let rapide = attendue || enMouvement || instant < rapideJusqua
        toursSansLecture += 1
        // Tout caché et souris loin : une lecture sur deux suffit (réveil au clavier, filet).
        let espacement = sous != nil ? Self.toursProches : cachees.count == tous.count ? 2 : 1
        if rapide || toursSansLecture >= espacement {
            toursSansLecture = 0
            lire()
        }
        if rapide || enMouvement {
            return Self.attenteRapide
        }
        return sous == nil ? attenteLoin : Self.attenteProche
    }

    private var enMouvement: Bool {
        decalages.values.contains { $0 > 0 }
    }

    func lire() {
        guard let systeme else { return }
        let cadres = systeme.cadresAffiches()
        var lus: [String: CGFloat] = [:]
        var nouvelles: Set<String> = []
        for ecran in ecrans.ecrans {
            if let decalage = systeme.decalage(sur: ecran, cadres: cadres) {
                lus[ecran.identifiant] = decalage
            } else {
                nouvelles.insert(ecran.identifiant)
            }
        }
        // La position d'abord : une barre qui revient apparaît à la place de la barre de menus.
        noter(decalages: lus)
        noter(nouvelles)
    }

    private func noter(decalages lus: [String: CGFloat]) {
        guard lus != decalages else { return }
        decalages = lus
        deplacement(lus)
    }

    private func noter(_ nouvelles: Set<String>) {
        guard nouvelles != cachees else { return }
        let revenues = !cachees.subtracting(nouvelles).isEmpty
        cachees = nouvelles
        changement(nouvelles, revenues)
    }
}
