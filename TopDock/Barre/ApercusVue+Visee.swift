import AppKit

// MARK: - Loupe et assombrissement dans les bureaux en miniature

/// La souris vise un bureau et une fenêtre, sur les aperçus ou par la barre (`ViseeApercus`) : sur les aperçus, la
/// fenêtre où elle se pose dans un bureau en miniature grossit à sa place, les autres reculent d'un même cran
/// (`LoupeFenetres`) ; et ce qui n'est pas visé s'assombrit (réglages, `OptionsVisee`). Tout glisse en `dureeVisee`
/// quand la visée change, et rien ne bouge tant qu'elle reste la même.
extension ApercusVue {
    /// Durée du grossissement et du fondu du voile.
    static let dureeVisee: CFTimeInterval = 0.12

    /// Ce que la souris vise : sur les aperçus, la miniature sous elle et son bureau (entre deux bureaux, le dernier
    /// survolé ; avant le premier, ce que vise la barre) ; sinon, par la barre, la miniature de l'icône survolée et le
    /// bureau de la pastille. Sur le fond d'un bureau, aucune fenêtre : toutes reviennent à leur taille.
    var viseeApercus: ViseeApercus {
        guard sourisDedans else {
            // Sortie des aperçus, pas encore revenue sur la barre (comme l'écart, `pastilleAttendue`) : le dernier
            // bureau regardé le reste. En remontant vers sa pastille, il s'éteignait, puis se rallumait.
            if pastilleAttendue, let regarde = visees.dernierBureau {
                return ViseeApercus(bureau: regarde, fenetre: nil, directe: true)
            }
            return viseeParLaBarre
        }
        let rang = survolee
        // Entrée hors de tout bureau, avant d'en avoir regardé un : rien ne change avant l'arrivée sur une case, la
        // visée reste celle de la barre. Tout s'éclaircissait, puis s'assombrissait de nouveau sur la case.
        guard rang != nil || bureauVise != nil || visees.dernierBureau != nil else { return viseeParLaBarre }
        // Une fenêtre libre (celle d'une icône, à côté de bureaux en miniature) est sur le bureau de la pastille.
        let bureau = rang.map { bureau(deRang: $0) ?? bureauPastille } ?? bureauVise ?? visees.dernierBureau
        return ViseeApercus(bureau: bureau, fenetre: rang, directe: true, grossie: visees.intention.retenue)
    }

    /// Par la barre : le bureau de la pastille, et la miniature de l'icône survolée.
    private var viseeParLaBarre: ViseeApercus {
        ViseeApercus(bureau: bureauPastille ?? fonds.seul?.bureau, fenetre: marquee, directe: false)
    }

    /// Rangs des fenêtres de chaque bureau montré en miniature : le bureau seul, ou chaque case côte à côte.
    var rangsParBureau: [UInt64: [Int]] {
        if let seul = fonds.seul {
            return [seul.bureau: Array(calquesMiniatures.indices)]
        }
        let cases = (disposition?.groupesInclus ?? []).compactMap { groupe in groupe.bureau.map { ($0, groupe.rangs) } }
        return Dictionary(cases) { premier, _ in premier }
    }

    /// Réglages de la visée (autre genre de bureau, sans que les aperçus se rouvrent) et visée relue : la pastille
    /// survolée a pu changer.
    func regler(visee options: OptionsVisee) {
        visees.options = options
        if options.loupeFenetres == nil {
            oublierIntention()
        }
        appliquerVisee()
    }

    /// Grossit la fenêtre visée à sa place, les autres reculant d'un même cran (`LoupeFenetres`), et assombrit ce
    /// qui n'est pas visé, ou ramène tout, en `dureeVisee` (d'un coup avec « Réduire les animations », ou `anime`
    /// faux). La rangée ou la case qui glissent ou grandissent, la loupe les suit sans glisser. Les icônes posées sur
    /// les fenêtres les suivent. Rien si rien ne change.
    func appliquerVisee(anime: Bool = true) {
        if let bureau = bureauVise, sourisDedans {
            visees.dernierBureau = bureau
        }
        let visee = viseeApercus
        let effets = EffetsVisee.calculer(visee, options: visees.options, bureaux: rangsParBureau)
        let loupe = cadresLoupe(effets.loupe)
        defer { garderDevant(effets.loupe?.rang) }
        let assombri = effets.voiles != visees.effets.voiles || effets.voilesBureaux != visees.effets.voilesBureaux
        let deformation = loupe.cadres != visees.cadres || effets.loupe?.rang != visees.effets.loupe?.rang
        // La même fenêtre grossie, son bureau posé de même (la rangée ou la case ont pu glisser ou grandir) : la
        // loupe les suit sans glisser.
        let suivie = loupe.pose.map { $0.suit(visees.pose) } == true && effets.loupe == visees.effets.loupe
        visees.effets = effets
        visees.cadres = loupe.cadres
        visees.pose = loupe.pose
        visees.zoneLoupe = effets.loupe.flatMap { cadreLocal($0.bureau) }
        let duree = anime ? Self.dureeVisee : 0
        let glissement = anime && !suivie ? Self.dureeVisee : nil
        if deformation {
            glisserCalques(duree: glissement) {
                for (rang, miniature) in calquesMiniatures.enumerated() {
                    miniature.deformer(loupe.cadres[rang], grossie: rang == effets.loupe?.rang)
                }
            }
            loupeDeplacee?(glissement)
        }
        guard assombri else { return }
        for (rang, miniature) in calquesMiniatures.enumerated() {
            fondre(miniature.voile, vers: Float(effets.voiles[rang] ?? 0), duree: duree)
        }
        blocs.assombrir(effets.voilesBureaux, duree: duree)
        groupe.assombrir(fonds.seul.flatMap { effets.voilesBureaux[$0.bureau] } ?? 0, duree: duree)
    }

    /// Cadres que la loupe donne aux fenêtres posées du bureau de la fenêtre grossie, par rang, et ce bureau tel
    /// qu'il est posé ; rien sans loupe.
    private func cadresLoupe(_ loupe: EffetsVisee.Loupe?) -> (cadres: [Int: CGRect], pose: PoseLoupe?) {
        guard let loupe, let disposition, let zone = cadreLocal(loupe.bureau), let rangs = rangsParBureau[loupe.bureau]
        else {
            return ([:], nil)
        }
        // Un bureau seul, ou une case : toutes ses fenêtres sont posées à leur place.
        let posees = rangs.filter {
            disposition.images.indices.contains($0)
                && (disposition.cadreCommun != nil || disposition.groupeSuperpose(de: $0) != nil)
        }.sorted()
        guard let cible = posees.firstIndex(of: loupe.rang) else { return ([:], nil) }
        let images = posees.map { disposition.images[$0] }
        let pose = PoseLoupe(bureau: loupe.bureau, zone: zone, images: images)
        // La même loupe sur le même bureau posé de même (surbrillance relue, souris passée sur une autre fenêtre) :
        // les mêmes cadres, sans les recalculer.
        if loupe == visees.effets.loupe, pose == visees.pose, zone == visees.zoneLoupe {
            return (visees.cadres, pose)
        }
        let cadres = LoupeFenetres.cadres(images, cible: cible, zone: zone, facteur: loupe.facteur)
        return (Dictionary(zip(posees, cadres)) { premier, _ in premier }, pose)
    }

    /// La souris à `point` sur les aperçus : la fenêtre sous elle (son icône posée comprise, jamais celle maintenue
    /// depuis le logo) devient la visée de la loupe aussitôt (`IntentionLoupe`).
    func suivreIntention(_ point: NSPoint) {
        // Sans loupe des fenêtres, ou sans bureau en miniature, rien à grossir.
        guard visees.options.loupeFenetres != nil, !rangsParBureau.isEmpty,
              visees.intention.suivre(rangIcone?(point, false) ?? rang(a: point)) else { return }
        noterLoupe()
        appliquerVisee()
    }

    /// Le journal dit quelle fenêtre grossit, ou que plus rien ne grossit.
    private func noterLoupe() {
        guard let rang = visees.intention.retenue else {
            visees.journal?("aperçus : loupe des fenêtres retirée (souris hors des fenêtres)")
            return
        }
        let fenetre = fenetresMontrees[safe: rang].map { "fenêtre \($0)" } ?? "rang \(rang)"
        visees.journal?("aperçus : \(fenetre) grossie")
    }

    /// Les copies d'icônes partent vers leurs miniatures, où elles ne comptent qu'une fois posées : à leur arrivée,
    /// la souris est relue, et celle restée immobile sur l'une d'elles la vise sans attendre un mouvement.
    func relireALArriveeDesIcones() {
        visees.tacheArrivee?.cancel()
        visees.tacheArrivee = visees.attendre?(.seconds(TrajetIcone.duree)) { [weak self] in
            self?.visees.tacheArrivee = nil
            self?.relireSouris()
        }
    }

    /// La souris, immobile, est relue où elle est à l'écran (la vue a pu glisser sous elle). Aperçus refermés
    /// entre-temps
    /// (un clic, un menu), rien.
    private func relireSouris() {
        guard sourisDedans, let window, window.isVisible else { return }
        if let souris = positionSouris?() {
            etatEcart.dernierPoint = convert(window.convertPoint(fromScreen: souris), from: nil)
        }
        if let point = etatEcart.dernierPoint {
            suivre(point: point)
        }
    }

    /// Plus rien de visé (souris sortie, aperçus refaits).
    func oublierIntention() {
        visees.intention.oublier()
    }

    /// Fenêtre grossie sous `point` (coordonnées de la vue) : grossie, elle reste visée sur toute sa taille, devant
    /// ses voisines.
    func rangGrossi(a point: NSPoint) -> Int? {
        guard let rang = visees.effets.loupe?.rang,
              calquesMiniatures[safe: rang]?.cadreGrossi?.contains(point) == true
        else {
            return nil
        }
        return rang
    }

    /// La fenêtre grossie passe devant les autres, fenêtre en surbrillance comprise (`planGrossie`) ; celle qui
    /// l'était reprend le plan qu'elle avait. La surbrillance remet chaque fenêtre à son plan (`remonter`), puis la
    /// visée la fait repasser devant.
    private func garderDevant(_ rang: Int?) {
        let miniature = rang.flatMap { calquesMiniatures[safe: $0] }
        let devant = miniature?.cadre.zPosition == Self.planGrossie
        guard visees.devant?.rang != rang || miniature != nil && !devant else { return }
        changerCalques(anime: false) {
            if let ancienne = visees.devant, ancienne.rang != rang,
               let quittee = calquesMiniatures[safe: ancienne.rang], quittee.cadre.zPosition == Self.planGrossie
            {
                quittee.cadre.zPosition = ancienne.plan
            }
            visees.devant = nil
            guard let rang, let miniature, !devant else { return }
            visees.devant = FenetreDevant(rang: rang, plan: miniature.cadre.zPosition)
            miniature.cadre.zPosition = Self.planGrossie
        }
    }

    /// Plan de la fenêtre grossie : devant la fenêtre en surbrillance (1), derrière le contour d'un groupe passé
    /// devant (1,05).
    static let planGrossie: CGFloat = 1.02

    /// Cadre affiché de l'image de chaque miniature (loupe comprise), dans l'ordre du panneau.
    var imagesAffichees: [CGRect] {
        (disposition?.images ?? []).enumerated().map { rang, image in
            calquesMiniatures[safe: rang]?.cadreAffiche ?? image
        }
    }

    /// Panneau refait sous la souris (aperçus élargis par une languette) : le bureau regardé le reste s'il est
    /// encore montré, comme les bureaux écartés ; sinon, la souris sur la languette, celui de la pastille
    /// s'éclairait à sa place.
    func reprendreRegarde(_ regarde: UInt64?) {
        guard let regarde, fenetresMontrees.indices.contains(where: { bureau(deRang: $0) == regarde }) else { return }
        visees.dernierBureau = regarde
    }

    /// Panneau vidé : plus rien de grossi ni d'assombri.
    func oublierVisee() {
        oublierIntention()
        visees.effets = .aucun
        visees.cadres = [:]
        visees.pose = nil
        visees.devant = nil
        visees.zoneLoupe = nil
        visees.dernierBureau = nil
    }
}

/// État de la visée dans la vue des aperçus (écrit seulement par ApercusVue*.swift).
struct EtatVisee {
    var options = OptionsVisee()
    /// Effets appliqués, les cadres que la loupe donne aux fenêtres de son bureau, et ce bureau tel qu'il était posé.
    var effets = EffetsVisee.aucun
    var cadres: [Int: CGRect] = [:]
    var pose: PoseLoupe?
    /// Fenêtre que la loupe a fait passer devant, et le plan qu'elle avait avant.
    var devant: FenetreDevant?
    /// Cadre du bureau pour lequel les cadres de la loupe ont été calculés.
    var zoneLoupe: CGRect?
    /// Dernier bureau survolé sur les aperçus : entre deux bureaux, il reste visé.
    var dernierBureau: UInt64?
    /// Fenêtre visée par la loupe : celle sous la souris (`IntentionLoupe`), et le journal d'activité (remplacé par les
    /// aperçus).
    var intention = IntentionLoupe()
    var journal: (@MainActor (String) -> Void)?
    /// Relecture de la souris à l'arrivée des icônes posées (`relireALArriveeDesIcones`), et son attente (celle des
    /// aperçus).
    var tacheArrivee: Task<Void, Never>?
    var attendre: (@MainActor (Duration, @escaping @MainActor () -> Void) -> Task<Void, Never>)?
}

/// Opacité de `calque` vers `opacite`, en fondu de `duree` secondes depuis ce qui est affiché (aussitôt si `duree`
/// est nulle).
@MainActor
func fondre(_ calque: CALayer, vers opacite: Float, duree: CFTimeInterval) {
    let affichee = calque.presentation()?.opacity ?? calque.opacity
    guard opacite != calque.opacity || affichee != opacite else { return }
    changerCalques(anime: false) { calque.opacity = opacite }
    guard duree > 0, affichee != opacite else {
        calque.removeAnimation(forKey: "voile")
        return
    }
    let fondu = CABasicAnimation(keyPath: "opacity")
    fondu.fromValue = affichee
    fondu.toValue = opacite
    fondu.duration = duree
    fondu.timingFunction = CAMediaTimingFunction(name: .easeOut)
    calque.add(fondu, forKey: "voile")
}

/// Fenêtre passée devant les autres par la loupe, et le plan qu'elle avait avant.
struct FenetreDevant: Equatable {
    var rang: Int
    var plan: CGFloat
}

/// Un bureau sous la loupe tel qu'il est posé : les places de ses fenêtres, en parts de son cadre. Le même d'une
/// disposition à l'autre (la rangée a pu glisser, la case grandir), la loupe le suit sans glisser.
struct PoseLoupe: Equatable {
    var bureau: UInt64
    var images: [CGRect]

    init(bureau: UInt64, zone: CGRect, images: [CGRect]) {
        self.bureau = bureau
        self.images = images.map { image in
            CGRect(
                x: (image.minX - zone.minX) / max(zone.width, 1),
                y: (image.minY - zone.minY) / max(zone.height, 1),
                width: image.width / max(zone.width, 1),
                height: image.height / max(zone.height, 1)
            )
        }
    }

    /// Même bureau, fenêtres aux mêmes places à un millième près (arrondis d'une case qui grandit).
    func suit(_ autre: PoseLoupe?) -> Bool {
        guard let autre, autre.bureau == bureau, autre.images.count == images.count else { return false }
        return zip(images, autre.images).allSatisfy { un, deux in
            abs(un.minX - deux.minX) < 0.001 && abs(un.minY - deux.minY) < 0.001
                && abs(un.width - deux.width) < 0.001 && abs(un.height - deux.height) < 0.001
        }
    }
}
