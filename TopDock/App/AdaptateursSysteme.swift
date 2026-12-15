import AppKit

/// Accès au système dont le coordinateur a besoin ; les tests passent des doublures.
@MainActor
struct AdaptateursSysteme {
    var espaces: SourceEspaces
    var fenetres: FenetresSysteme
    var ecrans: EcransSysteme
    var accessibilite: AccessibiliteSysteme
    var actions: ActionsFenetres
    var commutateur: Commutateur
    var autorisations: GestionAutorisations
    var magasin: MagasinReglages
    var lancement: LancementAuDemarrage
    /// Écrans branchés et leur nom, pour les Préférences.
    var ecransNommes: @MainActor () -> [EcranNomme]
    /// Centre de notifications de NSWorkspace (bureaux, apps, veille des écrans).
    var notificationsEspace: NotificationCenter
    /// Interception des clics des pastilles, et centre où `--diagnostic` demande les pastilles affichées.
    var interception: InterceptionClics?
    var notificationsDistribuees: DistributedNotificationCenter?
    /// Suivi de l'app au premier plan (fenêtre active, fenêtre déplacée) pour remesurer ses menus.
    var observation: ObservationAccessibilite?
    var captures: CapturesFenetres?
    /// Écoute des glissements de fenêtres sur les barres (démarrée et arrêtée avec elles).
    var glissements: GlissementsFenetres?
    /// Création et fermeture des bureaux (pont de SkyLight, Mission Control en secours) et menus des apps
    /// (« Nouvelle fenêtre »).
    var gestionBureaux: GestionBureaux?
    var menusApps: MenusApps?
    /// Où les groupes de fenêtres sont gardés (sans elle, ils ne survivent pas à un relancement).
    var memoireGroupes: MemoireGroupes?
    /// Mises à jour par Sparkle ; `nil` tant que la publication n'est pas configurée.
    var misesAJour: GestionMisesAJour?
    /// Raccourcis clavier globaux (module Actions).
    var raccourcisGlobaux: RaccourcisGlobaux?
    /// Barre de menus masquée automatiquement (`SuiviBarreMenus`).
    var barreMenus: BarreMenusSysteme?
    /// Envoi de fenêtres sur un autre bureau (dépôt sur une autre pastille, « Déplacer vers »).
    var deplacement: DeplacementFenetres?
    /// Mur au bord des languettes des aperçus, dans le flux des événements de la souris.
    var murSouris: PoseurMurSouris?
    /// Arguments du lancement (`--mesurer-plus`).
    var arguments: [String] = CommandLine.arguments
    /// Journal d'activité, partagé avec les actions (premier plan des fenêtres de Top Dock).
    var activite = JournalActivite()

    /// Ce qui met une fenêtre devant après un clic sur une pastille ou un logo.
    var focaliseur: Focaliseur {
        Focaliseur(
            espaces: espaces,
            fenetres: fenetres,
            actions: actions,
            accessibilite: accessibilite,
            monPid: ProcessInfo.processInfo.processIdentifier
        )
    }

    static func systeme() -> AdaptateursSysteme {
        let activite = JournalActivite()
        let espaces = EspacesSkyLight()
        // Étapes et durées de la création et de la fermeture des bureaux (pont, pilotage de Mission Control),
        // pour les rapports.
        let missionControl = GestionMissionControl()
        missionControl.pilote.journal = { activite.noter(.operation, $0) }
        let gestionBureaux = GestionParPont(pont: PontBureauxSkyLight(), espaces: espaces, secours: missionControl)
        gestionBureaux.journal = { activite.noter(.operation, $0) }
        var adaptateurs = AdaptateursSysteme(
            espaces: espaces,
            fenetres: FenetresCGWindowList(),
            ecrans: EcransAppKit(),
            accessibilite: AccessibiliteAX(),
            actions: ActionsSysteme(journal: activite),
            commutateur: CommutateurISS(),
            autorisations: AutorisationsSysteme(),
            magasin: MagasinUserDefaults(),
            lancement: LancementSMAppService(),
            ecransNommes: {
                NSScreen.screens.compactMap { ecran in
                    ecran.identifiantEspaces.map { EcranNomme(
                        id: $0,
                        nom: ecran.localizedName,
                        largeur: ecran.frame.width,
                        principal: ecran.frame.origin == .zero
                    ) }
                }
            },
            notificationsEspace: NSWorkspace.shared.notificationCenter,
            interception: InterceptionCGEventTap(),
            notificationsDistribuees: Diagnostic.ecouteAutorisee() ? DistributedNotificationCenter.default() : nil,
            observation: ObservationAX(),
            captures: CapturesEnCache(),
            glissements: GlissementsCGEventTap(),
            gestionBureaux: gestionBureaux,
            menusApps: MenusAppsAX(),
            memoireGroupes: MemoireGroupesReglages(),
            misesAJour: MisesAJourSparkle(),
            raccourcisGlobaux: RaccourcisCarbon(),
            barreMenus: BarreMenusServeur(),
            deplacement: DeplacementParPont.systeme(espaces: espaces),
            murSouris: MurSourisSysteme()
        )
        adaptateurs.activite = activite
        return adaptateurs
    }
}
