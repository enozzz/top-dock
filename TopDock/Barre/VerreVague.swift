import AppKit

/// Verre de la barre et, sous elle, celui des pastilles étendues par la loupe (`VagueLoupe`) : sur
/// macOS 26, un conteneur de verre les fond en une seule forme, la pastille étendue coule de la barre en
/// courbes douces ; avant, ou en repli, des fonds flous voisins, de la même matière.
///
/// Le conteneur ne rétrécit jamais avec la fenêtre (agrandie le temps de la loupe) : il garderait la
/// taille de sa vue interne (hôte SwiftUI) et y ramènerait la fenêtre.
/// Il couvre la plus grande fenêtre vue, sans masque d'autoredimensionnement, et la fenêtre le coupe.
///
/// Les bosses suivent la forme affichée des pastilles, glissements compris (retour au repos, pastilles
/// qui glissent) : une horloge d'images les recale tant qu'une forme bouge, 1 s au plus après le dernier
/// changement animé, jamais au repos ; chaque image vise la forme qui s'affichera (`FondFlou.cadreVise`).
///
/// Sur le conteneur, un masque adoucit le liseré du verre (`LisereAdouci`), recalé à chaque changement du verre de la
/// barre ou des bosses.
@MainActor
final class VerreVague: NSObject {
    /// Vue posée dans la barre, sous les pastilles : le conteneur de verre (ou une simple vue).
    let vue: NSView
    private let contenu = VueRetournee()
    /// Le verre de la barre (sa variante et son accessibilité valent pour les bosses).
    let fond: FondFlou
    private let ressorts: Ressorts
    /// Verre sous chaque pastille étendue (clé : son bureau), réutilisé d'un survol à l'autre.
    private(set) var bosses: [UInt64: FondFlou] = [:]
    /// Liseré adouci du verre (sur le conteneur de verre seulement).
    let lisere = LisereAdouci()
    /// Formes des pastilles étendues ou qui glissent (`BarreVue`).
    var formes: (() -> FormesVague)?
    /// Bas de la barre de menus dans la vue : les bosses commencent là.
    var basBarre: CGFloat = 0
    /// Bas du verre de la barre et des pastilles au repos : une bosse n'en descend que si sa pastille descend.
    var pied = PiedVerre(verre: 0, pastilles: -VerreVague.marge, pixel: 0.5)
    private var horloge: CADisplayLink?
    /// Dernier changement animé : l'horloge s'arrête au plus tard `dureeMaxHorloge` après (un glissement dure
    /// 0,35 s), les bosses posées à l'arrivée.
    private var debutHorloge: CFTimeInterval = 0
    /// Formes affichées à l'image précédente, pour prolonger leur mouvement jusqu'à l'image visée.
    private var dernieres: (temps: CFTimeInterval, cadres: [UInt64: CGRect])?
    static let dureeMaxHorloge: CFTimeInterval = 1

    /// Verre autour de la pastille (comme la rangée autour de ses pastilles).
    static let marge = ParametresMiseEnPage.bordInterieur
    /// La bosse entre de tant dans le verre de la barre : les deux se fondent sans liseré entre eux.
    static let dansLaBarre: CGFloat = 6
    /// Rayon de ses coins : celui de la pastille étendue au plus, plus la marge (celui du panneau des
    /// aperçus, juste dessous).
    static let rayon: CGFloat = 14
    /// Distance de fusion des verres.
    static let fusion: CGFloat = 10

    init(fond: FondFlou, ressorts: Ressorts) {
        self.fond = fond
        self.ressorts = ressorts
        vue = Self.nouveauConteneur(contenu)
        super.init()
        contenu.autoresizingMask = [.width, .height]
        contenu.addSubview(fond)
        if vue !== contenu {
            vue.wantsLayer = true
        }
        fond.verreChange = { [weak self] in self?.actualiserLisere() }
    }

    private static func nouveauConteneur(_ contenu: NSView) -> NSView {
        guard #available(macOS 26, *) else { return contenu }
        let verre = NSGlassEffectContainerView()
        verre.contentView = contenu
        verre.spacing = fusion
        return verre
    }

    /// La vue de la barre a pris la taille `taille` : le conteneur grandit s'il le faut, jamais il ne
    /// rétrécit.
    func couvrir(_ taille: CGSize) {
        let voulue = CGSize(width: max(vue.frame.width, taille.width), height: max(vue.frame.height, taille.height))
        guard voulue != vue.frame.size else { return }
        vue.frame = CGRect(origin: .zero, size: voulue)
        if vue !== contenu {
            contenu.frame = vue.bounds
        }
        actualiserLisere()
    }

    /// Recale les bosses sur les formes des pastilles : celles qu'elles prennent si rien ne glisse, sinon celles
    /// affichées, qu'une horloge suit tant qu'une forme bouge. `anime` : juste après un changement animé, pas encore
    /// affiché : les bosses restent où elles sont, et l'horloge les pose dès l'image suivante.
    func actualiser(anime: Bool = false) {
        guard let formes else { return }
        let lues = formes()
        guard lues.bougent else {
            arreterHorloge()
            // Rien ne glisse : les formes du modèle sont celles qui s'afficheront. Les formes affichées, elles,
            // n'ont pas encore vu un changement fait dans la transaction en cours (la loupe qui saute d'une
            // pastille à l'autre) : la bosse garderait l'ancienne forme, sans pastille au-dessus, jusqu'au
            // changement suivant.
            poser(lues.arrivees)
            return
        }
        if lancerHorloge(nouvelleAnimation: anime), anime {
            return
        }
        poser(lues.affichees)
    }

    /// La rangée et la fenêtre ont bougé ensemble (`BarreVue.decaler`) : les bosses aussi.
    func decaler(_ dx: CGFloat) {
        guard dx != 0 else { return }
        for bosse in bosses.values where !bosse.isHidden {
            bosse.frame.origin.x += dx
        }
        dernieres = dernieres.map { ($0.temps, $0.cadres.mapValues { $0.offsetBy(dx: dx, dy: 0) }) }
        actualiserLisere()
    }

    /// Cadre du verre sous une pastille de forme `forme` (repère de la vue), `nil` si elle tient dans le verre de la
    /// barre (`pied`).
    ///
    /// Sous elle, le verre de la barre au repos, puis, à mesure qu'elle descend, la marge entière (`marge`), deux fois
    /// plus vite qu'elle : la bosse sort du bas de la barre sans saut. Une pastille poussée par la loupe sans
    /// descendre n'en a pas : avec une rangée plus haute que la barre de menus (grands logos), chaque pastille de la
    /// rangée étirée en avait une, plus basse que le verre de la barre, et le bas de la barre faisait une marche sous
    /// le « + » et entre deux pastilles.
    ///
    /// Au bout de la barre (son bord à moins de `aimantBout` de celui de `barre`, le verre de la barre tel qu'il
    /// s'affiche), la bosse monte jusqu'au haut de la barre, moins `retraitHaut` : la barre et la pastille n'ont
    /// plus qu'un côté, droit. Sinon, le coin du bas de la barre et celui du haut de la bosse, arrondis l'un sous
    /// l'autre au même bord, y creusaient une encoche (une forme en B). Le coin du haut de la bosse se perd alors
    /// dans la barre : dans son coin, moins arrondi (verre liquide), ou sous lui (`retraitHaut`, repli aux coins
    /// du haut droits).
    ///
    /// Son bord ne va jamais au-delà du sien : une barre qui s'élargit (un « + » qui arrive au bout) la couvre
    /// déjà, et la bosse ne pousse pas d'épaule de verre sous elle. Il rentre jusqu'au bord d'une barre plus
    /// étroite (en retard d'une image sur la pastille), d'une marge au plus : la pastille ne sort jamais de son
    /// verre.
    static func bosse(
        _ forme: CGRect,
        basBarre: CGFloat,
        pied: PiedVerre,
        barre: CGRect? = nil,
        retraitHaut: CGFloat = 0
    ) -> CGRect? {
        let descente = max(0, forme.maxY - pied.pastilles)
        // Le cadre : son verre s'arrête un pixel au-dessus (`FondFlou.sousLaBarre`).
        let bas = forme.maxY + min(marge, pied.marge + pied.pixel + descente)
        guard bas - pied.pixel > pied.repos + pied.pixel / 2, forme.width > 0 else { return nil }
        var gauche = forme.minX - marge
        var droite = forme.maxX + marge
        var haut = basBarre - dansLaBarre
        if let barre, !barre.isEmpty {
            let hautAuBout = min(haut, barre.minY + retraitHaut)
            if abs(gauche - barre.minX) < aimantBout {
                haut = hautAuBout
                gauche = min(max(gauche, barre.minX), forme.minX)
            }
            if abs(barre.maxX - droite) < aimantBout {
                haut = hautAuBout
                droite = max(min(droite, barre.maxX), forme.maxX)
            }
        }
        return CGRect(x: gauche, y: haut, width: droite - gauche, height: bas - haut)
    }

    /// En deçà, la bosse est au bout de la barre : une pastille au bout de la rangée en touche le bord (même
    /// marge), un « + » ou une autre pastille au bout l'en écarte bien plus ; entre les deux, les glissements, que
    /// la barre et la bosse suivent chacune à son horloge.
    static let aimantBout: CGFloat = rayon

    /// Le verre de la barre tel qu'il s'affiche (repère de la vue), et de combien une bosse à son bout commence
    /// sous son haut : verre liquide, tous ses coins sont arrondis, plus que ceux de la barre ; en repli, ceux du
    /// haut sont droits et dépasseraient du coin arrondi de la barre.
    private var barreAffichee: (cadre: CGRect, retraitHaut: CGFloat) {
        let cadre = fond.cadreAffiche.offsetBy(dx: fond.frame.minX, dy: fond.frame.minY)
        return (cadre, fond.variante == .verreLiquide ? 0 : fond.rayonCoins)
    }

    /// Cadre du verre sous une pastille de forme `forme` (repère de la vue), d'après le verre de la barre tel
    /// qu'il s'affiche (`bosse(_:basBarre:pied:barre:retraitHaut:)`).
    func bosse(sous forme: CGRect) -> CGRect? {
        let barre = barreAffichee
        return Self.bosse(forme, basBarre: basBarre, pied: pied, barre: barre.cadre, retraitHaut: barre.retraitHaut)
    }

    private func poser(_ formes: [UInt64: CGRect]) {
        let barre = barreAffichee
        let voulues = fond.isHidden ? [:] : formes.compactMapValues {
            Self.bosse($0, basBarre: basBarre, pied: pied, barre: barre.cadre, retraitHaut: barre.retraitHaut)
        }
        for (bureau, bosse) in bosses where voulues[bureau] == nil && !bosse.isHidden {
            bosse.isHidden = true
        }
        for (bureau, cadre) in voulues {
            let bosse = bosses[bureau] ?? creerBosse(bureau)
            bosse.accessibilite = fond.accessibilite
            // Bords sur les pixels de l'écran (pas de verre flou entre deux pixels).
            let aligne = vue.window == nil ? cadre : contenu.backingAlignedRect(cadre, options: .alignAllEdgesNearest)
            if bosse.isHidden {
                bosse.isHidden = false
            }
            guard bosse.frame != aligne else { continue }
            bosse.frame = aligne
            bosse.placer(bosse.bounds, anime: false)
        }
        actualiserLisere()
    }

    private func creerBosse(_ bureau: UInt64) -> FondFlou {
        let bosse = FondFlou(masque: .masqueFond(ressorts), rayon: Self.rayon)
        bosse.autoresizingMask = []
        bosse.coinsDuBasSeuls = true
        bosse.isHidden = true
        bosse.setAccessibilityElement(false)
        // Sous le verre de la barre : il passe devant là où ils se fondent.
        contenu.addSubview(bosse, positioned: .below, relativeTo: fond)
        bosses[bureau] = bosse
        return bosse
    }

    /// Bosses des bureaux partis retirées.
    func oublier(sauf bureaux: Set<UInt64>) {
        for (bureau, bosse) in bosses where !bureaux.contains(bureau) {
            bosse.removeFromSuperview()
            bosses[bureau] = nil
        }
        actualiserLisere()
    }

    // MARK: - Liseré adouci

    /// Recale le liseré adouci (`LisereAdouci`) sur le verre affiché : la barre, ses bosses et les plis où elles s'y
    /// fondent. Seulement sur le conteneur de verre (macOS 26), en verre liquide, hors mode performance (le masque
    /// fait rendre le conteneur hors écran) ; sinon, aucun masque (le repli n'a pas de liseré). Il reste quand le fond
    /// flou est caché (rien à adoucir) : le fond « au chevauchement » va et vient pendant un déplacement de la barre,
    /// et le masque, retiré puis reposé, ferait recomposer tout le verre.
    func actualiserLisere() {
        guard vue !== contenu, let calque = vue.layer else { return }
        guard fond.variante == .verreLiquide, !ressorts.modePerformance else {
            if calque.mask != nil {
                calque.mask = nil
            }
            return
        }
        let barre = barreAffichee.cadre
        var verres = [LisereAdouci.Forme(cadre: barre, rayon: fond.rayonCoins)]
        var plis: [CGRect] = []
        for (_, bosse) in bosses.sorted(by: { $0.key < $1.key }) where !bosse.isHidden {
            let cadre = bosse.cadreAffiche.offsetBy(dx: bosse.frame.minX, dy: bosse.frame.minY)
            verres.append(LisereAdouci.Forme(cadre: cadre, rayon: bosse.rayonCoins))
            plis += LisereAdouci.plis(
                barre: barre,
                bosse: cadre,
                rayon: fond.rayonCoins,
                fusion: Self.fusion,
                aimant: Self.aimantBout
            )
        }
        lisere.poser(
            taille: vue.bounds.size,
            verres: verres,
            plis: plis,
            retourne: !vue.isFlipped,
            echelle: vue.window?.backingScaleFactor ?? 2
        )
        if calque.mask !== lisere.masque {
            calque.mask = lisere.masque
        }
    }

    // MARK: - Horloge d'images

    /// Lance l'horloge (ou la garde) ; `nouvelleAnimation` repousse sa limite. Rend `false` sans fenêtre.
    @discardableResult
    private func lancerHorloge(nouvelleAnimation: Bool) -> Bool {
        if horloge == nil {
            guard vue.window != nil else { return false }
            let lien = vue.displayLink(target: self, selector: #selector(imageSuivante(_:)))
            lien.add(to: .main, forMode: .common)
            horloge = lien
            debutHorloge = CACurrentMediaTime()
        } else if nouvelleAnimation {
            debutHorloge = CACurrentMediaTime()
        }
        return true
    }

    @objc private func imageSuivante(_ lien: CADisplayLink) {
        suivreImage(maintenant: CACurrentMediaTime(), vise: lien.targetTimestamp)
    }

    /// Une image (horloge, ou tests) : chaque bosse prend la forme que sa pastille aura à l'image `vise` ;
    /// plus rien ne bouge, ou la limite passée : les formes d'arrivée, et l'horloge s'arrête.
    func suivreImage(maintenant: CFTimeInterval, vise: CFTimeInterval) {
        guard let formes else {
            arreterHorloge()
            return
        }
        let lues = formes()
        guard lues.bougent, maintenant - debutHorloge < Self.dureeMaxHorloge else {
            arreterHorloge()
            poser(lues.arrivees)
            return
        }
        let precedentes = dernieres
        dernieres = (maintenant, lues.affichees)
        poser(lues.affichees.reduce(into: [:]) { vues, forme in
            let precedente = precedentes.flatMap { avant in avant.cadres[forme.key].map { (avant.temps, $0) } }
            vues[forme.key] = FondFlou.cadreVise(
                affiche: forme.value,
                precedent: precedente,
                maintenant: maintenant,
                vise: vise,
                arrivee: lues.arrivees[forme.key] ?? forme.value
            )
        })
    }

    func arreterHorloge() {
        horloge?.invalidate()
        horloge = nil
        dernieres = nil
    }

    /// Horloge en marche (tests).
    var suitLesFormes: Bool {
        horloge != nil
    }
}

/// Bas du verre de la barre et des pastilles au repos (repère de la vue), pour le verre sous une pastille qui descend
/// (`VerreVague.bosse`).
struct PiedVerre: Equatable {
    /// Bas du verre de la barre, tel qu'il s'affiche.
    var verre: CGFloat
    /// Bas des pastilles au repos.
    var pastilles: CGFloat
    /// Un pixel de l'écran.
    var pixel: CGFloat

    /// Verre sous une pastille au repos (moins que `VerreVague.marge` quand la barre de menus est juste).
    var marge: CGFloat {
        max(0, verre - pastilles)
    }

    /// Bas de la barre au repos : celui de son verre, ou de ses pastilles quand elles en dépassent (plus hautes que
    /// la barre de menus) ; une pastille poussée par la loupe n'y ajoute pas de verre.
    var repos: CGFloat {
        max(verre, pastilles)
    }
}

/// Formes des pastilles étendues ou qui glissent, dans le repère de la vue : affichées, à l'arrivée (celles qui
/// restent étendues), et si l'une bouge encore.
struct FormesVague {
    var affichees: [UInt64: CGRect] = [:]
    var arrivees: [UInt64: CGRect] = [:]
    var bougent = false
}
