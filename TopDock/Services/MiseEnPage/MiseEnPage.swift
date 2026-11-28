import AppKit

/// Mesure les menus de l'app affichée et les icônes de droite de chaque écran (API d'accessibilité)
/// et donne la place disponible pour les pastilles.
///
/// La disposition elle-même est une fonction
/// pure : voir `ParametresMiseEnPage.disposer`.
///
/// Hors survol, la barre doit toujours tenir dans la place libre : quand
/// une mesure est impossible ou douteuse, la place retenue est celle qui ne recouvre rien (largeur par
/// défaut, estimation d'après les titres des menus, borne de l'icône de Top Dock), jamais une place
/// plus grande que la vraie.
@MainActor
final class MiseEnPage: ServiceMiseEnPage {
    var parametres: ParametresMiseEnPage

    /// Largeur occupée par les menus de l'app, par écran.
    private(set) var finMenus: [String: CGFloat] = [:]
    /// App dont les menus sont affichés sur chaque écran (le fond de sa barre n'est pas une icône).
    private(set) var appsDesMenus: [String: pid_t] = [:]
    private(set) var ecranActif: String?
    private(set) var clavierAilleurs = false

    /// Cadre (repère d'AppKit) de l'icône de Top Dock dans la barre de menus, si elle est affichée.
    /// Tout ce qui est à sa droite est une icône : c'est une borne sûre de la largeur des icônes, même
    /// sans Accessibilité et même sous la barre étendue.
    var cadreIconeTopDock: (() -> CGRect?)?
    /// Cadres des barres de Top Dock non étendues, en coordonnées du haut (`nil` pendant un survol) :
    /// une icône collée à l'une d'elles a pu pousser dessous.
    var cadresBarres: (() -> [CGRect]?)?
    /// Écrans dont la barre de menus est cachée : rien à y sonder, l'accessibilité y lit les fenêtres.
    var barresMenusCachees: () -> Set<String> = { [] }
    /// Processus de Top Dock (remplacé dans les tests) : au premier plan, ses réglages sont devant.
    var pidTopDock = ProcessInfo.processInfo.processIdentifier

    /// Sans mesure possible d'un côté, on réserve une place raisonnable.
    static let finMenusParDefaut: CGFloat = 450
    static let debutIconesParDefaut: CGFloat = 450
    /// Mode réduit (sans Accessibilité) : place prudente de chaque côté, au moins 40 % de l'écran.
    static let partReduite: CGFloat = 0.4
    /// Suites de mesure au plus, rapprochées (50 ms), tant qu'un écran n'a eu aucune mesure complète.
    static let suitesDemarrage = 40

    /// Appelé quand une sonde des icônes s'est arrêtée au plafond : la suite est à relancer bientôt,
    /// au tour suivant (le travail est réparti sur plusieurs tours du fil principal). Cinq fois de suite au plus
    /// (`suitesDemarrage` tant qu'un écran n'a eu aucune mesure complète).
    var suiteDeMesure: (() -> Void)?
    /// Dernière largeur complète des icônes de chaque écran, gardée d'un lancement à l'autre.
    var memoireIcones = MemoireIcones.aucune {
        didSet { souvenirsIcones = memoireIcones.lire() }
    }

    private var souvenirsIcones: [String: CGFloat] = [:]
    /// Écrans à encoche : vrai si la rangée est à droite de l'encoche.
    private var cotesEncoche: [String: Bool] = [:]
    private var suites = 0
    /// Mesure écartée (Mission Control ou App Exposé affiché) : relié par `DeclencheursMesures.demarrer`.
    var mesureEcartee: ((_ menus: Bool, _ icones: Bool) -> Void)?

    let icones: MesureIcones
    private let accessibilite: AccessibiliteSysteme
    private let fenetres: FenetresSysteme
    private let ecrans: EcransSysteme
    private let evenements: Evenements
    /// Dernière borne vue sans Accessibilité (un changement redispose les barres).
    private var borneSansAccessibilite: CGFloat?

    init(
        parametres: ParametresMiseEnPage = .standard,
        accessibilite: AccessibiliteSysteme,
        fenetres: FenetresSysteme,
        ecrans: EcransSysteme,
        evenements: Evenements,
        horloge: @escaping () -> Date = Date.init
    ) {
        self.parametres = parametres
        self.accessibilite = accessibilite
        self.fenetres = fenetres
        self.ecrans = ecrans
        self.evenements = evenements
        icones = MesureIcones(accessibilite: accessibilite, horloge: horloge)
    }

    /// Largeur des icônes retenue, par écran.
    var debutIcones: [String: CGFloat] {
        icones.debut
    }

    /// Place gagnée à droite en attente, par écran.
    var debutIconesEnAttente: [String: CGFloat] {
        icones.attente
    }

    func demarrer() {}

    /// Lignes de `--diagnostic` : `Sonde des icônes <écran> : de <x> à <x>, N sondes, fin <bord trouvé |
    /// milieu atteint | barre touchée | plafond | masquée | mission control | aucune icône> ; fonds <pids> ;
    /// vu <suites>` (abscisses depuis le bord gauche de l'écran ; i icône, e<pid> élément, m<pid> menu,
    /// r rien, f fenêtre, p fenêtre de Top Dock, c bande des bureaux de Mission Control), ou `sautée
    /// (balayage espacé)`, ou `écartée (mission control affiché)`.
    var lignesSonde: [String] {
        icones.bilans.keys.sorted().compactMap { identifiant in
            icones.bilans[identifiant].map { "Sonde des icônes \(identifiant) : \($0)" }
        }
    }

    func arreter() {}

    func place(pour ecran: Ecran) -> PlaceBarre {
        guard accessibilite.autorise else {
            // Mode réduit : rien n'est mesuré, la place réservée est prudente ; la barre se cache si
            // elle n'y tient pas.
            let prudente = Self.placeReduite(largeurEcran: ecran.cadre.width)
            return autourDeLEncoche(PlaceBarre(
                largeurEcran: ecran.cadre.width,
                finMenus: prudente,
                debutIcones: max(prudente, borneIcones() ?? 0),
                menusMesures: false,
                iconesMesurees: false
            ).bornee(menusParDefaut: prudente, iconesParDefaut: prudente), ecran: ecran)
        }
        // Aucune mesure des icônes allée au bout sur cet écran (démarrage, accessibilité lente) : au moins la
        // place prudente, que la première mesure complète remplace (`MesureIcones.completes`).
        let mesuree = debutIcones[ecran.identifiant] ?? Self.debutIconesParDefaut
        let reservee = icones.completes.contains(ecran.identifiant)
            ? mesuree
            : max(
                mesuree,
                Self.placeReduite(largeurEcran: ecran.cadre.width),
                souvenirsIcones[ecran.identifiant] ?? 0
            )
        return autourDeLEncoche(PlaceBarre(
            largeurEcran: ecran.cadre.width,
            finMenus: finMenus[ecran.identifiant] ?? Self.finMenusParDefaut,
            debutIcones: reservee,
            menusMesures: finMenus[ecran.identifiant] != nil,
            iconesMesurees: icones.completes.contains(ecran.identifiant)
        ).bornee(menusParDefaut: Self.finMenusParDefaut, iconesParDefaut: Self.debutIconesParDefaut), ecran: ecran)
    }

    /// Côté retenu sur les écrans à encoche : la rangée y reste tant qu'il convient.
    private func autourDeLEncoche(_ place: PlaceBarre, ecran: Ecran) -> PlaceBarre {
        guard let encoche = ecran.encoche else { return place }
        let placee = place.avecEncoche(encoche, aDroite: cotesEncoche[ecran.identifiant])
        cotesEncoche[ecran.identifiant] = (placee.zone?.lowerBound ?? 0) > 0
        return placee
    }

    static func placeReduite(largeurEcran: CGFloat) -> CGFloat {
        max(finMenusParDefaut, (largeurEcran * partReduite).rounded(.up))
    }

    func pidDesMenus(ecran: String) -> pid_t? {
        appsDesMenus[ecran]
    }

    func prendrePlaceEnAttente() {
        icones.prendreAttente()
    }

    @discardableResult
    func mesurerTout() -> Bool {
        mesurer(menus: true, icones: true)
    }

    @discardableResult
    func mesurerMenus() -> Bool {
        mesurer(menus: true, icones: false)
    }

    @discardableResult
    func mesurerIcones() -> Bool {
        mesurer(menus: false, icones: true)
    }

    func prendreBorneIcones() -> Bool {
        let borne = borneIcones()
        let change: Bool
        if accessibilite.autorise {
            // CGWindowList n'est lu que si la borne changerait quelque chose (l'icône de Top Dock bouge
            // chaque seconde avec Stats ou l'horloge) : pendant Mission Control, rien n'est retenu.
            let grandirait = ecrans.ecrans.contains { ecran in
                borneIcones(pour: ecran).map { $0 > icones.debut[ecran.identifiant] ?? 0 } ?? false
            }
            guard grandirait, !fenetres.lireAffichage().missionControl else { return false }
            var noteeUneFois = false
            for ecran in ecrans.ecrans {
                noteeUneFois = icones.noterBorne(borneIcones(pour: ecran), ecran: ecran.identifiant) || noteeUneFois
            }
            change = noteeUneFois
        } else {
            guard borne != borneSansAccessibilite, !fenetres.lireAffichage().missionControl else { return false }
            change = true
            borneSansAccessibilite = borne
        }
        if change {
            evenements.publier(.mesures)
        }
        return change
    }

    /// Mesure les côtés demandés ; un changement d'un côté fait mesurer l'autre. Un seul événement
    /// à la fin : la rangée ne bouge qu'une fois (un de plus, sans mouvement, si le clavier change de Mac).
    ///
    /// Mission Control ou App Exposé affiché (lu une fois, au début de la mesure) : la barre de menus est
    /// cachée et l'accessibilité lit en haut de l'écran la bande des bureaux. Rien n'est retenu (ni les
    /// menus ni les icônes) ; la même mesure est refaite bientôt (`mesureEcartee`), et la première faite
    /// une fois Mission Control refermé est retenue. Sans ce garde-fou, la sonde prenait la bande des bureaux pour des
    /// icônes jusqu'au milieu de l'écran : après la fermeture, la barre restait cachée ou rétrécie.
    ///
    /// Le clavier est noté avant tout : il se lit sans Accessibilité et pendant Mission Control.
    private func mesurer(menus: Bool, icones mesurerIcones: Bool) -> Bool {
        let clavierChange = noterClavier()
        if clavierChange {
            evenements.publier(.mesures)
        }
        return mesurerAffichage(menus: menus, icones: mesurerIcones) || clavierChange
    }

    /// Clavier parti sur un autre Mac ou revenu : vrai si cela change.
    private func noterClavier() -> Bool {
        let ailleurs = accessibilite.clavierSurAutreMac
        guard ailleurs != clavierAilleurs else { return false }
        clavierAilleurs = ailleurs
        return true
    }

    /// App dont les menus sont en avant : celle au premier plan, ou celle quittée quand le clavier est sur un
    /// autre Mac (Contrôle universel, au premier plan, n'a pas de menus : ceux de cette app restent affichés).
    private var appDesMenusDevant: AppInfo? {
        guard clavierAilleurs else { return accessibilite.appDevant }
        return ecranActif.flatMap { appsDesMenus[$0] }.flatMap { accessibilite.app($0) }
    }

    private func mesurerAffichage(menus: Bool, icones mesurerIcones: Bool) -> Bool {
        guard accessibilite.autorise else {
            return mesurerIcones && prendreBorneIcones()
        }
        let affichage = fenetres.lireAffichage()
        guard !affichage.missionControl else {
            if mesurerIcones {
                icones.ecarter(ecrans.ecrans)
            }
            mesureEcartee?(menus, mesurerIcones)
            return false
        }
        // Une autre app, même aux menus de même largeur, a peut-être ses propres bords.
        let appsAvant = appsDesMenus
        var menusChanges = menus && mesurerLesMenus(affichees: affichage.fenetres)
        var iconesChangees = mesurerIcones && mesurerLesIcones()
        if menusChanges, !mesurerIcones {
            iconesChangees = mesurerLesIcones()
        }
        if iconesChangees, !menus {
            menusChanges = mesurerLesMenus(affichees: affichage.fenetres)
        }
        var change = menusChanges || iconesChangees
        // Un autre changement arrive : la place gagnée à droite en attente est prise avec lui
        // (sauf si les icônes étaient cachées par une fenêtre de Top Dock : on ne sait pas où elles sont).
        if menusChanges, !icones.masquees, !icones.attente.isEmpty {
            icones.prendreAttente()
            change = true
        }
        if change || appsDesMenus != appsAvant {
            evenements.publier(.mesures)
        }
        return change
    }

    private func mesurerLesIcones() -> Bool {
        let barres = cadresBarres?()
        let devant = appDesMenusDevant?.pid
        let nousDevant = devant == pidTopDock
        let cachees = barresMenusCachees()
        let sondes = ecrans.ecrans.filter { !cachees.contains($0.identifiant) }
        let change = icones.mesurer(sondes) { [appsDesMenus, ecranActif, finMenus] ecran in
            let focus = ecran.identifiant == ecranActif
            return MesureIcones.Contexte(
                borne: borneIcones(pour: ecran),
                fonds: focus ? Set([devant].compactMap(\.self)) : [],
                repli: appsDesMenus[ecran.identifiant],
                barres: barres,
                illisibles: nousDevant ? (focus ? .jamais : .bornees) : .icones,
                finMenus: finMenus[ecran.identifiant]
            )
        }
        if icones.missionControlVu {
            mesureEcartee?(false, true)
        }
        retenirIcones()
        // Tant qu'un écran n'a eu aucune mesure complète (démarrage), les suites sont plus nombreuses : la
        // place prudente cède vite à la vraie.
        let demarrage = sondes.contains { !icones.completes.contains($0.identifiant) }
        if icones.incomplete, suites < (demarrage ? Self.suitesDemarrage : 5) {
            suites += 1
            suiteDeMesure?()
        } else if !icones.incomplete {
            suites = 0
        }
        return change
    }

    /// Garde la largeur des écrans mesurés jusqu'au bout, si elle a changé (une écriture par changement).
    private func retenirIcones() {
        var souvenirs = souvenirsIcones
        for identifiant in icones.completes {
            souvenirs[identifiant] = icones.debut[identifiant]
        }
        guard souvenirs != souvenirsIcones else { return }
        souvenirsIcones = souvenirs
        memoireIcones.ecrire(souvenirs)
    }

    /// Largeur que couvrent à coup sûr les icônes : de l'icône de Top Dock au bord droit de son écran
    /// (les icônes sont les mêmes, alignées à droite, sur chaque écran). L'icône doit être dans la bande
    /// de la barre de menus d'un écran, dans sa moitié droite.
    func borneIcones() -> CGFloat? {
        iconeTopDock()?.borne
    }

    /// La borne pour cet écran. Un écran à encoche où l'icône n'est pas n'en a pas : macOS y cache les
    /// icônes qui ne tiennent pas à droite de l'encoche, il en montre moins que l'autre écran.
    func borneIcones(pour ecran: Ecran) -> CGFloat? {
        guard let (ecranIcone, borne) = iconeTopDock() else { return nil }
        return ecranIcone == ecran || ecran.encoche == nil ? borne : nil
    }

    private func iconeTopDock() -> (ecran: Ecran, borne: CGFloat)? {
        guard let icone = cadreIconeTopDock?(), icone.width > 0,
              let ecran = ecrans.ecrans.first(where: { ecran in
                  let bande = ecran.cadre.maxY - ecran.hauteurBarreMenus - 1
                  return icone.midY >= bande && icone.midY <= ecran.cadre.maxY
                      && icone.minX >= ecran.cadre.midX && icone.maxX <= ecran.cadre.maxX + 1
              })
        else {
            return nil
        }
        return (ecran, (ecran.cadre.maxX - icone.minX + MesureIcones.marge).rounded(.up))
    }

    // MARK: - Menus de l'app

    /// Place minimale à gauche : le logo Apple est toujours là, même sans app trouvée.
    static let largeurLogoApple: CGFloat = 40
    /// Largeur minimale d'un vrai menu en moyenne : en dessous, les cadres donnés par l'app sont faux.
    static let largeurMinMenu: CGFloat = 20

    /// Menus de chaque écran : l'app au premier plan sur l'écran de ses menus, et sur les autres
    /// écrans l'app de la fenêtre la plus en avant (ses menus y restent en grisé), ou le Finder sur un
    /// écran sans fenêtre. Les menus de chaque app ne sont lus qu'une fois par mesure (une app figée
    /// peut faire attendre 0,3 s).
    private func mesurerLesMenus(affichees: [DescriptionFenetre]) -> Bool {
        let accessibilite = accessibilite
        var lus: [pid_t: [CGRect]] = [:]
        func cadresMenus(_ pid: pid_t) -> [CGRect] {
            if let cadres = lus[pid] {
                return cadres
            }
            let cadres = accessibilite.cadresMenus(pid)
            lus[pid] = cadres
            return cadres
        }

        let tous = ecrans.ecrans
        let devant = appDesMenusDevant
        let ecranDevant = devant.flatMap { app in
            // Écran de ses menus d'après ses cadres valides ; sinon celui de sa fenêtre la plus en avant,
            // sinon le précédent.
            let valides = Self.cadresValides(cadresMenus(app.pid))
            return (Self.cadresCredibles(valides) ? Self.ecranDesMenus(valides, ecrans: tous) : nil)
                ?? ecranDeLaFenetre(de: app.pid, affichees: affichees, ecrans: tous)
                ?? tous.first { $0.identifiant == ecranActif }
        }
        var change = false
        if let ecranDevant, ecranDevant.identifiant != ecranActif {
            ecranActif = ecranDevant.identifiant
            change = true
        }
        for ecran in tous {
            let estDevant = ecranDevant == ecran
            let app = estDevant ? devant : appDevant(sur: ecran, affichees: affichees) ?? accessibilite.finder
            appsDesMenus[ecran.identifiant] = app?.pid
            let mesuree: CGFloat = if !estDevant, let app, app.pid == devant?.pid {
                // Menus partis sur l'autre écran : macOS ne laisse ici que le logo et le nom de l'app.
                Self.largeurNom(app.nom)
            } else if let app {
                largeurAffichee(app.pid, cadres: cadresMenus(app.pid), encoche: ecran.encoche)
            } else {
                Self.finMenusParDefaut
            }
            let largeur = max(Self.largeurLogoApple, mesuree)
            if largeur != finMenus[ecran.identifiant] {
                finMenus[ecran.identifiant] = largeur
                change = true
            }
        }
        return change
    }

    /// Largeur des menus d'une app. Un seul cadre faux (certaines apps sans focus donnent leurs menus à
    /// x = -1 ou -1920, de largeur nulle ou négative) suffit à ne plus se fier aux cadres : on estime
    /// alors d'après les titres des menus (sans descendre sous l'étendue des cadres valides), et sans
    /// titres on réserve la largeur par défaut.
    private func largeurAffichee(_ pid: pid_t, cadres: [CGRect], encoche: Encoche?) -> CGFloat {
        let valides = Self.cadresValides(cadres, saut: encoche?.largeur ?? 0)
        if valides.count == cadres.count, Self.cadresCredibles(valides) {
            return Self.largeurMenus(valides)
        }
        let titres = accessibilite.titresMenus(pid)
        let etendue = Self.largeurMenus(valides)
        guard !titres.isEmpty else { return max(etendue, Self.finMenusParDefaut) }
        return max(etendue, Self.apresEncoche(Self.largeurEstimee(titres), encoche: encoche))
    }
}

// MARK: - Fonctions pures des menus

extension MiseEnPage {
    /// Cadres de menus valides : finis (une app peut donner NaN ou l'infini), de taille réelle (largeur > 1,
    /// hauteur > 0), sur la même ligne que le premier d'entre eux et du même côté que lui (un menu à
    /// 2000 pt du précédent n'est pas sur le même écran : les menus d'une app se suivent). `saut` : écart de
    /// plus admis, largeur de l'encoche que les menus sautent.
    static func cadresValides(_ cadres: [CGRect], saut: CGFloat = 0) -> [CGRect] {
        let tailles = cadres.filter { cadre in
            [cadre.origin.x, cadre.origin.y, cadre.size.width, cadre.size.height].allSatisfy(\.isFinite)
                && cadre.size.width > 1 && cadre.size.height > 0
        }
        guard let premier = tailles.first else { return [] }
        var valides: [CGRect] = []
        var fin = premier.minX
        for cadre in tailles where abs(cadre.minY - premier.minY) <= 2 {
            // Les menus se suivent, chacun à moins de 40 pt de la fin du précédent.
            guard cadre.minX >= fin - 40, cadre.minX <= fin + 40 + saut else { continue }
            valides.append(cadre)
            fin = max(fin, cadre.maxX)
        }
        return valides
    }

    /// Des cadres de menus utilisables : au moins `largeurMinMenu` par menu en moyenne.
    static func cadresCredibles(_ cadres: [CGRect]) -> Bool {
        !cadres.isEmpty && largeurMenus(cadres) >= CGFloat(cadres.count) * largeurMinMenu
    }

    /// Largeur des menus d'une app (logo Apple compris), plus une marge avant le logo Apple.
    static func largeurMenus(_ cadres: [CGRect]) -> CGFloat {
        guard let debut = cadres.map(\.minX).min(), let fin = cadres.map(\.maxX).max() else { return 0 }
        return fin - debut + 10
    }

    /// Écran où sont affichés les menus de l'app, d'après la position de son premier menu valide :
    /// l'abscisse d'abord (certaines apps, comme Obsidian, donnent une ordonnée fausse) ; l'ordonnée
    /// seulement pour départager des écrans empilés, sinon `nil` (l'appelant passe à la fenêtre de l'app).
    func ecranDesMenus(_ pid: pid_t, ecrans: [Ecran]) -> Ecran? {
        Self.ecranDesMenus(Self.cadresValides(accessibilite.cadresMenus(pid)), ecrans: ecrans)
    }

    private static func ecranDesMenus(_ cadres: [CGRect], ecrans: [Ecran]) -> Ecran? {
        guard let premier = cadres.first else { return nil }
        let x = premier.minX + 1
        let colonne = ecrans.filter { x >= $0.cadreHaut.minX && x < $0.cadreHaut.maxX }
        guard colonne.count > 1 else { return colonne.first }
        return colonne.first { $0.cadreHaut.contains(CGPoint(x: x, y: premier.midY)) }
    }

    private func appDevant(sur ecran: Ecran, affichees: [DescriptionFenetre]) -> AppInfo? {
        let fenetre = affichees.first { description in
            description.couche == 0 && description.cadre.width > 50 && description.cadre.height > 50
                && ecran.cadreHaut.contains(CGPoint(x: description.cadre.midX, y: description.cadre.midY))
        }
        return fenetre.flatMap { accessibilite.app($0.pid) }
    }

    /// Écran de la fenêtre la plus en avant d'une app.
    private func ecranDeLaFenetre(de pid: pid_t, affichees: [DescriptionFenetre], ecrans: [Ecran]) -> Ecran? {
        let fenetre = affichees.first { $0.pid == pid && $0.couche == 0 && $0.cadre.width > 50 }
        return fenetre.flatMap { fenetre in
            ecrans.first { $0.cadreHaut.contains(CGPoint(x: fenetre.cadre.midX, y: fenetre.cadre.midY)) }
        }
    }
}
