import AppKit

/// Ce dont les aperçus ont besoin.
@MainActor
struct DependancesApercus {
    let captures: CapturesFenetres
    let fenetres: FenetresSysteme
    let actions: ActionsFenetres
    let apparence: ServiceApparence
    let ecrans: EcransSysteme
    let ressorts: Ressorts
    /// Le bureau d'un écran est affiché (ou demandé par le survol en cours) : lu à chaque capture.
    var bureauAffiche: @MainActor (_ ecran: String, _ bureau: UInt64) -> Bool = { _, _ in true }
    /// Cadre visible d'un écran (sans le Dock), en coordonnées d'AppKit.
    var cadreVisible: @MainActor (Ecran) -> CGRect = { ecran in
        NSScreen.screens.first { $0.frame == ecran.cadre }?.visibleFrame ?? ecran.cadre
    }

    /// Hauteur réservée par la barre de menus en haut d'un écran ; `nil` : celle de son cadre visible du moment.
    var bandeBarreMenus: (@MainActor (Ecran) -> CGFloat)?

    /// Mouvements de la souris sur tout l'écran, et souris posée à un point (coordonnées du haut).
    var mouvementsSouris: SourisMouvements = SourisSysteme()
    var remettreSouris: @MainActor (CGPoint) -> Void = SourisSysteme.remettre
    /// Mur au bord des languettes, dans le flux des événements de la souris ; sans lui (ou si macOS refuse son tap),
    /// la souris qui le franchit est ramenée après coup (`buterSouris`).
    var murSouris: PoseurMurSouris?
    /// Attente d'un délai (remplacée dans les tests) ; lève une erreur si la tâche est annulée.
    var attendre: @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    var maintenant: @MainActor () -> Date = Date.init
    /// Image du fond d'un bureau (écran, bureau), lue hors du fil principal ; `nil` si elle ne se lit pas.
    var urlFond: @Sendable (String, UInt64) -> URL? = { FondsBureaux.url(ecran: $0, bureau: $1) }
    /// Image du fond du bureau affiché de cet écran, lue par `NSWorkspace` (repli).
    var urlFondEcran: @MainActor (Ecran) -> URL? = { ecran in
        NSScreen.screens.first { $0.frame == ecran.cadre }.flatMap { NSWorkspace.shared.desktopImageURL(for: $0) }
    }
}

/// Délais réglables des aperçus. Par défaut, ceux d'`Apercus`.
struct DelaisApercus: Equatable, Sendable {
    /// Délai d'ouverture quand la loupe est active.
    var loupe = Apercus.delaiLoupe
    /// Pause sur une miniature avant l'aperçu taille réelle.
    var tailleReelle = Apercus.pauseReelle
    /// Aperçu taille réelle montré : arrêt avant que la voisine le remplace.
    var voisine = Apercus.pauseVoisine
    /// Temps laissé pour aller du logo au panneau sans refermer.
    var grace = Apercus.grace
    /// Souris sur une languette : attente avant le premier aperçu qui entre, puis entre les suivants.
    var languette = Apercus.delaiLanguette
    var repetitionLanguette = Apercus.repetitionLanguette
    /// Panneau ouvert : attente avant de passer aux miniatures d'une autre app.
    var visee = Apercus.visee
}

/// Logo survolé dans une barre : de quoi choisir et placer les miniatures.
/// Fenêtre de la même app montrée ailleurs que sur le bureau du logo (portée des aperçus), avec son
/// bureau et ce qui le dit (« Bureau 3 », « Écran 2 · Bureau 1 »).
struct FenetreAilleurs: Equatable {
    let fenetre: Fenetre
    let bureau: UInt64
    let ecran: String
    let libelle: String
}

struct LogoSurvole: Equatable {
    /// Écran de la barre.
    let ecran: Ecran
    var contenu: ContenuPastille
    var fenetre: Fenetre
    /// Abscisse sous laquelle centrer les miniatures, et bas de la fenêtre de la barre, agrandie ou
    /// non par la loupe (coordonnées d'AppKit).
    let ancre: CGFloat
    var haut: CGFloat
    /// Bas de la barre de menus : entre lui et le panneau, la souris va de la barre aux miniatures.
    var pont: CGFloat
    /// Logo d'un groupe de plusieurs fenêtres sur cet écran : l'aperçu groupé.
    var groupe: ApercuGroupe?
    /// Écart gardé au plus entre la barre et le panneau : la place de la loupe (sans la bulle, masquée
    /// tant que le panneau est ouvert). Au-delà, le panneau remonte vers la barre.
    var ecartMax: CGFloat = 0
    /// Fenêtres de la même app sur d'autres bureaux ou écrans, après celles du bureau (portée des aperçus).
    var ailleurs: [FenetreAilleurs] = []
    /// Fenêtres d'ailleurs des bureaux qui précèdent celui du logo sur son écran : les aperçus vont dans
    /// l'ordre réel des bureaux (bureau 1 à gauche), celles du logo à leur place.
    var ailleursAvant = 0
    /// Aperçu de plusieurs fenêtres : les groupes du bureau et d'ailleurs, montrés au milieu des autres
    /// fenêtres selon « Aperçu des groupes » (une case superposée, ou côte à côte).
    var groupesInclus: [ApercuGroupe] = []
    /// Fenêtres du bureau du logo quand elles ne viennent pas de `quoi` : un logo groupé montre son groupe,
    /// même suivi de fenêtres d'ailleurs.
    var fenetresIci: [Fenetre]?
    /// Couleur de chaque groupe inclus, par son rang.
    var couleursInclus: [Int: CouleurGroupe] = [:]
    /// App de l'icône survolée, restée vraie sur le fond de sa pastille : `ReglagesApercus.bureauxMemeApp`.
    var appVisee: String?
    /// Fenêtres de la pastille montrées (réglage) : celle du logo, celles de son app, ou toutes.
    var quoi: Reglages.QuoiApercus = .memeApp
    /// La fenêtre est celle d'un logo sous la souris : sa miniature passe devant. Faux sur le fond d'une
    /// pastille (bureau en miniature).
    var marque = true

    /// Uniquement des bureaux, les mêmes (`caseBureau`), celui du logo compris des deux côtés.
    private func memeRangeeDeBureaux(que autre: LogoSurvole) -> Bool {
        let bureaux = groupesInclus.map(\.caseBureau)
        guard quoi == .toutes, autre.quoi == .toutes, !bureaux.isEmpty, !bureaux.contains(nil),
              bureaux.contains(where: { $0?.bureau == contenu.bureau }),
              bureaux.contains(where: { $0?.bureau == autre.contenu.bureau })
        else {
            return false
        }
        return Set(bureaux) == Set(autre.groupesInclus.map(\.caseBureau))
    }

    /// Pastille d'un autre bureau, ou d'un autre écran, que celle de `autre`.
    func autrePastille(que autre: LogoSurvole) -> Bool {
        ecran.identifiant != autre.ecran.identifiant || contenu.bureau != autre.contenu.bureau
            || contenu.ecranAutre != autre.contenu.ecranAutre
    }

    /// Mêmes miniatures : même écran, même bureau, même app ; ou même groupe sur le même écran.
    func memesApercus(que autre: LogoSurvole) -> Bool {
        guard ecran.identifiant == autre.ecran.identifiant else { return false }
        // Les mêmes bureaux côte à côte : d'une pastille à l'autre, la rangée glisse.
        if memeRangeeDeBureaux(que: autre) {
            return true
        }
        // Les pastilles révélées par le survol ajoutent des fenêtres d'ailleurs : l'aperçu se rouvre.
        guard ailleurs.map(\.fenetre.id) == autre.ailleurs.map(\.fenetre.id) else { return false }
        if let ici = fenetresIci, ici == autre.fenetresIci {
            return true
        }
        if groupe != nil || autre.groupe != nil {
            return groupe?.id == autre.groupe?.id
        }
        guard contenu.bureau == autre.contenu.bureau, quoi == autre.quoi else { return false }
        switch quoi {
        case .fenetre: return fenetre.id == autre.fenetre.id
        case .memeApp: return fenetre.bundle == autre.fenetre.bundle
        case .toutes: return true
        }
    }
}

/// Aperçus façon DockDoor : au survol d'un logo, les miniatures des fenêtres de son app sur ce bureau
/// se déploient sous la barre ; après une pause sur une miniature, la fenêtre s'affiche en taille réelle
/// à sa place ; un clic la met au premier plan. Quitter le logo et le panneau referme tout.
///
/// Aucune minuterie au repos : délais d'ouverture, de visée et de grâce ne vivent que pendant un
/// survol. Les captures passent par la file de `CapturesFenetres` (une à la fois).
@MainActor
final class Apercus {
    /// Temps laissé pour aller du logo au panneau (ou d'un logo à son voisin) sans refermer.
    nonisolated static let grace: Duration = .milliseconds(250)
    /// Écart entre le verre de la pastille étendue et le haut du panneau : deux objets distincts, l'un
    /// sous l'autre.
    static let ecartBarre: CGFloat = 4
    /// Pause sur une miniature avant l'aperçu taille réelle.
    nonisolated static let pauseReelle: Duration = .milliseconds(400)
    /// Aperçu taille réelle montré : la voisine le remplace après ce court arrêt (un balayage rapide ne
    /// demande pas une capture pleine taille par miniature traversée).
    nonisolated static let pauseVoisine: Duration = .milliseconds(120)
    /// Panneau ouvert : le passage sur le logo d'une autre app attend ce temps (la souris va peut-être
    /// en diagonale vers le panneau, comme pour un sous-menu).
    nonisolated static let visee: Duration = .milliseconds(120)
    /// Souris sur une languette du bord : petit temps avant que l'aperçu suivant entre.
    nonisolated static let delaiLanguette: Duration = .milliseconds(350)
    /// Puis temps entre deux aperçus, tant qu'elle y reste.
    nonisolated static let repetitionLanguette: Duration = .milliseconds(600)
    /// Délai d'ouverture quand la loupe est active.
    nonisolated static let delaiLoupe: Duration = .milliseconds(100)

    let dependances: DependancesApercus
    /// Délai avant l'ouverture, en secondes (réglage).
    var delai: TimeInterval = 0.3
    /// Délais réglables des aperçus (réglages ; par défaut, les constantes ci-dessus).
    var delais = DelaisApercus()
    /// Aperçu de la fenêtre en taille réelle au survol d'une miniature (réglage).
    var tailleReelle = true
    /// Pour la montrer, l'écran passe sur le bureau de la fenêtre, puis revient (réglage).
    var tailleReelleSurSonBureau = false
    /// Une pause sur le fond d'un aperçu de bureau y emmène l'écran, le temps de l'aperçu (réglage).
    var bureauTailleReelle = false
    /// Une languette agit au survol, ou seulement au clic (réglage).
    var languette: ReglagesApercus.Languette = .survol
    /// Force qu'il faut pour passer une languette, de 0 (aucun mur) à 1 (mur complet) (réglage, `MurSouris.seuil`).
    var forceMur = ReglagesApercus.standard.forceMur {
        didSet {
            guard forceMur != oldValue else { return }
            panel.vue.languettes.retient = forceMur > 0
            ajusterButee()
        }
    }

    /// Écran mis sur un bureau le temps d'un aperçu en taille réelle, et fin de cette visite : l'écran
    /// revient d'où il vient, sauf `resteSur`, celui où un clic va.
    var visiterBureau: ((_ bureau: UInt64, _ ecran: String) -> Void)?
    var finirVisite: ((_ resteSur: String?) -> Void)?
    /// Bureaux en miniature : écart de leurs fenêtres, au survol ou toujours, et maintien de la fenêtre visée
    /// (réglages).
    var superposition = OptionsSuperposition()
    /// Taille des aperçus (× la taille standard), et fenêtres de la même app mises en valeur avec celle
    /// survolée (réglages).
    var taille: CGFloat = 1
    var memeApp = false
    /// Bureaux en miniature : loupe de la fenêtre visée et assombrissement de ce qui ne l'est pas (réglages).
    var visee = OptionsVisee()
    /// Mode sans clic (réglage), `nil` s'il est coupé.
    var sansClic: OptionsSansClic?
    /// Clic sur une miniature : (fenêtre, écran, bureau).
    var clic: ((Fenetre, String, UInt64) -> Void)?
    /// Clic sur le fond d'un aperçu de bureau : (bureau, écran de la barre).
    var clicBureau: ((CaseBureau, String) -> Void)?
    /// Clic droit sur une miniature : (fenêtre, écran, bureau, point de l'écran en coordonnées d'AppKit).
    var clicDroit: ((Fenetre, String, UInt64, CGPoint) -> Void)?
    /// Clic du milieu sur une miniature : (fenêtre, écran, bureau) ; vrai pour en faire un clic (l'action réglée
    /// est « Mettre au premier plan »). Le panneau reste ouvert : une fenêtre fermée y garde sa miniature, estompée.
    var clicMilieu: ((Fenetre, String, UInt64) -> Bool)?
    /// Bouton « Modifier le groupe » d'un aperçu groupé : (groupe, écran, cadre du panneau en
    /// coordonnées d'AppKit) ; le panneau est déjà fermé.
    var edition: ((UUID, String, CGRect) -> Void)?
    /// La souris a quitté les aperçus sans revenir sur un logo de la même app.
    var sortie: (() -> Void)?
    /// Le panneau s'est ouvert, déplacé ou fermé (zones des clics, bulle de la loupe, filet).
    var changement: (() -> Void)?
    /// Logos de la pastille en face de leurs miniatures quand la souris est dessus (réglage).
    var alignerIcones = true
    /// Groupe : ses fenêtres en miniatures côte à côte plutôt qu'en un cadre à leur place (réglage ; pas
    /// pour un bureau en miniature).
    var groupesCoteACote = false
    /// Logos au repos de la pastille d'un aperçu, lus dans sa barre (`nil` : barre cachée ou partie).
    var logosBarre: ((LogoSurvole) -> LogosBarre?)?
    /// Cache (vrai) ou remontre dans la barre les logos alignés au-dessus des miniatures.
    var cacherLogos: ((LogoSurvole, Set<CGWindowID>, Bool, Bool) -> Void)?
    /// Pastille d'un bureau sur un écran, `nil` : barre cachée ou bureau sans pastille.
    var contenuBureau: ((String, UInt64) -> ContenuPastille?)?
    /// Logo qui représente une fenêtre (écran, bureau, fenêtre), lu dans sa barre.
    var logoFenetre: ((String, UInt64, CGWindowID) -> LogoAligne?)?
    /// Loupe du logo posé sur la fenêtre survolée (réglages de la loupe), `nil` : loupe coupée.
    var loupeIcones: LoupeIcones?
    /// Cadre à l'écran de la pastille d'un aperçu, `nil` : barre cachée.
    var pastilleBarre: ((LogoSurvole) -> CGRect?)?
    /// Range le panneau juste derrière la barre de cet écran (la pastille étendue passe devant lui).
    var rangerSousLaBarre: ((String) -> Void)?
    /// Côtés de la rangée où des aperçus attendent que leur pastille entre dans la barre.
    var cotesAttente: ((LogoSurvole) -> Set<CoteBord>)?
    /// Fait entrer ces pastilles dans la barre (et rouvre les aperçus par `elargir`) ; faux si rien n'est entré.
    var faireEntrer: (() -> Bool)?
    /// Déploie dans la barre la pastille de cet aperçu si ses logos n'y tiennent pas ; vrai si la barre a bougé.
    var faireDeLaPlace: ((LogoSurvole) -> Bool)?
    /// Logos alignés, cachés dans la barre, et l'aperçu d'où ils viennent (écrit seulement par
    /// Apercus*.swift).
    var logosAlignes: (logo: LogoSurvole, logos: Set<CGWindowID>)?
    /// Bureau sous la souris dans les aperçus (le dernier, entre deux bureaux) ; `nil` hors d'eux.
    var bureauDesigne: UInt64?
    /// Le bureau désigné change : sa pastille le montre.
    var bureauSuivi: ((BarresController.PastilleSurvolee?) -> Void)?
    private(set) lazy var iconesAlignees: IconesAligneesPanel = {
        let panneau = IconesAligneesPanel(ressorts: dependances.ressorts)
        panneau.horloge = { [weak self] in self?.dependances.maintenant().timeIntervalSinceReferenceDate ?? 0 }
        return panneau
    }()

    /// Logo mis en valeur sur son écran, pour une miniature d'un autre écran.
    private(set) lazy var repere = RepereLogoPanel(ressorts: dependances.ressorts)

    // État du panneau, interne pour que les extensions d'autres fichiers y écrivent : écrit seulement par
    // Apercus*.swift (`Apercus`, `+Ouverture`, `+Panneau`, `+Miniatures`, `+Groupes`) ; les barres et les
    // tests ne font que le lire.

    /// Logo des miniatures affichées (écrit seulement par Apercus*.swift).
    var ouverts: LogoSurvole?
    /// Dernier logo survolé dans une barre, `nil` hors d'un logo (écrit seulement par Apercus*.swift).
    var logo: LogoSurvole?
    /// Miniatures affichées (écrit seulement par Apercus*.swift).
    var elements: [ElementApercu] = []
    /// Toutes les fenêtres de l'app sur ce bureau, montrées ou comptées dans « +N » (écrit seulement par
    /// Apercus*.swift).
    var toutes: [CGWindowID] = []
    /// Cadres des fenêtres (coordonnées du haut), pour l'aperçu taille réelle (écrit seulement par
    /// Apercus*.swift).
    var cadres: [CGWindowID: CGRect] = [:]
    /// Bureau de chaque miniature d'un aperçu groupé, sinon celui de la pastille du logo (écrit seulement
    /// par Apercus*.swift).
    var bureauDe: [CGWindowID: UInt64] = [:]
    /// Fenêtres d'ailleurs des miniatures ouvertes (portée des aperçus).
    var ailleurs: [CGWindowID: FenetreAilleurs] = [:]
    /// Icônes des apps, 32 au plus (écrit seulement par Apercus*.swift).
    var icones: [String: NSImage] = [:]
    /// Fonds d'écran réduits, 8 au plus, et ceux en cours de lecture (écrits seulement par Apercus*.swift).
    var fonds: [URL: CGImage] = [:]
    var fondsEnLecture: Set<URL> = []
    /// Bureaux côte à côte qui attendent une image déjà en lecture (écrit seulement par Apercus*.swift).
    var fondsAttendus: [URL: [UInt64]] = [:]
    /// Fonds recadrés sans la barre de menus, par fond, écran et bande (écrit seulement par Apercus*.swift).
    var fondsRognes: [FondRogne: CGImage] = [:]
    /// Image du fond de chaque bureau (« écran bureau »), dernière lue (écrit seulement par Apercus*.swift).
    var urlsFonds: [String: URL?] = [:]
    /// Mode sans clic : fenêtre retenue (rang de sa miniature), pause en cours et sa fenêtre (écrits
    /// seulement par Apercus*.swift).
    var retenue: (rang: Int, fenetre: CGWindowID)?
    /// Mode sans clic : bureau retenu et bureau dont la pause est en cours ; à la place d'une fenêtre, jamais
    /// avec (écrits seulement par Apercus*.swift).
    var bureauRetenu: CaseBureau?
    var bureauEnAttente: CaseBureau?
    /// Bureau où l'écran est passé le temps de l'aperçu, et la pause avant d'y aller (écrits seulement par
    /// Apercus*.swift).
    var bureauVisite: CaseBureau?
    var tacheVisite: Task<Void, Never>?
    /// Fenêtres fermées dont la miniature reste estompée, souris sur la barre ou le panneau (écrit
    /// seulement par Apercus*.swift).
    var disparues: Set<CGWindowID> = []
    var tacheSansClic: Task<Void, Never>?
    var enAttenteSansClic: CGWindowID?
    /// Chute de la fenêtre retenue, quittée par le haut ou les côtés (`SansClic.margeChute`).
    var chuteSansClic: Task<Void, Never>?
    /// Fait noté au journal d'activité (sans titre ni contenu personnel).
    var journal: ((String) -> Void)?
    /// Délais d'ouverture, de fermeture, de visée et de l'aperçu taille réelle (écrits seulement par
    /// Apercus*.swift).
    var ouverture: Task<Void, Never>?
    var fermeture: Task<Void, Never>?
    var changementApp: Task<Void, Never>?
    /// La rangée rejoint la souris arrêtée dans la barre après être descendue vers les aperçus (`suivreSouris`).
    var relanceSuivi: Task<Void, Never>?
    /// Pastille traversée en route vers les aperçus, que les aperçus suivront après la visée (`suivreApresLaVisee`).
    var survolDiffere: (logo: LogoSurvole, loupe: Bool)?
    /// Départ d'un geste vif vers les aperçus ouverts (`rattraperGesteVif`).
    var gesteVif = GesteVif()
    /// Règle les aperçus pour la pastille d'un logo (bureau courant ou non), comme à son survol.
    var reglerPour: ((Apercus, LogoSurvole) -> Void)?
    var tacheReelle: Task<Void, Never>?
    /// Fin du maintien de la fenêtre visée en entrant sur le panneau (écrit seulement par Apercus*.swift).
    var tacheMaintien: Task<Void, Never>?
    /// Cadre du panneau à l'ouverture, avant qu'il grandisse pour les fenêtres écartées (écrit seulement
    /// par Apercus*.swift).
    var panneauDeBase: CGRect?
    /// Miniatures côte à côte : la rangée entière (cellules depuis son bord gauche), son suivi du curseur,
    /// et l'abscisse de son bord gauche, affichée et visée (écrit seulement par Apercus*.swift).
    var rangee: DispositionApercus?
    var suiviRangee: SuiviRangee?
    var origineRangee: CGFloat = 0
    var origineVisee: CGFloat = 0
    /// Derniers déplacements demandés à la rangée et leur cause (`--diagnostic`, journal).
    var mouvementsRangee = MouvementsRangee()
    /// Rangée rouverte par `elargir` : l'origine qui garde ses aperçus à leur place (rangée neuve, ses fenêtres).
    var origineGardee: ((DispositionApercus, [Fenetre]) -> CGFloat?)?
    /// Abscisse du curseur au dernier décalage d'un aperçu coupé, aperçu de la rangée sous la souris, et
    /// attente de la languette survolée (écrits seulement par Apercus*.swift).
    var departDecalage: CGFloat?
    var caseSurvolee: CGRect?
    var buteeActive = false
    /// Mur posé au bord des languettes, et s'il est tenu dans le flux des événements (écrits seulement par
    /// Apercus+Languettes.swift).
    var murPose: MurSouris?
    var murTenu = false
    /// Ce que le mur avait déjà fait quand il a été posé (journal).
    var bilanAvantMur = BilanMur()
    var tacheLanguette: Task<Void, Never>?
    /// Horloge d'images de la rangée, son suivi amorti et le grossissement de ses cases ; `nil` dès que tout est
    /// arrivé (rien ne tourne au repos).
    var horlogeSuivi: HorlogeSuivi?
    /// Cases grossies de la rangée, bureau visé, et grossissement pour lequel le panneau ouvert a la profondeur de
    /// son encoche (écrits seulement par Apercus+LoupeCases.swift).
    var casesGrossies = LoupeCases.aucune
    var caseVisee: UInt64?
    var loupeOuverte: CGFloat?
    /// Plus grand grossissement des bureaux des deux réglages d'aperçus (bureau courant, autres bureaux) : la
    /// fenêtre du panneau en garde la profondeur d'une pastille à l'autre.
    var loupeBureauxMax: CGFloat?
    /// Cadre voulu du panneau : l'arrivée d'un déplacement animé, pas sa position du moment (écrit
    /// seulement par Apercus*.swift).
    var cadrePanneau: CGRect?
    /// Un déplacement animé du panneau est en cours (écrit seulement par Apercus*.swift).
    var deplacementPanneau = false
    private(set) lazy var panel: ApercusPanel = {
        let panel = ApercusPanel(ressorts: dependances.ressorts)
        let vue = panel.vue
        vue.entree = { [weak self] in self?.entrerPanneau(arrivee: true) }
        vue.survol = { [weak self] rang in self?.survolerMiniature(rang) }
        vue.imagesDeplacees = { [weak self] in self?.suivreImages() }
        vue.loupeDeplacee = { [weak self] duree in self?.suivreLoupe(duree) }
        vue.clic = { [weak self] rang in self?.cliquer(rang) }
        vue.clicBureau = { [weak self] bureau in self?.cliquerFond(bureau) }
        vue.survolBureau = { [weak self] bureau, surFond in self?.survolerFond(bureau, surFond: surFond) }
        vue.clicDroit = { [weak self] rang, point in self?.cliquerDroit(rang, point: point) }
        vue.clicMilieu = { [weak self] rang in self?.cliquerMilieu(rang) }
        vue.sortie = { [weak self] in self?.quitterPanneau() }
        vue.edition = { [weak self] in self?.editerGroupe() }
        vue.positionSouris = { [weak self] in self?.dependances.ecrans.souris ?? .zero }
        vue.rangIcone = { [weak self] point, memeEnRoute in self?.rangSousIcone(point, memeEnRoute: memeEnRoute) }
        brancherVisees(vue)
        vue.defilement = { [weak self] delta in self?.defiler(delta) }
        vue.languettes.survol = { [weak self] cote in self?.survolerLanguette(cote) }
        vue.languettes.clic = { [weak self] cote in self?.montrerSuivant(cote) }
        vue.languettes.mouvement = { [weak self] in self?.revelerSousLaSouris() }
        vue.languettes.changement = { [weak self] in self?.ajusterButee() }
        vue.languettes.rameneeApresCoup = { [weak self] in self?.rameneeApresCoup ?? true }
        vue.languettes.animationsReduites = { [weak self] in self?.dependances.ressorts.animationsReduites ?? false }
        return panel
    }()

    private(set) lazy var reel = ApercuReelPanel(ressorts: dependances.ressorts)

    init(dependances: DependancesApercus) {
        self.dependances = dependances
        dependances.captures.refusee = { [weak self] in self?.fermerEtSortir() }
    }

    var ouvert: Bool {
        ouverts != nil
    }

    /// Une ouverture attend la fin du délai (tests).
    var ouvertureEnAttente: Bool {
        ouverture != nil
    }

    /// Un changement d'app attend la fin de la visée (tests).
    var changementEnAttente: Bool {
        changementApp != nil
    }

    /// Fenêtres des miniatures affichées.
    var fenetres: [Fenetre] {
        elements.map(\.fenetre)
    }

    // MARK: - Survol des logos

    /// Souris sur un logo d'une barre, ou sur aucun (`nil`). `loupe` : la loupe est active (délai court).
    /// `trajet` : où va la souris, pour un bureau en miniature ; arrivée sur une autre pastille sans aller vers le
    /// panneau (le long de la barre, en remontant), les aperçus la suivent aussitôt, sans la visée, comme la loupe.
    func survoler(_ logo: LogoSurvole?, loupe: Bool, trajet: TrajetSouris? = nil) {
        self.logo = logo
        guard let logo else {
            [ouverture, changementApp].forEach { $0?.cancel() }
            ouverture = nil
            changementApp = nil
            survolDiffere = nil
            panel.vue.marquer(nil)
            if ouverts != nil {
                fermerBientot()
            }
            return
        }
        annulerFermeture()
        // Les réglages de l'écart changent d'un bureau à l'autre (bureau courant ou non) : la rangée glisse
        // quand même, sauf si l'un des deux écarte tous les bureaux dès l'ouverture.
        if let ouverts, ouverts.memesApercus(que: logo), panel.vue.peutSuivre(superposition) {
            suivreMemesApercus(logo, ouverts: ouverts, loupe: loupe, trajet: trajet)
            return
        }
        ouverture?.cancel()
        ouverture = nil
        if let ouverts {
            changementApp?.cancel()
            changementApp = nil
            survolDiffere = nil
            if let trajet, ouverts.autrePastille(que: logo), trajet.suivreAussitot(panel.corps),
               !enRouteVersLesApercus(trajet)
            {
                ouvrir(logo)
                return
            }
            // Autre app, panneau ouvert : passage après la visée, annulé si la souris entre sur le panneau.
            changementApp = apres(delais.visee) { [weak self] in
                guard let self, self.logo == logo else { return }
                changementApp = nil
                ouvrir(logo)
            }
            return
        }
        // Autorisation lue une fois par ouverture ; mode réduit : pas d'aperçus.
        guard dependances.captures.verifierAutorisation() else { return }
        let attente = loupe ? delais.loupe : .milliseconds(Int(max(0, delai) * 1000))
        guard attente > .zero else {
            ouvrir(logo)
            return
        }
        ouverture = apres(attente) { [weak self] in
            self?.ouverture = nil
            self?.ouvrir(logo)
        }
    }
}
