import AppKit

/// Vue du panneau des miniatures : fond Liquid Glass (la même fabrique que la barre, `FondFlou`),
/// une miniature par fenêtre avec son titre, la surbrillance de celle sous la souris (et, plus légère,
/// de celle du logo survolé), et « +N » pour les fenêtres non montrées.
/// Les calques suivent les ressorts de la barre (« Réduire les animations » compris).
final class ApercusVue: NSView {
    /// La souris est entrée sur le panneau.
    var entree: (() -> Void)?
    /// Souris sur une miniature (son rang), ou entre elles (`nil`).
    var survol: ((Int?) -> Void)?
    /// Les fenêtres d'un aperçu superposé ou d'un bureau côte à côte ont bougé (écart, retour à leur place).
    var imagesDeplacees: (() -> Void)?
    /// La loupe d'un bureau en miniature a changé ses fenêtres de place, en glissant pendant la durée donnée
    /// (`nil` : d'un coup).
    var loupeDeplacee: ((CFTimeInterval?) -> Void)?
    var clic: ((Int) -> Void)?
    /// Clic sur le fond d'un aperçu de bureau.
    var clicBureau: ((UInt64) -> Void)?
    /// Bureau sous la souris (`nil` : aucun), fond à nu ou sous une fenêtre.
    var survolBureau: ((UInt64?, _ surFond: Bool) -> Void)?
    /// Clic droit sur une miniature : (rang, point dans la vue).
    var clicDroit: ((Int, NSPoint) -> Void)?
    /// Clic du milieu sur une miniature : son rang.
    var clicMilieu: ((Int) -> Void)?
    var clicMilieuBureau: ((UInt64) -> Void)?
    /// La souris a quitté le panneau.
    var sortie: (() -> Void)?
    /// Bouton « Modifier le groupe » de l'en-tête d'un aperçu groupé.
    var edition: (() -> Void)?
    /// Position de la souris à l'écran (coordonnées d'AppKit), pour écarter une sortie signalée à tort.
    var positionSouris: (() -> CGPoint)?
    /// Miniature dont l'icône posée (`IconesAligneesPanel`, transparent à la souris) est sous ce point de la vue :
    /// elle l'emporte sur la miniature dessous, au survol comme au clic ; encore en route, au clic seulement.
    var rangIcone: ((NSPoint, _ memeEnRoute: Bool) -> Int?)?
    /// Molette ou trackpad sur une bande de miniatures : défilement voulu, en points.
    var defilement: ((CGFloat) -> Void)?

    static let rayon: CGFloat = 14

    let fond: FondFlou
    /// Verre du panneau et, sous lui, celui des encoches des bureaux grossis, fondus en une forme (`VerreVague`).
    let verre: VerreVague
    /// Hauteur du panneau sans ses encoches (`nil` : le panneau entier), et le verre de chaque encoche (écrits
    /// seulement par Apercus+LoupeCases.swift).
    var hauteurFrise: CGFloat?
    var encoches: [UInt64: CGRect] = [:]
    private let ressorts: Ressorts
    let contenu = VueRetournee()
    private var miniatures: [CalquesMiniature] = []
    /// Calques des miniatures affichées (tests).
    var calquesMiniatures: [CalquesMiniature] {
        miniatures
    }

    private let plus = CATextLayer()
    /// Bureau seul en miniature : fenêtres écartées quand la souris est dessus, ou toujours.
    let superposition = SuperpositionApercu()
    /// La souris est sur le panneau (les fenêtres d'un bureau sont alors écartées) ; écrit seulement par
    /// ApercusVue*.swift.
    var sourisDedans = false
    /// Fenêtre gardée en place et maintien (écrit seulement par ApercusVue*.swift).
    var etatEcart = EtatEcartVue()
    /// Bureaux côte à côte dont les fenêtres sont écartées (cadres d'origine de leurs miniatures, par rang),
    /// bureau de la pastille survolée, réglages de l'écart et du maintien (écrits seulement par
    /// ApercusVue*.swift).
    var casesEcartees: [UInt64: [Int: CGRect]] = [:]
    var bureauPastille: UInt64?
    var optionsEcart = OptionsSuperposition()
    /// La souris a quitté le panneau : les bureaux écartés attendent son retour sur la barre pour redevenir
    /// ceux de la pastille (écrit seulement par ApercusVue*.swift).
    var pastilleAttendue = false
    /// Écarts des bureaux côte à côte déjà calculés (vidés à la fermeture des aperçus).
    let ecarts = EcartsBureaux()
    /// Fenêtre de chaque miniature, dans l'ordre : la fenêtre gardée en place se retrouve dans un panneau refait.
    private(set) var fenetresMontrees: [CGWindowID] = []
    /// Cadres des groupes d'un bureau en miniature, et fenêtres mises en valeur avec celle survolée.
    let miseEnValeur: MiseEnValeurApercu
    let languettes = LanguettesApercus()
    /// Fond et nom des groupes montrés au milieu des autres fenêtres.
    let blocs: BlocsGroupesApercu
    /// Traits entre les aperçus de deux écrans.
    let separateurs: SeparateursEcransApercu
    /// En-tête au nom du groupe (aperçu groupé), sinon invisible.
    let entete = CATextLayer()
    /// Place des miniatures (écrite seulement par ApercusVue*.swift).
    var disposition: DispositionApercus?
    private(set) var survolee: Int?
    /// Miniature du logo survolé dans la barre (surbrillance légère).
    private(set) var marquee: Int?
    /// Miniature montrée en taille réelle : en surbrillance, même souris entre deux miniatures.
    private(set) var retenue: Int?
    /// Un bouton par miniature, pour VoiceOver (écrit seulement par ApercusVue*.swift).
    var boutons: [BoutonMiniature] = []
    /// Loupe et assombrissement des bureaux en miniature (écrit seulement par ApercusVue*.swift).
    var visees = EtatVisee()
    /// Fond des bureaux montrés : bureau seul, anneau du bureau retenu, boutons.
    let fonds: FondsBureauxApercu
    var libelle = String(localized: "Fenêtres", comment: "VoiceOver label of the window previews panel")
    /// Cadre commun, légende et bouton « Modifier le groupe » d'un aperçu groupé.
    let groupe: EnteteGroupeApercu

    init(ressorts: Ressorts) {
        self.ressorts = ressorts
        fond = FondFlou(masque: .masqueFond(ressorts), rayon: Self.rayon)
        verre = VerreVague(fond: fond, ressorts: ressorts)
        groupe = EnteteGroupeApercu(ressorts: ressorts)
        miseEnValeur = MiseEnValeurApercu(ressorts: ressorts)
        blocs = BlocsGroupesApercu(ressorts: ressorts)
        separateurs = SeparateursEcransApercu(ressorts: ressorts)
        fonds = FondsBureauxApercu(ressorts: ressorts)
        super.init(frame: .zero)
        wantsLayer = true
        // Placé à la main (`calerFond`) : sous la frise, les encoches seules ont du verre.
        fond.autoresizingMask = []
        addSubview(verre.vue)
        verre.formes = { [weak self] in self?.formesEncoches ?? FormesVague() }
        contenu.wantsLayer = true
        // Placé à la main (`recalerContenu`) : un cadre seul garde sa taille d'ouverture.
        contenu.autoresizingMask = []
        addSubview(contenu)
        plus.delegate = ressorts
        plus.fontSize = 15
        plus.font = NSFont.systemFont(ofSize: 15, weight: .semibold)
        plus.alignmentMode = .center
        plus.opacity = 0
        contenu.layer?.addSublayer(plus)
        entete.delegate = ressorts
        entete.fontSize = 12
        entete.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        entete.alignmentMode = .center
        entete.truncationMode = .end
        entete.opacity = 0
        contenu.layer?.addSublayer(entete)
        if let calque = contenu.layer {
            groupe.installer(dans: calque)
            miseEnValeur.installer(dans: calque)
            blocs.installer(dans: calque)
            separateurs.installer(dans: calque)
            calque.addSublayer(fonds.anneau)
        }
        languettes.installer(dans: self)
        groupe.bouton.setAccessibilityParent(self)
        groupe.bouton.appui = { [weak self] in self?.edition?() }
        updateTrackingAreas()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) n'est pas pris en charge")
    }

    override var isFlipped: Bool {
        true
    }

    /// Le panneau passe sur un écran d'une autre densité : textes et images suivent.
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let echelle = window?.backingScaleFactor ?? 2
        changerCalques(anime: false) {
            plus.contentsScale = echelle
            entete.contentsScale = echelle
            miniatures.forEach { $0.changerEchelle(echelle) }
            groupe.changerEchelle(echelle)
            blocs.changerEchelle(echelle)
        }
    }

    override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
        true
    }

    /// Le panneau change de taille : le verre le suit ; un cadre seul garde la taille de son contenu.
    override func resizeSubviews(withOldSize ancienne: NSSize) {
        super.resizeSubviews(withOldSize: ancienne)
        // Côte à côte, le panneau change de largeur en glissant : le contenu et l'en-tête le suivent.
        if disposition?.cadreCommun == nil {
            etatEcart.taille = bounds.size
            recalerEntete()
        }
        calerFond()
        recalerContenu()
        estomperBords()
    }

    /// Calques des miniatures dans la vue (tests et mémoire).
    var nombreCalques: Int {
        contenu.layer?.sublayers?.count(where: {
            $0 !== plus && $0 !== entete && $0 !== fonds.anneau && !groupe.contient($0) && !miseEnValeur.contient($0)
        }) ?? 0
    }

    /// Nouvelle capture pour la miniature `rang`, en fondu.
    func mettreAJour(_ rang: Int, capture: CaptureFenetre) {
        guard rang < miniatures.count else { return }
        miniatures[rang].montrer(capture, anime: true)
        if rang < boutons.count {
            boutons[rang].ancienne = capture.ancienne
        }
    }

    /// Met en valeur la miniature `rang` (souris dessus), ou aucune.
    func surligner(_ rang: Int?) {
        guard rang != survolee else { return }
        survolee = rang
        appliquerSurbrillance()
    }

    /// Surbrillance de la miniature montrée en taille réelle, ou d'aucune.
    func retenir(_ rang: Int?) {
        guard rang != retenue else { return }
        retenue = rang
        appliquerSurbrillance()
    }

    /// Surbrillance légère de la miniature du logo survolé dans la barre.
    func marquer(_ rang: Int?) {
        guard rang != marquee else { return }
        marquee = rang
        appliquerSurbrillance()
    }

    private func appliquerSurbrillance() {
        // Aperçu groupé : la légende dit la fenêtre survolée (ou montrée en taille réelle, ou celle du logo).
        let rang = survolee ?? retenue ?? marquee
        groupe.montrerLegende(rang.flatMap { $0 < boutons.count ? boutons[$0].titre : nil })
        // Un aperçu superposé, ou la case superposée d'un groupe parmi les miniatures.
        let superposees = disposition?.cadreCommun != nil
            || rang.flatMap { disposition?.groupeSuperpose(de: $0) } != nil
        // Son groupe (cadre commun) et, si le réglage le veut, les fenêtres de son app passent avec elle.
        let associees = superposees ? miseEnValeur.associees(a: rang) : []
        remonter(superposees ? rang : nil, associees: associees)
        changerCalques(anime: true) {
            for (index, miniature) in miniatures.enumerated() {
                miniature.surbrillance.opacity = index == survolee || index == retenue
                    || (superposees && index == rang) ? 1 : index == marquee || associees.contains(index) ? 0.45 : 0
            }
        }
        appliquerVisee()
    }

    // MARK: - Souris

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        // `.inVisibleRect` suit déjà la taille de la vue : la zone n'est jamais recréée (une zone neuve
        // sous la souris, à chaque image d'un agrandissement, renvoyait entrées et sorties).
        guard trackingAreas.isEmpty else { return }
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self
        ))
    }

    override func mouseEntered(with evenement: NSEvent) {
        entrer(point: convert(evenement.locationInWindow, from: nil))
    }

    override func mouseMoved(with evenement: NSEvent) {
        suivre(point: convert(evenement.locationInWindow, from: nil))
        languettes.mouvement?()
    }

    override func mouseExited(with _: NSEvent) {
        sortir()
    }

    /// Souris à `point` (coordonnées de la vue). Pendant le maintien, la fenêtre visée depuis le logo
    /// reste choisie.
    func suivre(point: NSPoint) {
        etatEcart.dernierPoint = point
        languettes.survoler(point)
        ecarterCase(sous: languettes.survolee == nil ? point : nil)
        groupe.survoler(groupe.zoneCrayon?.contains(point) == true)
        let rang = rangIcone?(point, false) ?? etatEcart.maintenue ?? rang(a: point)
        suivreIntention(point)
        if rang != survolee {
            surligner(rang)
            survol?(rang)
        }
        suivreBureau(point: point, rang: rang)
    }

    // MARK: - VoiceOver

    /// Envoi des notifications d'accessibilité (remplacé dans les tests).
    var poster: (Any, NSAccessibility.Notification) -> Void = { NSAccessibility.post(element: $0, notification: $1) }

    override func isAccessibilityElement() -> Bool {
        true
    }

    override func accessibilityChildren() -> [Any]? {
        (groupe.visible && groupe.avecCrayon ? [groupe.bouton] : [])
            + boutonsDansLOrdre.filter { $0.isAccessibilityElement() } + fonds.boutons + languettes.visibles
    }

    override func accessibilityRole() -> NSAccessibility.Role? {
        .group
    }

    override func accessibilityLabel() -> String? {
        libelle
    }
}

// MARK: - Contenu

extension ApercusVue {
    /// Remplace les miniatures. `deploiement` : elles descendent de quelques points en apparaissant.
    func afficher(_ contenuPanneau: ContenuApercus, accessibilite: AccessibiliteAffichage, deploiement: Bool) {
        let (elements, disposition, reste) = (contenuPanneau.elements, contenuPanneau.disposition, contenuPanneau.reste)
        // Panneau refait sous la souris (aperçus élargis) : la fenêtre gardée et celle maintenue restent les
        // mêmes, sinon le bureau écarté se replierait, puis se réécarterait autrement.
        let gardees = sourisDedans ? etatEcart.fenetres(parmi: fenetresMontrees) : nil
        let ecartees = sourisDedans ? Set(casesEcartees.keys) : []
        let grossie = sourisDedans ? visees.intention.retenue.flatMap { fenetresMontrees[safe: $0] } : nil
        let regarde = sourisDedans ? visees.dernierBureau : nil
        vider()
        self.disposition = disposition
        fonds.seul = contenuPanneau.bureauSeul.map { ($0, contenuPanneau.entete ?? "") }
        fenetresMontrees = elements.map(\.fenetre.id)
        etatEcart = EtatEcartVue(taille: bounds.size)
        if let gardees {
            etatEcart.reprendre(gardees, parmi: fenetresMontrees)
        }
        recalerContenu()
        fond.accessibilite = accessibilite
        calerFond()
        let sombre = fond.sombre
        let echelle = window?.backingScaleFactor ?? 2
        creerMiniatures(elements, disposition: disposition, sombre: sombre, echelle: echelle)
        poserPlus(disposition.plus, reste: reste, sombre: sombre, echelle: echelle)
        afficherEntete(contenuPanneau, contraste: accessibilite.contrasteAugmente, sombre: sombre, echelle: echelle)
        changerCalques(anime: false) {
            miseEnValeur.preparer(
                contenuPanneau,
                miniatures: miniatures.map(\.cadre),
                sombre: sombre,
                contraste: accessibilite.contrasteAugmente
            )
        }
        optionsEcart = contenuPanneau.superposition
        bureauPastille = contenuPanneau.bureauPastille
        preparerSuperposition(contenuPanneau, retenues: ecartees)
        visees.options = contenuPanneau.visee
        // La fenêtre grossie le reste, à son nouveau rang.
        if let grossie, visees.options.loupeFenetres != nil, let rang = fenetresMontrees.firstIndex(of: grossie) {
            visees.intention.reprendre(rang)
        }
        reprendreRegarde(regarde)
        appliquerVisee(anime: false)
        estomperBords()
        if deploiement {
            descendre()
        }
        libelle = contenuPanneau.entete.map(TextesAccessibilite.fenetresDuGroupe)
            ?? TextesApercus.fenetresDe(contenuPanneau.nomApp)
        construireAccessibilite(elements, reste: reste, groupes: contenuPanneau.groupes)
    }

    /// Retire les miniatures (fermeture : plus aucune image gardée par les calques).
    func vider() {
        miniatures.forEach { $0.cadre.removeFromSuperlayer() }
        miniatures = []
        boutons = []
        fonds.vider()
        disposition = nil
        fenetresMontrees = []
        survolee = nil
        marquee = nil
        retenue = nil
        superposition.vider()
        oublierVisee()
        casesEcartees = [:]
        bureauPastille = nil
        pastilleAttendue = false
        miseEnValeur.vider()
        plus.opacity = 0
        entete.opacity = 0
        groupe.cacher()
        blocs.afficher([], sombre: true, contraste: false, echelle: 2)
        separateurs.afficher([], sombre: true, contraste: false)
        estomperBords()
    }

    /// Un calque par miniature, à sa place.
    private func creerMiniatures(
        _ elements: [ElementApercu],
        disposition: DispositionApercus,
        sombre: Bool,
        echelle: CGFloat
    ) {
        miniatures = zip(elements, zip(disposition.cellules, disposition.images)).enumerated().map { rang, paire in
            let (element, cadres) = paire
            let miniature = CalquesMiniature(ressorts: ressorts, echelle: echelle, sombre: sombre)
            miniature.placer(
                cellule: cadres.0,
                image: cadres.1,
                superposee: disposition.cadreCommun != nil || disposition.groupeSuperpose(de: rang) != nil,
                sombre: sombre
            )
            miniature.remplir(element)
            miniature.cadre.isHidden = element.fenetre.estBureauVide
            contenu.layer?.addSublayer(miniature.cadre)
            return miniature
        }
    }

    /// « +N » dans sa case, ou caché.
    private func poserPlus(_ cadre: CGRect?, reste: Int, sombre: Bool, echelle: CGFloat) {
        changerCalques(anime: false) {
            if let cadre {
                plus.string = "+\(reste)"
                plus.contentsScale = echelle
                plus.foregroundColor = sombre ? CGColor(gray: 1, alpha: 0.75) : CGColor(gray: 0, alpha: 0.7)
                plus.frame = CGRect(x: cadre.minX, y: cadre.midY - 10, width: cadre.width, height: 20)
                plus.opacity = 1
            } else {
                plus.opacity = 0
            }
        }
    }

    /// Les miniatures apparaissent un peu plus haut, puis descendent avec le ressort de la barre (rien avec
    /// « Réduire les animations ») ; les cadres des groupes descendent avec leurs fenêtres.
    private func descendre() {
        changerCalques(anime: false) {
            miniatures.forEach { $0.cadre.position.y -= 10 }
            miseEnValeur.decaler(dy: -10)
        }
        changerCalques(anime: true) {
            miniatures.forEach { $0.cadre.position.y += 10 }
            miseEnValeur.decaler(dy: 10)
        }
    }
}

// MARK: - Aperçu groupé : la fenêtre visée devant

extension ApercusVue {
    /// Calque du contenu (miniatures, en-tête), que la bande estompe sur ses bords.
    var calqueContenu: CALayer? {
        contenu.layer
    }

    /// Nombre de miniatures affichées.
    var nombre: Int {
        miniatures.count
    }

    /// Texte de l'en-tête (vide sans groupe).
    var texteEntete: String {
        entete.opacity > 0 ? entete.string as? String ?? "" : ""
    }

    /// Texte du « +N » (vide s'il n'y en a pas).
    var textePlus: String {
        plus.opacity > 0 ? plus.string as? String ?? "" : ""
    }

    /// Image de la miniature `rang` (tests) : une capture, ou l'icône de l'app.
    func capture(_ rang: Int) -> CaptureFenetre? {
        rang < miniatures.count ? miniatures[rang].capture : nil
    }

    /// Indice « ancienne » visible sur la miniature `rang` (tests).
    func indiceAncienne(_ rang: Int) -> Bool {
        rang < miniatures.count && miniatures[rang].indice.opacity > 0
    }

    /// Opacité de la surbrillance de la miniature `rang` (tests).
    func surbrillance(_ rang: Int) -> Float {
        rang < miniatures.count ? miniatures[rang].surbrillance.opacity : 0
    }

    /// Miniature remontée au-dessus des autres dans le cadre commun d'un aperçu groupé par la surbrillance (la
    /// fenêtre grossie passée devant compte au plan qu'elle avait).
    var miniatureDevant: Int? {
        miniatures.indices.first { rang in
            let devant = visees.devant.flatMap { $0.rang == rang ? $0.plan : nil }
            return (devant ?? miniatures[rang].cadre.zPosition) >= 1
        }
    }

    /// La miniature `rang` (fenêtre du logo ou de la miniature sous la souris) passe au-dessus des autres
    /// du cadre commun, en pleine surbrillance, ses `associees` (groupe, app) juste dessous, puis reprend
    /// sa place (`nil`) : sans animation (rien ne glisse, « Réduire les animations » compris) ni nouvelle
    /// capture (les images restent dans leurs calques).
    private func remonter(_ rang: Int?, associees: Set<Int>) {
        changerCalques(anime: false) {
            for (index, miniature) in miniatures.enumerated() {
                miniature.cadre.zPosition = index == rang ? 1 : associees.contains(index) ? 0.5 : 0
            }
            miseEnValeur.remonter(groupeDe: rang)
        }
    }
}
