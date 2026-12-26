import AppKit

// MARK: - Fond d'un aperçu de bureau

/// Le fond d'un bureau en miniature, seul ou côte à côte : un clic y va, comme sur sa pastille ; une pause
/// le retient (mode sans clic, `OptionsSansClic.bureau`) ou y emmène l'écran le temps de l'aperçu
/// (`bureauTailleReelle`). L'image ne vaut pas la visite : un bureau non affiché n'a pas de capture d'ensemble.
extension Apercus {
    /// Bureau montré dans le panneau ouvert, avec son écran.
    func caseMontree(_ bureau: UInt64) -> CaseBureau? {
        guard let ouverts else { return nil }
        if ouverts.groupe?.bureauEntier == true, ouverts.contenu.bureau == bureau {
            return CaseBureau(bureau: bureau, ecran: ouverts.contenu.ecranAutre ?? ouverts.ecran.identifiant)
        }
        return ouverts.groupesInclus.lazy.compactMap(\.caseBureau).first { $0.bureau == bureau }
    }

    /// Clic sur le fond du bureau : tout se referme, et ce bureau devient le bureau affiché. Sur le point d'être
    /// fermé, il reste, et rien d'autre ne se passe.
    func cliquerFond(_ bureau: UInt64) {
        guard let ouverts, let place = caseMontree(bureau), !annulerFermeture(bureau: bureau) else { return }
        // Le clic va sur ce bureau : son écran ne fait pas l'aller-retour.
        bureauVisite = nil
        finirVisite?(place.ecran)
        fermer()
        clicBureau?(place, ouverts.ecran.identifiant)
    }

    /// Souris sur ce bureau (`surFond` : à nu, sous elle aucune fenêtre), ou sur aucun.
    func survolerFond(_ bureau: UInt64?, surFond: Bool) {
        // Entre deux bureaux, ni l'entrée ni une miniature ne le signalent : ses logos viennent ici.
        if bureau != nil {
            aligner()
        }
        let place = bureau.flatMap(caseMontree)
        suivreSansClicBureau(place, surFond: surFond)
        suivreVisite(place, surFond: surFond)
    }

    /// La visite tient tant que la souris reste sur son bureau, et entre deux bureaux. Sur une fenêtre
    /// d'ailleurs, elle s'achève après un court arrêt ; une pause sur le fond d'un autre bureau y passe après
    /// le même arrêt, comme d'une fenêtre à sa voisine : balayer la rangée ne fait pas d'aller-retour.
    private func suivreVisite(_ place: CaseBureau?, surFond: Bool) {
        tacheVisite?.cancel()
        tacheVisite = nil
        guard place != bureauVisite else { return }
        guard surFond else {
            guard bureauVisite != nil else { return }
            tacheVisite = apres(delais.voisine) { [weak self] in self?.oublierVisite() }
            return
        }
        guard let place, bureauTailleReelle else { return }
        tacheVisite = apres(bureauVisite == nil ? delais.tailleReelle : delais.voisine) { [weak self] in
            guard let self else { return }
            tacheVisite = nil
            bureauVisite = place
            cacherReel()
            visiterBureau?(place.bureau, place.ecran)
        }
    }

    /// Plus de visite d'un bureau : l'écran revient d'où il vient.
    func oublierVisite() {
        tacheVisite?.cancel()
        tacheVisite = nil
        guard bureauVisite != nil else { return }
        bureauVisite = nil
        finirVisite?(nil)
        reprendreAccueil()
    }

    // MARK: Mode sans clic

    /// Une pause sur le fond (partout sur le bureau avec `bureauSeul`) retient ce bureau, à la place de la
    /// fenêtre retenue s'il y en a une.
    private func suivreSansClicBureau(_ place: CaseBureau?, surFond: Bool) {
        guard let sansClic else { return }
        suivreSortieBureau(place)
        guard sansClic.bureau else { return }
        guard surFond || sansClic.bureauSeul, let place, !fermetures.bureauxEstompes.contains(place.bureau) else {
            if bureauEnAttente != nil {
                tacheSansClic?.cancel()
                tacheSansClic = nil
                bureauEnAttente = nil
            }
            return
        }
        guard bureauRetenu != place, bureauEnAttente != place else { return }
        tacheSansClic?.cancel()
        enAttenteSansClic = nil
        bureauEnAttente = place
        tacheSansClic = apres(sansClic.duree) { [weak self] in
            guard let self else { return }
            tacheSansClic = nil
            bureauEnAttente = nil
            chuteSansClic?.cancel()
            chuteSansClic = nil
            retenue = nil
            panel.vue.armer(nil)
            bureauRetenu = place
            panel.vue.armerBureau(place.bureau)
            journal?("sans clic : bureau \(place.bureau) retenu")
        }
    }

    /// Bureau retenu quitté par le haut ou les côtés : sa sélection tombe, comme celle d'une fenêtre ;
    /// revenue sur lui, elle reste.
    func suivreSortieBureau(_ place: CaseBureau?) {
        guard let bureauRetenu else { return }
        guard place != bureauRetenu else {
            chuteSansClic?.cancel()
            chuteSansClic = nil
            return
        }
        guard chuteSansClic == nil, let cadre = panel.vue.cadreBureau(bureauRetenu.bureau) else { return }
        let sortie = SansClic.sortie(dependances.ecrans.souris, de: cadre)
        guard sortie == .haut || sortie == .cotes else { return }
        chuteSansClic = apres(SansClic.margeChute) { [weak self] in
            guard let self else { return }
            chuteSansClic = nil
            guard self.bureauRetenu == bureauRetenu, !cadre.contains(dependances.ecrans.souris) else { return }
            self.bureauRetenu = nil
            panel.vue.armerBureau(nil)
            journal?("sans clic : bureau \(bureauRetenu.bureau) lâché (sortie \(sortie.rawValue))")
        }
    }

    /// La souris quitte le panneau, un bureau retenu : vrai si l'écran y va (tout est alors fermé). Rien
    /// vers la barre ; avec la condition de mouvement, seulement dans le rail qui va à l'écran de ce bureau.
    func confirmerBureau(_ bureau: CaseBureau) -> Bool {
        let souris = dependances.ecrans.souris
        guard let sansClic, chuteSansClic == nil, logo == nil, souris.y < panel.corps.maxY - 1 else { return false }
        if sansClic.mouvement {
            guard let cadre = panel.vue.cadreBureau(bureau.bureau), let ecran = ecran(bureau.ecran),
                  SansClic.versLaFenetre(souris, miniature: cadre, fenetre: ecran.cadre)
            else {
                return false
            }
        }
        cliquerFond(bureau.bureau)
        return true
    }
}

/// Ce que la vue des aperçus garde du fond des bureaux montrés.
@MainActor
final class FondsBureauxApercu {
    /// Bureau seul montré (son nom), et ce qui est sous la souris.
    var seul: (bureau: UInt64, nom: String)?
    var sur: (bureau: UInt64?, surFond: Bool) = (nil, false)
    /// Bureau retenu par le mode sans clic, et son anneau.
    var arme: UInt64?
    let anneau = CALayer()
    /// Un bouton par bureau montré, pour VoiceOver.
    var boutons: [BoutonMiniature] = []

    init(ressorts: Ressorts) {
        anneau.delegate = ressorts
        anneau.borderWidth = 3
        anneau.cornerRadius = 6
        anneau.zPosition = 3
        anneau.opacity = 0
    }

    func vider() {
        seul = nil
        sur = (nil, false)
        arme = nil
        boutons = []
        changerCalques(anime: false) { anneau.opacity = 0 }
    }
}

extension ApercusVue {
    /// Bureau sous `point` (coordonnées de la vue), fenêtre ou non : tout le panneau pour un bureau seul.
    func bureau(a point: NSPoint) -> UInt64? {
        guard languettes.cote(a: point) == nil else { return nil }
        if let seul = fonds.seul {
            return seul.bureau
        }
        return disposition?.groupesInclus.first { $0.bureau != nil && $0.cadre.contains(point) }?.bureau
    }

    /// Bureau montré auquel appartient la miniature `rang`.
    func bureau(deRang rang: Int) -> UInt64? {
        if let seul = fonds.seul {
            return seul.bureau
        }
        return disposition?.groupesInclus.first { $0.bureau != nil && $0.rangs.contains(rang) }?.bureau
    }

    /// Bureau que la souris désigne, à l'entrée sur le panneau comme ensuite.
    var bureauVise: UInt64? {
        etatEcart.dernierPoint.flatMap(bureau(a:))
    }

    /// Signale le bureau sous la souris quand lui, ou ce qui le recouvre, change.
    func suivreBureau(point: NSPoint, rang: Int?) {
        // Hors de tout bureau, `surFond` dit encore si une fenêtre est sous la souris (rangée mêlée).
        let vu: (bureau: UInt64?, surFond: Bool) = (bureau(a: point), rang == nil)
        guard vu != fonds.sur else { return }
        fonds.sur = vu
        appliquerVisee()
        survolBureau?(vu.bureau, vu.surFond)
    }

    /// Cadre du contenu d'un bureau montré : son écran réduit, seul ou en case.
    func cadreLocal(_ bureau: UInt64) -> CGRect? {
        if fonds.seul?.bureau == bureau {
            return disposition?.cadreCommun
        }
        return disposition?.groupesInclus.first { $0.bureau == bureau }?.cadre
    }

    /// Cadre à l'écran d'un bureau montré (coordonnées d'AppKit) ; pour un bureau seul, tout le panneau.
    func cadreBureau(_ bureau: UInt64) -> CGRect? {
        if fonds.seul?.bureau == bureau {
            return cadreEcran(bounds)
        }
        return cadreLocal(bureau).map(cadreEcran)
    }

    /// Anneau de la couleur d'accent autour du bureau retenu par le mode sans clic, ou aucun.
    func armerBureau(_ bureau: UInt64?) {
        fonds.arme = bureau
        placerAnneauBureau()
        changerCalques(anime: true) { fonds.anneau.opacity = bureau == nil ? 0 : 1 }
    }

    /// L'anneau suit son bureau : la rangée glisse.
    func placerAnneauBureau() {
        guard let arme = fonds.arme, let cadre = cadreLocal(arme) else { return }
        changerCalques(anime: false) {
            fonds.anneau.frame = cadre
            fonds.anneau.borderColor = NSColor.controlAccentColor.cgColor
        }
    }

    /// Un bouton par bureau montré, pour VoiceOver : il fait ce que fait un clic sur son fond.
    func construireBoutonsBureaux(_ elements: [ElementApercu]) {
        /// Un bureau vide le dit : aucune miniature ne suit son bouton.
        func nom(_ nom: String, rangs: [Int]) -> String {
            guard rangs.allSatisfy({ elements[safe: $0]?.fenetre.estBureauVide == true }) else { return nom }
            return "\(nom), \(String(localized: "aucune fenêtre", comment: "VoiceOver: a desktop with no windows"))"
        }
        let bureaux = fonds.seul.map { [($0.bureau, nom($0.nom, rangs: Array(elements.indices)))] }
            ?? (disposition?.groupesInclus ?? []).compactMap { groupe in
                groupe.bureau.map { (bureau: $0, nom: nom(groupe.nom, rangs: groupe.rangs)) }
            }
        fonds.boutons = bureaux.map { bureau, nom in
            let bouton = BoutonMiniature(titre: nom, ancienne: false)
            bouton.setAccessibilityParent(self)
            bouton.setAccessibilityHelp(String(localized: "Va sur ce bureau", comment: "VoiceOver help"))
            bouton.cadreLu = { [weak self] in
                guard let self else { return .zero }
                let enCase = fonds.seul == nil ? cadreLocal(bureau) : nil
                return enCase.map(cadreVisible) ?? cadreBureau(bureau) ?? .zero
            }
            bouton.appui = { [weak self] in self?.clicBureau?(bureau) }
            return bouton
        }
    }

    /// Bureau retenu par le mode sans clic (tests).
    var bureauArmeVisible: UInt64? {
        fonds.anneau.opacity > 0 ? fonds.arme : nil
    }
}
