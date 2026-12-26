import AppKit

// MARK: - Panneau des icônes alignées

/// Les logos de la pastille, le temps que la souris est sur les miniatures : des copies sortent de leur
/// place dans la pastille et se posent chacune sur sa miniature ; elles y reviennent par le même chemin
/// quand la souris quitte le panneau. Transparent à la souris et aux clics, jamais au premier plan, devant
/// la barre et le panneau. Rien ne tourne au repos.
///
/// Tous les trajets sont relatifs, comme les glissements de la barre (`GlissementAdditif`) : le modèle de
/// chaque copie est aussitôt à sa place d'arrivée, et les animations additives portent seulement l'écart
/// avec ce qui est affiché. Une bande qui défile, un panneau qui se déplace ou une loupe qui change
/// déplacent donc le modèle sans rien interrompre : la copie arrive au bon endroit, sans recalage ; et un
/// aller-retour s'ajoute au trajet en cours au lieu de le couper.
@MainActor
final class IconesAligneesPanel: NSPanel {
    private let ressorts: Ressorts
    let vue = VueRetournee()
    /// Copies montrées, par fenêtre de leur miniature, et le logo de la pastille de chacune.
    private(set) var icones: [CGWindowID: CALayer] = [:]
    private(set) var logoDe: [CGWindowID: CGWindowID] = [:]
    /// Ce qui est montré, `nil` au repos (lu par les tests et le diagnostic).
    private(set) var alignement: AlignementIcones?
    /// Chaque retour compte : la fin d'un retour interrompu par un nouvel alignement ne fait rien.
    private var generation = 0
    /// Copies parties vers leur pastille pendant que d'autres sortent de la leur (`basculer`), et ce
    /// qu'il reste à faire à leur arrivée, par numéro de bascule.
    private var bascules: [Int: (calques: [CALayer], fin: @MainActor () -> Void)] = [:]
    private var numeroBascule = 0
    /// Loupe du logo de la fenêtre survolée, `nil` : les logos gardent leur taille.
    var loupe: LoupeIcones?
    /// Fenêtre survolée, par sa miniature ou par son logo posé.
    var survolee: CGWindowID?
    /// Icônes estompées, celles des fenêtres qui vont se fermer ou sont fermées (`Apercus+Fermetures`).
    var opacites: [CGWindowID: Float] = [:] {
        didSet { suivreOpacites() }
    }

    /// Fin du trajet de chaque copie partie de sa pastille vers sa miniature (`enRoute`), à l'horloge `horloge`.
    private(set) var arrivees: [CGWindowID: TimeInterval] = [:]
    var horloge: @MainActor () -> TimeInterval = { Date().timeIntervalSinceReferenceDate }
    /// Cadres affichés des logos où reviennent les copies, relus à chaque image du retour (`suivreLesLogos`).
    var logosAffiches: (@MainActor () -> [CGWindowID: ArriveeLogo])?
    var horlogeRetour: HorlogeSuivi?
    var tempsRetour: CFTimeInterval = 0

    /// Au-delà de cet écart, une cible qui bouge pendant le retour est un bond, pas la loupe qui suit.
    private static let bondSuivi: CGFloat = 16
    /// Marge autour des trajets (ombre comprise).
    private static let marge: CGFloat = 8

    init(ressorts: Ressorts) {
        self.ressorts = ressorts
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        ApercusPanel.configurer(self)
        ignoresMouseEvents = true
        // Au niveau du panneau des miniatures et des barres, rangé devant eux.
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        vue.wantsLayer = true
        vue.setAccessibilityElement(false)
        contentView = vue
    }

    /// Repère local de la fenêtre (y vers le bas) pour un cadre d'écran.
    func local(_ cadre: CGRect) -> CGRect {
        CGRect(x: cadre.minX - frame.minX, y: frame.maxY - cadre.maxY, width: cadre.width, height: cadre.height)
    }

    private func local(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x - frame.minX, y: frame.maxY - point.y)
    }

    /// Cadre d'arrivée d'un logo, à l'écran.
    private static func arrivee(_ centre: CGPoint, cote: CGFloat) -> CGRect {
        CGRect(x: centre.x - cote / 2, y: centre.y - cote / 2, width: cote, height: cote)
    }

    /// Montre les logos alignés : chaque copie sort de son logo dans la pastille et se pose sur sa miniature.
    /// `zone` : le panneau des aperçus (les copies le parcourent quand la bande défile) ; `visibles` : les
    /// fenêtres dont la miniature est dans le cadre (les autres copies restent effacées), `nil` : toutes.
    func montrer(
        _ alignement: AlignementIcones,
        barre: LogosBarre,
        zone: CGRect? = nil,
        visibles: Set<CGWindowID>? = nil,
        icone: (String) -> NSImage? = { _ in nil }
    ) {
        bascules.keys.sorted().forEach(finirBascule)
        arreterRetour()
        generation += 1
        let sorties = sorties(alignement, barre: barre)
        let couvert = couvert(sorties, alignement: alignement, zone: zone)
        self.alignement = alignement
        guard !couvert.isNull else {
            retirerTout()
            return
        }
        // Des copies peuvent encore se dissoudre sans être dans `icones` : elles gardent leur place à l'écran.
        if vue.layer?.sublayers?.isEmpty ?? true {
            setFrame(couvert.insetBy(dx: -Self.marge, dy: -Self.marge).integral, display: false)
        } else {
            couvrir(couvert)
        }
        orderFrontRegardless()
        poser(sorties, alignement: alignement, visibles: visibles, icone: icone)
    }

    /// La fenêtre s'agrandit pour couvrir `couvert` ; les copies en route gardent leur place à l'écran.
    func couvrir(_ couvert: CGRect) {
        guard !couvert.isNull else { return }
        let voulu = couvert.insetBy(dx: -Self.marge, dy: -Self.marge).integral
        guard !frame.contains(voulu) else { return }
        let reuni = frame.union(voulu)
        let dx = frame.minX - reuni.minX
        let dy = reuni.maxY - frame.maxY
        changerCalques(anime: false) {
            for calque in vue.layer?.sublayers ?? [] {
                calque.position.x += dx
                calque.position.y += dy
            }
        }
        setFrame(reuni, display: false)
    }

    /// Une copie par miniature : celles d'une icône réunie sortent toutes de son logo.
    private func sorties(_ alignement: AlignementIcones, barre: LogosBarre) -> [(CibleIcone, LogoAligne)] {
        let logos = Dictionary(barre.logos.map { ($0.fenetre, $0) }) { premier, _ in premier }
        return alignement.cibles.compactMap { cible in logos[cible.logo].map { (cible, $0) } }
    }

    /// Ce que la fenêtre doit couvrir : les trajets et les logos à leur plus grand.
    private func couvert(
        _ sorties: [(CibleIcone, LogoAligne)],
        alignement: AlignementIcones,
        zone: CGRect?
    ) -> CGRect {
        let cote = loupe?.cote(pose: alignement.cote, repos: repos(alignement), survolee: true) ?? alignement.cote
        return sorties.reduce(zone ?? .null) { total, sortie in
            total.union(sortie.1.cadre)
                .union(Self.arrivee(sortie.0.centre, cote: alignement.cote))
                .union(LoupeIcones.cadre(centre: sortie.0.centre, pose: alignement.cote, cote: cote))
        }
    }

    /// Les copies sortent de leurs logos et se posent sur leurs miniatures. Une copie encore en route vers
    /// la pastille (la souris est revenue sur le panneau) repart de là où elle est, sans à-coup.
    private func poser(
        _ sorties: [(CibleIcone, LogoAligne)],
        alignement: AlignementIcones,
        visibles: Set<CGWindowID>?,
        icone: (String) -> NSImage?
    ) {
        logoDe = Dictionary(sorties.map { ($0.0.fenetre, $0.0.logo) }) { premier, _ in premier }
        let glisser = !ressorts.animationsReduites
        let enRoute = icones
        icones = [:]
        arrivees = [:]
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (id, calque) in enRoute where logoDe[id] == nil {
            calque.removeFromSuperlayer()
        }
        for (cible, logo) in sorties {
            let reprise = enRoute[cible.fenetre]
            let calque = reprise ?? nouvelleCopie(de: logo, icone: icone(logo.bundle))
            // Déjà à sa taille de fenêtre survolée : le trajet s'y termine.
            let fin = local(LoupeIcones.cadre(
                centre: cible.centre,
                pose: alignement.cote,
                cote: cote(de: cible.fenetre, alignement)
            ))
            // Le modèle est aussitôt à l'arrivée : le trajet n'en porte que l'écart.
            let depart = reprise?.frame ?? local(logo.affiche ?? logo.cadre)
            calque.frame = fin
            calque.zPosition = cible.fenetre == survolee ? 2 : 1
            if reprise == nil {
                vue.layer?.addSublayer(calque)
            }
            icones[cible.fenetre] = calque
            if visibles?.contains(cible.fenetre) == false {
                // Miniature hors du cadre de la bande : elle paraîtra quand elle y entrera.
                if reprise == nil {
                    calque.opacity = 0
                } else {
                    // Elle s'efface en continuant depuis là où elle est.
                    if glisser {
                        aller(calque, cible.fenetre, de: depart, vers: fin)
                    }
                    TrajetIcone.fondu(calque, vers: 0)
                }
            } else if glisser {
                prendreOpacitePosee(calque, cible.fenetre, logo: reprise == nil ? logo.opacite : nil)
                aller(calque, cible.fenetre, de: depart, vers: fin)
            } else {
                // « Réduire les animations » : en fondu à sa place.
                if reprise == nil {
                    calque.opacity = 0
                }
                TrajetIcone.fondu(calque, vers: opacitePosee(cible.fenetre))
            }
        }
        CATransaction.commit()
    }

    /// Trajet vers la miniature de `fenetre` : la copie est en route jusqu'à son arrivée (`enRoute`).
    private func aller(_ calque: CALayer, _ fenetre: CGWindowID, de depart: CGRect, vers fin: CGRect) {
        TrajetIcone.aller(calque, de: depart, vers: fin)
        arrivees[fenetre] = horloge() + TrajetIcone.duree
    }

    /// Les copies posées changent de bureau : celles d'à présent repartent vers leur pastille pendant que
    /// celles d'`alignement` sortent de la leur, dans la même fenêtre. `fin` : les premières sont arrivées
    /// (aussitôt sans animation). Sans alignement en cours, ou s'il faut une fenêtre plus grande, les
    /// premières se posent d'un coup.
    func basculer(
        vers alignement: AlignementIcones,
        barre: LogosBarre,
        repos: [CGWindowID: ArriveeLogo],
        zone: CGRect? = nil,
        visibles: Set<CGWindowID>? = nil,
        icone: (String) -> NSImage? = { _ in nil },
        fin: @escaping @MainActor () -> Void
    ) {
        arreterRetour()
        let sorties = sorties(alignement, barre: barre)
        let couvert = couvert(sorties, alignement: alignement, zone: zone)
        guard self.alignement != nil, !ressorts.animationsReduites, frame.contains(couvert) else {
            retirerTout()
            fin()
            montrer(alignement, barre: barre, zone: zone, visibles: visibles, icone: icone)
            return
        }
        generation += 1
        self.alignement = alignement
        numeroBascule += 1
        let numero = numeroBascule
        bascules[numero] = (Array(icones.values), fin)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated { self?.finirBascule(numero) }
        }
        ramenerCopies(repos: repos, glisser: true)
        CATransaction.commit()
        icones.removeAll()
        poser(sorties, alignement: alignement, visibles: visibles, icone: icone)
    }

    private func finirBascule(_ numero: Int) {
        guard let bascule = bascules.removeValue(forKey: numero) else { return }
        bascule.fin()
        dissoudre(bascule.calques) { [bascule] in
            bascule.calques.forEach { $0.removeFromSuperlayer() }
        }
    }

    /// Côté d'un logo au repos, à défaut celui du logo posé.
    private func repos(_ alignement: AlignementIcones) -> CGFloat {
        alignement.repos > 0 ? alignement.repos : alignement.cote
    }

    /// Côté du logo posé sur la miniature de `fenetre`.
    private func cote(de fenetre: CGWindowID, _ alignement: AlignementIcones) -> CGFloat {
        loupe?.cote(pose: alignement.cote, repos: repos(alignement), survolee: fenetre == survolee) ?? alignement.cote
    }

    /// La fenêtre survolée change : son logo prend la taille de la loupe, le précédent reprend la sienne.
    func survoler(_ fenetre: CGWindowID?) {
        survolee = fenetre
        guard let alignement else { return }
        for cible in alignement.cibles {
            guard let calque = icones[cible.fenetre] else { continue }
            calque.zPosition = cible.fenetre == fenetre ? 2 : 1
            let cote = cote(de: cible.fenetre, alignement)
            guard cote != calque.bounds.width else { continue }
            let centre = CGPoint(x: frame.minX + calque.position.x, y: cible.centre.y)
            let cadre = local(LoupeIcones.cadre(centre: centre, pose: alignement.cote, cote: cote))
            changerCalques(anime: !ressorts.animationsReduites) {
                calque.bounds.size = cadre.size
                calque.position = CGPoint(x: cadre.midX, y: cadre.midY)
            }
        }
    }

    /// Copie d'un logo de la barre : l'icône de l'app sans le badge de nombre (il reste au logo réuni),
    /// avec une légère ombre pour se détacher de la capture.
    private func nouvelleCopie(de logo: LogoAligne, icone: NSImage?) -> CALayer {
        let calque = CALayer.barre(ressorts)
        calque.preparerCommeLogo()
        calque.contents = icone ?? logo.image.contents
        calque.contentsScale = logo.image.contentsScale
        calque.zPosition = 1
        calque.shadowColor = .black
        calque.shadowOpacity = TrajetIcone.ombre
        calque.shadowRadius = 3
        calque.shadowOffset = CGSize(width: 0, height: 1)
        return calque
    }
}

// MARK: - Retour et suivi

extension IconesAligneesPanel {
    /// Les copies reviennent sur les logos de la barre par le même chemin (`repos` : cadres d'écran des logos,
    /// lus à l'instant ; une copie sans logo s'efface) ; `fin` est appelé quand c'est fini (aussitôt sans
    /// `anime`), sauf si un nouvel alignement a commencé entre-temps.
    func ramener(vers repos: [CGWindowID: ArriveeLogo], anime: Bool, fin: @escaping @MainActor () -> Void) {
        guard alignement != nil else {
            fin()
            return
        }
        alignement = nil
        generation += 1
        let numero = generation
        guard anime else {
            retirerTout()
            orderOut(nil)
            fin()
            return
        }
        let glisser = !ressorts.animationsReduites
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated { self?.finirRetour(numero, fin: fin) }
        }
        ramenerCopies(repos: repos, glisser: glisser)
        CATransaction.commit()
        if glisser {
            suivreLesLogos()
        }
    }

    /// Les copies sont arrivées : le vrai logo reparaît dessous, et elles s'y dissolvent. Ni ombre, ni netteté,
    /// ni chevauchement ne changent d'un coup.
    private func finirRetour(_ numero: Int, fin: @MainActor () -> Void) {
        guard generation == numero else { return }
        fin()
        dissoudre(Array(icones.values)) { [weak self] in
            guard let self, generation == numero else { return }
            retirerTout()
            orderOut(nil)
        }
    }

    /// Retour vers le logo de chacune : les copies d'une icône réunie s'y rejoignent. Une copie hors du
    /// cadre de la bande revient aussi : elle paraît au bord de la fenêtre et glisse jusqu'à son logo.
    private func ramenerCopies(repos: [CGWindowID: ArriveeLogo], glisser: Bool) {
        // Loupe comprise, les logos peuvent être plus loin que leur place au repos.
        couvrir(places(repos))
        for (id, calque) in icones {
            guard glisser, let arrivee = logoDe[id].flatMap({ repos[$0] }) else {
                TrajetIcone.fondu(calque, vers: 0)
                continue
            }
            let place = local(arrivee.cadre)
            var ici = calque.frame
            if calque.opacity == 0 {
                ici = Self.borner(ici, dans: vue.bounds)
                TrajetIcone.fondu(calque, vers: arrivee.opacite)
            } else if calque.opacity != arrivee.opacite {
                TrajetIcone.fondu(calque, vers: arrivee.opacite, duree: TrajetIcone.duree)
            }
            calque.frame = place
            calque.zPosition = 1 + arrivee.plan
            TrajetIcone.retour(calque, de: ici, vers: place)
        }
    }

    /// `cadre` ramené juste au bord de `limites` s'il est au-delà, en largeur.
    private static func borner(_ cadre: CGRect, dans limites: CGRect) -> CGRect {
        let x = min(max(cadre.minX, limites.minX - cadre.width), limites.maxX)
        return CGRect(x: x, y: cadre.minY, width: cadre.width, height: cadre.height)
    }

    /// Des copies reviennent vers la barre (le retour n'est pas fini).
    var enRetour: Bool {
        alignement == nil && !icones.isEmpty
    }

    /// Les logos ont bougé pendant le retour (loupe, barre qui glisse) : chaque copie vise leur nouvelle
    /// place, sans rien interrompre, et se pose exactement sur eux, à leur taille du moment.
    ///
    /// Un petit écart (la loupe qui suit la souris) passe tel quel : la copie reste calée sur son logo. Un
    /// bond (la barre se redispose) repart avec le ressort de la barre, comme le logo caché.
    func suivreRepos(_ repos: [CGWindowID: ArriveeLogo]) {
        // Calées image par image sur les logos affichés, elles n'ont rien à viser de plus.
        guard enRetour, horlogeRetour == nil else { return }
        couvrir(places(repos))
        for (id, calque) in icones {
            guard let arrivee = logoDe[id].flatMap({ repos[$0] }) else { continue }
            let place = local(arrivee.cadre)
            let bond = hypot(place.midX - calque.position.x, place.midY - calque.position.y) > Self.bondSuivi
            changerCalques(anime: bond && !ressorts.animationsReduites) {
                calque.bounds.size = place.size
                calque.position = CGPoint(x: place.midX, y: place.midY)
            }
        }
    }

    /// Réunion des places visées par les copies, à l'écran.
    func places(_ repos: [CGWindowID: ArriveeLogo]) -> CGRect {
        icones.keys.reduce(CGRect.null) { total, id in
            logoDe[id].flatMap { repos[$0] }.map { total.union($0.cadre) } ?? total
        }
    }

    /// Les copies s'effacent ; `fin` à la fin du fondu (aussitôt si rien n'est animé).
    private func dissoudre(_ calques: [CALayer], fin: @escaping @MainActor () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { fin() } }
        for calque in calques where calque.opacity > 0 {
            TrajetIcone.fondu(calque, vers: 0, duree: TrajetIcone.dissolution)
        }
        CATransaction.commit()
    }

    /// Le panneau a bougé sous les copies posées (il glisse sous la barre) : elles visent leur miniature à
    /// sa nouvelle place, avec le ressort de la barre, ou en `duree` (nulle : d'un coup) pour suivre une
    /// fenêtre qui glisse ainsi.
    func recaler(_ nouvel: AlignementIcones, duree: CFTimeInterval? = nil) {
        guard alignement != nil else { return }
        alignement = nouvel
        let glisser = !ressorts.animationsReduites
        let plusGrand = loupe?.cote(pose: nouvel.cote, repos: repos(nouvel), survolee: true) ?? nouvel.cote
        couvrir(nouvel.cibles.reduce(CGRect.null) { total, cible in
            total.union(Self.arrivee(cible.centre, cote: nouvel.cote))
                .union(LoupeIcones.cadre(centre: cible.centre, pose: nouvel.cote, cote: plusGrand))
        })
        for cible in nouvel.cibles {
            guard let calque = icones[cible.fenetre] else { continue }
            let fin = local(LoupeIcones.cadre(
                centre: cible.centre,
                pose: nouvel.cote,
                cote: cote(de: cible.fenetre, nouvel)
            ))
            let position = CGPoint(x: fin.midX, y: fin.midY)
            guard calque.bounds.size != fin.size || calque.position != position else { continue }
            let poser = {
                calque.bounds.size = fin.size
                calque.position = position
            }
            if let duree {
                glisserCalques(duree: glisser && duree > 0 ? duree : nil, poser)
            } else {
                changerCalques(anime: glisser, poser)
            }
        }
    }

    /// La bande des miniatures a défilé de `dx` points : les copies la suivent aussitôt, chacune sur la
    /// sienne, même en plein trajet ; celles dont la miniature sort du cadre s'effacent, celles qui y
    /// entrent paraissent.
    func decaler(_ dx: CGFloat, visibles: Set<CGWindowID>) {
        guard let posees = alignement else { return }
        alignement = posees.decale(dx)
        changerCalques(anime: false) {
            for calque in icones.values {
                calque.position.x += dx
            }
        }
        for (id, calque) in icones {
            let voulue = visibles.contains(id) ? opacitePosee(id) : 0
            if calque.opacity != voulue {
                TrajetIcone.fondu(calque, vers: voulue)
            }
        }
    }

    private func retirerTout() {
        arreterRetour()
        changerCalques(anime: false) {
            icones.values.forEach { $0.removeFromSuperlayer() }
        }
        icones.removeAll()
        arrivees.removeAll()
        bascules.keys.sorted().forEach(finirBascule)
    }

    override var canBecomeKey: Bool {
        false
    }

    override var canBecomeMain: Bool {
        false
    }
}
