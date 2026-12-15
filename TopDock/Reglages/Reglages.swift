import CoreGraphics
import Foundation

/// Réglages de la fenêtre Préférences.
///
/// Le décodage est tolérant : une clé absente (réglage ajouté dans une version plus récente) ou une
/// valeur illisible prend sa valeur par défaut, sans faire perdre les autres réglages, et les nombres
/// sont ramenés dans leurs bornes.
struct Reglages: Codable, Equatable, Sendable {
    enum Survol: String, Codable, CaseIterable, Sendable {
        /// Le bureau survolé s'affiche aussitôt (défaut).
        case basculeInstantanee
        /// Rien au survol : seul le clic change de bureau.
        case clicSeulement
    }

    typealias ModeApercus = ReglagesApercus.Mode

    /// Ordre des logos dans une pastille.
    enum OrdreLogos: String, Codable, CaseIterable, Sendable {
        /// La fenêtre la plus récemment utilisée d'abord (défaut).
        case recent
        /// Regroupés par app, dans l'ordre alphabétique des apps (de A à Z, ou de Z à A).
        case parApp
        case parAppInverse
        /// Ordre d'ouverture des fenêtres : la plus ancienne d'abord, ou la plus récente.
        case ouvertureAncienne
        case ouvertureRecente
        /// Ordre personnalisé par app, réglé en glissant les icônes (`DonneesApps.ordre`).
        case personnalise
    }

    /// Quand le fond flou est dessiné sous les pastilles.
    enum FondFlou: String, Codable, CaseIterable, Sendable {
        /// Toujours sous les pastilles (défaut).
        case toujours
        /// Seulement quand les pastilles passent devant les menus ou les icônes.
        case chevauchement
        /// Jamais.
        case jamais
    }

    /// Pastilles montrées dans la barre.
    enum BureauxMontres: String, Codable, CaseIterable, Sendable {
        /// Une pastille par bureau de l'écran (défaut).
        case tous
        /// Celle du bureau courant seule.
        case courant
        /// Celle du bureau courant ; au survol de la barre, les autres apparaissent de part et d'autre,
        /// sans la déplacer.
        case courantPuisTousAuSurvol
    }

    /// Ce que montre la barre.
    enum Contenu: String, Codable, CaseIterable, Sendable {
        /// Une pastille par bureau, avec les icônes de ses fenêtres (défaut).
        case bureauxEtIcones
        /// Les pastilles numérotées, sans icônes.
        case bureauxSeuls
        /// Les icônes des fenêtres en une seule rangée, sans pastilles : comme si toutes les fenêtres de
        /// l'écran étaient sur un même bureau.
        case iconesSeules
    }

    /// Pastilles qui montrent leurs icônes.
    enum IconesDe: String, Codable, CaseIterable, Sendable {
        /// Chaque pastille montre les icônes de son bureau (défaut).
        case tousLesBureaux
        /// Seule la pastille du bureau courant montre ses icônes ; les autres, leur numéro.
        case bureauCourant
    }

    var survol: Survol = .basculeInstantanee
    var extensionAuSurvol = true
    var loupe = true
    /// Taille maximale de la loupe (× la taille d'un logo).
    var agrandissementLoupe: CGFloat = 2
    var largeurMaxPastille: CGFloat = 240
    /// Largeur minimale d'une pastille quand la place ne manque pas ; 0 : automatique (son numéro et une icône).
    var largeurMinPastille: CGFloat = 0
    var bureauxMontres: BureauxMontres = .tous
    /// Pas de pastille pour un bureau vide, sauf ceux qu'on regarde (`BarresController.bureauxCaches`).
    var cacherBureauxVides = false
    /// Bouton « + » au survol, à droite des pastilles, pour créer un bureau.
    var boutonAjout = true
    /// Une seule icône par app et par pastille, avec le nombre de ses fenêtres (`ReunionApps`).
    var regrouperParApp = false
    /// Avec les groupes d'abord : les fenêtres d'une même app réunies aussi à l'intérieur d'un groupe.
    var regrouperDansLesGroupes = false
    /// Fenêtres réduites dans le Dock montrées dans la pastille de leur bureau.
    var fenetresReduites = true
    var fenetresSecondaires: FenetresSecondaires = .dansLeLogo
    /// Clic sur une fenêtre réduite : aller sur son bureau (défaut) ou la rouvrir sans changer de bureau.
    var rouvrirReduite: RouvrirReduite = .suivre
    /// Apps gardées (`BarresController+Gardees`) : montrées toujours ou seulement au survol de la barre,
    /// à part pour celles du bureau courant, des autres bureaux et sans bureau (l'étagère) ; et sans
    /// doublon (une app gardée sur un bureau montré ne se répète pas dans l'étagère).
    var gardeesCourant: VisibiliteGardees = .toujours
    var gardeesAutres: VisibiliteGardees = .toujours
    var gardeesSansBureau: VisibiliteGardees = .toujours
    var gardeesSansDoublon = false
    /// Badges des apps (ceux du Dock) sur leurs icônes : où, et sur quelles icônes (`Reglages+Badges`).
    var badgesApps: PlaceBadges = .non
    var badgesSur: CibleBadges = .toutes
    /// Une app gardée garde sa place même ouverte, selon où sont ses fenêtres (`PorteeOuvertes`).
    var gardeesRestent: PorteeOuvertes = .jamais
    /// Ce qui peut céder (page Importance) : une pastille vide garde la largeur de base (coupé : son numéro
    /// seul, `sansConfort`) ; l'étagère peut passer en « +n », puis se cacher.
    var pastillesConfort = true
    var etagerePlusN = true
    var etagereSeCache = true
    /// Repère sur l'icône de la fenêtre qui a le focus (`SuiviFocus`).
    var repereFocus: RepereFocus = .aucun
    /// Étagère des apps sans fenêtre (`AppsOuvertes`, `DonneesApps.gardees`).
    var appsSansFenetre: AppsSansFenetre = .non
    /// L'étagère cachée au repos, montrée pendant un survol, sauf avec VoiceOver (`etagereMontree`).
    var etagereAuSurvol = false
    /// Opacité des icônes de l'étagère et des icônes placées sans fenêtre ; une app éteinte un peu moins.
    var opaciteEtagere: CGFloat = 0.6
    /// Apps éteintes de l'étagère et icônes placées d'une app éteinte en couleur, plutôt qu'en gris.
    var eteintesEnCouleur = false
    /// Multi-écran : bureaux (unifié : chaque barre montre aussi les pastilles des autres écrans), icônes
    /// seules (unifié : les fenêtres de tous les écrans), étagère (unifié : sur l'écran principal seul).
    var porteeBureaux: PorteeEcrans = .parEcran
    /// Bureaux unifiés : les pastilles des autres écrans n'apparaissent qu'au survol de la barre.
    var autresEcransAuSurvol = false
    var porteeIconesSeules: PorteeEcrans = .parEcran
    var porteeEtagere: PorteeEcrans = .parEcran
    /// Module Actions : geste → action sur un logo et sur une pastille (défaut : l'action habituelle de chaque geste),
    /// et raccourcis globaux par action (`ActionRaccourci.rawValue`), aucun par défaut.
    var actionClicLogo: ActionLogo = .premierPlan
    var actionOptionClicLogo: ActionLogo = .premierPlan
    /// Clic du milieu : fermer, comme un onglet (la fenêtre du logo ; le bureau d'une pastille sans logo).
    var actionClicMilieuLogo: ActionLogo = .fermerFenetre
    var actionClicPastille: ActionPastille = .allerAuBureau
    var actionOptionClicPastille: ActionPastille = .allerAuBureau
    var actionClicMilieuPastille: ActionPastille = .fermerSiVide
    /// Clic tout en haut de la barre (`BarreVue.bandeBureauHaut`) : le bureau, même au-dessus d'un logo.
    /// `margeHautSaufCourant` : sur le bureau courant, ce clic reste celui du logo dessous.
    var margeHautBureau = true
    var margeHautSaufCourant = true
    var raccourcis: [String: Raccourci] = [:]
    /// Module « Focus entre écrans » (`FocusEntreEcrans`) : la souris qui change d'écran donne le focus à
    /// la fenêtre la plus en avant de cet écran, après `delaiFocusEcrans` secondes.
    var focusEntreEcrans = false
    var delaiFocusEcrans: CGFloat = 0
    /// Module « Mission Control » (`IconesMissionControl`, `Reglages+DecodageModules`).
    var iconesMissionControl = false
    var tailleIconesMissionControl: CGFloat = 128
    /// Marge avec les menus et les icônes, puis marge de dernier recours (points).
    var margeNormale: CGFloat = 60
    var margeReduite: CGFloat = 30
    var tailleLogo: CGFloat = 26
    /// Marge entre les dessins de deux icônes d'une pastille (points) : 0, bord à bord ; négative, elles se
    /// chevauchent un peu (`Reglages+Bornes`, `videIcones`).
    var margeIcones: CGFloat = 8
    var contenu: Contenu = .bureauxEtIcones
    /// Ordre d'importance de ce qui prend de la place (voir `ElementImportance`).
    var importance: [ElementImportance] = ElementImportance.ordreStandard
    var iconesDe: IconesDe = .tousLesBureaux
    var ordreLogos: OrdreLogos = .recent
    /// Opacité des logos du bureau affiché ou visité, et des autres bureaux.
    var opaciteLogoActif: CGFloat = 0.82
    var opaciteLogoAutre: CGFloat = 0.45
    /// Bureaux unifiés : opacité des pastilles des autres écrans.
    var opaciteAutresEcrans: CGFloat = 0.6
    var fondFlou: FondFlou = .toujours
    /// Aperçus au survol de la barre (demande l'Enregistrement de l'écran) : les coupe tous.
    var apercus = true
    /// Délai de survol d'un logo avant les miniatures (secondes) ; 0,1 s quand la loupe est active
    /// (`Apercus.delaiLoupe`).
    var delaiApercus: CGFloat = 0.3
    /// Réglages des aperçus du bureau courant (celui de départ pendant un survol), et des autres bureaux.
    var apercusCourant = ReglagesApercus()
    var apercusAutres = ReglagesApercus()
    /// Chaque genre de bureau a ses réglages d'aperçus. Coupé, ceux du bureau courant valent pour tous les
    /// bureaux, et ceux des autres bureaux les suivent (`accorderApercus`).
    var apercusDistincts = false
    /// Logos des bureaux non affichés traités comme ceux du bureau affiché : loupe (si elle est
    /// activée) et clic direct sur la fenêtre. Coupé : un clic sur l'un d'eux va d'abord au bureau.
    var logosAutresBureauxActifs = false
    /// Délais (secondes) : avant d'afficher le bureau survolé (au début d'un survol), avant les
    /// aperçus quand la loupe est active, avant la taille réelle, avant qu'une voisine remplace la
    /// taille réelle, et avant de refermer les aperçus quand la souris les quitte.
    var delaiSurvolPastille: CGFloat = 0
    var delaiApercusLoupe: CGFloat = 0.1
    var delaiTailleReelle: CGFloat = 0.4
    var delaiVoisineReelle: CGFloat = 0.12
    var delaiFermetureApercus: CGFloat = 0.25
    /// Mode sans clic : une pause sur une miniature (`dureeSansClic`, secondes) retient sa fenêtre, et
    /// quitter les aperçus la met au premier plan ; `sansClicMouvement` : seulement en allant vers la
    /// fenêtre en taille réelle ; `sansClicBureau` : la pause sur le fond d'un aperçu de bureau retient
    /// ce bureau, et quitter les aperçus y emmène ; `sansClicBureauSeul` : dans un aperçu de bureau, la
    /// pause retient le bureau où qu'elle soit, jamais une de ses fenêtres.
    var modeSansClic = false
    var dureeSansClic: CGFloat = 0.5
    var sansClicMouvement = false
    var sansClicBureau = false
    var sansClicBureauSeul = false
    /// Glisser une fenêtre sur une pastille l'emporte sur ce bureau.
    var glisserFenetres = true
    /// Glisser-déposer d'un logo dans sa pastille : poubelle, cisaille, dupliquer, grouper sur un autre
    /// logo. Coupé, le clic est traité dès l'appui.
    var glisserDeposer = true
    /// Écrans (identifiants au format des bureaux) où la barre n'est pas affichée. Un écran
    /// branché pour la première fois affiche donc la barre.
    var ecransMasques: Set<String> = []
    var suivreBarreMenus = true
    /// Top Dock reste caché et n'apparaît qu'au bord haut de l'écran, à sa place, comme le Dock
    /// (`MasquageAutomatique`). Un seul réglage pour tous les écrans.
    var masquageAutomatique = false
    /// Recouvrement des menus et des icônes de la barre de menus (`ReglagesZones`).
    var zones = ReglagesZones()
    /// Réglages propres à certains écrans (mêmes identifiants) : un écran absent suit tout (`SurchargesEcran`).
    var surchargesEcrans: [String: SurchargesEcran] = [:]
    /// Réduit au maximum ce que Top Dock consomme (`Reglages+Performance`) : l'app suit `effectifs`.
    var modePerformance = false
    /// Intention de l'utilisateur ; l'état réel est lu par `LancementAuDemarrage`.
    var lancementALOuverture = false
    /// Ouvre la fenêtre des autorisations au démarrage s'il en manque une.
    var autorisationsAuDemarrage = true

    static let standard = Reglages()

    /// Icônes des fenêtres montrées (tout sauf « Bureaux seuls ») ; les montrer avec « Bureaux seuls »
    /// revient à « Bureaux et icônes ».
    var logosAffiches: Bool {
        get { contenu != .bureauxSeuls }
        set {
            if newValue, contenu == .bureauxSeuls {
                contenu = .bureauxEtIcones
            } else if !newValue {
                contenu = .bureauxSeuls
            }
        }
    }

    /// Pastilles des bureaux montrées (tout sauf « Icônes seules ») ; les couper donne « Icônes seules ».
    var bureauxAffiches: Bool {
        get { contenu != .iconesSeules }
        set {
            if newValue, contenu == .iconesSeules {
                contenu = .bureauxEtIcones
            } else if !newValue {
                contenu = .iconesSeules
            }
        }
    }

    /// Une seule pastille hors survol (celle du bureau courant).
    var bureauCourantSeul: Bool {
        get { bureauxMontres != .tous }
        set { bureauxMontres = newValue ? .courant : .tous }
    }

    init() {}

    /// Paramètres de mise en page correspondant à ces réglages.
    var parametres: ParametresMiseEnPage {
        var parametres = ParametresMiseEnPage.standard
        parametres.largeurMaxPastille = max(parametres.largeurMinPastille, largeurMaxPastille)
        parametres.largeurMinVoulue = largeurMinPastille
        parametres.placesParties = zones.parties
        if bureauxMontres != .tous {
            parametres.placesParties.bureaux = nil
        }
        parametres.pastillesConfort = pastillesConfort
        parametres.etagerePlusN = etagerePlusN
        parametres.tailleLogo = tailleLogo
        parametres.ecartLogos = margeIcones - 2 * Self.videIcones * tailleLogo
        // Les grands logos grandissent la pastille (un point de bord en haut et en bas).
        parametres.hauteurPastille = max(parametres.hauteurPastille, tailleLogo + 2)
        parametres.margeNormale = max(0, margeNormale)
        parametres.margeReduite = min(max(0, margeReduite), parametres.margeNormale)
        parametres.sansNumero = contenu == .iconesSeules
        return parametres
    }

    /// Réglages des aperçus d'un bureau, selon qu'il est le bureau courant ou non (les mêmes pour tous sans
    /// `apercusDistincts`).
    func reglagesApercus(courant: Bool) -> ReglagesApercus {
        courant || !apercusDistincts ? apercusCourant : apercusAutres
    }

    /// Aperçus permis sur un bureau, selon qu'il est le bureau courant ou non.
    func apercusPermis(courant: Bool) -> Bool {
        let profil = reglagesApercus(courant: courant)
        // Le bureau en miniature se passe des logos.
        return apercus && profil.actifs && (logosAffiches || profil.mode == .bureau)
    }

    /// Vrai si la barre doit être affichée sur cet écran.
    func barreAffichee(sur ecran: String) -> Bool {
        !ecransMasques.contains(ecran)
    }

    /// Bornes proposées dans les Préférences.
    static let bornesLargeurMax: ClosedRange<CGFloat> = 60 ... 400
    /// 0 : automatique ; au-delà, jamais plus que la largeur maximale (`bornes()`).
    static let bornesLargeurMin: ClosedRange<CGFloat> = 0 ... 400
    static let bornesTailleLogo: ClosedRange<CGFloat> = 16 ... 40
    static let bornesMargeIcones: ClosedRange<CGFloat> = -8 ... 16
    static let bornesDelaiFocusEcrans: ClosedRange<CGFloat> = 0 ... 0.5
    static let bornesLoupe: ClosedRange<CGFloat> = 1.2 ... 3
    static let bornesMargeNormale: ClosedRange<CGFloat> = 20 ... 100
    static let bornesMargeReduite: ClosedRange<CGFloat> = 0 ... 60
    static let bornesOpacite: ClosedRange<CGFloat> = 0.2 ... 1
    static let bornesDelaiApercus: ClosedRange<CGFloat> = 0 ... 1
    static let bornesDelaiSurvolPastille: ClosedRange<CGFloat> = 0 ... 0.6
    static let bornesDelaiTailleReelle: ClosedRange<CGFloat> = 0.1 ... 2

    // MARK: Décodage tolérant

    enum CodingKeys: String, CodingKey {
        case survol, extensionAuSurvol, loupe, agrandissementLoupe, largeurMaxPastille, bureauxMontres, boutonAjout
        case cacherBureauxVides, largeurMinPastille
        case margeNormale, margeReduite, tailleLogo, contenu, importance, iconesDe, ordreLogos
        case opaciteLogoActif, opaciteLogoAutre, fondFlou, apercus, delaiApercus
        case apercusCourant, apercusAutres, apercusDistincts, logosAutresBureauxActifs
        case delaiSurvolPastille, delaiApercusLoupe, delaiTailleReelle, delaiVoisineReelle, delaiFermetureApercus
        case modeSansClic, dureeSansClic, sansClicMouvement, sansClicBureau, sansClicBureauSeul
        case glisserFenetres, glisserDeposer, regrouperParApp, repereFocus, appsSansFenetre
        case margeIcones, opaciteAutresEcrans, regrouperDansLesGroupes, focusEntreEcrans, delaiFocusEcrans
        case iconesMissionControl, tailleIconesMissionControl
        case fenetresReduites, rouvrirReduite, gardeesCourant, gardeesAutres, gardeesSansBureau, gardeesSansDoublon
        case fenetresSecondaires
        case badgesApps, badgesSur, gardeesRestent, pastillesConfort, etagerePlusN, etagereSeCache
        case ecransMasques, suivreBarreMenus, masquageAutomatique, surchargesEcrans, porteeBureaux, porteeIconesSeules
        case porteeEtagere, etagereAuSurvol, opaciteEtagere, eteintesEnCouleur, autresEcransAuSurvol
        case actionClicLogo, actionOptionClicLogo
        // Clés du clic du milieu renommées quand il a reçu ses actions par défaut (fermer) : sous l'ancienne
        // clé, « Rien » était le défaut, que rien ne distingue d'un choix (`clicMilieuAncien`).
        case actionClicMilieuLogo = "clicMilieuLogo"
        case actionClicPastille, actionOptionClicPastille
        case actionClicMilieuPastille = "clicMilieuPastille"
        case raccourcis
        case margeHautBureau, margeHautSaufCourant
        case modePerformance, lancementALOuverture, autorisationsAuDemarrage, zones
    }

    init(from decoder: Decoder) throws {
        let conteneur = try decoder.container(keyedBy: CodingKeys.self)
        // Valeur enregistrée, ou celle par défaut si elle manque ou ne se lit pas.
        func lire<T: Decodable>(_ cle: CodingKeys, _ defaut: T) -> T {
            (try? conteneur.decodeIfPresent(T.self, forKey: cle)) ?? defaut
        }
        let defaut = Reglages.standard
        survol = lire(.survol, defaut.survol)
        extensionAuSurvol = lire(.extensionAuSurvol, defaut.extensionAuSurvol)
        loupe = lire(.loupe, defaut.loupe)
        agrandissementLoupe = lire(.agrandissementLoupe, defaut.agrandissementLoupe)
        largeurMaxPastille = lire(.largeurMaxPastille, defaut.largeurMaxPastille)
        largeurMinPastille = lire(.largeurMinPastille, defaut.largeurMinPastille)
        // Ancien format : « Bureaux montrés » était un booléen.
        let courantSeul = (try? decoder.container(keyedBy: ClesAnciennes.self))
            .flatMap { try? $0.decodeIfPresent(Bool.self, forKey: .bureauCourantSeul) }
        bureauxMontres = lire(.bureauxMontres, courantSeul == true ? .courant : defaut.bureauxMontres)
        cacherBureauxVides = lire(.cacherBureauxVides, defaut.cacherBureauxVides)
        boutonAjout = lire(.boutonAjout, defaut.boutonAjout)
        margeNormale = lire(.margeNormale, defaut.margeNormale)
        margeReduite = lire(.margeReduite, defaut.margeReduite)
        tailleLogo = lire(.tailleLogo, defaut.tailleLogo)
        // Ancien format : « Afficher les logos » était un booléen.
        let logos = (try? decoder.container(keyedBy: ClesAnciennes.self))
            .flatMap { try? $0.decodeIfPresent(Bool.self, forKey: .logosAffiches) }
        contenu = lire(.contenu, logos == false ? .bureauxSeuls : defaut.contenu)
        importance = ElementImportance.complet(lire(.importance, defaut.importance))
        iconesDe = lire(.iconesDe, defaut.iconesDe)
        ordreLogos = lire(.ordreLogos, defaut.ordreLogos)
        opaciteLogoActif = lire(.opaciteLogoActif, defaut.opaciteLogoActif)
        opaciteLogoAutre = lire(.opaciteLogoAutre, defaut.opaciteLogoAutre)
        fondFlou = lire(.fondFlou, defaut.fondFlou)
        lireModules(conteneur, decoder, defaut: defaut)
        apercus = lire(.apercus, defaut.apercus)
        delaiApercus = lire(.delaiApercus, defaut.delaiApercus)
        let anciens = (try? decoder.container(keyedBy: ClesAnciennes.self)).map(Self.apercusAnciens)
        apercusCourant = lire(.apercusCourant, anciens?.courant ?? defaut.apercusCourant)
        apercusAutres = lire(.apercusAutres, anciens?.autres ?? defaut.apercusAutres)
        reprendreApercus(decoder)
        logosAutresBureauxActifs = lire(.logosAutresBureauxActifs, defaut.logosAutresBureauxActifs)
        delaiSurvolPastille = lire(.delaiSurvolPastille, defaut.delaiSurvolPastille)
        delaiApercusLoupe = lire(.delaiApercusLoupe, defaut.delaiApercusLoupe)
        delaiTailleReelle = lire(.delaiTailleReelle, defaut.delaiTailleReelle)
        delaiVoisineReelle = lire(.delaiVoisineReelle, defaut.delaiVoisineReelle)
        delaiFermetureApercus = lire(.delaiFermetureApercus, defaut.delaiFermetureApercus)
        lireSansClic(conteneur, defaut: defaut)
        glisserFenetres = lire(.glisserFenetres, defaut.glisserFenetres)
        glisserDeposer = lire(.glisserDeposer, defaut.glisserDeposer)
        ecransMasques = lire(.ecransMasques, defaut.ecransMasques)
        suivreBarreMenus = lire(.suivreBarreMenus, defaut.suivreBarreMenus)
        surchargesEcrans = lire(.surchargesEcrans, defaut.surchargesEcrans)
        lancementALOuverture = lire(.lancementALOuverture, defaut.lancementALOuverture)
        autorisationsAuDemarrage = lire(.autorisationsAuDemarrage, defaut.autorisationsAuDemarrage)
        self = bornes()
    }

    /// Clés des anciens formats : mêmes réglages d'aperçus pour tous les bureaux, « Bureaux montrés »
    /// en booléen.
    private enum ClesAnciennes: String, CodingKey {
        case apercuTailleReelle, apercusBureauAffiche, apercusAutresBureaux, modeApercus
        case ecarterFenetres
        case bureauCourantSeul, logosAffiches
    }

    /// Réglages d'aperçus d'un ancien format, recopiés pour les deux genres de bureaux.
    private static func apercusAnciens(
        _ conteneur: KeyedDecodingContainer<ClesAnciennes>
    ) -> (courant: ReglagesApercus, autres: ReglagesApercus) {
        func lire<T: Decodable>(_ cle: ClesAnciennes) -> T? {
            try? conteneur.decodeIfPresent(T.self, forKey: cle)
        }
        var profil = ReglagesApercus()
        profil.tailleReelle = lire(.apercuTailleReelle) ?? profil.tailleReelle
        profil.mode = lire(.modeApercus) ?? profil.mode
        profil.ecarter = lire(.ecarterFenetres) ?? profil.ecarter
        var courant = profil
        var autres = profil
        courant.actifs = lire(.apercusBureauAffiche) ?? true
        autres.actifs = lire(.apercusAutresBureaux) ?? true
        return (courant, autres)
    }
}

// MARK: - Modules de la refonte

extension Reglages {
    /// Portée d'une fonction sur plusieurs écrans : chaque barre pour son écran, ou toutes ensemble.
    enum PorteeEcrans: String, Codable, CaseIterable, Sendable {
        case parEcran, unifie
    }

    /// Apps sans fenêtre dans l'étagère, au bout de la barre.
    enum AppsSansFenetre: String, Codable, CaseIterable, Sendable {
        case non, ouvertes, ouvertesEtGardees
    }

    /// Réglages des modules ajoutés depuis la refonte (même décodage tolérant).
    private mutating func lireModules(
        _ conteneur: KeyedDecodingContainer<CodingKeys>,
        _ decoder: Decoder,
        defaut: Reglages
    ) {
        func lire<T: Decodable>(_ cle: CodingKeys, _ valeur: T) -> T {
            (try? conteneur.decodeIfPresent(T.self, forKey: cle)) ?? valeur
        }
        modePerformance = lire(.modePerformance, defaut.modePerformance)
        masquageAutomatique = lire(.masquageAutomatique, defaut.masquageAutomatique)
        regrouperParApp = lire(.regrouperParApp, defaut.regrouperParApp)
        regrouperDansLesGroupes = lire(.regrouperDansLesGroupes, defaut.regrouperDansLesGroupes)
        // Ancienne « marge » (écart entre les cadres des logos, 3 pt par défaut) : reprise avec le même rendu
        // pour des réglages déjà enregistrés (ils ont toujours la taille des logos).
        let ancienEcart = Self.ecartIconesAncien(decoder) ?? (conteneur.contains(.tailleLogo) ? 3 : nil)
        margeIcones = lire(
            .margeIcones,
            ancienEcart.map { $0 + 2 * Self.videIcones * tailleLogo } ?? defaut.margeIcones
        )
        opaciteAutresEcrans = lire(.opaciteAutresEcrans, defaut.opaciteAutresEcrans)
        focusEntreEcrans = lire(.focusEntreEcrans, defaut.focusEntreEcrans)
        fenetresReduites = lire(.fenetresReduites, defaut.fenetresReduites)
        fenetresSecondaires = lire(.fenetresSecondaires, defaut.fenetresSecondaires)
        rouvrirReduite = lire(.rouvrirReduite, defaut.rouvrirReduite)
        gardeesCourant = lire(.gardeesCourant, defaut.gardeesCourant)
        gardeesAutres = lire(.gardeesAutres, defaut.gardeesAutres)
        gardeesSansBureau = lire(.gardeesSansBureau, defaut.gardeesSansBureau)
        gardeesSansDoublon = lire(.gardeesSansDoublon, defaut.gardeesSansDoublon)
        badgesApps = lire(.badgesApps, defaut.badgesApps)
        badgesSur = lire(.badgesSur, defaut.badgesSur)
        gardeesRestent = lire(.gardeesRestent, defaut.gardeesRestent)
        pastillesConfort = lire(.pastillesConfort, defaut.pastillesConfort)
        etagerePlusN = lire(.etagerePlusN, defaut.etagerePlusN)
        etagereSeCache = lire(.etagereSeCache, defaut.etagereSeCache)
        delaiFocusEcrans = lire(.delaiFocusEcrans, defaut.delaiFocusEcrans)
        lireMissionControl(conteneur, defaut: defaut)
        repereFocus = lire(.repereFocus, defaut.repereFocus)
        appsSansFenetre = lire(.appsSansFenetre, defaut.appsSansFenetre)
        etagereAuSurvol = lire(.etagereAuSurvol, defaut.etagereAuSurvol)
        opaciteEtagere = lire(.opaciteEtagere, defaut.opaciteEtagere)
        eteintesEnCouleur = lire(.eteintesEnCouleur, defaut.eteintesEnCouleur)
        // Ancien réglage « Fenêtres de l'app montrées » (une seule dimension) : repris s'il est seul.
        porteeBureaux = lire(.porteeBureaux, defaut.porteeBureaux)
        autresEcransAuSurvol = lire(.autresEcransAuSurvol, defaut.autresEcransAuSurvol)
        porteeIconesSeules = lire(.porteeIconesSeules, defaut.porteeIconesSeules)
        porteeEtagere = lire(.porteeEtagere, defaut.porteeEtagere)
        actionClicLogo = lire(.actionClicLogo, defaut.actionClicLogo)
        actionOptionClicLogo = lire(.actionOptionClicLogo, defaut.actionOptionClicLogo)
        let ancienClic = Self.clicMilieuAncien(decoder)
        actionClicMilieuLogo = lire(.actionClicMilieuLogo, ancienClic.logo ?? defaut.actionClicMilieuLogo)
        actionClicPastille = lire(.actionClicPastille, defaut.actionClicPastille)
        actionOptionClicPastille = lire(.actionOptionClicPastille, defaut.actionOptionClicPastille)
        actionClicMilieuPastille =
            lire(.actionClicMilieuPastille, ancienClic.pastille ?? defaut.actionClicMilieuPastille)
        margeHautBureau = lire(.margeHautBureau, defaut.margeHautBureau)
        margeHautSaufCourant = lire(.margeHautSaufCourant, defaut.margeHautSaufCourant)
        raccourcis = lire(.raccourcis, defaut.raccourcis)
        zones = lire(.zones, defaut.zones)
    }
}
