import AppKit
import Combine
import CoreGraphics

/// Un écran tel que les Préférences le présentent.
struct EcranNomme: Equatable, Identifiable, Sendable {
    /// Identifiant au format des bureaux (voir `Ecran.identifiant`).
    let id: String
    let nom: String
    /// Largeur de l'écran, en points.
    var largeur: CGFloat = 1920
    /// Écran principal : celui de l'étagère unifiée.
    var principal = false
}

/// État de la fenêtre Préférences, recréé à chaque ouverture à partir des réglages du coordinateur.
///
/// Les changements sont transmis aussitôt, sauf pendant qu'un curseur est tiré : ils sont alors
/// regroupés et transmis quand on le lâche (une seule mise en page, un seul enregistrement).
@MainActor
final class ModelePreferences: ObservableObject {
    @Published var reglages: Reglages {
        didSet {
            if reglages != oldValue, !retablissement {
                // Un autre changement après un rétablissement : l'annuler défairait aussi celui-ci.
                avantRetablissement = nil
            }
            guard reglages != oldValue, !enEdition, !reprise else { return }
            changement(reglages)
        }
    }

    /// Réglages d'avant le dernier rétablissement, tant qu'on peut l'annuler (rien n'a changé depuis).
    @Published private(set) var avantRetablissement: Reglages?
    /// Vrai pendant un rétablissement ou son annulation.
    private var retablissement = false

    /// Vrai pendant `reprendre` : les réglages viennent d'ailleurs, rien n'est renvoyé.
    private var reprise = false

    /// Module montré à droite de la barre latérale.
    @Published var moduleChoisi: Module = .general

    /// Remet un module (et ses enfants) à ses réglages par défaut ; `annulerRetablissement` le défait.
    func reinitialiser(_ module: Module) {
        remplacerEnRetablissant(module.reinitialiser(reglages))
    }

    /// Remet tous les modules à leurs réglages par défaut (sauf le lancement à l'ouverture de session).
    func toutReinitialiser() {
        remplacerEnRetablissant(Module.toutReinitialiser(reglages))
    }

    /// Défait le dernier rétablissement.
    func annulerRetablissement() {
        guard let avant = avantRetablissement else { return }
        retablissement = true
        reglages = avant
        retablissement = false
        avantRetablissement = nil
    }

    private func remplacerEnRetablissant(_ nouveaux: Reglages) {
        guard nouveaux != reglages else { return }
        let avant = reglages
        retablissement = true
        reglages = nouveaux
        retablissement = false
        avantRetablissement = avant
    }

    /// Écran dont on personnalise les réglages (`ModelePreferences+Surcharges`) ; `nil` : le premier.
    @Published var ecranPersonnalise: String?
    /// Page « Position dans la barre » : écran réglé (`nil` : tous les écrans).
    @Published var ecranPosition: String?

    /// Réglages d'aperçus montrés : ceux des autres bureaux, sinon ceux du bureau courant.
    @Published var apercusAutresMontres = false

    /// Réglages d'aperçus montrés dans les Préférences.
    var cheminApercus: WritableKeyPath<Reglages, ReglagesApercus> {
        autresBureauxPossibles && apercusAutresMontres ? \.apercusAutres : \.apercusCourant
    }

    /// Recopie les réglages d'aperçus montrés sur l'autre genre de bureaux.
    func copierApercus() {
        if apercusAutresMontres {
            reglages.apercusCourant = reglages.apercusAutres
        } else {
            reglages.apercusAutres = reglages.apercusCourant
        }
    }

    /// État réel du lancement à l'ouverture de session (l'intention est dans `reglages`).
    @Published private(set) var etatLancement: EtatLancement
    /// Dernière erreur de `SMAppService`, affichée sous l'interrupteur.
    @Published var erreurLancement: String?

    /// Écrans branchés, relus quand ils changent (fenêtre restée ouverte).
    @Published private(set) var ecrans: [EcranNomme]
    private let changement: (Reglages) -> Void
    private let lireEtatLancement: () -> EtatLancement
    let ouvrirReglagesLancement: () -> Void
    /// Enregistrement de l'écran accordé (sinon : pas d'aperçus), relu à l'activation de la fenêtre.
    @Published private(set) var ecranAutorise: Bool
    private let lireEcranAutorise: () -> Bool
    let ouvrirAutorisations: () -> Void
    /// Raccourcis « Déplacer d’un Space vers la gauche / la droite » de macOS (relus à l'activation de
    /// la fenêtre).
    @Published private(set) var raccourcisBureaux: RaccourcisEspaces
    private let lireRaccourcisBureaux: () -> RaccourcisEspaces
    private let ouvrirAdresse: (URL) -> Void
    /// Créer et fermer un bureau constatés indisponibles sur cette version de macOS (relu à
    /// l'activation de la fenêtre).
    @Published private(set) var bureauxIndisponibles: Bool
    private let lireBureauxIndisponibles: () -> Bool
    private let oublierBureauxIndisponibles: () -> Void
    /// Les API privées de SkyLight manquent sur ce macOS : aucun bureau n'est lu (mode réduit).
    let bureauxIllisibles: Bool
    /// Mises à jour par Sparkle ; `nil` tant que la publication n'est pas configurée (pas de section).
    private let misesAJour: GestionMisesAJour?
    /// Vérification automatique des mises à jour, transmise aussitôt à Sparkle (qui la garde).
    @Published var verificationAutomatique: Bool {
        didSet {
            guard verificationAutomatique != oldValue else { return }
            misesAJour?.verificationAutomatique = verificationAutomatique
        }
    }

    /// Vrai pendant qu'un curseur est tiré.
    var enEdition = false {
        didSet {
            if !oldValue, enEdition {
                avantEdition = reglages
            }
            if oldValue, !enEdition {
                appliquerRepriseEnAttente()
                changement(reglages)
            }
        }
    }

    /// Réglages au début de l'édition, et ceux repris d'ailleurs pendant l'édition (appliqués à sa fin).
    private var avantEdition: Reglages?
    private var repriseEnAttente: Reglages?
    /// Ordre personnalisé et apps gardées (données, pas réglages : « Oublier… » à part).
    let apps: DonneesApps?
    private var observationApps: UUID?

    init(
        reglages: Reglages,
        ecrans: [EcranNomme],
        lireEtatLancement: @escaping () -> EtatLancement,
        ouvrirReglagesLancement: @escaping () -> Void,
        changement: @escaping (Reglages) -> Void,
        lireEcranAutorise: @escaping () -> Bool = { true },
        ouvrirAutorisations: @escaping () -> Void = {},
        lireRaccourcisBureaux: @escaping () -> RaccourcisEspaces = { .parDefaut },
        ouvrirAdresse: @escaping (URL) -> Void = { NSWorkspace.shared.open($0) },
        lireBureauxIndisponibles: @escaping () -> Bool = { false },
        reessayerBureaux: @escaping () -> Void = {},
        misesAJour: GestionMisesAJour? = nil,
        bureauxIllisibles: Bool = false,
        apps: DonneesApps? = nil
    ) {
        self.apps = apps
        self.bureauxIllisibles = bureauxIllisibles
        self.misesAJour = misesAJour
        verificationAutomatique = misesAJour?.verificationAutomatique ?? false
        self.lireBureauxIndisponibles = lireBureauxIndisponibles
        oublierBureauxIndisponibles = reessayerBureaux
        bureauxIndisponibles = lireBureauxIndisponibles()
        self.ouvrirAdresse = ouvrirAdresse
        self.reglages = reglages
        self.ecrans = ecrans
        self.lireEtatLancement = lireEtatLancement
        self.ouvrirReglagesLancement = ouvrirReglagesLancement
        self.changement = changement
        self.lireEcranAutorise = lireEcranAutorise
        ecranAutorise = lireEcranAutorise()
        self.ouvrirAutorisations = ouvrirAutorisations
        self.lireRaccourcisBureaux = lireRaccourcisBureaux
        raccourcisBureaux = lireRaccourcisBureaux()
        etatLancement = lireEtatLancement()
        observationApps = apps?.observer { [weak self] in self?.objectWillChange.send() }
    }

    isolated deinit {
        observationApps.map { apps?.oublier(observateur: $0) }
    }

    /// « Oublier l'ordre personnalisé… » confirmé.
    func oublierOrdre() {
        apps?.oublierOrdre()
    }

    /// « Importer les apps du Dock » : ses apps (`persistent-apps`) rejoignent les apps gardées ; rend le
    /// nombre d'apps ajoutées.
    @discardableResult
    func importerAppsDuDock() -> Int {
        apps?.importer(AppsDuDock.lire()) ?? 0
    }

    /// Raccourcis refusés par macOS (déjà pris par une autre app), relus à chaque affichage.
    var raccourcisRefuses: () -> Set<String> = { [] }
    /// Place de chaque partie de la barre d'un écran (`nil` : un écran qui suit le général), relue à chaque affichage.
    var lireParties: (String?) -> [PartieBarre: EtatPartie] = { _ in [:] }
    /// Enregistre un rapport dans `~/Library/Logs/Top Dock` (`nil` dans les tests : pas de bouton).
    var enregistrerRapport: (() -> URL?)?

    /// « Oublier les icônes placées… » confirmé.
    func oublierIconesPlacees() {
        apps?.oublierPlacees()
    }

    /// « Oublier les apps gardées… » confirmé.
    func oublierAppsGardees() {
        apps?.oublierGardees()
    }

    /// Réglages changés ailleurs (fenêtre Autorisations) pendant que celle-ci est ouverte : le modèle les
    /// reprend, pour qu'un changement fait ici n'écrase pas ceux d'ailleurs (`autorisationsAuDemarrage`).
    /// Un curseur tiré garde sa valeur.
    func reprendre(_ actuels: Reglages) {
        guard actuels != reglages else { return }
        guard !enEdition else {
            // Le curseur tiré garde sa valeur ; la reprise attend la fin de l'édition.
            repriseEnAttente = actuels
            return
        }
        reprise = true
        reglages = actuels
        reprise = false
    }

    /// Fin de l'édition : les réglages repris d'ailleurs entre-temps sont appliqués, sauf ceux que
    /// l'édition a changés.
    private func appliquerRepriseEnAttente() {
        defer {
            repriseEnAttente = nil
            avantEdition = nil
        }
        guard let ailleurs = repriseEnAttente, let avant = avantEdition else { return }
        reprise = true
        reglages = Self.fusionner(avant: avant, edites: reglages, ailleurs: ailleurs)
        reprise = false
    }

    /// Chaque réglage changé par l'édition (`avant` → `edites`) garde sa valeur éditée ; les autres
    /// prennent celle d'`ailleurs`. Pur (par l'encodage des réglages, champ par champ).
    static func fusionner(avant: Reglages, edites: Reglages, ailleurs: Reglages) -> Reglages {
        guard let avantLu = dictionnaire(avant), let editesLu = dictionnaire(edites),
              var fusion = dictionnaire(ailleurs)
        else {
            return edites
        }
        for (cle, valeur) in editesLu where !(avantLu[cle].map { valeur.isEqual($0) } ?? false) {
            fusion[cle] = valeur
        }
        guard let donnees = try? JSONSerialization.data(withJSONObject: fusion),
              let resultat = try? JSONDecoder().decode(Reglages.self, from: donnees)
        else {
            return edites
        }
        return resultat
    }

    private static func dictionnaire(_ reglages: Reglages) -> [String: NSObject]? {
        guard let donnees = try? JSONEncoder().encode(reglages) else { return nil }
        return (try? JSONSerialization.jsonObject(with: donnees)) as? [String: NSObject]
    }

    /// Écrans branchés ou débranchés pendant que la fenêtre est ouverte.
    func actualiserEcrans(_ nouveaux: [EcranNomme]) {
        guard nouveaux != ecrans else { return }
        ecrans = nouveaux
    }

    /// Relit ce qui a pu changer dans les Réglages Système (à l'activation de la fenêtre).
    func actualiser() {
        actualiserLancement()
        let autorise = lireEcranAutorise()
        if autorise != ecranAutorise {
            ecranAutorise = autorise
        }
        let raccourcis = lireRaccourcisBureaux()
        if raccourcis != raccourcisBureaux {
            raccourcisBureaux = raccourcis
        }
        let indisponibles = lireBureauxIndisponibles()
        if indisponibles != bureauxIndisponibles {
            bureauxIndisponibles = indisponibles
        }
        if let automatique = misesAJour?.verificationAutomatique, automatique != verificationAutomatique {
            verificationAutomatique = automatique
        }
    }

    /// Vrai si les mises à jour sont configurées : la section « Mises à jour » s'affiche.
    var misesAJourDisponibles: Bool {
        misesAJour != nil
    }

    /// « Rechercher maintenant… » : Sparkle affiche sa fenêtre.
    func rechercherMisesAJour() {
        misesAJour?.rechercher()
    }

    /// « Réessayer » : le constat est oublié, la prochaine création ou fermeture repasse par Mission
    /// Control.
    func reessayerBureaux() {
        oublierBureauxIndisponibles()
        bureauxIndisponibles = lireBureauxIndisponibles()
    }

    /// Pourquoi glisser une fenêtre sur une pastille est sans effet, si c'est activé mais impossible.
    var raisonGlissementInactif: String? {
        guard reglages.glisserFenetres, !raccourcisBureaux.utilisables else { return nil }
        // Intitulés de macOS 27 en français, lus dans les ressources de Réglages Système
        // (KeyboardSettings.appex, DefaultShortcutsTable et Localizable).
        return String(localized: """
        Sans effet : les raccourcis « Déplacer d’un Space vers la gauche » et « Déplacer d’un Space \
        vers la droite » sont désactivés dans Réglages Système > Clavier > Raccourcis clavier… > \
        Mission Control.
        """, comment: "Quote the shortcut and System Settings names as macOS shows them in the target language.")
    }

    /// Ouvre le panneau Clavier de Réglages Système.
    func ouvrirReglagesClavier() {
        guard let adresse = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") else {
            return
        }
        ouvrirAdresse(adresse)
    }

    /// Relit l'état du lancement (il a pu changer dans les Réglages Système).
    func actualiserLancement() {
        let etat = lireEtatLancement()
        if etat != etatLancement {
            etatLancement = etat
        }
    }

    /// Phrase à afficher sous l'interrupteur quand l'état réel ne suit pas l'intention.
    var explicationLancement: String? {
        switch (reglages.lancementALOuverture, etatLancement) {
        case (_, .aApprouver):
            String(localized: "En attente de votre accord dans Réglages Système > Général > Ouverture.")
        case (true, .inactif):
            String(localized: "Désactivé dans Réglages Système > Général > Ouverture.")
        case (false, .actif):
            String(localized: "Toujours activé dans Réglages Système > Général > Ouverture.")
        case (false, .inactif), (true, .actif):
            nil
        }
    }

    /// Pourquoi les aperçus ne s'affichent pas, s'ils sont activés mais inactifs.
    var raisonApercusInactifs: String? {
        guard reglages.apercus else { return nil }
        if !ecranAutorise {
            return String(localized: "Inactifs : l'autorisation Enregistrement de l'écran manque.")
        }
        if !apercusMontresPossibles, reglages[keyPath: cheminApercus].actifs {
            return String(localized: "Inactifs : les icônes des fenêtres sont masquées.")
        }
        return nil
    }

    /// Des aperçus peuvent s'ouvrir sur le bureau courant ou sur les autres.
    var apercusQuelquePart: Bool {
        reglages.apercusPermis(courant: true) || reglages.apercusPermis(courant: false)
    }

    /// Réglages qui se contredisent pour les aperçus, s'il y en a : aperçus des autres bureaux alors que
    /// leurs logos ne réagissent pas (pas de loupe, un clic va d'abord au bureau), ou aucun aperçu.
    var incoherenceApercus: String? {
        let reglages = reglages
        guard reglages.apercus, reglages.logosAffiches else { return nil }
        if !reglages.apercusCourant.actifs, !reglages.apercusAutres.actifs {
            return String(localized: "Aucun aperçu : ni sur le bureau courant, ni sur les autres.")
        }
        if reglages.apercusAutres.actifs, reglages.apercusAutres.mode == .bureau,
           reglages.survol == .basculeInstantanee
        {
            return String(localized: """
            Le survol d'une pastille affiche déjà son bureau en grand : le bureau en miniature sert surtout \
            avec « Rien (clic seulement) ».
            """)
        }
        guard logosAutresBureauxInertes else { return nil }
        return String(localized: """
        Les aperçus des autres bureaux s'ouvrent, mais leurs icônes ne réagissent pas : un clic va d'abord \
        au bureau.
        """)
    }

    /// Avec « Rien (clic seulement) », les logos des autres bureaux ont des aperçus mais ni loupe ni
    /// clic direct : l'incohérence que l'on peut corriger d'un bouton.
    var logosAutresBureauxInertes: Bool {
        let reglages = reglages
        return reglages.survol == .clicSeulement && reglages.apercusAutres.actifs
            && reglages.apercusAutres.mode == .fenetres && !reglages.logosAutresBureauxActifs
    }

    /// Affichage de la barre sur un écran, pour un interrupteur.
    func barreAffichee(sur ecran: String) -> Bool {
        reglages.barreAffichee(sur: ecran)
    }

    func afficherBarre(_ affichee: Bool, sur ecran: String) {
        if affichee {
            reglages.ecransMasques.remove(ecran)
        } else {
            reglages.ecransMasques.insert(ecran)
        }
    }
}

// MARK: - Aperçus

extension ModelePreferences {
    /// Une rangée d'icônes seules n'a pas de pastilles : ni autres bureaux à part, ni bureau de la pastille.
    var autresBureauxPossibles: Bool {
        reglages.contenu != .iconesSeules
    }

    /// Autres bureaux montrés, mais rien d'eux n'apparaît dans la barre, même au survol.
    var autresBureauxInvisibles: Bool {
        guard autresBureauxPossibles, apercusAutresMontres else { return false }
        return reglages.apercusAutres.mode == .bureau
            ? reglages.manquePartout(pour: .bureauxDeLEcran, ecrans: ecrans.map(\.id)) != nil
            && reglages.bureauxMontres == .courant
            : reglages.manquePartout(pour: .bureauxDeLEcran, ecrans: ecrans.map(\.id)) != nil
    }

    /// Aperçus possibles pour le genre de bureau montré.
    var apercusMontresPossibles: Bool {
        reglages.apercusPermisQuelquePart(courant: !(autresBureauxPossibles && apercusAutresMontres))
    }
}
