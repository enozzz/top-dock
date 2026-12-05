import AppKit

/// Ce dont les barres ont besoin : les services et les accès au système.
@MainActor
struct DependancesBarres {
    let miseEnPage: ServiceMiseEnPage
    let bascule: ServiceBascule
    let index: ServiceIndexFenetres
    let apparence: ServiceApparence
    let espaces: SourceEspaces
    let ecrans: EcransSysteme
    let fenetres: FenetresSysteme
    let actions: ActionsFenetres
    let focaliseur: Focaliseur
    /// Interception des clics des pastilles (sans elle, les fenêtres des barres reçoivent les clics).
    var interception: InterceptionClics?
    /// Réparation d'une barre qui n'est plus sur tous les bureaux de son écran.
    var rattachement: RattachementBureaux = RattachementAppKit()
    /// Captures des fenêtres pour les aperçus (sans elles, pas d'aperçus).
    var captures: CapturesFenetres?
    /// Attente du filet de la souris et des délais des aperçus (pilotée à la main dans les tests).
    var attendre: @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    /// Écoute des glissements de fenêtres sur les barres, et bascule qui emporte la fenêtre tenue.
    var glissements: GlissementsFenetres?
    var basculeEmportee: ServiceBasculeEmportee?
    /// Création et fermeture des bureaux (sans elle, ni bouton « + » ni menus des bureaux).
    var gestionBureaux: GestionBureaux?
    /// Menus des apps, pour « Nouvelle fenêtre » (sans eux, l'élément n'est pas proposé).
    var menusApps: MenusApps?
    /// Glisser-déposer dans la barre (sans lui, un clic est traité dès l'appui et rien ne se glisse).
    var depot: DependancesDepot?
    /// Groupes de fenêtres (sans eux, ni « Grouper » ni repères de groupe).
    var groupes: ServiceGroupes?
    /// Envoi d'une fenêtre sur un autre bureau (sans lui, ou indisponible sur ce macOS : ni dépôt sur une
    /// autre pastille, ni « Déplacer vers »).
    var deplacement: DeplacementFenetres?
    /// Fenêtre qui a le focus, pour le repère « Fenêtre au premier plan ».
    var focus: SuiviFocus?
    /// Ordre personnalisé des icônes et apps gardées (données, pas réglages).
    var apps: DonneesApps?
    /// Apps lancées, pour l'étagère des apps sans fenêtre.
    var appsOuvertes: AppsOuvertes?
    /// Badges des apps (Dock), lus seulement avec l'option « Badges des apps ».
    var badges: BadgesApps? = BadgesDockAX()
    /// Journal d'activité des 30 dernières secondes (rapport d'un problème) ; `nil` dans les tests.
    var activite: JournalActivite?
    /// Mouvements de la souris pour le survol des zones de la barre de menus (`BarresController+Zones`).
    var sourisZones: SourisMouvements?
    /// Mouvements de la souris sous la bande de la barre pendant une loupe (`BarresController+LoupesOubliees`).
    var sourisLoupe: SourisMouvements? = SourisAppKit(local: false)
}

/// Gère une barre de pastilles par écran : disposition et couleurs. Le cadre des fenêtres (glissement,
/// apparition, extension, loupe) est dans `BarresController+Cadres` ; le survol (prévisualisation),
/// le clic (validation), le retour au bureau de départ et les menus dans `BarresController+Survol`.
@MainActor
final class BarresController {
    struct Barre {
        /// Fenêtre de la barre (remplacée si le serveur de fenêtres ne la rattache plus à tous les bureaux).
        var panel: BarrePanel
        var ecran: Ecran
        var disposition: DispositionBarre?
        var contenus: [ContenuPastille] = []
        /// Place de la barre (bande de la barre de menus), sans la loupe.
        var cadre: NSRect = .zero
        /// Place de sa dernière disposition au repos (`disposer`), sans extension ni cibles d'un geste.
        var cadreRepos: NSRect = .zero
        var visible = false
        /// Une disposition vient de changer sous la souris : entrées ignorées jusque-là.
        var ignorerJusqua: Date = .distantPast
        var finAnimation: Task<Void, Never>?
        /// Pendant un glissement : bande couverte à la fois par l'ancienne et la nouvelle place.
        var glissement: NSRect?
        /// Place ouverte sous la barre : loupe (`loupeDemandee`) et bulle, ou pastille tenue sous les aperçus.
        var loupeOuverte = false, loupeDemandee = false
        /// Loupe refermée ou pastille relâchée : la fenêtre garde ce cadre le temps que les pastilles
        /// reviennent au repos (`retenirCadre`), sans quoi leur retour serait coupé net.
        var cadreRetenu: NSRect?
        var finRetrait: Task<Void, Never>?
        /// Réparation du rattachement aux bureaux (voir `BarresController+Rattachement`).
        var reparation = Reparation()
        /// Pas la place de toutes les pastilles : seule celle du bureau courant est montrée, les autres
        /// au survol (`disposer`).
        var repliee = false
        /// Parties de sa dernière disposition au repos (`BarresController+Parties`).
        var partiesRepos: [PartiePlacee] = []
    }

    struct Survol: Equatable {
        /// Bureau de départ (avant le premier survol).
        var origine: UInt64
        let ecran: String
        var vu: UInt64
        /// Un bureau de cet écran a été montré au survol : la sortie y ramène `origine`. Faux en « clic seulement »
        /// (le survol révèle sans changer de bureau), et pour un survol commencé sur l'étagère ou la pastille d'un
        /// autre écran tant qu'aucune pastille de cet écran n'a changé de bureau (le délai de survol vaut alors
        /// encore).
        var bascule = true
    }

    let dependances: DependancesBarres
    var barres: [String: Barre] = [:]
    var pastilleSurvolee: PastilleSurvolee?
    var bureauApercus: PastilleSurvolee?
    /// Lecture des logos demandée pour les copies en retour (`suivreLogosBientot`).
    var suiviLogos: Task<Void, Never>?
    var survol: Survol? {
        didSet {
            surveillerSouris()
            arreterApparitionAjout()
            survolChange(depuis: oldValue)
            if survol == nil {
                gardeesRevelees = nil
            } else if oldValue == nil {
                suiviVise = SuiviVise()
            }
        }
    }

    var survolSousMissionControl = false
    /// Barre qui montre, le temps d'un survol, les apps gardées « au survol » (de la barre, ou de pastilles).
    var gardeesRevelees: RevelationGardees?
    /// Une disposition attend que la souris quitte les barres et les aperçus (après un clic, en « clic
    /// seulement ») ; `forceDifferee` : elle avait été demandée avec `force`.
    var dispositionDifferee = false
    var forceDifferee = false
    /// Déplacements de l'élément visé pendant le survol en cours (`Ancrage`, ligne `Visé` du diagnostic).
    var suiviVise = SuiviVise()
    /// Badges lus dans le Dock (option « Badges des apps »), par identifiant de bundle.
    var badgesApps: [String: String] = [:]
    var lectureBadges: Task<Void, Never>?

    var retenus: [String: Retenu] = [:]
    var gardeMasquage = GardeMasquage()
    /// Dernier défilement appliqué à une barre : un nouveau geste au-delà d'une courte pause (`defiler`).
    var dernierDefilement: Date = .distantPast
    /// Écran dont la barre a été défilée depuis son dernier repos : ce qui était caché y est déjà entré.
    var barreDefilee: String? {
        didSet {
            if barreDefilee == nil {
                barreDevoilee = nil
            }
            surveillerSouris()
        }
    }

    /// Écran où ce que le survol seul n'a pas pu montrer est déjà entré, une fois par survol.
    var barreDevoilee: String?

    /// Après un clic, plus de prévisualisation tant que la souris n'a pas quitté la barre, ou n'a pas
    /// bougé vers une autre pastille ou un autre logo (`verrouAction`).
    var ignorerJusquaSortie = false {
        didSet {
            verrouAction = ignorerJusquaSortie ? verrouSousLaSouris() : nil
            surveillerSouris()
        }
    }

    /// Ce qui était sous la souris à la dernière action (voir `VerrouAction`).
    var verrouAction: VerrouAction?
    /// Début d'un survol qui attend son délai (réglage « Avant d'afficher le bureau survolé »).
    var entreeDifferee: Task<Void, Never>?

    /// Un menu contextuel est ouvert : pas de retour au bureau de départ avant sa fermeture.
    var menuOuvert = false {
        didSet {
            if oldValue, !menuOuvert {
                menuFerme()
                actualiserMasquage()
            }
        }
    }

    var verificationSortie: Task<Void, Never>?
    /// Filet qui ne tourne que pendant un survol (ou après un clic, tant que la souris est sur la barre).
    var filetSurvol: Task<Void, Never>?
    /// Dernier menu ouvert sur une barre, pour `--diagnostic` :
    /// « Menu : pastille N, fenêtre X, sélectionnée oui | non ».
    var dernierMenu: String?
    /// Tours du filet depuis son départ ou le dernier changement des zones, quand seul un clic le garde
    /// (souris restée sur la barre) : il s'arrête après `BarresController.toursFiletApresClic`.
    var toursFiletSansChangement = 0
    /// Recoloration quand la dernière demande ne l'emporte plus.
    var echeanceRetenu: Task<Void, Never>?
    var taches: [UUID: Task<Void, Never>] = [:]
    /// Zones des clics à transmettre à l'interception à la fin de ce tour du fil principal.
    var publicationZones: Task<Void, Never>?
    /// Dernières zones transmises (rien n'est renvoyé si elles n'ont pas changé).
    var zonesPubliees: ZonesClic?
    /// Focus donné après un clic sur une pastille (150 ms puis 450 ms), annulé par le clic suivant.
    var focusDiffere: Task<Void, Never>?
    /// Noms des apps gardés par processus (tri par app, bulle de la loupe).
    var nomsApps = NomsApps()
    /// Fenêtres de l'index dont les captures ont été gardées (`actualiserApercus`).
    var capturesGardees: Set<CGWindowID>?
    /// Écran passé sur un autre bureau le temps d'un aperçu en taille réelle, et son bureau de départ.
    var visiteApercu: (ecran: String, origine: UInt64)?
    /// Autre écran montrant le bureau d'une pastille survolée dans une barre.
    var visiteAutreEcran: VisiteAutreEcran? {
        didSet { surveillerSouris() }
    }

    var actif = false
    /// Écrans en train de changer (branchement, veille de l'écran, réveil), jusqu'à 2 s de stabilité :
    /// aucune barre n'est retirée, recréée ni déplacée. `NSScreen` peut un instant perdre un écran ou
    /// le déplacer ; la barre disparaissait alors quelques secondes, ou se posait au mauvais endroit.
    var ecransInstables = false
    /// Écrans dont la barre de menus est cachée en ce moment (`SuiviBarreMenus`).
    var barresMenusCachees: Set<String> = []
    /// Remontée de la barre de menus des écrans qui la suivent, pendant qu'elle se masque (`suivreBarreMenus`).
    var decalagesBarreMenus: [String: CGFloat] = [:]
    /// Fenêtres de barre recréées faute d'être sur tous les bureaux (pour `--diagnostic`).
    var remplacementsDeFenetre = 0
    /// Heure courante (remplacée dans les tests).
    var horloge: () -> Date = Date.init
    let menus: MenusContextuels
    /// Création et fermeture des bureaux, bouton « + » et bulle des messages (`BarresController+Bureaux`).
    lazy var outilsBureaux = OutilsBureaux(dependances, ressorts: ressorts)
    /// Ressorts des calques des barres (« Réduire les animations » recopié depuis l'apparence).
    let ressorts = Ressorts()
    /// Ouvre un menu contextuel et rend la main à sa fermeture (remplacé dans les tests).
    var ouvrirMenuContextuel: (NSMenu, NSEvent, NSView) -> Void = { menu, evenement, vue in
        NSMenu.popUpContextMenu(menu, with: evenement, for: vue)
    }

    /// Réglages des Préférences (mode de survol, extension, loupe, logos).
    var reglages = Reglages.standard {
        didSet {
            reglagesEcrans = reglages.surchargesEcrans.mapValues { $0.appliquer(sur: reglages) }
            barres.values.forEach { $0.panel.vue.oublierCouleurs() }
            if reglages.modePerformance != oldValue.modePerformance {
                ressorts.modePerformance = reglages.modePerformance
                // Une disposition inchangée ne repasse pas par les logos.
                barres.values.forEach { $0.panel.vue.actualiserOmbres() }
            }
            if reglages.masquageAutomatique != oldValue.masquageAutomatique {
                masquageReglageChange()
            }
            suivreFocus()
            suivreAppsOuvertes()
            rafraichir(force: true)
        }
    }

    /// Réglages des écrans personnalisés (`BarresController+ReglagesEcrans`), recalculés avec `reglages`.
    private(set) var reglagesEcrans: [String: Reglages] = [:]

    /// Appelé à la fin d'un survol (mesures et lectures remises à plus tard).
    var finSurvol: (() -> Void)?
    /// Miniatures des fenêtres au survol d'un logo (`BarresController+Apercus`).
    var apercus: Apercus?
    /// Fenêtre glissée sur les pastilles (voir `BarresController+Glissement`).
    var glissementFenetre = GlissementFenetre()
    /// Glisser-déposer d'un logo ou d'une pastille (voir `BarresController+Geste`).
    var geste = EtatGeste()
    /// Sélection multiple (voir `BarresController+Selection`).
    var selection = EtatSelection()
    /// Dernier dépôt, pour `--diagnostic` (voir `BarresController+Depot`).
    var journalDepot = JournalDepot()
    /// Groupes de fenêtres (voir `BarresController+Groupes`).
    var groupesBarres = EtatGroupesBarres()
    /// Réordonner les icônes au glisser (voir `BarresController+Reordre`), et le geste où cela a été tenté.
    var reordre: ReordreGeste?
    /// Fenêtre attendue par une icône placée dans un groupe (voir `BarresController+Placees`).
    var attentePlacee: AttentePlacee?
    var reordreTente = -1
    /// Zones de la barre de menus, recouvrement et dégagement (voir `BarresController+Zones`).
    var etatZones = EtatZones()
    /// Masquage automatique, par écran (voir `BarresController+MasquageAutomatique`).
    var masquage = MasquageAutomatique()
    /// VoiceOver allumé : le masquage automatique est suspendu (remplacé dans les tests), et observé tant que le
    /// réglage est allumé (`observerVoiceOver`).
    var voiceOverActif: () -> Bool = { NSWorkspace.shared.isVoiceOverEnabled }
    var observationVoiceOver: NSKeyValueObservation?
    /// Horloge d'images du masquage automatique (`ImagesMasquage`), remplacée dans les tests.
    var imagesMasquage: ImagesMasquage.Lanceur = ImagesMasquage.lancer
    /// macOS masque la barre de menus (`SuiviBarreMenus.masquageAuto`), posé par le coordinateur.
    var barreMenusMasqueeParMacOS: () -> Bool = { false }
    /// Zones de la barre de menus changées depuis la barre (bords tirés) : gardées dans les réglages.
    var retenirReglages: ((@escaping (inout Reglages) -> Void) -> Void)?
    /// macOS accepte que Top Dock change le curseur en arrière-plan (`CurseurSysteme`).
    var curseurArrierePlan = false
    /// Mesure de l'apparition du « + », coupée par défaut (voir `BarresController+MesurePlus`).
    let mesurePlus = MesureApparitionPlus()
    /// Mesure de la loupe, active avec celle du « + » (voir `MesureLoupe`).
    let mesureLoupe = MesureLoupe()

    init(dependances: DependancesBarres) {
        self.dependances = dependances
        defer {
            dependances.apps?.observer { [weak self] in
                self?.suivreAppsOuvertes()
                self?.rafraichir(force: true)
            }
        }
        menus = MenusContextuels(actions: dependances.actions, fenetres: dependances.fenetres)
        brancherInterception()
        brancherApercus()
        brancherGlissements()
        brancherGroupes()
    }

    var enSurvol: Bool {
        survol != nil
    }

    func afficher() {
        actif = true
        dependances.glissements?.demarrer()
        suivreFocus()
        suivreAppsOuvertes()
        rafraichir(force: true)
    }

    func masquer() {
        actif = false
        oublierZones()
        suivreFocus()
        suivreAppsOuvertes()
        // Barres masquées (pause, veille, écrans changés) : plus de fenêtre qui passe devant après coup.
        dependances.actions.annulerPremiersPlansEnAttente()
        [filetSurvol, verificationSortie, echeanceRetenu, outilsBureaux.retourFocus].forEach { $0?.cancel() }
        filetSurvol = nil
        verificationSortie = nil
        echeanceRetenu = nil
        taches.values.forEach { $0.cancel() }
        taches.removeAll()
        focusDiffere?.cancel()
        focusDiffere = nil
        entreeDifferee?.cancel()
        entreeDifferee = nil
        survol = nil
        visiteAutreEcran = nil
        pastilleSurvolee = nil
        ignorerJusquaSortie = false
        menuOuvert = false
        oublierSelection()
        arreterGroupes()
        // Un rangement ou une fermeture groupée s'arrête (il reste connu jusqu'à sa fin réelle).
        geste.operation?.cancel()
        mesurePlus.arreter()
        masquage.oublier()
        observerVoiceOver(false)
        fermerApercus()
        arreterGlissements()
        arreterGeste()
        for barre in barres.values {
            barre.finAnimation?.cancel()
            barre.finRetrait?.cancel()
            barre.panel.vue.poignee = nil
            barre.panel.orderOut(nil)
            barre.panel.vue.arreterHorloges()
            barre.panel.vue.retirerAccessibilite()
        }
        barres.removeAll()
        publierZones()
    }
}

// MARK: - Disposition

extension BarresController {
    /// Redispose les barres si quelque chose a changé ; pendant un survol, seules les couleurs changent
    /// (et les logos des fenêtres fermées s'en vont). `deFond` : changement venu de macOS (fenêtres,
    /// bureaux, focus, mesures) ou de la suite d'un clic, pas d'une action dans la barre ; il attend que
    /// la souris quitte les barres et les aperçus. `malgreSelection` : même pendant une sélection (des bureaux
    /// rangés depuis la barre, dont les pastilles sont déjà là où la disposition les met).
    func rafraichir(force: Bool = false, deFond: Bool = false, malgreSelection: Bool = false) {
        guard actif else { return }
        oublierEnvoisArrives()
        // Dans tous les cas, disposition figée comprise : une barre nouvelle naît cachée, une barre quittée se cache.
        defer { actualiserMasquage() }
        ressorts.animationsReduites = animationsReduites
        ressorts.modePerformance = reglages.modePerformance
        if survol != nil, !menuOuvert, !sourisSurUneBarre() {
            sortir()
        }
        guard !ecransInstables else { return }
        // Écrans masqués dans les Préférences : pas de barre, comme un écran débranché.
        let tous = dependances.ecrans.ecrans
        noterEcransMasquage(tous)
        let ecrans = tous.filter { reglages.barreAffichee(sur: $0.identifiant) }
        retirerBarres(horsDe: ecrans)
        // Pendant un survol, un glissement, une sélection faite à la souris, ou un changement de fond la
        // souris sur une barre ou les aperçus : disposition figée.
        guard survol == nil, !(deFond && retenirSousLaSouris(force: force)), !glissementFenetreEnCours(), !gesteEnCours,
              !selectionFigee || malgreSelection
        else {
            retirerLogosFermes()
            let espaces = dependances.espaces.lire()
            suivreBureauSansBascule(espaces)
            cacherSansBarreMenus(ecrans)
            // Pendant un survol aussi : sinon la barre disparaît sur le bureau visité.
            verifierRattachements(espaces: espaces)
            colorer(espaces: espaces)
            actualiserFondus()
            return
        }
        if force || forceDifferee {
            dependances.miseEnPage.prendrePlaceEnAttente()
        }
        dispositionDifferee = false
        forceDifferee = false
        // Redisposée, la barre n'est plus défilée : ce qui en est sorti pourra y entrer de nouveau.
        barreDefilee = nil
        let espaces = dependances.espaces.lire()
        for ecran in ecrans {
            disposer(ecran: ecran, bureaux: espaces.pour(ecran.identifiant))
        }
        verifierRattachements(espaces: espaces)
        colorer(espaces: espaces)
        demanderZones()
        verifierAttentePlacee()
        actualiserFondus()
        suivreSourisZones()
    }

    func disposer(ecran: Ecran, bureaux: BureauxEcran?) {
        if let raison = raisonDeCacher(ecran, bureaux: bureaux) {
            masquerBarre(ecran, raison: raison)
            return
        }
        guard let bureaux else { return }
        // Un retour (ou un clic) pas encore arrivé : on dispose déjà pour le bureau demandé
        // (sinon deux glissements de suite).
        let affiche = bureauAffiche(ecran.identifiant, actif: bureaux.actif)
        let tous = contenus(bureaux, affiche: affiche, ecran: ecran.identifiant)
        let place = placeRecouvrante(tous, affiche: affiche, ecran: ecran)
        guard let rangee = rangee(tous, affiche: affiche, place: place, ecran: ecran.identifiant) else {
            masquerBarre(ecran, raison: raisonSansPlace(ecran.identifiant))
            return
        }
        placeTrouvee(ecran.identifiant)
        let (contenus, disposition) = rangeeComplete(rangee, affiche: affiche, place: place, ecran: ecran)

        let cadre = Self.cadre(disposition, ecran: ecran)
        noterRecouvertsFondu(ecran.identifiant, cadre: cadre, ecran: ecran)
        // Fenêtre créée directement à sa place, sur son écran (voir `BarrePanel`).
        var barre = barres[ecran.identifiant] ?? nouvelleBarre(ecran, cadre: cadre)
        barre.ecran = ecran
        barre.cadreRepos = cadre
        noterParties(&barre, contenus: contenus, disposition: disposition, repliee: rangee.repliee)
        noterRepli(&barre, repliee: rangee.repliee)
        defer { barres[ecran.identifiant] = barre }
        guard !barre.visible || barre.disposition != disposition || barre.contenus != contenus
            || barre.cadre != cadre
        else {
            // Fenêtre déplacée par macOS (écran reconfiguré, réveil) : remise à sa place.
            if barre.finAnimation == nil, barre.glissement == nil {
                // Sans cadre à changer, le dégradé peut changer : la zone libre suit l'app au premier plan.
                placerFenetre(barre)
            }
            return
        }
        // Cachée par le masquage automatique : posée d'un coup, rien ne s'anime sur une fenêtre transparente.
        let cachee = barre.visible && phaseMasquage(ecran.identifiant) == .cachee
        let anime = barre.visible && !cachee
        barre.disposition = disposition
        barre.contenus = contenus
        barre.cadre = cadre
        barre.finAnimation?.cancel()
        let tiree = etatZones.tirage.map { $0.commence && $0.ecran == ecran.identifiant && $0.etalee == nil }
        if tiree == true, barre.visible {
            suivreTirage(&barre)
        } else if anime {
            animer(&barre, vers: cadre)
        } else if cachee {
            poserSansAnimation(&barre)
        } else {
            montrer(&barre)
        }
    }

    /// La rangée avec tout ce qui s'y ajoute, à sa position.
    private func rangeeComplete(
        _ rangee: RangeeEcran,
        affiche: UInt64,
        place: PlaceBarre,
        ecran: Ecran
    ) -> ([ContenuPastille], DispositionBarre) {
        let identifiant = ecran.identifiant
        let parametres = parametresMiseEnPage(de: identifiant)
        let lus = rangee.contenus
        // « Pastilles vides » coupé : les pastilles s'en tiennent à leur contenu (sauf à une place posée).
        let base = reglages.pastillesConfort || parametres.placesParties.bureaux != nil ? rangee.disposition
            : parametres.sansConfort(rangee.disposition, logos: lus.map(\.fenetres.count), place: place)
        let cedes = reglages(de: identifiant).placeesCedent ? Self.cederPlacees(lus, disposition: base) : lus
        let gardes = reglages(de: identifiant).focusProtege ? Self.garderFocus(
            cedes,
            disposition: base,
            focus: fenetreFocus
        ) : cedes
        let (contenus, complete) = completer(gardes, disposition: base, place: place, actif: rangee.actif, ecran: ecran)
        return (contenus, positionnee(complete, contenus: contenus, affiche: affiche, place: place, ecran: identifiant))
    }

    private func nouvelleBarre(_ ecran: Ecran, cadre: NSRect) -> Barre {
        Barre(panel: nouveauPanneau(ecran.identifiant, cadre: cadre), ecran: ecran)
    }
}
