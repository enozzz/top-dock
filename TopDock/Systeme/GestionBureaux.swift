import AppKit
import ApplicationServices

/// Échec de la création, de la fermeture ou du rangement d'un bureau.
enum ErreurBureaux: Error, Equatable, Sendable {
    case sansAccessibilite
    /// Mission Control n'a pas montré son arbre d'accessibilité.
    case missionControlMuet
    /// Mission Control s'est affiché avec un arbre d'accessibilité vide (ni `mc.display` sous
    /// WindowManager, ni dans le groupe `mc` du Dock) : cette version de macOS ne permet pas de le
    /// piloter. Plus d'essai avant « Réessayer » ou une mise à jour de macOS.
    case indisponible
    /// Mission Control ne montre pas l'écran voulu.
    case ecranIntrouvable
    /// Pas de bouton d'ajout utilisable dans la barre des bureaux de l'écran.
    case boutonIntrouvable
    /// Le bureau n'est pas (ou pas au rang attendu) dans la barre des bureaux de l'écran.
    case bureauIntrouvable
    /// Mission Control a refusé l'action (code AXError).
    case refus(Int32)
    case dernierBureau
    case pleinEcran
    /// Seize bureaux sur cet écran : macOS n'en crée pas davantage.
    case limiteAtteinte
    /// Le bureau à fermer est encore affiché (Mission Control ne ferme pas le bureau affiché).
    case bureauAffiche
    /// Mission Control a répondu, mais les bureaux de l'écran n'ont pas changé.
    case pasDeChangement
    /// Le pont de SkyLight n'a rien changé à temps, sans Mission Control en secours.
    case pontSansEffet
    /// Opération interrompue (barres masquées) : rien n'est signalé.
    case annulee

    /// Message montré à l'utilisateur : ce qui s'est passé et quoi faire, sans détail technique.
    var message: String {
        switch self {
        case .sansAccessibilite:
            String(localized: "Top Dock a besoin de l'autorisation Accessibilité pour créer ou fermer un bureau.")
        case .indisponible:
            String(localized: """
            Sur cette version de macOS, Top Dock ne peut ni créer ni fermer de bureau. Utilisez Mission Control.
            """)
        case .boutonIntrouvable, .bureauIntrouvable, .ecranIntrouvable, .missionControlMuet, .pasDeChangement,
             .refus:
            String(localized: "Mission Control n'a pas répondu. Réessayez.")
        case .pontSansEffet:
            String(localized: "macOS n'a pas répondu. Réessayez.", comment: "Bubble: a desktop operation had no effect")
        case .dernierBureau:
            String(localized: "Le dernier bureau d'un écran ne peut pas être fermé.")
        case .pleinEcran:
            String(localized: "Un bureau d'app en plein écran se ferme en quittant le plein écran.")
        case .limiteAtteinte:
            String(localized: "macOS ne permet pas plus de 16 bureaux par écran.")
        case .bureauAffiche:
            String(localized: "Top Dock n'a pas pu quitter ce bureau avant de le fermer. Réessayez.")
        case .annulee:
            String(localized: "Opération interrompue.")
        }
    }

    /// Détail pour le journal (jamais montré).
    var detail: String {
        switch self {
        case let .refus(code): "refus de Mission Control (AXError \(code))"
        case .indisponible:
            "Mission Control affiché avec un arbre d'accessibilité vide (ni mc.display sous WindowManager, "
                + "ni dans le groupe mc du Dock)"
        default: "\(self)"
        }
    }
}

/// Création et fermeture des bureaux : par le pont de SkyLight quand macOS le permet (`GestionParPont`),
/// sinon par Mission Control, piloté par l'accessibilité, comme `hs.spaces.addSpaceToScreen` et
/// `hs.spaces.removeSpace` de Hammerspoon (`GestionMissionControl`).
@MainActor
protocol GestionBureaux: AnyObject {
    /// Créer et fermer est permis : Accessibilité accordée (Mission Control en a besoin, et changer de bureau
    /// avant ou après l'opération aussi).
    var autorise: Bool { get }
    /// Ce que l'on sait de la voie : constaté à la première tentative, puis gardé (pour cette version de
    /// macOS quand elle est indisponible).
    var voie: VoieBureaux { get }
    /// Processus où l'arbre de Mission Control a été lu pour la dernière fois (`nil` : jamais).
    var sourceArbre: ProcessusMC? { get }
    /// Oublie le constat d'indisponibilité (bouton « Réessayer » des Préférences).
    func reessayer()
    /// Crée un bureau à la fin de ceux de l'écran `ecran` (identifiant des bureaux, ou « Main » quand
    /// les écrans partagent les mêmes bureaux).
    func creer(ecran: String) async throws(ErreurBureaux)
    /// Ferme le bureau au rang `rang` parmi les `nombre` bureaux de l'écran (plein écran compris, dans
    /// l'ordre de Mission Control). Mission Control doit en montrer exactement `nombre` : sinon rien
    /// n'est fermé (le rang ne désignerait peut-être pas le bon). macOS déplace ses fenêtres sur un
    /// bureau voisin (Mission Control) ou sur le bureau affiché de l'écran (pont).
    func fermer(rang: Int, nombre: Int, ecran: String) async throws(ErreurBureaux)
    /// Ligne de `--diagnostic` sur la voie prise par les opérations, s'il y a plus d'une voie.
    var ligneVoie: String? { get }
    /// Les fenêtres d'un bureau fermé iront sur le bureau affiché de son écran (pont), et non sur son voisin
    /// (Mission Control).
    var fenetresVersBureauAffiche: Bool { get }
    /// Les bureaux peuvent être rangés maintenant : seul le pont le fait, sans secours.
    var rangementPossible: Bool { get }
    /// Le pont savait ranger sur ce macOS, mais il est coupé pour la session (macOS a refusé ses demandes).
    var rangementCoupe: Bool { get }
    /// Met le bureau au rang `rang` (à partir de 0) parmi tous les bureaux de l'écran `ecran`, plein écran
    /// compris, dans l'ordre que lit SkyLight. Le bureau affiché ne change pas.
    func ranger(_ bureau: UInt64, rang: Int, ecran: String) async throws(ErreurBureaux)
    /// Un rangement compté en échec (ordre pas vu à temps) est arrivé ensuite : le pont a bien répondu.
    func noterRangementTardif()
}

extension GestionBureaux {
    var ligneVoie: String? {
        nil
    }

    var fenetresVersBureauAffiche: Bool {
        false
    }
}

/// Écran visé dans Mission Control.
struct CibleEcranMC: Equatable, Sendable {
    /// Numéro de l'écran (CGDirectDisplayID) ; `nil` s'il est introuvable.
    let numero: UInt32?
    /// Bureaux partagés par tous les écrans (« Main ») ou un seul écran branché : l'unique
    /// `mc.display` convient.
    let seul: Bool

    /// Rang du `mc.display` de l'écran parmi ceux de Mission Control (leurs `AXDisplayID`, qui sont les
    /// CGDirectDisplayID : 3 et 2 relevés sous WindowManager, comme `NSScreenNumber`).
    /// Plusieurs écrans : seul celui qui a le bon numéro convient, jamais un autre.
    func rang(parmi ecrans: [UInt32?]) -> Int? {
        if seul, ecrans.count == 1 {
            return 0
        }
        guard let numero else { return nil }
        return ecrans.firstIndex { $0 == numero }
    }
}

/// Pilotage de Mission Control par `GestionBureaux`, sur l'adaptateur `ArbreMissionControlAX`.
@MainActor
final class GestionMissionControl: GestionBureaux {
    var pilote: PiloteMissionControl
    private(set) var voie: VoieBureaux
    private let memoire: MemoireVoieBureaux
    /// Accessibilité (remplacée dans les tests).
    var autorisation: () -> Bool = { AXIsProcessTrusted() }

    init(arbre: ArbreMissionControl = ArbreMissionControlAX(), memoire: MemoireVoieBureaux = .reglages) {
        pilote = PiloteMissionControl(arbre: arbre)
        self.memoire = memoire
        memoire.effacerAnciens()
        voie = memoire.indisponible ? .indisponible : .inconnue
        if memoire.lire().map({ $0 != memoire.version }) == true {
            // Constat d'une autre version de macOS : oublié.
            memoire.ecrire(nil)
        }
    }

    func reessayer() {
        memoire.ecrire(nil)
        voie = .inconnue
    }

    var autorise: Bool {
        autorisation()
    }

    var sourceArbre: ProcessusMC? {
        pilote.arbre.source
    }

    func creer(ecran: String) async throws(ErreurBureaux) {
        try verifier()
        try await noter(pilote.creer(Self.cible(ecran)))
    }

    func fermer(rang: Int, nombre: Int, ecran: String) async throws(ErreurBureaux) {
        try verifier()
        try await noter(pilote.fermer(rang: rang, nombre: nombre, Self.cible(ecran)))
    }

    /// Accessibilité, et voie pas déjà constatée indisponible (Mission Control n'est alors plus ouvert).
    private func verifier() throws(ErreurBureaux) {
        guard autorise else { throw .sansAccessibilite }
        guard voie != .indisponible else { throw .indisponible }
    }

    /// Retient ce que la tentative a appris de la voie, puis renvoie son échec. Seule une voie encore
    /// inconnue devient indisponible : après une réussite, un arbre vide est un échec passager.
    private func noter(_ erreur: ErreurBureaux?) throws(ErreurBureaux) {
        switch erreur {
        case nil:
            voie = .disponible
        case .indisponible? where voie == .inconnue:
            voie = .indisponible
            memoire.ecrire(memoire.version)
        case .indisponible?:
            throw .missionControlMuet
        default:
            break
        }
        if let erreur {
            throw erreur
        }
    }

    /// Écran visé d'après son identifiant de bureaux ; « Main » : l'écran principal.
    static func cible(_ identifiant: String) -> CibleEcranMC {
        if identifiant == "Main" {
            return CibleEcranMC(numero: CGMainDisplayID(), seul: true)
        }
        let ecran = NSScreen.screens.first { $0.identifiantEspaces == identifiant }
        let numero = (ecran?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
        // Un seul écran branché, et c'est bien celui-là (débranché entre-temps : rien ne convient).
        return CibleEcranMC(numero: numero, seul: numero != nil && NSScreen.screens.count == 1)
    }
}

/// Logique du pilotage, hors du fil principal : Mission Control est ouvert, sa barre des bureaux lue
/// toutes les `pas` jusqu'à pouvoir agir, l'action faite une seule fois, puis Mission Control est
/// toujours refermé s'il a été ouvert ici (ouvert avant par l'utilisateur, il le reste).
struct PiloteMissionControl: Sendable {
    let arbre: ArbreMissionControl
    var pas: Duration = .milliseconds(15)
    /// Délai pour que Mission Control montre de quoi agir.
    var attenteMax: Duration = .milliseconds(1500)
    /// Après l'action : attente de la liste à jour (un bureau de plus ou de moins) avant de refermer.
    var attenteResultat: Duration = .seconds(1)
    /// Après une fermeture, temps pendant lequel on vérifie qu'il ne revient pas.
    var pause: Duration = .milliseconds(150)
    /// Attente de la fermeture de Mission Control après chaque bascule.
    var attenteFermeture: Duration = .seconds(1)
    /// Mission Control jamais vu affiché : temps pendant lequel on guette une ouverture tardive.
    var attenteOuverture: Duration = .milliseconds(500)
    /// Groupe `mc` lu mais toujours sans écran : délai total avant de conclure que l'arbre est vide.
    var attenteArbreVide: Duration = .seconds(3)
    /// Version de macOS où l'arbre vide a été constaté (27 et plus) : seule elle peut conclure
    /// `indisponible`.
    var arbreVidePossible = ProcessInfo.processInfo.isOperatingSystemAtLeast(
        OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0)
    )
    var journal: @Sendable (String) -> Void = { _ in }
    /// Attente entre deux lectures, interrompue par une annulation (remplacée dans les tests). Les
    /// délais se comptent en lectures (délai / pas) : une attente pilotée ne change pas leur nombre.
    var attendre: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    /// Attente qu'une annulation n'abrège pas, pour refermer Mission Control (remplacée dans les tests).
    var dormir: @Sendable (Duration) async -> Void = PiloteMissionControl.dormir

    /// Nombre de lectures que dure `duree`.
    private func lectures(_ duree: Duration) -> Int {
        max(1, Int((duree / pas).rounded(.up)))
    }

    /// Décision prise après une lecture de la barre des bureaux.
    enum Decision {
        case attendre
        /// Attendre encore, au moins cette durée.
        case prolonger(Duration)
        case fini(ErreurBureaux?)
    }

    // MARK: - Créer

    /// Crée un bureau : bouton d'ajout présent avec `AXPress`, deux relevés identiques de la liste,
    /// un seul appui réussi, puis la liste attendue avec un bureau de plus.
    func creer(_ cible: CibleEcranMC) async -> ErreurBureaux? {
        var precedent: Int?
        var avant: Int?
        return await piloter(cible, manque: .boutonIntrouvable) { barre, ecran in
            guard let nombre = barre.bureaux?.count else { return .attendre }
            if let avant {
                guard nombre == avant + 1 else { return .attendre }
                journal("Mission Control : \(nombre) bureaux après l'ajout (\(avant + 1) attendus)")
                return .fini(nil)
            }
            defer { precedent = nombre }
            guard barre.ajout?.contains(kAXPressAction) == true, precedent == nombre else { return .attendre }
            switch arbre.appuyerAjout(ecran: ecran) {
            case .reussie:
                avant = nombre
                journal("Mission Control : ajout pressé, \(nombre) bureaux avant")
                return .prolonger(attenteResultat)
            case .passagere:
                return .attendre
            case let .refusee(code):
                return .fini(.refus(code))
            }
        } auDelai: { etape in
            // Appui fait, liste pas encore à jour : les bureaux lus par macOS trancheront.
            avant == nil ? etape : nil
        }
    }

    // MARK: - Fermer

    /// Ferme le bureau `rang` : la liste doit compter exactement `nombre` boutons et le bouton offrir
    /// `AXRemoveDesktop` ; jamais deux actions réussies. Après une tentative, une liste d'un bureau de
    /// moins vaut réussite (même si macOS a répondu par une erreur).
    func fermer(rang: Int, nombre: Int, _ cible: CibleEcranMC) async -> ErreurBureaux? {
        var tente = false
        var reussi = false
        var refus: ErreurBureaux?
        var vus: Int?
        return await piloter(cible, manque: .bureauIntrouvable) { barre, ecran in
            guard let liste = barre.bureaux else { return .attendre }
            if vus != liste.count {
                vus = liste.count
                journal("Mission Control : \(liste.count) bureaux lus, \(nombre) attendus")
            }
            if tente, liste.count == nombre - 1 {
                return .fini(nil)
            }
            if reussi {
                return .attendre
            }
            guard liste.count == nombre, liste.indices.contains(rang) else { return .attendre }
            if let refus {
                return .fini(refus)
            }
            guard liste[rang].contains(ArbreMissionControlAX.actionRetrait) else { return .attendre }
            tente = true
            switch arbre.retirer(bureau: rang, ecran: ecran) {
            case .reussie:
                reussi = true
                return .prolonger(attenteResultat)
            case .passagere:
                return .attendre
            case let .refusee(code):
                // Une lecture de plus : le bureau a peut-être disparu quand même.
                refus = .refus(code)
                return .attendre
            }
        } auDelai: { etape in
            reussi ? nil : refus ?? etape
        }
    }

    // MARK: - Pilotage

    /// Ouvre Mission Control (s'il ne l'est pas), sonde, puis le referme.
    private func piloter(
        _ cible: CibleEcranMC,
        manque: ErreurBureaux,
        decider: (BarreBureauxMC, Int) -> Decision,
        auDelai: (ErreurBureaux) -> ErreurBureaux?
    ) async -> ErreurBureaux? {
        let debut = ContinuousClock.now
        // Annulé avant le départ : Mission Control n'est pas ouvert du tout.
        guard !Task.isCancelled else { return .annulee }
        let dejaOuvert = estOuvert
        if !dejaOuvert {
            arbre.basculer()
        }
        let erreur = await sonder(cible, manque: manque, decider: decider, auDelai: auDelai)
        let issue = erreur.map { "échec (\($0.detail))" } ?? "action faite"
        let source = arbre.source.map { "arbre lu dans \($0.nom)" } ?? "arbre jamais lu"
        journal("Mission Control : \(issue) en \(ContinuousClock.now - debut), \(source)")
        if !dejaOuvert {
            await refermer()
            journal("Mission Control refermé \(ContinuousClock.now - debut) après l'ouverture")
        }
        return erreur
    }

    /// Mission Control affiché : fenêtres du Dock et de WindowManager (CGWindowList), ou son arbre
    /// d'accessibilité.
    var estOuvert: Bool {
        arbre.ouvert || arbre.ecrans() != nil
    }

    private func sonder(
        _ cible: CibleEcranMC,
        manque: ErreurBureaux,
        decider: (BarreBureauxMC, Int) -> Decision,
        auDelai: (ErreurBureaux) -> ErreurBureaux?
    ) async -> ErreurBureaux? {
        var restantes = lectures(attenteMax)
        var etape = ErreurBureaux.missionControlMuet
        var constat = ConstatArbre()
        var nombreLectures = 0
        var plusLongue = Duration.zero
        var prolonge = false
        defer { journal("Mission Control : \(nombreLectures) lectures, la plus longue en \(plusLongue)") }
        while true {
            if restantes == 0 {
                // Groupe `mc` lu, jamais d'écran : WindowManager ou le Dock est peut-être lent, on
                // attend une fois de plus.
                guard constat.groupeVu, !constat.ecranVu, !prolonge else { break }
                prolonge = true
                restantes = lectures(attenteArbreVide - attenteMax)
            }
            restantes -= 1
            guard !Task.isCancelled else { return .annulee }
            let debutLecture = ContinuousClock.now
            let decision = lire(cible, manque: manque, etape: &etape, constat: &constat, decider: decider)
            nombreLectures += 1
            plusLongue = max(plusLongue, ContinuousClock.now - debutLecture)
            switch decision {
            case .attendre:
                break
            case let .prolonger(duree):
                restantes = max(restantes, lectures(duree))
            case let .fini(erreur):
                return erreur
            }
            do {
                try await attendre(pas)
            } catch {
                return .annulee
            }
        }
        // Groupe `mc` du Dock toujours sans écran pendant les deux délais, sans aucun `mc.display` sous
        // WindowManager, et encore lu ainsi à l'instant (donc Mission Control toujours affiché : le
        // groupe n'existe qu'ouvert). Constat réservé à macOS 27 et plus ; avant, c'est un échec
        // passager.
        if constat.groupeVu, !constat.ecranVu, arbre.ecrans()?.isEmpty == true {
            return arbreVidePossible ? .indisponible : .missionControlMuet
        }
        return auDelai(etape)
    }

    /// Ce que les lectures d'un sondage ont vu de l'arbre.
    struct ConstatArbre {
        /// Un arbre a été lu : des `mc.display` sous WindowManager, ou les enfants du groupe `mc` du
        /// Dock (une lecture en échec ne compte pas).
        var groupeVu = false
        /// Au moins un `mc.display` a été lu.
        var ecranVu = false
    }

    /// Une lecture de l'arbre ; `etape` retient la dernière étape atteinte (pour l'erreur au délai).
    private func lire(
        _ cible: CibleEcranMC,
        manque: ErreurBureaux,
        etape: inout ErreurBureaux,
        constat: inout ConstatArbre,
        decider: (BarreBureauxMC, Int) -> Decision
    ) -> Decision {
        guard let ecrans = arbre.ecrans() else { return .attendre }
        constat.groupeVu = true
        constat.ecranVu = constat.ecranVu || !ecrans.isEmpty
        etape = .ecranIntrouvable
        guard let ecran = cible.rang(parmi: ecrans), let barre = arbre.barre(ecran: ecran) else {
            return .attendre
        }
        etape = manque
        return decider(barre, ecran)
    }

    /// Referme Mission Control : rebascule dès qu'il est affiché, deux fois au plus. Après une bascule,
    /// sa fermeture est attendue `attenteFermeture`, deux fois si seul l'arbre le montre encore (un
    /// arbre qui disparaît en retard ne fait pas rouvrir Mission Control). Jamais vu affiché,
    /// il est guetté `attenteOuverture` (il a pu s'ouvrir en retard) ; refermé, encore `pause` (il ne
    /// doit pas revenir). Les attentes ne sont pas interrompues par une annulation : Mission Control
    /// n'est jamais laissé ouvert, et tout est compté en lectures (jamais de boucle active).
    func refermer() async {
        var bascules = 0
        var restantes = lectures(attenteOuverture)
        while bascules < 2 {
            guard estOuvert else {
                guard restantes > 0 else { return }
                restantes -= 1
                await dormir(pas)
                continue
            }
            arbre.basculer()
            bascules += 1
            var fermeture = lectures(attenteFermeture)
            var prolonge = false
            while estOuvert {
                if fermeture == 0 {
                    // Seul l'arbre le dit encore ouvert (CGWindowList le dit fermé) : il peut disparaître
                    // en retard, et rebasculer rouvrirait Mission Control. Une attente de plus.
                    guard !prolonge, !arbre.ouvert else { break }
                    prolonge = true
                    fermeture = lectures(attenteFermeture)
                }
                fermeture -= 1
                await dormir(pas)
            }
            restantes = lectures(pause)
        }
    }

    /// Attente qu'une annulation n'abrège pas (jamais de boucle active).
    @Sendable
    static func dormir(_ duree: Duration) async {
        let secondes = Double(duree.components.seconds) + Double(duree.components.attoseconds) * 1e-18
        await withCheckedContinuation { suite in
            DispatchQueue.global().asyncAfter(deadline: .now() + secondes) { suite.resume() }
        }
    }
}
