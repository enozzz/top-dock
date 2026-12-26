import AppKit
import ScreenCaptureKit

/// Taille voulue d'une capture.
enum QualiteCapture: Hashable, Sendable {
    /// Miniature des aperçus : tient dans `CapturesEnCache.boiteMiniature` (points).
    case miniature
    /// Aperçu taille réelle : la taille de la fenêtre, au plus `CaptureurSCK.pixelsMaxReelle` pixels.
    case reelle
}

/// Image d'une fenêtre et ce qu'on sait de sa fraîcheur.
struct CaptureFenetre: Sendable {
    let image: CGImage
    let date: Date
    /// Image peut-être ancienne : prise quand le bureau de la fenêtre n'était pas affiché (macOS rend
    /// alors la dernière image que l'app a dessinée), ou reprise du cache après un échec.
    let ancienne: Bool
}

/// Ce que macOS a rendu pour une capture.
enum ResultatCapture: Sendable {
    case image(CGImage)
    /// Fenêtre introuvable, cachée ou jamais dessinée (image vide).
    case echec
    /// macOS refuse les captures (autorisation retirée, ou refusée à une redemande).
    case refus
}

/// Une capture demandée par les aperçus.
struct DemandeCapture {
    let fenetre: CGWindowID
    /// Le bureau de la fenêtre est affiché : lu au moment de la capture (l'image sera fraîche).
    let bureauAffiche: @MainActor () -> Bool
    /// Capture neuve, ou la dernière connue si elle est récente (ou si la capture échoue).
    let recue: @MainActor (CaptureFenetre) -> Void
    /// Aucune image à donner : la capture a échoué et rien n'est connu de cette fenêtre.
    var manquee: (@MainActor () -> Void)?
}

/// Captures des fenêtres pour les aperçus, avec un cache par fenêtre et une limite de fréquence.
/// Rien n'est capturé au repos : seulement à la demande des aperçus, pendant un survol.
@MainActor
protocol CapturesFenetres: AnyObject {
    /// Lit l'autorisation (une fois par ouverture des aperçus). Faux sans l'Enregistrement de l'écran,
    /// ou après un refus de macOS tant que l'autorisation n'a pas changé : mode réduit, cache vidé.
    func verifierAutorisation() -> Bool
    /// macOS vient de refuser une capture : les aperçus se ferment.
    var refusee: (() -> Void)? { get set }
    /// Un refus de macOS suspend encore les captures.
    var suspendues: Bool { get }
    /// Dernière capture connue, sans rien capturer.
    func connue(_ fenetre: CGWindowID, qualite: QualiteCapture) -> CaptureFenetre?
    /// Remplace les demandes en attente de cette qualité (dans l'ordre voulu ; vide : les jette).
    func demander(_ demandes: [DemandeCapture], qualite: QualiteCapture)
    /// Oublie les fenêtres qui n'existent plus (une capture en cours de l'une d'elles est jetée).
    func garder(_ fenetres: Set<CGWindowID>)
    /// Fin des aperçus : demandes jetées, capture en cours ignorée, images en taille réelle libérées.
    func terminer()
    /// Taille des miniatures (× `CapturesEnCache.boiteMiniature`, réglage « Taille des aperçus ») : une
    /// autre taille oublie les miniatures gardées.
    var echelleMiniatures: CGFloat { get set }
}

/// Ce que ScreenCaptureKit sait faire, derrière un protocole pour les tests.
protocol CaptureurFenetres: Sendable {
    /// Image de la fenêtre, tenant dans `boite` (points) ou en taille réelle si `boite` est `nil`.
    func capturer(_ fenetre: CGWindowID, boite: CGSize?) async -> ResultatCapture
    /// Oublie la liste des fenêtres de macOS (relue au prochain survol).
    func oublier() async
}

/// Cache, file et limite de fréquence devant ScreenCaptureKit.
///
/// - **Une capture à la fois** : une file à un emplacement, avec une liste de demandes en attente par
///   qualité ; la taille réelle passe avant les miniatures, et une nouvelle liste remplace l'ancienne
///   (les demandes devenues inutiles sont jetées).
/// - Une capture par fenêtre et par qualité au plus toutes les `intervalle` secondes, réussie ou non.
/// - **Génération** : `terminer` (et `garder`, si la fenêtre en cours a disparu) l'augmente ; une capture
///   finie après coup n'est pas rangée.
/// - Mémoire bornée : `maxMiniatures` miniatures, oubliées `dureeOubli` après la dernière fermeture des
///   aperçus ; deux images en taille réelle, libérées à la fermeture.
@MainActor
final class CapturesEnCache: CapturesFenetres {
    /// Place d'une miniature, en points (l'image est capturée à la densité de l'écran).
    nonisolated static let boiteMiniature = CGSize(width: 240, height: 150)
    static let intervalleStandard: TimeInterval = 1
    static let maxMiniaturesStandard = 16
    static let maxReelles = 2
    static let dureeOubliStandard: Duration = .seconds(180)
    /// Après un refus de macOS, les captures reprennent au plus tard après cette durée.
    static let dureeRefus: TimeInterval = 600

    private struct Cle: Hashable {
        let fenetre: CGWindowID
        let qualite: QualiteCapture
    }

    private let captureur: CaptureurFenetres
    private let autorise: () -> Bool
    private let horloge: () -> Date
    let intervalle: TimeInterval
    let maxMiniatures: Int
    let dureeOubli: Duration
    /// Attente de l'oubli des miniatures : en temps réel, pilotée à la main dans les tests.
    private let attendre: @MainActor (Duration) async throws -> Void
    var refusee: (() -> Void)?

    private var miniatures: [CGWindowID: CaptureFenetre] = [:]
    /// Dernières images en taille réelle, la plus récente à la fin.
    private var reelles: [(fenetre: CGWindowID, capture: CaptureFenetre)] = []
    private var echecs: [Cle: Date] = [:]
    private var enAttente: [QualiteCapture: [DemandeCapture]] = [:]
    /// File : la seule tâche qui capture, tant qu'il y a des demandes.
    private var travail: Task<Void, Never>?
    private var enCours: (fenetre: CGWindowID, tache: Task<ResultatCapture, Never>)?
    private var generation = 0
    /// Refus de macOS constaté : l'autorisation lue à ce moment-là, et sa date.
    private var refus: (autorisation: Bool, date: Date)?
    private var oubli: Task<Void, Never>?
    /// Nombre de captures demandées à macOS (tests).
    private(set) var capturesDemandees = 0
    var echelleMiniatures: CGFloat = 1 {
        didSet {
            guard echelleMiniatures != oldValue else { return }
            miniatures.removeAll()
        }
    }

    init(
        captureur: CaptureurFenetres = CaptureurSCK(),
        autorise: @escaping () -> Bool = { CGPreflightScreenCaptureAccess() },
        horloge: @escaping () -> Date = Date.init,
        intervalle: TimeInterval = CapturesEnCache.intervalleStandard,
        maxMiniatures: Int = CapturesEnCache.maxMiniaturesStandard,
        dureeOubli: Duration = CapturesEnCache.dureeOubliStandard,
        attendre: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.captureur = captureur
        self.autorise = autorise
        self.horloge = horloge
        self.intervalle = intervalle
        self.maxMiniatures = maxMiniatures
        self.dureeOubli = dureeOubli
        self.attendre = attendre
    }

    /// Nombre d'images gardées (tests et mémoire).
    var nombreEnCache: Int {
        miniatures.count + reelles.count
    }

    /// La file travaille (tests).
    var occupee: Bool {
        travail != nil
    }

    var suspendues: Bool {
        refus != nil && refusTient(autorise())
    }

    /// Faux si l'autorisation, `lue`, a changé depuis le refus (retirée puis accordée de nouveau), ou si le
    /// refus date : on réessaie (une redemande de macOS refusée ne coupe pas jusqu'au redémarrage).
    private func refusTient(_ lue: Bool) -> Bool {
        guard let refus else { return false }
        return lue == refus.autorisation && horloge().timeIntervalSince(refus.date) < Self.dureeRefus
    }

    func verifierAutorisation() -> Bool {
        let lue = autorise()
        if refusTient(lue) {
            return false
        }
        refus = nil
        if !lue {
            vider()
        }
        return lue
    }

    func connue(_ fenetre: CGWindowID, qualite: QualiteCapture) -> CaptureFenetre? {
        switch qualite {
        case .miniature: miniatures[fenetre]
        case .reelle: reelles.last { $0.fenetre == fenetre }?.capture
        }
    }

    func demander(_ demandes: [DemandeCapture], qualite: QualiteCapture) {
        // Une liste vide jette les demandes : elle ne rouvre pas les aperçus (l'oubli reste prévu).
        if !demandes.isEmpty {
            oubli?.cancel()
            oubli = nil
        }
        enAttente[qualite] = demandes
        guard !demandes.isEmpty, travail == nil, refus == nil else { return }
        travail = Task { [weak self] in
            while let self, let suivante = prochaine() {
                await traiter(suivante.demande, qualite: suivante.qualite)
            }
            self?.travail = nil
        }
    }

    func garder(_ fenetres: Set<CGWindowID>) {
        miniatures = miniatures.filter { fenetres.contains($0.key) }
        reelles.removeAll { !fenetres.contains($0.fenetre) }
        echecs = echecs.filter { fenetres.contains($0.key.fenetre) }
        for qualite in Array(enAttente.keys) {
            enAttente[qualite]?.removeAll { !fenetres.contains($0.fenetre) }
        }
        if let enCours, !fenetres.contains(enCours.fenetre) {
            generation += 1
        }
    }

    func terminer() {
        generation += 1
        enAttente.removeAll()
        enCours?.tache.cancel()
        reelles.removeAll()
        echecs.removeAll()
        let captureur = captureur
        Task { await captureur.oublier() }
        // Miniatures oubliées si les aperçus ne se rouvrent pas d'ici là (une seule attente, pas de boucle).
        oubli?.cancel()
        let duree = dureeOubli
        let attendre = attendre
        oubli = Task { [weak self] in
            try? await attendre(duree)
            guard let self, !Task.isCancelled else { return }
            oubli = nil
            miniatures.removeAll()
        }
    }

    // MARK: - File

    /// Prochaine demande : la taille réelle d'abord.
    private func prochaine() -> (demande: DemandeCapture, qualite: QualiteCapture)? {
        for qualite in [QualiteCapture.reelle, .miniature] {
            if var liste = enAttente[qualite], !liste.isEmpty {
                let demande = liste.removeFirst()
                enAttente[qualite] = liste
                return (demande, qualite)
            }
        }
        return nil
    }

    private func traiter(_ demande: DemandeCapture, qualite: QualiteCapture) async {
        guard refus == nil else { return }
        let fenetre = demande.fenetre
        let cle = Cle(fenetre: fenetre, qualite: qualite)
        // Fraîcheur lue maintenant, au moment de la capture.
        let affiche = demande.bureauAffiche()
        let maintenant = horloge()
        let derniere = connue(fenetre, qualite: qualite)
        if let derniere, maintenant.timeIntervalSince(derniere.date) < intervalle, !(derniere.ancienne && affiche) {
            demande.recue(derniere)
            return
        }
        if let echec = echecs[cle], maintenant.timeIntervalSince(echec) < intervalle {
            Self.donner(derniere, a: demande)
            return
        }
        let numero = generation
        capturesDemandees += 1
        let captureur = captureur
        let boite: CGSize? = qualite == .miniature
            ? CGSize(
                width: Self.boiteMiniature.width * echelleMiniatures,
                height: Self.boiteMiniature.height * echelleMiniatures
            )
            : nil
        let tache = Task { await captureur.capturer(fenetre, boite: boite) }
        enCours = (fenetre, tache)
        let resultat = await tache.value
        enCours = nil
        // Aperçus fermés ou fenêtre disparue entre-temps : rien n'est rangé.
        guard numero == generation else { return }
        switch resultat {
        case let .image(image):
            echecs[cle] = nil
            let capture = CaptureFenetre(image: image, date: horloge(), ancienne: !affiche)
            ranger(capture, fenetre: fenetre, qualite: qualite)
            demande.recue(capture)
        case .echec:
            echecs[cle] = horloge()
            Self.donner(derniere, a: demande)
        case .refus:
            refuser()
        }
    }

    private func refuser() {
        refus = (autorise(), horloge())
        vider()
        refusee?()
    }

    private func vider() {
        generation += 1
        enAttente.removeAll()
        miniatures.removeAll()
        reelles.removeAll()
        echecs.removeAll()
    }

    private func ranger(_ capture: CaptureFenetre, fenetre: CGWindowID, qualite: QualiteCapture) {
        switch qualite {
        case .reelle:
            reelles.removeAll { $0.fenetre == fenetre }
            reelles.append((fenetre, capture))
            if reelles.count > Self.maxReelles {
                reelles.removeFirst(reelles.count - Self.maxReelles)
            }
        case .miniature:
            miniatures[fenetre] = capture
            // Mémoire bornée : les plus anciennes s'en vont.
            while miniatures.count > maxMiniatures,
                  let plusAncienne = miniatures.min(by: { $0.value.date < $1.value.date })?.key
            {
                miniatures[plusAncienne] = nil
            }
        }
    }

    /// Après un échec : la dernière capture connue, marquée ancienne, ou rien (`manquee`).
    private static func donner(_ derniere: CaptureFenetre?, a demande: DemandeCapture) {
        if let derniere {
            demande.recue(vieillie(derniere))
        } else {
            demande.manquee?()
        }
    }

    private static func vieillie(_ capture: CaptureFenetre) -> CaptureFenetre {
        CaptureFenetre(image: capture.image, date: capture.date, ancienne: true)
    }
}

/// Captures par ScreenCaptureKit (`SCScreenshotManager`), hors du fil principal.
///
/// Mesuré sur macOS 27 : une capture prend 25 à 30 ms (jusqu'à 110 ms),
/// dont moins de 1 ms de processeur pour Top Dock ; la liste des fenêtres (`SCShareableContent`)
/// 30 ms et 7 ms de processeur : elle sert 2 s, et une seule lecture est partagée entre les appels.
/// Les fenêtres d'un bureau non affiché sont capturées (dernière image dessinée par l'app) ; une
/// fenêtre cachée renvoie une image vide, traitée comme un échec.
actor CaptureurSCK: CaptureurFenetres {
    /// Au plus 15 millions de pixels pour un aperçu taille réelle (une fenêtre 5K plein écran, 60 Mo),
    /// libéré à la fermeture des aperçus.
    static let pixelsMaxReelle: CGFloat = 15_000_000
    /// Durée pendant laquelle la liste des fenêtres de macOS sert sans être relue.
    static let dureeListe: TimeInterval = 2

    private var fenetres: [CGWindowID: SCWindow] = [:]
    private var lecture: Date?
    private var lectureEnCours = false
    private var attentes: [CheckedContinuation<Void, Never>] = []
    private var erreurLecture: Error?
    /// Lectures de la liste des fenêtres (diagnostic).
    private(set) var lecturesListe = 0

    init() {}

    func capturer(_ id: CGWindowID, boite: CGSize?) async -> ResultatCapture {
        let fenetre: SCWindow?
        do {
            fenetre = try await self.fenetre(id)
        } catch {
            return Self.estRefus(error) ? .refus : .echec
        }
        guard let fenetre else { return .echec }
        let filtre = SCContentFilter(desktopIndependentWindow: fenetre)
        let info = SCShareableContent.info(for: filtre)
        let taille = info.contentRect.size
        guard taille.width >= 1, taille.height >= 1 else { return .echec }
        let densite = CGFloat(info.pointPixelScale)
        var facteur = densite
        if let boite {
            facteur *= min(1, boite.width / taille.width, boite.height / taille.height)
        } else {
            let pixels = taille.width * taille.height * densite * densite
            if pixels > Self.pixelsMaxReelle {
                facteur *= (Self.pixelsMaxReelle / pixels).squareRoot()
            }
        }
        let configuration = SCStreamConfiguration()
        configuration.width = max(1, Int((taille.width * facteur).rounded()))
        configuration.height = max(1, Int((taille.height * facteur).rounded()))
        configuration.showsCursor = false
        configuration.ignoreShadowsSingleWindow = true
        do {
            let image = try await SCScreenshotManager.captureImage(contentFilter: filtre, configuration: configuration)
            return Self.estVide(image) ? .echec : .image(image)
        } catch {
            return Self.estRefus(error) ? .refus : .echec
        }
    }

    func oublier() {
        fenetres.removeAll()
        lecture = nil
    }

    /// Refus de macOS : l'utilisateur a refusé (redemande périodique), ou l'autorisation manque.
    static func estRefus(_ error: Error) -> Bool {
        let erreur = error as NSError
        if erreur.domain == SCStreamErrorDomain, erreur.code == SCStreamError.Code.userDeclined.rawValue {
            return true
        }
        return !CGPreflightScreenCaptureAccess()
    }

    /// Fenêtre de macOS : liste relue si elle date de plus de `dureeListe`, ou si la fenêtre est nouvelle ;
    /// une lecture en cours est partagée.
    private func fenetre(_ id: CGWindowID) async throws -> SCWindow? {
        let age = lecture.map { Date().timeIntervalSince($0) } ?? .infinity
        if age < Self.dureeListe, let connue = fenetres[id] {
            return connue
        }
        // Une fenêtre absente d'une liste toute fraîche n'est pas cherchée de nouveau.
        if age < 0.5 {
            return fenetres[id]
        }
        if lectureEnCours {
            // Une lecture est en cours : on attend la même.
            await withCheckedContinuation { attente in attentes.append(attente) }
            if let erreurLecture {
                throw erreurLecture
            }
            return fenetres[id]
        }
        lectureEnCours = true
        defer {
            lectureEnCours = false
            attentes.forEach { $0.resume() }
            attentes.removeAll()
        }
        lecturesListe += 1
        do {
            let contenu = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
            fenetres = Dictionary(
                contenu.windows.map { ($0.windowID, $0) },
                uniquingKeysWith: { premiere, _ in premiere }
            )
            lecture = Date()
            erreurLecture = nil
        } catch {
            erreurLecture = error
            throw error
        }
        return fenetres[id]
    }

    /// Vrai si l'image est (presque) entièrement transparente : fenêtre cachée ou jamais dessinée.
    static func estVide(_ image: CGImage) -> Bool {
        let cote = 8
        var pixels = [UInt8](repeating: 0, count: cote * cote * 4)
        let dessine = pixels.withUnsafeMutableBytes { tampon -> Bool in
            guard let contexte = CGContext(
                data: tampon.baseAddress,
                width: cote,
                height: cote,
                bitsPerComponent: 8,
                bytesPerRow: cote * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                return false
            }
            contexte.interpolationQuality = .low
            contexte.draw(image, in: CGRect(x: 0, y: 0, width: cote, height: cote))
            return true
        }
        guard dessine else { return false }
        let opacite = stride(from: 3, to: pixels.count, by: 4).reduce(0) { $0 + Int(pixels[$1]) }
        return Double(opacite) / Double(cote * cote * 255) < 0.02
    }
}
