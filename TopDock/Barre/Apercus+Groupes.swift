import AppKit

/// Une fenêtre d'un groupe dans la barre, avec le bureau de sa pastille.
struct FenetreDuGroupe: Equatable {
    let fenetre: Fenetre
    let bureau: UInt64
}

/// Bureau montré en case, côte à côte avec d'autres.
struct CaseBureau: Equatable, Hashable, Sendable {
    let bureau: UInt64
    let ecran: String
}

/// Aperçu groupé : au survol d'un logo d'un groupe, un seul cadre (le bureau en réduction) où toutes
/// ses fenêtres de cet écran sont posées à leur place et à l'échelle, superposées comme à l'écran, sous
/// un en-tête au nom du groupe avec le bouton « Modifier le groupe ». Chaque miniature garde son
/// bureau : la capture d'un bureau non affiché porte l'horloge, et un clic amène le groupe, comme un
/// clic sur un logo groupé.
struct ApercuGroupe: Equatable {
    let id: UUID
    let nom: String
    var fenetres: [FenetreDuGroupe]
    /// Ordre de superposition, la plus en avant d'abord (l'ordre d'usage récent de l'index ; celles
    /// qui n'y sont pas passent derrière).
    var plans: [CGWindowID] = []
    /// Aperçu du bureau réduit : toutes les fenêtres d'une pastille, posées sur l'écran (sans la barre de
    /// menus) avec son fond, sans bouton « Modifier le groupe ».
    var bureauEntier = false
    /// Bureau réduit : le groupe (numéroté) de chaque fenêtre groupée, et la couleur de chaque groupe ;
    /// les fenêtres d'un groupe y partagent un cadre et restent ensemble quand elles s'écartent.
    var groupesFenetres: [CGWindowID: Int] = [:]
    var couleursGroupes: [Int: CouleurGroupe] = [:]
    /// Un bureau montré parmi d'autres, côte à côte : son rendu est celui d'un bureau seul, l'écran avec son
    /// fond et ses fenêtres à leur place.
    var caseBureau: CaseBureau?

    /// Fenêtres de la plus en arrière à la plus en avant (ordre des calques du cadre commun).
    func derriereDevant(_ fenetres: [Fenetre]) -> [Fenetre] {
        var rangs: [CGWindowID: Int] = [:]
        for (rang, id) in plans.enumerated() where rangs[id] == nil {
            rangs[id] = rang
        }
        return fenetres.enumerated().sorted { gauche, droite in
            let rangGauche = rangs[gauche.element.id] ?? plans.count + gauche.offset
            let rangDroite = rangs[droite.element.id] ?? plans.count + droite.offset
            return rangGauche > rangDroite
        }.map(\.element)
    }

    /// Un bureau en une case parmi d'autres. Son identifiant est tiré du bureau : le même d'une ouverture
    /// à l'autre.
    static func caseBureau(_ place: CaseBureau, nom: String, fenetres: [Fenetre], plans: [CGWindowID]) -> ApercuGroupe {
        let bureau = place.bureau
        var octets = [UInt8](repeating: 0, count: 16)
        withUnsafeBytes(of: bureau) { source in octets.replaceSubrange(0 ..< source.count, with: source) }
        var apercu = ApercuGroupe(
            id: octets.withUnsafeBytes { UUID(uuid: $0.load(as: uuid_t.self)) },
            nom: nom,
            fenetres: fenetres.map { FenetreDuGroupe(fenetre: $0, bureau: bureau) },
            plans: plans
        )
        apercu.caseBureau = place
        return apercu
    }

    var bureaux: [CGWindowID: UInt64] {
        Dictionary(fenetres.map { ($0.fenetre.id, $0.bureau) }) { premier, _ in premier }
    }

    /// Fenêtres encore dans les pastilles de l'écran (avec leur bureau actuel), dans le même ordre.
    func restantes(dans contenus: [ContenuPastille]) -> [FenetreDuGroupe] {
        fenetres.compactMap { membre in
            contenus.first { $0.toutesLesFenetres.contains { $0.id == membre.fenetre.id } }
                .map { FenetreDuGroupe(fenetre: membre.fenetre, bureau: $0.bureau) }
        }
    }
}

extension DispositionApercus {
    /// Hauteur de l'en-tête au nom du groupe.
    static let hauteurEntete: CGFloat = 22

    /// La même disposition avec un en-tête en haut du panneau : le panneau garde son haut et grandit
    /// vers le bas, les miniatures descendent d'autant.
    func avecEntete(_ hauteur: CGFloat = hauteurEntete) -> DispositionApercus {
        var disposition = self
        disposition.panneau = CGRect(
            x: panneau.minX,
            y: panneau.minY - hauteur,
            width: panneau.width,
            height: panneau.height + hauteur
        )
        disposition.cellules = cellules.map { $0.offsetBy(dx: 0, dy: hauteur) }
        disposition.images = images.map { $0.offsetBy(dx: 0, dy: hauteur) }
        disposition.plus = plus?.offsetBy(dx: 0, dy: hauteur)
        disposition.cadreCommun = cadreCommun?.offsetBy(dx: 0, dy: hauteur)
        disposition.legende = legende?.offsetBy(dx: 0, dy: hauteur)
        disposition.groupesInclus = groupesInclus.map { groupe in
            var groupe = groupe
            groupe.cadre = groupe.cadre.offsetBy(dx: 0, dy: hauteur)
            groupe.place = groupe.place.offsetBy(dx: 0, dy: hauteur)
            return groupe
        }
        disposition.separateursEcrans = separateursEcrans.map { $0.offsetBy(dx: 0, dy: hauteur) }
        return disposition
    }

    /// Hauteur de la légende sous le cadre commun d'un groupe (titre de la fenêtre survolée).
    static let hauteurLegende: CGFloat = 16
    /// Taille la plus grande du cadre commun d'un groupe, et de celui d'un bureau réduit.
    static let largeurCommune: CGFloat = 440
    static let hauteurCommune: CGFloat = 200
    static let tailleBureau = CGSize(width: 480, height: 300)
    /// Largeur la plus petite du panneau d'un groupe (en-tête, nom et bouton).
    static let largeurMinGroupe: CGFloat = 220

    /// Aperçu d'un groupe : un seul cadre, le rectangle qui englobe ses fenêtres (`cadres`, en
    /// coordonnées du haut, de la plus en arrière à la plus en avant), réduit en gardant ses
    /// proportions, et chaque fenêtre posée dedans à sa place et à l'échelle ; une légende dessous. Une
    /// fenêtre sans cadre connu prend la moitié du cadre, en haut à gauche. L'échelle est bornée pour
    /// qu'aucune fenêtre ne soit dessinée plus grande que sa capture (`boite`). Le panneau est centré sous
    /// `ancre`, gardé dans le cadre visible, et borné par sa place sous la barre. Bureau réduit
    /// (`bureau` : l'écran sans la barre de menus, coordonnées du haut) : le cadre commun est l'écran, plus grand, et
    /// toujours de la même taille, quelles que soient ses fenêtres (pas de borne des captures). Le tout
    /// est multiplié par la taille des aperçus (`parametres.facteur`).
    static func disposerGroupe(
        cadres: [CGRect?],
        ancre: CGFloat,
        haut: CGFloat,
        ecran: CGRect,
        bureau: CGRect? = nil,
        parametres: Parametres = .standard
    ) -> DispositionApercus {
        let connus = cadres.compactMap(\.self).filter { $0.width > 0 && $0.height > 0 }
        // Bureau réduit : l'écran seul (une fenêtre qui en déborde, ou qui passe sous la barre de menus, déborde
        // aussi du cadre commun).
        let englobant = bureau ?? connus.dropFirst().reduce(
            connus.first ?? CGRect(x: 0, y: 0, width: 1600, height: 1000)
        ) { $0.union($1) }
        let (tailleMax, echelleCapture) = bornesGroupe(connus, bureau: bureau != nil, facteur: parametres.facteur)
        let largeurDispo = max(1, ecran.width - 2 * (parametres.bordEcran + parametres.marge))
        let hauteurDispo = max(
            1,
            haut - ecran.minY - parametres.bordEcran - 2 * parametres.marge - hauteurEntete
                - hauteurLegende - parametres.ecartTitre
        )
        let echelle = min(
            min(tailleMax.width, largeurDispo) / englobant.width,
            min(tailleMax.height, hauteurDispo) / englobant.height,
            echelleCapture,
            1
        )
        let taille = CGSize(
            width: (englobant.width * echelle).rounded(),
            height: (englobant.height * echelle).rounded()
        )
        let largeurPanneau = max(largeurMinGroupe, taille.width + 2 * parametres.marge)
        let commun = CGRect(
            x: ((largeurPanneau - taille.width) / 2).rounded(),
            y: parametres.marge,
            width: taille.width,
            height: taille.height
        )
        let images = cadres.map { reduire($0, de: englobant, dans: commun, echelle: echelle) }
        let legende = CGRect(
            x: parametres.marge,
            y: commun.maxY + parametres.ecartTitre,
            width: largeurPanneau - 2 * parametres.marge,
            height: hauteurLegende
        )
        let hauteurPanneau = legende.maxY + parametres.marge
        let gauche = ecran.minX + parametres.bordEcran
        let droite = ecran.maxX - parametres.bordEcran - largeurPanneau
        let x = min(max(gauche, ancre - largeurPanneau / 2), max(gauche, droite))
        return DispositionApercus(
            panneau: CGRect(x: x.rounded(), y: haut - hauteurPanneau, width: largeurPanneau, height: hauteurPanneau),
            cellules: images,
            images: images,
            plus: nil,
            cadreCommun: commun,
            legende: legende
        )
    }

    /// Taille la plus grande du cadre commun (× `facteur`), et échelle la plus grande des fenêtres : jamais
    /// plus grandes que la capture d'une miniature, aucune n'est agrandie floue. Pas pour un `bureau` : sa
    /// taille ne dépend pas de ses fenêtres (une grande fenêtre le rapetissait).
    private static func bornesGroupe(
        _ connus: [CGRect],
        bureau: Bool,
        facteur: CGFloat
    ) -> (taille: CGSize, echelle: CGFloat) {
        let boite = CGSize(
            width: CapturesEnCache.boiteMiniature.width * facteur,
            height: CapturesEnCache.boiteMiniature.height * facteur
        )
        guard !bureau else {
            return (CGSize(width: tailleBureau.width * facteur, height: tailleBureau.height * facteur), 1)
        }
        let echelle = connus.map { min(boite.width / $0.width, boite.height / $0.height) }.min() ?? 1
        return (CGSize(width: largeurCommune * facteur, height: hauteurCommune * facteur), echelle)
    }

    /// Cadre d'une fenêtre (coordonnées du haut) posé dans le cadre commun : même place relative dans
    /// `englobant`, à l'échelle ; inconnu, la moitié du cadre en haut à gauche.
    private static func reduire(
        _ cadre: CGRect?,
        de englobant: CGRect,
        dans commun: CGRect,
        echelle: CGFloat
    ) -> CGRect {
        guard let cadre, cadre.width > 0, cadre.height > 0 else {
            return CGRect(x: commun.minX, y: commun.minY, width: commun.width / 2, height: commun.height / 2)
        }
        return CGRect(
            x: (commun.minX + (cadre.minX - englobant.minX) * echelle).rounded(),
            y: (commun.minY + (cadre.minY - englobant.minY) * echelle).rounded(),
            width: max(1, (cadre.width * echelle).rounded()),
            height: max(1, (cadre.height * echelle).rounded())
        )
    }
}

// MARK: - Miniatures

extension Apercus {
    /// Miniatures des fenêtres : titre (sinon le nom de l'app), icône de leur app (un groupe en mêle
    /// plusieurs) et capture déjà connue.
    func elementsApercus(_ fenetres: [Fenetre], titres: [CGWindowID: String?]) -> [ElementApercu] {
        let captures = dependances.captures
        // Un nom d'app lu une fois par processus.
        var noms: [pid_t: String] = [:]
        return fenetres.map { fenetre in
            let nom = noms[fenetre.pid] ?? dependances.actions.nomApp(fenetre.pid) ?? fenetre.bundle
            noms[fenetre.pid] = nom
            let titre = titres[fenetre.id].flatMap(\.self).flatMap { $0.isEmpty ? nil : $0 } ?? nom
            return ElementApercu(
                fenetre: fenetre,
                titre: titre,
                icone: icone(fenetre.bundle),
                capture: captures.connue(fenetre.id, qualite: .miniature)
            )
        }
    }

    /// Aperçu groupé : les miniatures suivent les fenêtres du groupe encore dans la barre (fenêtre fermée
    /// ou déplacée), et tout se ferme s'il n'en reste aucune.
    func actualiser(_ logo: LogoSurvole, groupe: ApercuGroupe, contenus: [ContenuPastille]) {
        let restantes = groupe.restantes(dans: contenus)
        guard let premiere = restantes.first else {
            fermerEtSortir()
            return
        }
        guard restantes != groupe.fenetres else { return }
        var logo = logo
        logo.groupe?.fenetres = restantes
        if let montree = reel.fenetre, !restantes.contains(where: { $0.fenetre.id == montree }) {
            cacherReel()
        }
        let actuelle = restantes.first { $0.fenetre.id == logo.fenetre.id } ?? premiere
        logo.fenetre = actuelle.fenetre
        if let contenu = contenus.first(where: { $0.bureau == actuelle.bureau }) {
            logo.contenu = contenu
        }
        ouvrir(logo)
    }

    /// « Modifier le groupe » : le panneau se ferme (la fenêtre de renommage prend sa place) et le
    /// contrôleur ouvre le renommage et la palette.
    func editerGroupe() {
        guard let ouverts, let groupe = ouverts.groupe, !groupe.bureauEntier else { return }
        let cadre = cadrePanneau ?? panel.corps
        fermerEtSortir()
        edition?(groupe.id, ouverts.ecran.identifiant, cadre)
    }

    /// Tâche gardée qui agit après `duree`, sauf si elle est annulée.
    func apres(_ duree: Duration, _ action: @escaping @MainActor () -> Void) -> Task<Void, Never> {
        let attendre = dependances.attendre
        return Task {
            do {
                try await attendre(duree)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            action()
        }
    }
}
