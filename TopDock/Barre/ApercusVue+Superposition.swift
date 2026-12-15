import AppKit

/// Réglages de l'écart des fenêtres d'un bureau en miniature (seul ou côte à côte).
struct OptionsSuperposition: Equatable, Sendable {
    /// Les fenêtres s'écartent pour que chacune se voie et se vise ; sinon, le bureau tel quel.
    var decaler = true
    /// Bureaux écartés la souris sur la barre, dès l'ouverture : aucun, celui de la pastille, ou tous.
    var pastilles: ReglagesApercus.EcartPastilles = .aucun
    /// Bureaux côte à côte écartés la souris sur les aperçus : celui sous elle, ou tous.
    var apercus: ReglagesApercus.EcartApercus = .sousLaSouris
    var regles = ReglesEcart()
    /// Passage du logo à l'aperçu : la fenêtre visée garde sa place et reste choisie ce temps ; `nil` :
    /// rien n'est gardé.
    var maintien: Duration? = .milliseconds(250)

    /// Tous les bureaux écartés dès l'ouverture : côte à côte, ils le sont dès la disposition
    /// (`Apercus.ecarterBureaux`).
    var toujours: Bool {
        pastilles == .tous
    }

    /// Les fenêtres d'un bureau seul sont écartées, la souris sur l'aperçu (`dedans`) ou non : écarté dès la
    /// pastille, il l'est déjà.
    func ecartees(dedans: Bool) -> Bool {
        decaler && (dedans || pastilles != .aucun)
    }
}

/// Fenêtres écartées d'un bureau seul en miniature : les cadres d'origine, et leur écart
/// (`DeploiementApercus`) dans le cadre du bureau. Rien pour les miniatures côte à côte ni pour un groupe,
/// dont les fenêtres restent à leur place relative.
@MainActor
final class SuperpositionApercu {
    private(set) var options = OptionsSuperposition()
    /// Cadres des fenêtres avant tout écart.
    private var origine: [CGRect] = []
    /// Cadre du bureau, où les fenêtres s'écartent.
    private var zone = CGRect.null
    private var contexte = ContexteDeploiement()
    /// Dernier écart calculé, et pour quelle fenêtre gardée : la souris qui bouge ne le refait pas.
    private var dernier: (ancre: Int?, cadres: [CGRect])?

    /// Nouvel aperçu (images de la plus en arrière à la plus en avant). Seul un bureau en miniature est
    /// gardé.
    func preparer(_ contenu: ContenuApercus) {
        vider()
        let images = contenu.disposition.images
        guard contenu.bureauSeul != nil, let commun = contenu.disposition.cadreCommun,
              contenu.elements.count == images.count, !images.isEmpty
        else {
            return
        }
        origine = images
        options = contenu.superposition
        zone = commun
        contexte = ContexteDeploiement(apps: contenu.elements.map(\.fenetre.bundle), groupes: contenu.groupes)
    }

    /// Cadres des fenêtres, écartées si la souris est sur le panneau (`dedans`) ou dès la pastille, selon le
    /// réglage ; la fenêtre `ancre` garde sa place (sauf écart dès la pastille, qui ne bouge plus à l'arrivée de
    /// la souris). `nil` sans bureau en miniature.
    func disposer(dedans: Bool, ancre: Int? = nil) -> [CGRect]? {
        guard !origine.isEmpty else { return nil }
        guard options.ecartees(dedans: dedans) else { return origine }
        let ancre = options.pastilles == .aucun ? ancre : nil
        if let dernier, dernier.ancre == ancre {
            return dernier.cadres
        }
        var contexte = contexte
        contexte.ancre = ancre
        let cadres = DeploiementApercus.ecarter(origine, dans: zone, contexte: contexte, regles: options.regles)
        dernier = (ancre, cadres)
        return cadres
    }

    func vider() {
        origine = []
        zone = .null
        contexte = ContexteDeploiement()
        dernier = nil
    }
}

/// État de l'écart dans la vue : la fenêtre gardée en place depuis l'entrée, celle choisie pendant le
/// maintien.
struct EtatEcartVue {
    /// Fenêtre visée en entrant (celle du logo) : elle garde sa place tant que la souris reste.
    var ancre: Int?
    /// Fenêtre qui reste choisie pendant le maintien, même souris sur une voisine.
    var maintenue: Int?
    /// Dernière position de la souris (coordonnées de la vue), pour la fin du maintien.
    var dernierPoint: NSPoint?
    /// Taille du contenu : celle du panneau à l'ouverture (un cadre seul), ou la sienne (côte à côte).
    var taille = CGSize.zero

    /// Fenêtres gardée et maintenue, par leur numéro (`ids` : la fenêtre de chaque miniature).
    func fenetres(parmi ids: [CGWindowID]) -> (ancre: CGWindowID?, maintenue: CGWindowID?) {
        (ancre.flatMap { ids[safe: $0] }, maintenue.flatMap { ids[safe: $0] })
    }

    /// Les mêmes fenêtres gardée et maintenue, dans un panneau refait (`ids` : ses miniatures).
    mutating func reprendre(_ fenetres: (ancre: CGWindowID?, maintenue: CGWindowID?), parmi ids: [CGWindowID]) {
        ancre = fenetres.ancre.flatMap { ids.firstIndex(of: $0) }
        maintenue = fenetres.maintenue.flatMap { ids.firstIndex(of: $0) }
    }
}

extension ApercusVue {
    /// Nouvel aperçu : cadres d'origine et réglages, puis les fenêtres à leur place (écartées si la
    /// souris est déjà sur le panneau, ou dès la pastille), signalées une seule fois. `retenues` : bureaux
    /// côte à côte écartés dans le panneau remplacé sous la souris, qui le restent.
    func preparerSuperposition(_ contenuPanneau: ContenuApercus, retenues: Set<UInt64> = []) {
        superposition.preparer(contenuPanneau)
        var deplacees = false
        if let cadres = superposition.disposer(dedans: sourisDedans, ancre: etatEcart.ancre) {
            poserCadres(cadres, anime: false)
            deplacees = true
        }
        // Les bureaux écartés dès la pastille naissent écartés ; la souris sur le panneau, `reprendreSouris`
        // retrouve celui sous elle.
        if ecarterCase(sous: nil, anime: false, retenues: retenues, notifier: false) {
            deplacees = true
        }
        if deplacees {
            imagesDeplacees?()
        }
    }

    /// Fenêtres écartées (souris sur le panneau, ou toujours) ou revenues à leur place.
    func appliquerSuperposition(anime: Bool) {
        guard let cadres = superposition.disposer(dedans: sourisDedans, ancre: etatEcart.ancre) else { return }
        poserCadres(cadres, anime: anime)
        imagesDeplacees?()
    }

    /// La souris entre sur le panneau à `point` (coordonnées de la vue) : la fenêtre visée depuis le
    /// logo garde sa place (réglage), et les fenêtres s'écartent autour d'elle.
    func entrer(point: NSPoint) {
        // Déjà dedans (entrée répétée par AppKit pendant que le panneau change de taille) : la fenêtre
        // gardée en place ne change pas, sinon les fenêtres se réécartent autour d'une autre, le panneau
        // change encore de taille, et ainsi de suite.
        guard !sourisDedans else {
            suivre(point: point)
            return
        }
        sourisDedans = true
        // Le point d'abord : la visée relue en chemin (bureaux écartés) prenait celui de la sortie précédente.
        etatEcart.dernierPoint = point
        // Revenue par la barre : le bureau regardé avant n'est plus visé (il s'éclairait un instant, à la place de
        // celui de la pastille, avant que la souris n'arrive sur une case).
        if !pastilleAttendue {
            visees.dernierBureau = nil
        }
        // La fenêtre du logo d'abord : le bureau écarté sous la souris (côte à côte) la garde aussi en place.
        if optionsEcart.maintien != nil, let marquee {
            etatEcart.ancre = marquee
            etatEcart.maintenue = marquee
        }
        ecarterCase(sous: point)
        appliquerSuperposition(anime: true)
        entree?()
        // La rangée a pu être ramenée à l'arrivée (`Apercus.rattraperGesteVif`) : la souris, immobile à l'écran, a
        // changé de place dans la vue.
        suivre(point: etatEcart.dernierPoint ?? point)
        appliquerVisee()
        languettes.mouvement?()
    }

    /// La souris quitte le panneau : les fenêtres décalées reprennent leur place. Les bureaux côte à côte
    /// écartés le restent jusqu'au retour sur la barre (`retrouverPastille`, `suivrePastille`) : remontée vers
    /// une autre pastille, le bureau regardé se refermait, puis se rouvrait à l'arrivée sur la sienne.
    func sortir() {
        // Sortie signalée alors que la souris est encore sur le panneau (il vient de changer de taille ou de
        // place) : ignorée.
        guard !sourisSurLaFenetre else { return }
        sourisDedans = false
        oublierIntention()
        languettes.survoler(nil)
        pastilleAttendue = true
        etatEcart.ancre = nil
        etatEcart.maintenue = nil
        appliquerSuperposition(anime: true)
        fonds.sur = (nil, false)
        appliquerVisee()
        sortie?()
    }

    /// Souris sur la fenêtre du panneau, d'après sa position réelle (pas d'après le suivi d'AppKit).
    private var sourisSurLaFenetre: Bool {
        guard let window, window.isVisible, let souris = positionSouris?() else { return false }
        // Le corps du panneau : la souris qui remonte vers la pastille en sort. Sous la frise, seules les encoches
        // en sont.
        let corps = cadreEcran(cadreFrise)
        // Une languette dépassée retient la souris (réglage) : passée quand même (tap refusé ou perdu), elle compte
        // encore comme sur le panneau, et `buterSouris` la ramène. Passée en force, elle l'a quitté.
        return formeEcran.contains { $0.contains(souris) }
            || (languettes.rameneeApresCoup() && languettes.depassee(par: souris, corps: corps) != nil)
    }

    /// Miniatures remplacées sous la souris : elle reste sur ce qu'elle désigne, sans nouvelle entrée.
    func reprendreSouris() {
        guard sourisDedans, let window, window.isVisible, let souris = positionSouris?() else { return }
        let point = convert(window.convertPoint(fromScreen: souris), from: nil)
        etatEcart.dernierPoint = point
        // Les miniatures neuves naissent déjà écartées : le bureau sous la souris ne se replie pas (sur une
        // languette, aucun bureau n'est sous elle, comme pour `suivre`).
        ecarterCase(sous: languettes.cote(a: point) == nil ? point : nil, anime: false)
        suivre(point: point)
    }

    /// Fin du maintien : la miniature sous la souris redevient celle choisie.
    func relacher() {
        guard etatEcart.maintenue != nil else { return }
        etatEcart.maintenue = nil
        guard let point = etatEcart.dernierPoint, sourisDedans else { return }
        suivre(point: point)
    }

    /// Miniature que la souris désigne, à l'entrée sur le panneau comme ensuite.
    var rangVise: Int? {
        etatEcart.maintenue ?? survolee ?? etatEcart.dernierPoint.flatMap(rang(a:))
    }

    /// Miniature sous `point` (coordonnées de la vue). La fenêtre grossie par la loupe reste visée sur toute sa
    /// taille ; ailleurs, ce sont les places posées qui comptent : quittée, la fenêtre grossie revient à sa place, et
    /// la fenêtre qui est alors sous la souris (dans sa place posée) est visée aussitôt, sans attendre un mouvement.
    func rang(a point: NSPoint) -> Int? {
        guard languettes.cote(a: point) == nil else { return nil }
        if let rang = rangIcone?(point, false) ?? rangGrossi(a: point) {
            return rang
        }
        return disposition?.cellule(
            a: point,
            devant: miniatureDevant,
            associees: miseEnValeur.associees(a: miniatureDevant)
        )
    }

    /// Nouveaux cadres des miniatures d'un aperçu superposé (fenêtres décalées ou revenues).
    func poserCadres(_ cadres: [CGRect], anime: Bool) {
        guard var disposition, disposition.cadreCommun != nil, cadres.count == nombre,
              cadres != disposition.images
        else {
            return
        }
        disposition.cellules = cadres
        disposition.images = cadres
        self.disposition = disposition
        changerCalques(anime: anime) {
            for (miniature, cadre) in zip(calquesMiniatures, cadres) {
                miniature.poser(cellule: cadre, image: cadre, superposee: true)
            }
            miseEnValeur.placer(cadres)
        }
    }
}

// MARK: - Mise en valeur des groupes et des apps

/// Cadre commun de chaque groupe d'un bureau en miniature (fond doux de la couleur du groupe sous ses
/// fenêtres, qui les suit quand elles s'écartent), et ce qui passe devant à la souris : tout le groupe
/// de la fenêtre survolée, et, si le réglage le veut, les autres fenêtres de son app.
@MainActor
final class MiseEnValeurApercu {
    private let ressorts: Ressorts
    private var calques: [Int: (fond: CALayer, contour: CALayer)] = [:]
    /// Groupe de chaque miniature (`nil` : seule), et app de chacune.
    private(set) var groupes: [Int?] = []
    private(set) var bundles: [String] = []
    private(set) var memeApp = false
    private weak var parent: CALayer?

    init(ressorts: Ressorts) {
        self.ressorts = ressorts
    }

    func installer(dans parent: CALayer) {
        self.parent = parent
    }

    func contient(_ calque: CALayer) -> Bool {
        calques.values.contains { $0.fond === calque || $0.contour === calque }
    }

    /// Nouvel aperçu : un cadre par groupe d'au moins deux fenêtres, son fond sous elles, son contour juste
    /// au-dessus de la plus en avant (`miniatures` : le calque de chaque miniature, de l'arrière vers l'avant),
    /// sinon il disparaîtrait partout où une fenêtre touche le bord du rectangle.
    func preparer(_ contenu: ContenuApercus, miniatures: [CALayer], sombre: Bool, contraste: Bool) {
        vider()
        groupes = contenu.groupes.count == contenu.elements.count ? contenu.groupes : []
        bundles = contenu.elements.map(\.fenetre.bundle)
        memeApp = contenu.memeApp
        let membres = Dictionary(grouping: groupes.indices.filter { groupes[$0] != nil }) { groupes[$0] ?? 0 }
        for (groupe, rangs) in membres where rangs.count > 1 {
            let teinte = TeinteFondGroupe.pour(
                contenu.couleursGroupes[groupe] ?? .automatique,
                sombre: sombre,
                contraste: contraste
            )
            let fond = CALayer.barre(ressorts)
            fond.backgroundColor = teinte.remplissage
            fond.cornerRadius = Self.rayon
            fond.zPosition = Self.planFond
            parent?.addSublayer(fond)
            let contour = CALayer.barre(ressorts)
            contour.borderColor = teinte.eclairee.bordure ?? teinte.remplissage
            contour.borderWidth = teinte.bordure == nil ? 1 : 1.5
            contour.cornerRadius = Self.rayon
            if let devant = rangs.max().flatMap({ miniatures[safe: $0] }) {
                parent?.insertSublayer(contour, above: devant)
            } else {
                parent?.addSublayer(contour)
            }
            calques[groupe] = (fond, contour)
        }
        placer(contenu.disposition.images)
    }

    /// Rayon des coins, celui des miniatures.
    private static let rayon: CGFloat = 3
    /// Plans du fond : sous toutes les fenêtres, ou, groupe devant, juste sous les siennes (0,5 et 1).
    private static let planFond: CGFloat = -0.5
    private static let planFondDevant: CGFloat = 0.4
    /// Plan du contour d'un groupe devant : au-dessus de sa fenêtre en tête. Sinon, au plan des fenêtres,
    /// juste au-dessus de la sienne la plus en avant.
    private static let planContourDevant: CGFloat = 1.05

    /// Cadre de chaque groupe, par son numéro (tests).
    var cadres: [Int: CGRect] {
        calques.mapValues(\.fond.frame)
    }

    /// Contour au-dessus des fenêtres de son groupe (tests).
    func contourDevant(_ groupe: Int, miniatures: [CALayer]) -> Bool {
        guard let contour = calques[groupe]?.contour,
              let rang = groupes.indices.last(where: { groupes[$0] == groupe }),
              let devant = miniatures[safe: rang]
        else {
            return false
        }
        if contour.zPosition != devant.zPosition {
            return contour.zPosition > devant.zPosition
        }
        let ordre = contour.superlayer?.sublayers ?? []
        return (ordre.firstIndex { $0 === contour } ?? 0) > (ordre.firstIndex { $0 === devant } ?? 0)
    }

    /// Les cadres des groupes suivent leurs fenêtres (dans la transaction de l'appelant) : chacun est le
    /// rectangle exact qui les englobe, comme le cadre commun de l'aperçu d'un groupe.
    func placer(_ cadres: [CGRect]) {
        for (groupe, calque) in calques {
            let membres = cadres.indices.filter { groupes[safe: $0] == groupe }.map { cadres[$0] }
            guard let premier = membres.first else { continue }
            let union = membres.dropFirst().reduce(premier) { $0.union($1) }
            calque.fond.frame = union
            calque.contour.frame = union
        }
    }

    /// Les cadres descendent avec les miniatures qui apparaissent (dans la transaction de l'appelant).
    func decaler(dy: CGFloat) {
        for calque in calques.values {
            calque.fond.position.y += dy
            calque.contour.position.y += dy
        }
    }

    /// Miniatures mises en valeur avec `rang` : celles de son groupe, et celles de son app (réglage).
    func associees(a rang: Int?) -> Set<Int> {
        guard let rang else { return [] }
        var associees = Set<Int>()
        if let groupe = groupes[safe: rang].flatMap(\.self) {
            associees.formUnion(groupes.indices.filter { groupes[$0] == groupe })
        }
        if memeApp, let bundle = bundles[safe: rang] {
            associees.formUnion(bundles.indices.filter { bundles[$0] == bundle })
        }
        associees.remove(rang)
        return associees
    }

    /// Le groupe de `rang` passe devant les autres fenêtres : son fond juste sous ses fenêtres, son contour
    /// au-dessus d'elles.
    func remonter(groupeDe rang: Int?) {
        let groupe = rang.flatMap { groupes[safe: $0] }.flatMap(\.self)
        for (numero, calque) in calques {
            calque.fond.zPosition = numero == groupe ? Self.planFondDevant : Self.planFond
            calque.contour.zPosition = numero == groupe ? Self.planContourDevant : 0
        }
    }

    func vider() {
        for value in calques.values {
            value.fond.removeFromSuperlayer()
            value.contour.removeFromSuperlayer()
        }
        calques = [:]
        groupes = []
        bundles = []
        memeApp = false
    }
}
