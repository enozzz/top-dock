import AppKit

/// Vignette d'une fenêtre dans Mission Control, lue dans son arbre d'accessibilité.
struct VignetteMC: Equatable, Sendable {
    let bundle: String
    /// Bureau de la fenêtre : Mission Control montre aussi celles des bureaux non affichés.
    let bureau: UInt64
    /// Cadre de la vignette, en coordonnées du haut.
    let cadre: CGRect
}

/// Une grande icône posée sur une vignette.
struct IconeMC: Equatable, Sendable {
    let bundle: String
    /// Cadre de l'icône à sa taille, en coordonnées du haut.
    let cadre: CGRect
}

/// Ce que montre Mission Control à une lecture.
enum LectureMC: Equatable, Sendable {
    /// Rien de Mission Control dans l'arbre : il est fermé (ou pas encore là).
    case fermee
    /// macOS n'a pas répondu à temps : on ne sait pas.
    case muette
    /// Mission Control est affiché : ses vignettes (aucune sur un bureau vide), et le bureau affiché de chaque écran.
    case ouverte([VignetteMC], bureauxAffiches: Set<UInt64>)
}

/// Ouverture et fermeture de Mission Control (et d'Exposé), dites par `TemoinMissionControl` ; transition
/// annoncée par le serveur de fenêtres (`TransitionsSkyLight` : Mission Control ou App Exposé qui s'ouvre ou se
/// ferme, changement de bureau), après laquelle l'arbre est cherché un court instant.
enum SignalMC: Equatable, Sendable {
    case ouverture
    case fermeture
    case transition
}

/// Signaux de Mission Control, sans rien relire au repos.
@MainActor
protocol SignauxMissionControl: AnyObject {
    func demarrer(_ signal: @escaping @MainActor (SignalMC) -> Void)
    func arreter()
    /// L'écoute est en place (pour `--diagnostic`).
    var enPlace: Bool { get }
}

/// Module « Mission Control » : l'icône de son app, en grand, sur chaque fenêtre de Mission Control.
///
/// Rien n'est relu au repos. Deux signaux : une fenêtre témoin, que macOS cache pendant Mission Control, en
/// signale l'ouverture et la fermeture (`TemoinMissionControl`), mais elle n'est cachée qu'à la fin de l'animation
/// d'ouverture ; le serveur de fenêtres annonce le début de la transition (`TransitionsSkyLight`), et l'arbre est
/// alors cherché un court instant (`attenteTransition`), pour que les icônes paraissent dès le début ; après une
/// fermeture aussi (`veilleApresFermeture`), car rouvert aussitôt, il n'est annoncé par personne. Mission
/// Control affiché, son arbre d'accessibilité est relu hors du fil principal (`intervalle`) ; les icônes
/// suivent ses vignettes (fenêtre fermée, autre bureau choisi). Elles grandissent depuis la taille de la petite
/// icône de macOS, que leur dessin prolonge, et rapetissent à la fermeture. Logique testable : tout ce qui
/// touche macOS est passé à l'initialisation.
@MainActor
final class IconesMissionControl {
    struct Dependances {
        var signaux: SignauxMissionControl
        /// Début des transitions annoncé par le serveur de fenêtres ; `nil` : le témoin seul.
        var transitions: SignauxMissionControl?
        /// Lecture de l'arbre, appelée hors du fil principal. `complet` faux : seule la présence de Mission Control
        /// est lue (rendue `.ouverte` sans vignettes), sans descendre dans l'arbre.
        var lire: @Sendable (_ complet: Bool) -> LectureMC
        /// Exécute `lire` hors du fil principal et rend son résultat sur le fil principal.
        var lireEnArrierePlan: (
            _ complet: Bool,
            @escaping @Sendable (Bool) -> LectureMC,
            @escaping @MainActor (LectureMC) -> Void
        ) -> Void = { complet, lire, fin in
            Task { @MainActor in
                // File série à part : les appels d'accessibilité bloquent (délai de 0,2 s par appel).
                let lue = await withCheckedContinuation { suite in
                    IconesMissionControl.fileLectures.async { suite.resume(returning: lire(complet)) }
                }
                fin(lue)
            }
        }

        /// Pose les icônes : elles grandissent (`anime`) ou paraissent telles quelles.
        var afficher: (_ icones: [IconeMC], _ anime: Bool) -> Void
        /// Retire les icônes : elles rapetissent (`anime`) ou partent d'un coup.
        var effacer: (_ anime: Bool) -> Void
        var noter: (String) -> Void = { _ in }
        var horloge: () -> Date = Date.init
        var apres: (TimeInterval, @escaping @MainActor () -> Void) -> Void = { delai, action in
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(Int(delai * 1000)))
                action()
            }
        }
    }

    /// Lecture de l'arbre de Mission Control à ce rythme tant qu'il est affiché et que ses vignettes bougent.
    static let intervalle: TimeInterval = 0.05
    /// Rythme plus calme une fois les vignettes immobiles depuis `lecturesAvantCalme` lectures (le premier
    /// changement reprend le rythme vif) : moins de requêtes à WindowManager pendant ses propres animations.
    static let intervalleCalme: TimeInterval = 0.15
    static let lecturesAvantCalme = 10
    /// Après une transition annoncée, l'arbre est cherché ce temps-là (il paraît quelques millisecondes après
    /// elle ; un changement de bureau en annonce une aussi, sans arbre), à `intervalleRecherche`.
    static let attenteTransition: TimeInterval = 0.3
    /// Rythme des lectures tant que l'arbre n'a pas encore été vu.
    static let intervalleRecherche: TimeInterval = 0.02
    /// Un bureau choisi tient au plus ce temps tant que macOS lit les bureaux d'avant (il les change environ 50 ms
    /// après l'envoi ; un changement refusé ou renvoyé n'est pas suivi au-delà).
    static let attenteBureauChoisi: TimeInterval = 0.5
    /// Après la fermeture, l'arbre est encore cherché ce temps-là : rouvert pendant l'animation de fermeture,
    /// Mission Control n'est annoncé ni par le serveur de fenêtres ni, avant la fin de son ouverture, par le témoin.
    static let veilleApresFermeture: TimeInterval = 1
    /// Une transition qui suit de si près un changement de bureau envoyé par Top Dock, Mission Control fermé, en
    /// est l'écho : ignorée (un survol de la barre en envoie un par pastille).
    static let echoEnvoi: TimeInterval = 0.2
    /// File des lectures de l'arbre, une à la fois.
    nonisolated static let fileLectures = DispatchQueue(
        label: "io.github.enozzz.topdock.mission-control",
        qos: .userInitiated
    )
    /// Après le signal d'ouverture, l'arbre peut tarder : on le cherche jusqu'à ce délai. De même après la
    /// dernière lecture qui l'a trouvé (un bureau choisi dans Mission Control le refait un instant), et quand
    /// macOS ne répond plus (écran verrouillé, WindowManager occupé) : les lectures s'arrêtent ensuite.
    static let attenteArbre: TimeInterval = 1.5
    /// Une icône ne dépasse pas cette part du petit côté de sa vignette.
    nonisolated static let partMax: CGFloat = 0.45
    /// Taille de la petite icône que macOS pose sous la vignette (dessin et marges), point de départ des icônes.
    nonisolated static let taillePetite: CGFloat = 47
    /// Le dessin de l'icône finit à cette distance sous la vignette, comme la petite icône de macOS.
    nonisolated static let basDessin: CGFloat = 11
    /// Marge transparente d'une icône d'app autour de son dessin (part de son côté).
    nonisolated static let margeIcone: CGFloat = 0.0977
    /// Vignettes plus petites ignorées.
    nonisolated static let vignetteMin: CGFloat = 8
    /// Mission Control est lu sous WindowManager depuis macOS 27 (avant, son arbre est dans le Dock).
    nonisolated static let disponible = ProcessInfo.processInfo.isOperatingSystemAtLeast(
        OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0)
    )

    private let dependances: Dependances
    private(set) var actif = false
    /// Taille voulue des icônes (réglage), réduite sur les petites vignettes.
    var tailleMax: CGFloat = 128
    /// Icônes posées (aucune au repos).
    private(set) var affichees: [IconeMC] = []
    /// Lectures en cours ; un nouveau tour (ouverture, fermeture, coupure) rend les anciennes sans effet.
    private(set) var enLecture = false
    private var tour = 0
    /// Fin de la recherche de l'arbre : `attenteArbre` après l'ouverture signalée ou la dernière lecture qui l'a
    /// trouvé, `attenteTransition` après une transition annoncée.
    private var finAttente: Date = .distantPast
    /// L'arbre a été vu depuis le début de ces lectures (rythme de recherche avant).
    private var arbreVu = false
    /// Fermeture signalée par le témoin : l'arbre encore lu est celui d'avant, en train de partir ; rien n'est
    /// montré avant qu'une lecture l'ait vu parti (ou que le témoin signale une ouverture).
    private var departAttendu = false
    /// Dernière lecture où l'arbre était là : vignettes et bureaux affichés selon macOS.
    private var derniereLecture: (vignettes: [VignetteMC], bureaux: Set<UInt64>)?
    /// Bureaux choisis que macOS n'affiche pas encore (`bureauChoisi`), un par écran au plus.
    private var choix: [ChoixBureau] = []
    /// Dernier changement de bureau envoyé par Top Dock.
    private var envoyeA: Date = .distantPast
    /// Transitions reçues du serveur de fenêtres depuis le lancement (pour `--diagnostic`).
    private(set) var transitionsRecues = 0

    private struct ChoixBureau {
        let cible: UInt64
        /// Tous les bureaux de son écran.
        let bureauxEcran: Set<UInt64>
        let jusqua: Date
    }

    /// Lectures de suite sans changement (rythme calme au-delà de `lecturesAvantCalme`).
    private var identiques = 0
    /// L'ouverture de cette suite de lectures est déjà notée au journal.
    private var ouvertureNotee = false
    /// Ouvertures vues depuis le lancement : arbre trouvé (pour `--diagnostic`).
    private(set) var ouvertures = 0

    init(_ dependances: Dependances) {
        self.dependances = dependances
    }

    func activer(_ actif: Bool) {
        guard actif != self.actif else {
            // Écoute perdue sans qu'on l'ait vu : elle est reprise.
            if actif, !dependances.signaux.enPlace {
                demarrerSignaux()
            }
            return
        }
        self.actif = actif
        if actif {
            demarrerSignaux()
        } else {
            dependances.signaux.arreter()
            dependances.transitions?.arreter()
            arreterLectures()
            retirer(anime: false)
        }
    }

    private func demarrerSignaux() {
        dependances.signaux.demarrer { [weak self] in self?.recevoir($0) }
        dependances.transitions?.demarrer { [weak self] in self?.recevoir($0) }
    }

    func recevoir(_ signal: SignalMC) {
        guard actif else { return }
        switch signal {
        case .ouverture:
            departAttendu = false
            chercher(pendant: Self.attenteArbre)
        case .transition:
            transitionsRecues += 1
            guard enLecture || dependances.horloge().timeIntervalSince(envoyeA) >= Self.echoEnvoi else { return }
            chercher(pendant: Self.attenteTransition, relire: true)
        case .fermeture:
            if !affichees.isEmpty {
                dependances.noter("Mission Control refermé : icônes retirées")
            }
            retirer(anime: true)
            finAttente = dependances.horloge().addingTimeInterval(Self.veilleApresFermeture)
            commencer(departAttendu: true)
        }
    }

    /// L'arbre est cherché au moins `duree` à partir de maintenant ; lectures lancées aussitôt si elles ne
    /// tournent pas. `relire` : une transition pendant Mission Control (autre bureau choisi) change les bureaux
    /// affichés sans toucher à l'arbre ; il est relu aussitôt, sans attendre le rythme calme.
    private func chercher(pendant duree: TimeInterval, relire: Bool = false) {
        finAttente = max(finAttente, dependances.horloge().addingTimeInterval(duree))
        guard enLecture else { return commencer() }
        guard relire else { return }
        identiques = 0
        tour += 1
        lire(tour)
    }

    /// Nouvelle suite de lectures, la précédente (et sa lecture en cours) sans effet.
    private func commencer(departAttendu: Bool = false) {
        enLecture = true
        arbreVu = false
        ouvertureNotee = false
        derniereLecture = nil
        choix = []
        identiques = 0
        self.departAttendu = departAttendu
        tour += 1
        lire(tour)
    }

    private func arreterLectures() {
        enLecture = false
        tour += 1
        derniereLecture = nil
        choix = []
    }

    /// Pendant le départ de l'arbre d'avant, seule sa présence est lue : son contenu serait ignoré.
    private func lire(_ tour: Int) {
        let complet = !departAttendu
        dependances.lireEnArrierePlan(complet, dependances.lire) { [weak self] lue in
            guard let self, actif, enLecture, tour == self.tour else { return }
            suivre(lue, complet: complet, tour)
        }
    }

    private func suivre(_ lue: LectureMC, complet: Bool, _ tour: Int) {
        guard let delai = continuer(apres: lue, complet: complet) else {
            enLecture = false
            return
        }
        dependances.apres(delai) { [weak self] in
            guard let self, actif, enLecture, tour == self.tour else { return }
            lire(tour)
        }
    }

    /// Suit une lecture : délai avant la suivante, `nil` si les lectures s'arrêtent (Mission Control fermé, ou
    /// macOS muet trop longtemps ; les icônes affichées restent alors jusqu'au signal de fermeture).
    private func continuer(apres lue: LectureMC, complet: Bool) -> TimeInterval? {
        switch lue {
        case .muette:
            identiques = 0
            return enAttente ? rythmeRecherche : nil
        case .fermee:
            identiques = 0
            derniereLecture = nil
            departAttendu = false
            if !affichees.isEmpty {
                // Refermé sans que le témoin l'ait dit, ou arbre refait un instant : cherché encore un moment.
                dependances.noter("Mission Control fermé : icônes retirées")
                retirer(anime: true)
                finAttente = dependances.horloge().addingTimeInterval(Self.attenteArbre)
            }
            return enAttente ? rythmeRecherche : nil
        case .ouverte where departAttendu || !complet:
            // Arbre d'avant pas encore parti, ou ouverture signalée pendant une lecture de présence : relu.
            return enAttente ? rythmeRecherche : nil
        case let .ouverte(vignettes, bureaux):
            finAttente = dependances.horloge().addingTimeInterval(Self.attenteArbre)
            if !arbreVu {
                arbreVu = true
                ouvertures += 1
            }
            derniereLecture = (vignettes, bureaux)
            guard montrer(vignettes, bureaux: bureauxMontres(lus: bureaux)) else {
                identiques += 1
                return identiques >= Self.lecturesAvantCalme ? Self.intervalleCalme : Self.intervalle
            }
            identiques = 0
            return Self.intervalle
        }
    }

    /// Pose les icônes des vignettes de `bureaux` ; faux si ce sont déjà celles affichées.
    @discardableResult
    private func montrer(_ vignettes: [VignetteMC], bureaux: Set<UInt64>) -> Bool {
        let icones = Self.icones(vignettes, bureaux: bureaux, tailleMax: tailleMax)
        guard icones != affichees else { return false }
        let premieres = affichees.isEmpty
        affichees = icones
        if icones.isEmpty {
            dependances.effacer(false)
        } else {
            dependances.afficher(icones, premieres)
        }
        if premieres, !ouvertureNotee {
            ouvertureNotee = true
            let apps = Set(icones.map(\.bundle)).count
            dependances.noter("Mission Control ouvert : \(icones.count) icônes, \(apps) apps")
        }
        return true
    }

    // MARK: - Bureau choisi

    /// Un changement de bureau vient d'être envoyé (`cible`, parmi `bureauxEcran`, tous les bureaux de son écran) :
    /// Mission Control affiché, les icônes passent aussitôt à celles de ce bureau, sans attendre que macOS l'ait
    /// affiché (environ 50 ms, puis la transition et une lecture). L'arbre a déjà les fenêtres de tous les bureaux :
    /// la dernière lecture suffit. Tant que macOS lit encore les bureaux d'avant, ce choix tient
    /// (`attenteBureauChoisi` au plus, puis les bureaux lus l'emportent : changement refusé).
    func bureauChoisi(_ cible: UInt64, parmi bureauxEcran: Set<UInt64>) {
        envoyeA = dependances.horloge()
        guard actif, enLecture, let (vignettes, lus) = derniereLecture else { return }
        // Un nouveau choix sur cet écran remplace le précédent ; ceux des autres écrans restent.
        choix.removeAll { !$0.bureauxEcran.isDisjoint(with: bureauxEcran) }
        if !lus.contains(cible) {
            choix.append(ChoixBureau(
                cible: cible,
                bureauxEcran: bureauxEcran,
                jusqua: envoyeA.addingTimeInterval(Self.attenteBureauChoisi)
            ))
        }
        identiques = 0
        montrer(vignettes, bureaux: bureauxMontres(lus: lus))
    }

    /// Bureaux dont les icônes sont montrées : ceux lus, chaque bureau choisi que macOS n'affiche pas encore à la
    /// place de ceux de son écran. Un choix tient jusqu'à ce que macOS l'affiche, ou `attenteBureauChoisi`.
    private func bureauxMontres(lus: Set<UInt64>) -> Set<UInt64> {
        let maintenant = dependances.horloge()
        choix.removeAll { maintenant >= $0.jusqua || lus.contains($0.cible) }
        return choix.reduce(lus) { $0.subtracting($1.bureauxEcran).union([$1.cible]) }
    }

    /// L'arbre est encore cherché.
    private var enAttente: Bool {
        dependances.horloge() < finAttente
    }

    /// Avant de voir l'arbre, il est cherché vite ; ensuite (arbre refait un instant), au rythme du suivi.
    private var rythmeRecherche: TimeInterval {
        arbreVu ? Self.intervalle : Self.intervalleRecherche
    }

    private func retirer(anime: Bool) {
        guard !affichees.isEmpty else { return }
        affichees = []
        dependances.effacer(anime)
    }

    // MARK: - Calcul pur

    /// Une icône par vignette assez grande d'un bureau affiché (toutes si on ne sait pas lesquels le sont).
    nonisolated static func icones(
        _ vignettes: [VignetteMC],
        bureaux: Set<UInt64>,
        tailleMax: CGFloat
    ) -> [IconeMC] {
        vignettes.compactMap { vignette in
            let cadre = vignette.cadre
            guard bureaux.isEmpty || bureaux.contains(vignette.bureau),
                  cadre.width >= vignetteMin, cadre.height >= vignetteMin else { return nil }
            let taille = min(tailleMax, min(cadre.width, cadre.height) * partMax).rounded(.down)
            return IconeMC(bundle: vignette.bundle, cadre: Self.cadre(sur: cadre, taille: taille))
        }
    }

    /// Cadre d'une icône de côté `taille` (coordonnées du haut) : centrée sur la vignette, son dessin (sans sa
    /// marge transparente) finit `basDessin` sous elle, comme la petite icône de macOS qu'elle recouvre.
    nonisolated static func cadre(sur vignette: CGRect, taille: CGFloat) -> CGRect {
        let basDuDessin = vignette.maxY + basDessin
        return CGRect(
            x: vignette.midX - taille / 2,
            y: basDuDessin + margeIcone * taille - taille,
            width: taille,
            height: taille
        )
    }

    /// Bundle et bureau d'un bouton de vignette, d'identifiant « <bundle>.space.<bureau> ».
    nonisolated static func identifiant(_ texte: String) -> (bundle: String, bureau: UInt64)? {
        guard let marque = texte.range(of: ".space.", options: .backwards),
              let bureau = UInt64(texte[marque.upperBound...]),
              marque.lowerBound > texte.startIndex
        else {
            return nil
        }
        return (String(texte[..<marque.lowerBound]), bureau)
    }

    /// Ligne de `--diagnostic`.
    func ligne() -> String {
        guard actif else { return "Icônes de Mission Control : coupées" }
        let ecoute = dependances.signaux.enPlace ? "témoin en place" : "témoin ABSENT"
        let transitions = switch dependances.transitions?.enPlace {
        case nil: "sans transitions"
        case true?: "transitions écoutées"
        case false?: "transitions ABSENTES"
        }
        let etat = switch (enLecture, arbreVu) {
        case (true, true): "Mission Control affiché, \(affichees.count) icônes"
        case (true, false): "Mission Control cherché"
        case (false, _): "Mission Control fermé"
        }
        return "Icônes de Mission Control : actives, \(ecoute), \(transitions), \(etat), "
            + "\(ouvertures) ouvertures vues, \(transitionsRecues) transitions"
    }
}

// MARK: - Parcours de l'arbre

/// Un élément de l'arbre de Mission Control, lu en une seule requête.
struct ElementLuMC<Element> {
    var identifiant: String?
    var role: String?
    /// Cadre en coordonnées du haut.
    var cadre: CGRect?
    var enfants: [Element] = []
}

extension IconesMissionControl {
    /// Vignettes sous les `mc.display` parmi `enfants` (ceux de l'application WindowManager), hors de la barre
    /// des bureaux (`mc.spaces`). Un élément que macOS ne décrit pas rend la lecture `muette` : une lecture
    /// partielle ferait partir puis revenir des icônes.
    nonisolated static func parcourir<Element>(
        _ enfants: [Element],
        bureaux: () -> Set<UInt64>,
        decrire: (Element) -> ElementLuMC<Element>?
    ) -> LectureMC {
        var vignettes: [VignetteMC] = []
        var ecrans = 0
        for enfant in enfants {
            guard let lu = decrire(enfant) else { return .muette }
            guard lu.identifiant == "mc.display" else { continue }
            ecrans += 1
            guard collecter(lu.enfants, profondeur: 0, dans: &vignettes, decrire: decrire) else { return .muette }
        }
        return ecrans == 0 ? .fermee : .ouverte(vignettes, bureauxAffiches: bureaux())
    }

    /// Profondeur maximale cherchée sous un `mc.display`.
    nonisolated static let profondeurMax = 8

    /// Faux : un élément n'a pas été décrit.
    private nonisolated static func collecter<Element>(
        _ enfants: [Element],
        profondeur: Int,
        dans vignettes: inout [VignetteMC],
        decrire: (Element) -> ElementLuMC<Element>?
    ) -> Bool {
        for enfant in enfants {
            guard let lu = decrire(enfant) else { return false }
            guard !(lu.identifiant ?? "").hasPrefix("mc.spaces") else { continue }
            guard lu.role == kAXButtonRole else {
                guard profondeur < profondeurMax else { continue }
                guard collecter(lu.enfants, profondeur: profondeur + 1, dans: &vignettes, decrire: decrire)
                else { return false }
                continue
            }
            if let (bundle, bureau) = lu.identifiant.flatMap(identifiant), let cadre = lu.cadre {
                vignettes.append(VignetteMC(bundle: bundle, bureau: bureau, cadre: cadre))
            }
        }
        return true
    }
}
