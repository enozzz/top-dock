import AppKit

/// Endroit de resize tiré à la souris : un bord de la barre ou le trait entre deux de ses parties (`EndroitResize`).
struct TirageEndroit: Equatable {
    /// Abscisse de l'autre bout de la barre (`boutLibre`), au déplacement `delta`.
    struct BoutLibre: Equatable {
        let delta: CGFloat
        let x: CGFloat
    }

    let ecran: String
    let endroit: EndroitResize
    /// Parties de la barre affichée à l'appui, et celles de la barre au repos.
    let parties: [PartiePlacee]
    let partiesRepos: [PartiePlacee]
    /// Bords de la barre au repos à l'appui, depuis le bord gauche de l'écran.
    let repos: ClosedRange<CGFloat>
    /// Barre étendue par un survol à l'appui : elle reste étendue, et c'est elle qui s'étire (`etirer`). `nil` : au
    /// repos, la barre est redisposée avec les places du tirage (`placesTirees`).
    let etalee: DispositionBarre?
    /// Déplacement permis depuis l'appui (`ParametresMiseEnPage.course`) : il comprend toujours 0.
    let course: ClosedRange<CGFloat>
    /// Abscisse de l'appui, globale.
    let depart: CGFloat
    /// Entre deux parties (ligne du trait comprise) ou entre le bord et la première pastille, en abscisses
    /// globales : un appui qui y reste un clic ne va à aucune pastille (le premier clic d'un double-clic ne change
    /// pas de bureau).
    let ecart: ClosedRange<CGFloat>
    /// Ce que l'étagère cédait à la partie à sa gauche à l'appui (`ajusterEtagere`) : les places sont comptées en
    /// places posées (`places`).
    var cession: CessionEtagere?
    /// Ce que peut prendre la partie à gauche de l'étagère au repos (`bornesPartie`) : au-delà, ce qu'elle a est ce
    /// que l'étagère lui laisse.
    var hautVoisine: CGFloat = .infinity
    /// Le premier geste a passé `seuil`.
    var commence = false
    /// Déplacement de l'endroit depuis l'appui, dans `course`.
    var delta: CGFloat = 0
    var debut: Date = .distantPast
    /// Au repos, l'abscisse où serait l'autre bout de la barre à `delta` avec sa propre position (`positionnee`) :
    /// s'il y reste, la position n'a pas besoin d'être retenue.
    var boutLibre: BoutLibre?

    /// Sous ce déplacement, l'appui reste un clic ; sous le second, aussi s'il dure moins de `dureeClic`
    /// (un clic tremblé ne pose pas un réglage durable).
    static let seuil: CGFloat = 4
    static let seuilRapide: CGFloat = 10
    static let dureeClic: TimeInterval = 0.3
    /// Une image à 60 images/s.
    static let dureeImage: Duration = .milliseconds(16)
    /// Filet d'un relâchement jamais reçu (interception coupée).
    static let filet: Duration = .milliseconds(150)
    /// Zone sensible autour d'un bord : surtout dans la barre, un peu dehors.
    static let dedans: CGFloat = 6
    static let dehors: CGFloat = 4

    /// Déplacement pour une souris à l'abscisse globale `x`.
    func delta(pour x: CGFloat) -> CGFloat {
        min(max((x - depart).rounded(), course.lowerBound), course.upperBound)
    }

    /// Place de chaque partie que l'endroit change, déplacé de `delta` : sa place au repos (celle affichée pour une
    /// partie que seul le survol montre), plus le changement. Comptée en place posée : ce que l'étagère cède à sa
    /// voisine (`cession`) lui revient, sauf pour le trait entre elles (`traitEtagere`), qui pose où il est lâché le
    /// plus loin que l'étagère peut aller vers la gauche. Tirer le bord droit change donc le maximum de l'étagère
    /// sans toucher à ce plus loin, et une partie de gauche tirée seule le garde aussi. Un trait de l'étagère que
    /// seul un survol montre (entre elle et les bureaux d'un autre écran) compte comme celui du repos : la partie
    /// qui est à sa gauche au repos prend ce que l'étagère gagne ou perd, rien n'est retenu pour l'autre. Ce que
    /// cette voisine a au-delà de ce qu'elle peut prendre (`hautVoisine`) reste à l'étagère, qui le lui cède.
    func places(_ delta: CGFloat) -> [PartieBarre: CGFloat] {
        if let tiree = etagereTiree(delta), let voisine = voisineRepos {
            let gain = tiree - (partiesRepos.last?.largeur ?? tiree)
            let place = voisine.partie.largeur - gain
            let surplus = max(0, place - hautVoisine)
            return [.etagere: tiree + surplus, voisine.partie.partie: place - surplus]
        }
        var places: [PartieBarre: CGFloat] = [:]
        for rang in endroit.effet.parties {
            guard let partie = parties[safe: rang] else { continue }
            let base = partiesRepos.first { $0.partie == partie.partie }?.largeur ?? partie.largeur
            places[partie.partie] = base + endroit.effet.changement(rang, delta: delta)
        }
        guard let cession, !traitEtagere else { return places }
        for (partie, place) in places {
            places[partie] = place + cession.ecart(partie)
        }
        return places
    }

    /// Le trait entre l'étagère et la partie à sa gauche : pendant le tirage, l'étagère prend sa largeur sous la
    /// souris (`etagereTiree`), le trait suit la souris ; au relâchement, elle se resserre sur ses apps, la partie de
    /// gauche prenant le reste.
    var traitEtagere: Bool {
        let changees = Set(endroit.effet.parties.compactMap { parties[safe: $0]?.partie })
        return changees.count > 1 && changees.contains(.etagere)
    }

    /// Pendant le tirage du trait de l'étagère, sa largeur sous la souris au déplacement `delta`, depuis sa place au
    /// repos (`ParametresMiseEnPage.etagereTiree`) ; `nil` pour un autre endroit.
    func etagereTiree(_ delta: CGFloat) -> CGFloat? {
        guard traitEtagere, let etagere = rangEtagere, let repos = partiesRepos.last, repos.partie == .etagere else {
            return nil
        }
        return repos.largeur + endroit.effet.changement(etagere, delta: delta)
    }

    /// L'écart de l'endroit à la limite `limite` entre les parties `parties` d'une barre de bords `barre` (abscisses
    /// globales) : entre deux parties, ligne du trait comprise, ou entre un bord et la première pastille.
    static func ecart(_ limite: Int, parties: [PartiePlacee], barre: ClosedRange<CGFloat>) -> ClosedRange<CGFloat> {
        let (gauche, droite) = (barre.lowerBound, barre.upperBound)
        return switch limite {
        case 0: gauche - dehors ... gauche + parties[0].debut
        case parties.count: gauche + parties[parties.count - 1].fin ... droite + dehors
        default: gauche + parties[limite - 1].fin ... gauche + parties[limite].debut + 1
        }
    }

    /// Rang de l'étagère dans la barre affichée à l'appui, si elle en est la dernière partie.
    var rangEtagere: Int? {
        parties.last?.partie == .etagere ? parties.count - 1 : nil
    }

    /// La partie qui est à gauche de l'étagère au repos (celle qui reçoit ce qu'elle cède), avec son rang dans la
    /// barre affichée à l'appui : pendant un survol, les bureaux d'un autre écran peuvent apparaître entre elles.
    var voisineRepos: (rang: Int, partie: PartiePlacee)? {
        Self.voisineRepos(parties: parties, repos: partiesRepos)
    }

    static func voisineRepos(parties: [PartiePlacee], repos: [PartiePlacee]) -> (rang: Int, partie: PartiePlacee)? {
        guard parties.count >= 2, parties.last?.partie == .etagere, repos.count >= 2, repos.last?.partie == .etagere
        else {
            return nil
        }
        let voisine = repos[repos.count - 2]
        guard let rang = parties.dropLast().lastIndex(where: { $0.partie == voisine.partie }) else { return nil }
        return (rang, voisine)
    }

    /// La position retenue au relâchement d'un bord du repos : sans elle, l'autre bout de la barre bougerait.
    var positionNecessaire: Bool {
        guard etalee == nil, let boutLibre, boutLibre.delta == delta else { return true }
        let bout = endroit.effet.gauche ? repos.upperBound : repos.lowerBound
        return abs(boutLibre.x - bout) > 0.5
    }

    /// Logos de chaque pastille de la partie, au repos si elle y est.
    func logos(_ partie: PartieBarre) -> [Int] {
        (partiesRepos.first { $0.partie == partie } ?? parties.first { $0.partie == partie })?.logos ?? []
    }
}

// MARK: - Endroits de resize

/// Comme le bord d'une fenêtre, chaque endroit de resize de la barre se tire à la souris : ses deux bords et les
/// traits entre ses parties (`EndroitResize`). Tous font la même chose : changer la place des parties qui les
/// touchent, ce qui est au-delà suivant. Au repos, la barre est redisposée avec ces places ; pendant un survol, la
/// barre étendue s'étire et le survol continue. Au relâchement, les places sont retenues, et pour un bord de la barre
/// au repos, sa position aussi (`BarresController+Parties`).
extension BarresController {
    /// Un endroit est tiré : la barre suit la souris, plus rien d'autre ne démarre dessus.
    var tirageEnCours: Bool {
        etatZones.tirage?.commence == true
    }

    /// Barre arrivée sous une souris immobile : poignée revue, sauf pendant un tirage, où elle reste celle de
    /// l'endroit tiré, même souris en butée.
    func reverifierPoignee(_ barre: Barre) {
        if !tirageEnCours {
            barre.panel.vue.reverifierPoignee()
        }
    }

    /// Zones d'appui des deux bords (coordonnées du haut) : un appui y est avalé, même juste à côté de la barre,
    /// sauf là où elle passe sur les menus ou les icônes (ils restent cliquables à ras). Aucune pendant un
    /// glissement : la barre n'est pas à sa place. Fenêtre élargie pour la loupe : aux bords de la barre.
    func zonesBords(_ barre: Barre) -> [CGRect] {
        guard barre.glissement == nil else { return [] }
        let vue = barre.panel.vue
        let hauteur = barre.ecran.hauteurBarreMenus
        let bords = bordsBarre(barre)
        let dedans = TirageEndroit.dedans
        let recouverts = etatZones.recouverts[barre.ecran.identifiant] ?? (0, 0)
        let dehorsGauche = recouverts.gauche > 0 ? 0 : TirageEndroit.dehors
        let dehorsDroite = recouverts.droite > 0 ? 0 : TirageEndroit.dehors
        let origine = origineHaut(barre)
        let poignees = Set(vue.resize.endroits.compactMap { endroit -> CoteBarre? in
            if case let .bord(cote) = endroit.poignee {
                cote
            } else {
                nil
            }
        })
        return [
            vue.bordsCoupes.gauche || !poignees.contains(.gauche) ? nil
                : CGRect(x: bords.lowerBound - dehorsGauche, y: 0, width: dehorsGauche + dedans, height: hauteur),
            vue.bordsCoupes.droite || !poignees.contains(.droite) ? nil
                : CGRect(x: bords.upperBound - dedans, y: 0, width: dehorsDroite + dedans, height: hauteur),
        ].compactMap { $0?.offsetBy(dx: origine.x, dy: origine.y) }
    }

    /// Endroit de resize de `barre` sous le point (coordonnées du haut), s'il y en a un.
    private func endroit(de barre: Barre, en point: CGPoint) -> EndroitResize? {
        guard barre.glissement == nil else { return nil }
        let origine = origineHaut(barre)
        return barre.panel.vue.endroit(a: NSPoint(x: point.x - origine.x, y: point.y - origine.y))
    }

    /// Appui gauche sur un endroit de resize : retenu. Reste un clic tant que la souris ne s'éloigne pas
    /// (`recevoirTirage`). ⌥ + clic garde son action sur la pastille d'à côté.
    func commencerTirage(_ clic: ClicIntercepte) -> Bool {
        abandonnerTirage()
        guard clic.bouton == .gauche, clic.modificateurs.isEmpty, !clic.option, !gesteEnCours, !operationExclusive,
              !operationEnCours, !selectionActive
        else {
            return false
        }
        for (identifiant, barre) in barres where barre.visible {
            guard let endroit = endroit(de: barre, en: clic.point),
                  let tirage = nouveauTirage(endroit, barre: barre, depart: clic.point.x)
            else {
                continue
            }
            etatZones.tirage = tirage
            let etat = tirage.etalee == nil ? "au repos" : "au survol"
            noter(.geste, "appui sur le \(endroit.nom) de \(identifiant) \(etat)")
            return true
        }
        return false
    }

    /// Tirage d'un endroit de la barre telle qu'elle est affichée : au repos, ou étendue par un survol.
    private func nouveauTirage(_ endroit: EndroitResize, barre: Barre, depart: CGFloat) -> TirageEndroit? {
        let identifiant = barre.ecran.identifiant
        let parties = barre.panel.vue.resize.parties
        guard let disposition = barre.disposition, !parties.isEmpty else { return nil }
        let parametres = parametresMiseEnPage(de: identifiant)
        let ecran = barre.ecran.cadre.minX
        let affichee = barre.cadre.minX - ecran ... barre.cadre.maxX - ecran
        // Pendant un survol, la barre au repos telle que les tirages déjà relâchés l'ont changée.
        let repos = etatZones.reposEtendus[identifiant]
            ?? (barre.cadreRepos.minX - ecran ... barre.cadreRepos.maxX - ecran)
        let etalee = survol?.ecran == identifiant ? disposition : nil
        // Au repos, la barre reste dans la place qu'elle peut garder une fois lâchée (`placeDuTirage`), jusqu'à la
        // marge réduite, où vont une place posée qui ne tient pas à la marge normale et la position manuelle que le
        // bord retient (`disposer`, `positionner`) ; étendue, dans la zone de la barre de menus, comme le survol.
        let marge = min(disposition.marge, parametres.margeReduite)
        let place = placeDuTirage(barre)
        let libre = place.bordGauche(marge: marge) ... max(
            place.bordGauche(marge: marge),
            place.bordDroit(marge: marge)
        )
        let etendue = etalee == nil ? libre : barre.ecran.zoneBarre(a: disposition.x)
        let cession = etatZones.cessionsEtagere[identifiant]
        let posees = parties.enPlacesPosees(cession, effet: endroit.effet)
        var course = parametres.course(endroit.effet, parties: posees, barre: affichee, etendue: etendue)
        course = parametres.courseEtagere(
            course,
            effet: endroit.effet,
            parties: parties,
            repos: barre.partiesRepos,
            cession: cession?.largeur ?? 0
        )
        if etalee != nil, case let .bord(_, cote, true) = endroit.effet {
            // Le bord de la barre au repos reste dans sa place : c'est là qu'il sera au retour.
            course = cote == .gauche
                ? max(course.lowerBound, min(0, libre.lowerBound - repos.lowerBound)) ... course.upperBound
                : course.lowerBound ... min(course.upperBound, max(0, libre.upperBound - repos.upperBound))
        }
        let voisine = TirageEndroit.voisineRepos(parties: parties, repos: barre.partiesRepos)?.partie
        return TirageEndroit(
            ecran: identifiant,
            endroit: endroit,
            parties: parties,
            partiesRepos: barre.partiesRepos,
            repos: repos,
            etalee: etalee,
            course: course,
            depart: depart,
            ecart: TirageEndroit.ecart(endroit.limite, parties: parties, barre: barre.cadre.minX ... barre.cadre.maxX),
            cession: cession,
            hautVoisine: voisine.map { parametres.bornesPartie($0.partie, logos: $0.logos).upperBound } ?? .infinity,
            debut: horloge()
        )
    }

    /// Glissement ou relâchement d'un appui retenu sur un endroit. Faux : ce n'est pas un tirage.
    func recevoirTirage(_ clic: ClicIntercepte) -> Bool {
        guard var tirage = etatZones.tirage else { return false }
        switch clic.phase {
        case .appui, .passage:
            return false
        case .glisse:
            if !tirage.commence {
                let ecart = abs(clic.point.x - tirage.depart)
                let rapide = horloge().timeIntervalSince(tirage.debut) < TirageEndroit.dureeClic
                guard ecart >= (rapide ? TirageEndroit.seuilRapide : TirageEndroit.seuil) else { return true }
                tirage.commence = true
                etatZones.tirage = tirage
                debuterTirage(tirage)
            }
            etatZones.signeTirage = true
            let delta = tirage.delta(pour: clic.point.x)
            guard delta != tirage.delta else { return true }
            tirage.delta = delta
            etatZones.tirage = tirage
            demanderImageTirage()
        case .relache:
            relacher(tirage, clic: clic)
        }
        return true
    }

    /// Relâchement : un tirage commencé est retenu, sinon c'est un clic (ou le second d'un double-clic).
    private func relacher(_ appuye: TirageEndroit, clic: ClicIntercepte) {
        var tirage = appuye
        etatZones.imageTirage?.cancel()
        etatZones.imageTirage = nil
        etatZones.filetTirage?.cancel()
        etatZones.filetTirage = nil
        if tirage.commence {
            // La dernière image, que l'attente d'une image aurait pu laisser de côté : la barre montre ce qui est
            // retenu.
            tirage.delta = tirage.delta(pour: clic.point.x)
            etatZones.tirage = tirage
            dessinerTirage()
            // Abandonné en chemin (barre cachée) : rien à retenir.
            guard let dessine = etatZones.tirage else { return }
            tirage = dessine
        }
        etatZones.tirage = nil
        if tirage.commence {
            retenir(tirage)
            resserrerEtagereEtendue(tirage)
            noterReposEtendu(tirage)
            barres[tirage.ecran]?.panel.vue.reverifierPoignee()
            // Relâché hors de la barre étendue : le survol finit, comme si la souris venait d'en sortir.
            if tirage.etalee != nil, survol != nil, !sourisSurBarreOuApercus() {
                sortir()
            }
        } else if !doubleClic(tirage), !tirage.ecart.contains(tirage.depart) || surLePlus(clic, ecran: tirage.ecran) {
            cliquerBarre(clic)
        }
    }

    /// Le relâchement `clic` tombe sur un « + » de la barre de `ecran` (le sien ou un gardé, `PlusGardes`) : un clic,
    /// même dans l'écart du bord droit (la zone intérieure du bord couvre la fin du « + » au bout de la rangée).
    private func surLePlus(_ clic: ClicIntercepte, ecran: String) -> Bool {
        guard let barre = barres[ecran], barre.visible else { return false }
        let origine = origineHaut(barre)
        let vue = barre.panel.vue
        let point = NSPoint(x: clic.point.x - origine.x, y: clic.point.y - origine.y)
        return vue.surLePlus(point) || vue.plusGardes.bureau(sous: point, hauteur: vue.hauteurBarre) != nil
    }

    /// Début d'un tirage : ce que le début d'un geste arrête, et le côté dégagé, que la barre doit pouvoir regagner.
    /// Pendant un survol, la barre reste étendue et le survol continue.
    private func debuterTirage(_ tirage: TirageEndroit) {
        let identifiant = tirage.ecran
        etatZones.degagees[identifiant] = nil
        // Le côté dégagé d'un autre écran attend encore d'être rendu.
        if etatZones.degagees.isEmpty {
            etatZones.sortie?.cancel()
            etatZones.sortie = nil
        }
        etatZones.entree?.cancel()
        etatZones.entree = nil
        oublierEntreeDifferee()
        outilsBureaux.apparitionAjout?.cancel()
        outilsBureaux.apparitionAjout = nil
        if let survol, tirage.etalee == nil {
            abandonner(survol)
        }
        fermerApercus()
        if let barre = barres[identifiant] {
            if barre.loupeOuverte || barre.panel.vue.loupeActive {
                barre.panel.vue.fermerLoupe()
                agrandir(identifiant: identifiant, false)
            }
            barre.panel.vue.pastilleLoupe = nil
            barre.panel.vue.loupe.surToutes = false
            barre.panel.vue.oublierSurvol()
        }
        etatZones.bureauxTirage = dependances.espaces.lire().pour(identifiant)
        actualiserFondus()
        surveillerTirage()
    }

    /// Au plus une disposition par image, de cet écran seulement, sans relire les bureaux.
    private func demanderImageTirage() {
        guard etatZones.imageTirage == nil else { return }
        let attendre = dependances.attendre
        etatZones.imageTirage = Task { [weak self] in
            do {
                try await attendre(TirageEndroit.dureeImage)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            etatZones.imageTirage = nil
            dessinerTirage()
        }
    }

    /// Une image du tirage : au repos, la barre redisposée avec ses places ; étendue, la barre de l'appui étirée.
    private func dessinerTirage() {
        guard let tirage = etatZones.tirage, tirage.commence, var barre = barres[tirage.ecran] else { return }
        guard let etalee = tirage.etalee else {
            disposer(ecran: barre.ecran, bureaux: etatZones.bureauxTirage)
            return
        }
        // Cachée entre-temps (barre de menus masquée, souris sur un autre écran) : plus rien à tirer.
        guard barre.visible else {
            abandonnerTirage()
            return
        }
        let parametres = parametresMiseEnPage(de: tirage.ecran)
        let etiree = if case let .bord(rang, .droite, true) = tirage.endroit.effet, rang == tirage.rangEtagere,
                        let voisine = tirage.voisineRepos
        {
            // L'étagère au bout reste ajustée à ses apps, comme au repos : la partie à sa gauche prend le reste.
            parametres.etirerBordEtagere(
                etalee,
                parties: tirage.parties,
                rangs: RangsEtagere(etagere: rang, voisine: voisine.rang),
                cession: tirage.cession?.largeur ?? 0,
                delta: tirage.delta
            )
        } else {
            parametres.etirer(etalee, parties: tirage.parties, effet: tirage.endroit.effet, delta: tirage.delta)
        }
        barre.disposition = etiree
        barre.cadre = Self.cadre(etiree, ecran: barre.ecran)
        suivreTirage(&barre)
        barres[tirage.ecran] = barre
        demanderZones()
    }

    /// Filet : un relâchement jamais reçu (interception coupée) ne laisse pas le tirage en place. Deux tours sans
    /// glissement ni bouton enfoncé : l'état du matériel seul dit « relevé » pour des événements imités.
    private func surveillerTirage() {
        let attendre = dependances.attendre
        etatZones.filetTirage?.cancel()
        etatZones.filetTirage = Task { [weak self] in
            var sansSigne = 0
            while true {
                do {
                    try await attendre(TirageEndroit.filet)
                } catch {
                    return
                }
                guard let self, tirageEnCours else { return }
                sansSigne = etatZones.signeTirage || geste.boutonEnfonceHID() ? 0 : sansSigne + 1
                etatZones.signeTirage = false
                if sansSigne >= 2 {
                    abandonnerTirage()
                    return
                }
            }
        }
    }

    /// Tirage arrêté sans relâchement vu : rien n'est retenu, la barre reprend sa place (étendue, pendant un survol ;
    /// une barre retirée avec son écran ne revient pas).
    func abandonnerTirage() {
        guard let tirage = etatZones.tirage else { return }
        etatZones.tirage = nil
        etatZones.imageTirage?.cancel()
        etatZones.imageTirage = nil
        etatZones.filetTirage?.cancel()
        etatZones.filetTirage = nil
        guard tirage.commence else { return }
        barres[tirage.ecran]?.panel.vue.reverifierPoignee()
        if let etalee = tirage.etalee, survol?.ecran == tirage.ecran {
            appliquerExtension(etalee, identifiant: tirage.ecran, ancrer: false)
        }
        // Peut-être en pleine publication des zones : à la fin de ce tour.
        Task { [weak self] in self?.rafraichir() }
    }

    /// La barre suit la souris, sans glissement : un cadre et des pastilles à leur place à chaque mouvement.
    func suivreTirage(_ barre: inout Barre) {
        guard let disposition = barre.disposition else { return }
        barre.glissement = nil
        // Un glissement en cours (logo fermé, « + ») ne finit pas en plein tirage.
        barre.finAnimation?.cancel()
        barre.finAnimation = nil
        placerFenetre(barre)
        barre.panel.vue.appliquer(
            disposition,
            contenus: barre.contenus,
            parametres: parametresMiseEnPage(de: barre.ecran.identifiant),
            decalage: decalageRangee(barre),
            anime: false
        )
        barre.panel.vue.poignee = etatZones.tirage?.endroit.poignee
        barre.panel.vue.afficherPoignee()
    }
}
