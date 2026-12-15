import AppKit
import SwiftUI

/// Assemble les services, les accès au système et les barres, relaie les événements des services
/// vers les barres et gère la pause.
@MainActor
final class Coordinateur {
    private let evenements = Evenements()
    /// Ce que Top Dock a vu et fait pendant les 30 dernières secondes (voir `Coordinateur+Rapport`).
    let activite: JournalActivite
    let miseEnPage: MiseEnPage
    private let basculeBureau: BasculeBureau
    let indexFenetres: IndexFenetres
    private let apparence: Apparence
    let barres: BarresController
    private let groupes: Groupes
    /// Ordre personnalisé des icônes et apps gardées, gardés dans les réglages de l'app.
    private let apps = DonneesApps(memoire: .reglages)
    /// Mouvements de la souris : une seule écoute de macOS pour le focus entre écrans, les barres et les aperçus.
    let sourceSouris: SourceSouris
    lazy var focusEcrans = FocusEntreEcrans(dependancesFocusEcrans())
    lazy var gardePremierPlan = GardePremierPlan(dependancesGardePremierPlan())
    lazy var iconesMissionControl = IconesMissionControl(dependancesIconesMissionControl())

    /// Sans mises à jour configurées (`adaptateurs.misesAJour` vide), le menu n'a pas l'élément.
    private lazy var menuBarre = MenuBarreController(
        ouvrirPreferences: { [weak self] in self?.ouvrirPreferences() },
        basculerPause: { [weak self] in self?.basculerPause() },
        rechercherMisesAJour: adaptateurs.misesAJour.map { misesAJour in { misesAJour.rechercher() } }
    )
    private(set) var preferences: PreferencesWindowController?
    var fenetreAutorisations: NSWindow?
    var delegueAutorisations: DelegueFermeture?
    let adaptateurs: AdaptateursSysteme
    private(set) var reglages: Reglages
    /// Dernière erreur de `SMAppService`, reprise par la fenêtre Préférences.
    private(set) var erreurLancement: String?
    /// macOS n'applique l'Enregistrement de l'écran qu'après une relance.
    let ecranAccordeAuLancement: Bool

    private(set) var enPause = false
    /// Services, observateurs et filets en marche.
    private(set) var actif = false
    /// Écrans en veille : tout est suspendu jusqu'au réveil.
    private(set) var ecransEndormis = false
    private var observateurs: [NSObjectProtocol] = []
    private var observateursVeille: [NSObjectProtocol] = []
    /// Réponse aux demandes de pastilles de `--diagnostic` (toute la vie de l'app, même en pause).
    private var repondeur: NSObjectProtocol?
    /// Activation de la mesure de l'apparition du « + » par la notification distribuée `Diagnostic.mesurerPlus`.
    private var ecouteMesurePlus: NSObjectProtocol?
    var filets: [Task<Void, Never>] = []
    private var travailDiffere: Task<Void, Never>?
    private var reconstruction: Task<Void, Never>?
    /// Mesures relancées par l'accessibilité, l'icône de Top Dock et les lancements d'apps.
    private(set) lazy var declencheurs = DeclencheursMesures(
        miseEnPage: miseEnPage,
        observation: adaptateurs.observation,
        accessibilite: adaptateurs.accessibilite,
        espace: adaptateurs.notificationsEspace,
        enSurvol: { [weak self] in self?.barres.enSurvol ?? false },
        remettre: { [weak self] in self?.apresChangements() }
    )

    /// Barre de menus masquée automatiquement : la barre de Top Dock la suit (`Coordinateur+BarreMenus`).
    private(set) lazy var suiviBarreMenus = creerSuiviBarreMenus()
    var mesureBarreMenus: Task<Void, Never>?

    /// Mesure de l'apparition du « + » active (`--mesurer-plus`, notification ; lu par les tests).
    var mesurePlusActive: Bool {
        barres.mesurePlus.active
    }

    var nombreFilets: Int {
        filets.count
    }

    var nombreObservateurs: Int {
        observateurs.count + observateursVeille.count
    }

    var autorisations: GestionAutorisations {
        adaptateurs.autorisations
    }

    private var lancement: LancementAuDemarrage {
        adaptateurs.lancement
    }

    init(adaptateurs: AdaptateursSysteme = .systeme()) {
        self.adaptateurs = adaptateurs
        activite = adaptateurs.activite
        reglages = Self.reglagesDeDepart(adaptateurs)
        ecranAccordeAuLancement = adaptateurs.autorisations.accordee(.enregistrementEcran)
        let espaces = adaptateurs.espaces
        let fenetres = adaptateurs.fenetres
        let ecrans = adaptateurs.ecrans
        let actions = adaptateurs.actions
        sourceSouris = SourceSouris { [activite = adaptateurs.activite] in activite.noter(.app, $0) }
        miseEnPage = MiseEnPage(
            accessibilite: adaptateurs.accessibilite,
            fenetres: fenetres,
            ecrans: ecrans,
            evenements: evenements
        )
        basculeBureau = BasculeBureau(commutateur: adaptateurs.commutateur, espaces: espaces, ecrans: ecrans)
        indexFenetres = IndexFenetres(espaces: espaces, systeme: fenetres, evenements: evenements)
        apparence = Apparence(evenements: evenements)
        let groupes = Self.groupes(adaptateurs: adaptateurs, index: indexFenetres)
        self.groupes = groupes
        barres = BarresController(dependances: DependancesBarres(
            miseEnPage: miseEnPage,
            bascule: basculeBureau,
            index: indexFenetres,
            apparence: apparence,
            espaces: espaces,
            ecrans: ecrans,
            fenetres: fenetres,
            actions: actions,
            focaliseur: adaptateurs.focaliseur,
            interception: adaptateurs.interception,
            captures: adaptateurs.captures,
            glissements: adaptateurs.glissements,
            basculeEmportee: BasculeEmportee.systeme(espaces: espaces, ecrans: ecrans),
            gestionBureaux: adaptateurs.gestionBureaux,
            menusApps: adaptateurs.menusApps,
            depot: .systeme(espaces: espaces, bascule: basculeBureau, actions: actions),
            groupes: groupes,
            deplacement: adaptateurs.deplacement,
            focus: SuiviFocusAX(),
            apps: apps,
            appsOuvertes: AppsOuvertesNSWorkspace(),
            activite: activite,
            sourisZones: SourisSysteme(source: sourceSouris),
            sourisLoupe: SourisSysteme(source: sourceSouris),
            sourisPassage: SourisSysteme(source: sourceSouris),
            sourisApercus: SourisSysteme(source: sourceSouris),
            murSouris: adaptateurs.murSouris
        ))
        brancherMiseEnPage()
    }

    private func brancherMiseEnPage() {
        miseEnPage.cadresBarres = { [weak barres] in barres?.cadresHorsSurvol() }
        miseEnPage.cadresRecouvrants = { [weak barres] in barres?.cadresRecouvrants() ?? [:] }
        barres.retenirReglages = { [weak self] in self?.retenir($0) }
        miseEnPage.barresMenusCachees = { [weak barres] in barres?.barresMenusCachees ?? [] }
        barres.barreMenusMasqueeParMacOS = { [weak self] in self?.suiviBarreMenus.masquageAuto ?? false }
        miseEnPage.memoireIcones = .reglages
        miseEnPage.suiteDeMesure = { [weak self] in self?.declencheurs.iconesChangees(apres: .milliseconds(50)) }
    }

    private var services: [Service] {
        [miseEnPage, basculeBureau, indexFenetres, apparence]
    }

    func demarrer() {
        barres.curseurArrierePlan = CurseurSysteme.autoriserEnArrierePlan()
        // Mission Control affiché, ses icônes suivent le bureau choisi dès l'envoi.
        basculeBureau.envoye = { [weak self] cible, bureaux in
            self?.iconesMissionControl.bureauChoisi(cible, parmi: bureaux)
        }
        menuBarre.ouvrirAutorisations = { [weak self] in self?.ouvrirAutorisations() }
        menuBarre.enregistrerRapport = { [weak self] in self?.enregistrerRapport() }
        menuBarre.elementsBureaux = { [weak self] in
            guard let self else { return [] }
            let noms = Dictionary(adaptateurs.ecransNommes().map { ($0.id, $0.nom) }) { premier, _ in premier }
            return barres.elementsMenuBureaux(noms: noms)
        }
        menuBarre.ouverture = { [weak self] ouvert in self?.barres.menuIconeOuvert(ouvert) }
        menuBarre.miseAJourEnAttente = { [weak self] in self?.adaptateurs.misesAJour?.miseAJourEnAttente }
        menuBarre.basculerModePerformance = { [weak self] in self?.basculerModePerformance() }
        menuBarre.installer()
        menuBarre.mettreAJour(modePerformance: reglages.modePerformance)
        appliquerModulesSysteme(reglages.effectifs)
        // Tout ce qui est à droite de l'icône de Top Dock est une icône : borne sûre des icônes.
        miseEnPage.cadreIconeTopDock = { [weak menuBarre = menuBarre] in menuBarre?.cadreIcone }
        // Premier lancement ou autorisation retirée : on explique avant de demander.
        if reglages.autorisationsAuDemarrage, !autorisations.manquantes.isEmpty {
            ouvrirAutorisations()
        }
        lancer()
    }

    /// Démarrage sans l'icône de la barre de menus ni la fenêtre des autorisations (utilisé seul par
    /// les tests). L'intention « lancer à l'ouverture » n'est pas réappliquée : macOS garde le choix
    /// fait dans les Réglages Système, et les Préférences montrent l'écart.
    func lancer() {
        activite.noter(.app, "lancement")
        evenements.abonner { [weak self] evenement in self?.recevoir(evenement) }
        miseEnPage.parametres = reglages.parametres
        barres.reglages = reglages.effectifs
        appliquerRythme()
        barres.finSurvol = { [weak self] in self?.apresChangements() }
        observerVeille()
        repondeur = repondeur ?? Diagnostic.repondre(adaptateurs.notificationsDistribuees) { [weak self] in
            self?.lignesEtat ?? []
        }
        if adaptateurs.arguments.contains(Diagnostic.optionMesurePlus) {
            barres.mesurePlus.active = true
        }
        let centre = adaptateurs.notificationsDistribuees
        ecouteMesurePlus = ecouteMesurePlus ?? Diagnostic.ecouterMesurePlus(centre) { [weak self] oui in
            self?.barres.mesurePlus.active = oui
            self?.barres.mesureLoupe.oublier()
        }
        reprendre()
    }

    /// Fin de l'app.
    func arreter() {
        observateursVeille.forEach(adaptateurs.notificationsEspace.removeObserver)
        observateursVeille.removeAll()
        repondeur.map { adaptateurs.notificationsDistribuees?.removeObserver($0) }
        repondeur = nil
        ecouteMesurePlus.map { adaptateurs.notificationsDistribuees?.removeObserver($0) }
        ecouteMesurePlus = nil
        suspendre()
    }

    /// Arrête services, observateurs et filets (pause, veille des écrans, fin de l'app).
    private func suspendre() {
        actif = false
        observateurs.forEach(adaptateurs.notificationsEspace.removeObserver)
        observateurs.forEach(NotificationCenter.default.removeObserver)
        observateurs.removeAll()
        filets.forEach { $0.cancel() }
        filets.removeAll()
        [travailDiffere, reconstruction].forEach { $0?.cancel() }
        barres.ecransInstables = false
        suiviBarreMenus.arreter()
        mesureBarreMenus?.cancel()
        declencheurs.arreter()
        services.forEach { $0.arreter() }
        barres.masquer()
        adaptateurs.interception?.arreter()
    }

    /// Les services signalent un changement ; seules les barres dessinent.
    private func recevoir(_ evenement: Evenement) {
        noterEvenement(evenement)
        guard !enPause else { return }
        switch evenement {
        case .apparence:
            barres.apparenceChangee()
            barres.rafraichir(force: true)
        case .ecrans:
            barres.rearmerRattachements()
            barres.rafraichir(force: true)
            preferences?.modele.actualiserEcrans(adaptateurs.ecransNommes())
        case .bureaux:
            // Menus du bureau arrivé et surbrillance tout de suite ; le reste une fois calmé.
            if !barres.enSurvol {
                miseEnPage.mesurerMenus()
            }
            barres.rafraichir(deFond: true)
            apresChangements()
        case .fenetres:
            declencheurs.menusChanges() // Menus de l'écran sans focus.
            barres.rafraichir(deFond: true)
        case .mesures:
            barres.rafraichir(deFond: true)
        }
    }

    /// Au réveil, les barres attendent 2 s d'écrans stables (sinon rattachées à un seul bureau).
    private func reprendre(apresReveil: Bool = false) {
        guard !actif else { return }
        actif = true
        suiviBarreMenus.verifier()
        services.forEach { $0.demarrer() }
        adaptateurs.interception?.demarrer()
        observer()
        if apresReveil {
            reconstruireBientot()
        } else {
            miseEnPage.mesurerTout()
            barres.afficher()
        }
        declencheurs.demarrer(fenetreIcone: { [weak menuBarre] in menuBarre?.fenetreIcone })
        lancerFilets()
    }

    /// Mesure les menus tout de suite, puis une seconde fois un peu après
    /// (l'app n'a peut-être pas fini d'afficher ses menus). Remis à la fin d'un survol.
    private func bientotMesurer() {
        guard !barres.enSurvol else {
            apresChangements()
            return
        }
        miseEnPage.mesurerMenus()
        // La seconde mesure partage le calme des notifications d'accessibilité : une seule pour les deux.
        declencheurs.menusChanges(apres: .milliseconds(400))
    }

    /// Mesures et lecture des fenêtres une fois les changements calmés et hors survol.
    private func apresChangements() {
        travailDiffere?.cancel()
        travailDiffere = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard let self, !Task.isCancelled else { return }
            if barres.enSurvol {
                apresChangements()
                return
            }
            // Icônes (elles ont pu grandir sous la barre étendue) et menus, une fois chacun.
            declencheurs.finDeSurvol(menus: true, icones: true)
            indexFenetres.rafraichir()
        }
    }

    /// Écran branché, débranché ou réveil : barres reconstruites après 2 s de stabilité.
    private func reconstruireBientot() {
        activite.noter(.ecrans, "écrans changés : barres reconstruites dans 2 s")
        reconstruction?.cancel()
        groupes.suspendreSuiviBureaux(pendant: 2 + Self.suiviSuspenduApresReconstruction)
        barres.ecransInstables = true
        reconstruction = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, !Task.isCancelled else { return }
            barres.ecransInstables = false
            groupes.suspendreSuiviBureaux(pendant: Self.suiviSuspenduApresReconstruction)
            miseEnPage.mesurerTout()
            if barres.actif {
                evenements.publier(.ecrans)
            } else {
                barres.afficher()
            }
        }
    }

    func basculerPause() {
        enPause.toggle()
        activite.noter(.app, enPause ? "pause" : "reprise")
        if enPause {
            suspendre()
        } else {
            // Le menu vient d'être utilisé : les écrans sont allumés.
            ecransEndormis = false
            reprendre()
        }
        menuBarre.mettreAJour(enPause: enPause)
    }
}

// MARK: - Veille et observateurs

extension Coordinateur {
    /// Écrans en veille : plus aucun filet ni service jusqu'au réveil (installé une seule fois).
    private func observerVeille() {
        guard observateursVeille.isEmpty else { return }
        let espace = adaptateurs.notificationsEspace
        observateursVeille.append(espace.addObserver(
            forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.ecransEnVeille(true) }
        })
        observateursVeille.append(espace.addObserver(
            forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.ecransEnVeille(false) }
        })
    }

    private func ecransEnVeille(_ veille: Bool) {
        guard veille != ecransEndormis else { return }
        activite.noter(.ecrans, veille ? "écrans en veille" : "réveil des écrans")
        ecransEndormis = veille
        guard !enPause else { return }
        if veille {
            suspendre()
        } else {
            reprendre(apresReveil: true)
        }
    }

    private func observer() {
        let espace = adaptateurs.notificationsEspace
        let evenements = evenements
        observateurs.append(espace.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.gardePremierPlan.relever()
                evenements.publier(.bureaux)
            }
        })
        observateurs.append(espace.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let nom = app?.bundleIdentifier ?? "?"
            MainActor.assumeIsolated {
                self?.activite.noter(.apps, "au premier plan : \(nom)")
                self?.bientotMesurer()
            }
        })
        observateurs.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reconstruireBientot() }
        })
    }
}

// MARK: - Réglages, Préférences et autorisations

extension Coordinateur {
    /// Réglages modifiés dans les Préférences : gardés et appliqués aussitôt, sans refaire ce qui n'a pas changé.
    func appliquer(_ demandes: Reglages) {
        let nouveaux = demandes.bornes()
        let anciens = reglages
        guard nouveaux != anciens else { return }
        noterReglages(anciens, nouveaux)
        reglages = nouveaux
        adaptateurs.magasin.enregistrer(nouveaux)
        if nouveaux.parametres != anciens.parametres {
            miseEnPage.parametres = nouveaux.parametres
        }
        appliquerModulesSysteme(nouveaux.effectifs)
        if !Self.memesPourLesBarres(nouveaux.effectifs, anciens.effectifs) {
            barres.reglages = nouveaux.effectifs
        }
        if nouveaux.rythme != anciens.rythme {
            appliquerRythme()
        }
        menuBarre.mettreAJour(modePerformance: nouveaux.modePerformance)
        if actif {
            suiviBarreMenus.verifier()
        }
        // SMAppService seulement si l'intention change : jamais pour un curseur.
        if nouveaux.lancementALOuverture != anciens.lancementALOuverture {
            changerLancement(nouveaux.lancementALOuverture)
        }
    }

    private func changerLancement(_ actif: Bool) {
        let etat = lancement.etat
        // Déjà dans l'état voulu (ou en attente de l'accord de l'utilisateur) : rien à demander.
        let dejaFait = actif ? etat != .inactif : etat == .inactif
        if dejaFait {
            erreurLancement = nil
        } else {
            do {
                try lancement.activer(actif)
                erreurLancement = nil
            } catch {
                let detail = error.localizedDescription
                erreurLancement = actif
                    ? String(localized: "Impossible d'ajouter Top Dock à l'ouverture de session : \(detail)")
                    : String(localized: "Impossible de retirer Top Dock de l'ouverture de session : \(detail)")
            }
        }
        preferences?.modele.erreurLancement = erreurLancement
        preferences?.modele.actualiserLancement()
    }

    /// Ouvre les Préférences ; une fenêtre fermée est recréée avec les réglages et l'état actuels.
    func ouvrirPreferences() {
        // Déjà ouverte (même réduite dans le Dock) : ramenée devant, sur le bureau affiché.
        if let fenetre = preferences, let fenetreReglages = fenetre.window,
           fenetreReglages.isVisible || fenetreReglages.isMiniaturized
        {
            fenetre.modele.actualiser()
            activite.noter(.app, "réglages ramenés devant (Top Dock actif : \(NSApp.isActive ? "oui" : "non"))")
            PremierPlanTopDock.amener(fenetreReglages, noter: noterPremierPlan)
            return
        }
        let lancement = lancement
        let modele = ModelePreferences(
            reglages: reglages,
            ecrans: adaptateurs.ecransNommes(),
            lireEtatLancement: { lancement.etat },
            ouvrirReglagesLancement: { lancement.ouvrirReglagesSysteme() },
            changement: { [weak self] nouveaux in self?.appliquer(nouveaux) },
            lireEcranAutorise: { [weak self] in self?.autorisations.accordee(.enregistrementEcran) ?? false },
            ouvrirAutorisations: { [weak self] in self?.ouvrirAutorisations() },
            lireRaccourcisBureaux: {
                let clavier = ClavierSysteme()
                clavier.relire()
                return clavier.raccourcis()
            },
            lireBureauxIndisponibles: { [weak self] in self?.adaptateurs.gestionBureaux?.voie == .indisponible },
            reessayerBureaux: { [weak self] in self?.adaptateurs.gestionBureaux?.reessayer() },
            misesAJour: adaptateurs.misesAJour,
            bureauxIllisibles: !EspacesSkyLight.apiDisponibles,
            apps: apps
        )
        modele.erreurLancement = erreurLancement
        modele.enregistrerRapport = { [weak self] in self?.enregistrerRapport() }
        modele.raccourcisRefuses = { [weak self] in self?.adaptateurs.raccourcisGlobaux?.refuses ?? [] }
        modele.lireParties = { [weak self] in self?.barres.partiesEnCours(ecran: $0) ?? [:] }
        let fenetre = PreferencesWindowController(modele: modele)
        preferences = fenetre
        activite.noter(.app, "réglages ouverts (Top Dock actif : \(NSApp.isActive ? "oui" : "non"))")
        if let fenetreReglages = fenetre.window {
            PremierPlanTopDock.amener(fenetreReglages, noter: noterPremierPlan)
        }
    }
}
