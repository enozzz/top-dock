import AppKit

// MARK: - Loupe : la rangée en largeur, la pastille sous la souris en hauteur

/// La loupe (`VagueLoupe`) étire toute la rangée autour de la souris, d'un seul tenant, les pastilles se
/// poussant sans se recouvrir ; seule la pastille sous la souris descend, et ses logos grossissent dans la
/// place que la vague leur fait. Une pastille vide grossit comme si elle avait un logo. Avec la loupe sur la
/// seule pastille du bureau affiché (`Loupe.surToutes` faux), les autres restent rigides (poussées) et,
/// survolées, descendent seulement.
extension BarreVue {
    func suivreLoupe(_ point: NSPoint, pastille index: Int?) {
        // Sur le « + », la souris est toujours sur la barre : la vague continue (la loupe est continue en largeur),
        // sans descente si aucune pastille n'y reste survolée (`pastilleGardeeSurLePlus`).
        guard index != nil || loupeActive && surLePlus(point), pastilleLoupe != nil, contenu.layer != nil,
              !ordre.isEmpty
        else {
            arreterLoupe()
            return
        }
        var point = point
        if !loupeActive {
            loupeActive = true
            let avant = rangee.position.x
            agrandissement?(true)
            // La fenêtre s'est peut-être élargie sur les côtés : la souris, immobile à l'écran, s'est décalée
            // dans la vue avec la rangée (`decaler`).
            point.x += rangee.position.x - avant
        }
        appliquerLoupe(point, sous: index)
        zonesChangees?()
    }

    /// Suit la souris à `point` sur `index`, puis, la rangée étirée autour d'elle, sur la pastille qu'elle y voit
    /// si c'en est une autre : la frontière affichée n'est pas celle du repos quand la loupe adoucie est en
    /// retard sur la souris ou que la rangée est décalée dans sa fenêtre (bord de l'écran, encoche). Sans
    /// boucle : l'étirement en largeur ne dépend pas de la pastille sous la souris. Rend la pastille suivie.
    /// Étirée, la rangée peut aussi avoir glissé le « + » sous la souris : la pastille qu'il garde survolée
    /// (`pastilleGardeeSurLePlus`) reste suivie. Sans cela, la souris vue sur le « + » entrait sur la pastille
    /// voisine, le « + » partait de sous elle, et la barre le suivait jusqu'au bord de l'écran (en
    /// passant des bureaux d'un autre écran à ceux de l'écran).
    func suivreLoupeVisee(_ point: NSPoint, pastille index: Int?) -> Int? {
        suivreLoupe(point, pastille: index)
        // `pointLoupe` : la fenêtre a pu s'élargir à l'ouverture, la souris immobile s'est décalée dans la vue.
        guard loupeActive, index != nil, let point = pointLoupe,
              let visee = pastilleSurvolable(a: point) ?? pastilleGardeeSurLePlus(point), visee != index
        else {
            return index
        }
        deplacerLoupe(vers: visee, point: point)
        suivreLoupe(point, pastille: visee)
        return visee
    }

    /// Réapplique la loupe au dernier point de la souris, sans animation, si la souris est toujours sur la
    /// barre ; sinon les pastilles reviennent au repos (le prochain mouvement ferme la loupe ou la déplace).
    /// `apresAnimation` : la disposition vient de changer avec animation (le verre attend l'image suivante).
    func reappliquerLoupe(apresAnimation: Bool = false) {
        guard loupeActive else { return }
        // Zones d'arrivée de la disposition (pas celles d'un glissement qui commence).
        let surUnePastille = { (point: NSPoint) in
            point.y > self.hauteurBarre ? self.pastilleSousLaBande(point) != nil
                : self.zones.contains { $0.contains(point.x) }
        }
        guard let point = pointLoupe, surUnePastille(point) || pastilleTenue != nil || surLePlus(point) else {
            reposerPastilles(anime: true)
            if bulle.opacity > 0 {
                changerCalques(anime: false) { bulle.opacity = 0 }
            }
            return
        }
        // La souris n'a pas bougé : la pastille qu'elle survole reste la même, même si la rangée glisse sous elle.
        appliquerLoupe(point, sous: survolee ?? pastille(a: point), reprise: true, apresAnimation: apresAnimation)
    }

    /// Une image de la loupe adoucie vers l'abscisse `x` ; le bilan de la montée part au journal quand elle finit.
    private func avancerLissage(vers x: CGFloat) {
        let maintenant = horlogeLoupe()
        let premiere = lissageLoupe.pointeur == nil
        lissageLoupe.avancer(vers: x, a: maintenant)
        if premiere {
            imagesMontee = ImagesMontee(debut: maintenant)
        } else if let images = imagesMontee, maintenant - images.derniere > LissageLoupe.dureeEntree {
            // Une pause (menu), pas un fil principal retenu : pas de bilan.
            imagesMontee = nil
        } else {
            imagesMontee?.noter(maintenant)
        }
        if lissageLoupe.force >= 1, let images = imagesMontee {
            imagesMontee = nil
            monteeLoupe?(images.bilan)
        }
    }

    /// L'entrée vient d'être signalée au contrôleur, qui a pu lire macOS et redisposer la barre : la montée de la
    /// loupe ouverte par ce même mouvement part d'ici, avec les glissements validés à la fin de ce tour.
    func recalerMontee() {
        guard loupeLissee, imagesMontee?.images == 1 else { return }
        let maintenant = horlogeLoupe()
        lissageLoupe.recaler(a: maintenant)
        imagesMontee = ImagesMontee(debut: maintenant)
    }

    /// Descente de la pastille tenue telle qu'elle est posée (0 sans pastille tenue).
    private var descenteAfficheeTenue: CGFloat {
        pastilleTenue.flatMap { ordre[safe: $0] }.flatMap { pastilles[$0]?.etendue?.descente } ?? 0
    }

    /// La loupe pour la souris à `point` (coordonnées de la vue), sur la pastille `sous` : celle sous la vraie
    /// souris (pas celle que la loupe adoucie suit), dès la frontière franchie la précédente remonte et la
    /// nouvelle descend. `reprise` (souris immobile) : bords du dernier mouvement gardés s'ils tiennent dans la
    /// fenêtre et contiennent la rangée au repos.
    func appliquerLoupe(_ point: NSPoint, sous: Int?, reprise: Bool = false, apresAnimation: Bool = false) {
        guard let couche = contenu.layer, var vague = vagueLoupe else { return }
        pointLoupe = point
        if loupeLissee, !ressorts.animationsReduites, !reprise {
            avancerLissage(vers: point.x)
        }
        vague.loupe = loupeAffichee
        // La pastille tenue (aperçus ouverts sous elle) ne remonte pas avec la montée de la loupe qui s'ouvre sur
        // elle : ce qui est déjà descendu le reste. Elle remontait presque jusqu'à la barre, quittait la souris posée
        // sur son bas, la loupe se refermait, elle redescendait sous la souris, et la pastille clignotait. Tenue
        // pendant la montée (aperçus ouverts aussitôt), elle finit de descendre avec la loupe, sans à-coup.
        let descenteTenue = max(vague.descenteMax, descenteAfficheeTenue)
        let decalage = rangee.frame.minX
        let pointeur = pointAffiche(point).x - decalage
        let calques = ordre.map { pastilles[$0] }
        let lues = calques.enumerated().map { rang, calques in
            calques?.vague(active: loupe.surToutes || rang == pastilleLoupe)
                ?? PastilleVague(debut: 0, largeur: 0, active: false)
        }
        // Bords de la fenêtre (repère de la vue), moins le verre autour des pastilles : la rangée étirée n'en
        // sort pas (elle serait coupée). Souris immobile, ceux du dernier mouvement restent (la fenêtre élargie
        // pour le « + » ne libère pas d'un coup la rangée retenue par son bord), sauf si la rangée au repos n'y
        // tient plus (pastilles arrivées à côté).
        let marge = VerreVague.marge
        // Le « + » qui suit la dernière pastille : ce qui la suit dans la rangée (lui et le verre qui l'entoure)
        // reste dans la fenêtre. Au milieu de la rangée, il est dans un écart, comme les autres.
        let repos = VagueLoupe.repos(lues)
        let plusAuBout = boutonAjout.visible && boutonAjout.dernier || plusGardes.visibles.contains(where: \.dernier)
        let apres = plusAuBout ? max(marge, rangee.bounds.width - (repos?.upperBound ?? 0)) : marge
        var bords = couche.bounds.minX + marge ... max(couche.bounds.minX + marge, couche.bounds.maxX - apres)
        if reprise, let derniers = bordsLoupe, derniers.overlaps(bords),
           let repos = repos.map({ ($0.lowerBound + decalage) ... ($0.upperBound + decalage) }),
           derniers.lowerBound <= repos.lowerBound, derniers.upperBound >= repos.upperBound
        {
            bords = max(bords.lowerBound, derniers.lowerBound) ... min(bords.upperBound, derniers.upperBound)
        }
        bordsLoupe = bords
        let etendues = vague.etendre(
            lues,
            pointeur: pointeur,
            sous: sous,
            etiree: sous == nil && surLePlus(point),
            limite: (bords.lowerBound - decalage) ... (bords.upperBound - decalage),
            tenue: pastilleTenue,
            descenteTenue: descenteTenue
        )
        for (calques, etendue) in zip(calques, etendues) {
            calques?.etendre(etendue, anime: false)
        }
        suivreContours(anime: false)
        etendreRangee(etendues, lues: lues, anime: false)
        verre.actualiser(anime: apresAnimation)
        // Bulle sous le logo pointé, dans la pastille sous la souris (une pastille où la loupe n'agit pas n'a
        // que des logos inertes).
        guard let index = sous, lues[safe: index]?.active == true, let pointee = calques[index]?.pointee(
            pointeur - lues[index].debut
        ) else {
            pastilleBulle = nil
            afficherBulle(nil, calques: nil)
            return
        }
        pastilleBulle = index
        afficherBulle(pointee, calques: calques[index])
    }

    /// Les contours des pastilles sélectionnées suivent leurs formes, dans le même ressort (`anime`) que la
    /// vague qui vient de les étendre ou de les reposer.
    private func suivreContours(anime: Bool) {
        guard !cadresBureaux.isEmpty else { return }
        changerCalques(anime: anime) { ajusterCadresBureaux() }
    }

    /// La vague de cette barre, d'après la dernière disposition ; `nil` avant la première.
    var vagueLoupe: VagueLoupe? {
        guard let parametres = parametresRangee else { return nil }
        return VagueLoupe(
            loupe: loupe,
            taille: parametres.tailleLogo,
            ecart: parametres.ecartLogos,
            haut: (parametres.hauteurPastille - parametres.tailleLogo) / 2
        )
    }

    /// Place à prévoir de chaque côté de la fenêtre pour la loupe (`VagueLoupe.debordements`), calculée une
    /// fois par disposition.
    var debordementsLoupe: (gauche: CGFloat, droite: CGFloat) {
        guard let vague = vagueLoupe else { return (0, 0) }
        let lues = ordre.map { pastilles[$0]?.vague(active: true) ?? PastilleVague(debut: 0, largeur: 0) }
        let cle = DebordementsLoupe.Cle(vague, lues)
        if let memorises = debordementsMemorises, memorises.cle == cle {
            return memorises.place
        }
        let place = vague.debordements(lues)
        debordementsMemorises = DebordementsLoupe(cle: cle, place: place)
        return place
    }

    /// Ferme la loupe sans redemander la taille de la fenêtre : la barre se montre ou se cache,
    /// et c'est le contrôleur qui place la fenêtre.
    func fermerLoupe() {
        sortieIgnoree = false
        arreterHorlogeMouvements()
        lissageLoupe.recommencer()
        imagesMontee = nil
        guard loupeActive else { return }
        loupeActive = false
        pointLoupe = nil
        bordsLoupe = nil
        pastilleBulle = nil
        titresLoupe.removeAll()
        reposerPastilles(anime: true)
        changerCalques(anime: false) { bulle.opacity = 0 }
        zonesChangees?()
    }

    func arreterLoupe() {
        guard loupeActive else { return }
        fermerLoupe()
        agrandissement?(false)
    }

    /// Toutes les pastilles au repos, avec le ressort habituel (`anime`), et la rangée avec elles ; sauf la
    /// pastille tenue (aperçus ouverts sous elle), gardée étendue vers le bas, logos au repos.
    func reposerPastilles(anime: Bool) {
        let calques = ordre.map { pastilles[$0] }
        var etendues: [PastilleEtendue?] = calques.map { _ in nil }
        if let tenue = pastilleTenue, let vague = vagueLoupe, calques.indices.contains(tenue) {
            let lues = calques.map { $0?.vague(active: false) ?? PastilleVague(debut: 0, largeur: 0, active: false) }
            // Aucune pastille sous la souris : seule la pastille tenue descend.
            etendues = vague.etendre(lues, pointeur: 0, sous: nil, tenue: tenue, descenteTenue: vague.descenteMax)
        }
        for (calques, etendue) in zip(calques, etendues) {
            calques?.etendre(etendue, anime: anime)
        }
        suivreContours(anime: anime)
        etendreRangee([], lues: [], anime: anime)
        verre.actualiser(anime: anime)
    }

    /// Garde la pastille `index` étendue vers le bas tant que les aperçus sont ouverts sous elle (`nil` :
    /// aucune) : elle relie la barre au panneau.
    func tenir(_ index: Int?) {
        guard index != pastilleTenue else { return }
        pastilleTenue = index
        if loupeActive, pointLoupe != nil {
            reappliquerLoupe()
        } else {
            reposerPastilles(anime: true)
        }
    }

    /// Formes des pastilles étendues ou qui glissent (repère de la vue), pour le verre sous elles :
    /// affichées, et à l'arrivée pour celles qui restent étendues ; et si l'une bouge encore.
    func formesAffichees() -> FormesVague {
        // Glissements de la rangée et des pastilles, et ceux du rangement des bureaux (sur le fond).
        let glisse = { (calque: CALayer) in
            calque.animationKeys()?.contains { $0.hasPrefix("glissement.") || $0.hasPrefix("rangement.") } == true
        }
        let affichee = { (calque: CALayer) in (calque.presentation() ?? calque).frame }
        let rangeeLue = affichee(rangee).origin
        var formes = FormesVague(bougent: glisse(rangee))
        for (bureau, calques) in pastilles {
            let bouge = glisse(calques.forme) || glisse(calques.fond)
            guard calques.etendue != nil || bouge else { continue }
            formes.bougent = formes.bougent || bouge
            let fondLu = affichee(calques.fond).origin
            formes.affichees[bureau] = affichee(calques.forme)
                .offsetBy(dx: rangeeLue.x + fondLu.x, dy: rangeeLue.y + fondLu.y)
            // À l'arrivée, seule une pastille qui reste étendue garde son verre (les autres reviennent au repos).
            guard calques.etendue != nil else { continue }
            let fond = calques.fond.frame.origin
            formes.arrivees[bureau] = calques.forme.frame
                .offsetBy(dx: rangee.frame.minX + fond.x, dy: rangee.frame.minY + fond.y)
        }
        return formes
    }

    // MARK: - Rangée élargie

    /// Hauteur du verre de la barre et bas des pastilles au repos, pour les bosses de la loupe : le verre garde la
    /// hauteur de la barre de menus, même quand la rangée en déborde (grands logos).
    func poserVerticale(_ verticale: VerticaleBarre, parametres: ParametresMiseEnPage, echelle: CGFloat) {
        fond.verticale = verticale.verre
        verre.basBarre = hauteurBarre
        verre.pied = PiedVerre(
            verre: verticale.verre.upperBound,
            pastilles: verticale.hautPastilles + parametres.hauteurPastille,
            pixel: 1 / echelle
        )
    }

    /// Cadre de la rangée (repère de la vue) élargi de la place que la vague lui fait gagner.
    func cadreEtendu(_ rangee: CGRect) -> CGRect {
        let (gauche, droite) = elargissementVague
        return CGRect(
            x: rangee.minX - gauche,
            y: rangee.minY,
            width: rangee.width + gauche + droite,
            height: rangee.height
        )
    }

    /// La rangée élargie par la loupe (`lues` : les pastilles au repos) : le verre de la barre s'élargit
    /// jusqu'à ses bouts, et le « + » suit la pastille qu'il suit.
    private func etendreRangee(_ etendues: [PastilleEtendue], lues: [PastilleVague], anime: Bool) {
        let pleines = zip(lues, etendues).filter { $0.0.largeur > 0 }
        var (gauche, droite) = (CGFloat(0), CGFloat(0))
        if let premiere = pleines.first?.0, let derniere = pleines.last {
            let debut = pleines.map { $0.0.debut + $0.1.decalage }.min() ?? premiere.debut
            let fin = pleines.map { $0.0.fin + $0.1.decalage + $0.1.elargissement }.max() ?? derniere.0.fin
            gauche = max(0, premiere.debut - debut)
            droite = max(0, fin - derniere.0.fin)
        }
        let plus = vaguePlus(etendues, bouton: boutonAjout)
        let gardes = plusGardes.visibles.map { ($0, vaguePlus(etendues, bouton: $0)) }
        let suivis = { (bouton: BoutonAjout, vague: (decalage: CGFloat, elargissement: CGFloat)) in
            vague.decalage == bouton.decalageVague && vague.elargissement == bouton.elargissementVague
        }
        guard (gauche, droite) != elargissementVague || !suivis(boutonAjout, plus) || !gardes.allSatisfy(suivis)
        else {
            return
        }
        elargissementVague = (gauche, droite)
        let anime = anime && !ressorts.animationsReduites
        changerCalques(anime: anime) {
            etendueRangee.frame = cadreEtendu(rangee.frame)
        }
        // Pendant un glissement de la rangée, le verre continue de la suivre image par image : posé d'un coup, il
        // arrêterait son horloge et prendrait l'arrivée pendant que la rangée glisse encore.
        fond.placer(etendueRangee.frame, anime: anime || fond.glissementEnCours)
        boutonAjout.suivreVague(plus.decalage, elargissement: plus.elargissement, anime: anime)
        for (bouton, vague) in gardes {
            bouton.suivreVague(vague.decalage, elargissement: vague.elargissement, anime: anime)
        }
    }

    /// Le « + » sous la vague : il n'a pas de loupe à lui, il reste collé à ce qui
    /// l'entoure. Son bord gauche suit le bord droit de la pastille qu'il suit. Entre deux pastilles, son fond
    /// s'élargit de ce que la rangée étirée gagne entre elles, jusqu'au bord gauche de la suivante (avant, il était
    /// au milieu de cet écart qui s'étirait, et s'éloignait de la pastille que la souris quittait pour lui). Au bout
    /// de la rangée, rien ne le suit : il glisse avec la pastille poussée vers la droite ; poussée vers la gauche
    /// (rangée décalée dans sa fenêtre), son bord droit reste, sous la souris. De même pour ceux des bureaux qu'il a
    /// quittés (`PlusGardes`).
    private func vaguePlus(
        _ etendues: [PastilleEtendue],
        bouton: BoutonAjout
    ) -> (decalage: CGFloat, elargissement: CGFloat) {
        guard let place = bouton.place, let avant = etendues[safe: place.apres] else { return (0, 0) }
        let bordAvant = avant.decalage + avant.elargissement
        guard !bouton.dernier, let suivante = etendues[safe: place.apres + 1] else {
            return (bordAvant, max(0, -bordAvant))
        }
        return (bordAvant, max(0, suivante.decalage - bordAvant))
    }

    // MARK: - Pastille visée

    /// Zones des pastilles telles que la loupe les montre : chaque frontière, au milieu de l'écart entre deux
    /// pastilles, déplacée comme le milieu de cet écart affiché. Le curseur vise la pastille vue sous lui, même
    /// quand la rangée étirée est décalée dans sa fenêtre (bord de l'écran, encoche) ou que la loupe adoucie
    /// est en retard sur la souris. Sans loupe, celles du repos (ou d'un glissement en cours).
    var zonesVisees: [ClosedRange<CGFloat>] {
        let affichees = zonesAffichees
        guard loupeActive, affichees.count == ordre.count else { return affichees }
        let etendues = ordre.map { pastilles[$0]?.etendue }
        guard etendues.contains(where: { $0 != nil }) else { return affichees }
        let gauche = { (rang: Int) in etendues[rang]?.decalage ?? 0 }
        let droite = { (rang: Int) in etendues[rang].map { $0.decalage + $0.elargissement } ?? 0 }
        let dernier = affichees.count - 1
        // Un « + » entre deux pastilles est collé à chacune et s'élargit de ce que gagne l'écart (`vaguePlus`) : de
        // chaque côté, la zone de la pastille suit son bord, et le « + » garde ce qui reste entre elles.
        let plus = Set(([boutonAjout] + plusGardes.visibles).compactMap { $0.visible ? $0.place?.apres : nil })
        return affichees.indices.map { rang in
            let avant = rang == 0 ? gauche(0)
                : plus.contains(rang - 1) ? gauche(rang) : (droite(rang - 1) + gauche(rang)) / 2
            let apres = rang == dernier || plus.contains(rang) ? droite(rang) : (droite(rang) + gauche(rang + 1)) / 2
            let debut = affichees[rang].lowerBound + avant
            return debut ... max(debut, affichees[rang].upperBound + apres)
        }
    }

    // MARK: - Sous la bande de la barre

    /// Pastille sous `point` (coordonnées de la vue), sous la bande de la barre de menus. Aperçus fermés,
    /// jusqu'au bas de la pastille descendue, elle se choisit par l'abscisse, comme dans la bande
    /// (`zonesVisees`) : la souris qui glisse à hauteur des logos agrandis passe d'une pastille à l'autre à
    /// leur frontière, et la nouvelle descend aussitôt (sans cela, la loupe se refermait au bord de la
    /// première). Plus bas, ou aperçus ouverts, seules les pastilles étendues qui y comptent et la bulle du
    /// titre : le reste de la place de la loupe n'est pas sur la barre.
    func pastilleSousLaBande(_ point: NSPoint) -> Int? {
        if pastilleTenue == nil, let bas = basPastilleDescendue, point.y <= bas,
           let index = Self.pastille(sous: point.x, zones: zonesVisees, retenue: retenueSurvol)
        {
            return index
        }
        return pastilleEtendue(sous: point)
    }

    /// Bas de la pastille que la loupe fait descendre (coordonnées de la vue), s'il y en a une.
    private var basPastilleDescendue: CGFloat? {
        guard loupeActive, let couche = contenu.layer else { return nil }
        return pastilles.values.filter { ($0.etendue?.descente ?? 0) > 0 }
            .map { couche.convert($0.cadreForme, from: $0.fond).maxY }
            .max()
    }

    /// Pastille étendue par la loupe sous `point` (coordonnées de la vue) : celle sous la souris passe
    /// devant ; puis la bulle du titre, qui reste à sa pastille.
    func pastilleEtendue(sous point: NSPoint) -> Int? {
        guard let couche = contenu.layer else { return nil }
        let touchees = ordre.indices.compactMap { index -> (Int, CGFloat)? in
            guard compteSousLaBarre(index), let calques = pastilles[ordre[index]], let etendue = calques.etendue,
                  couche.convert(calques.cadreForme, from: calques.fond).contains(point)
            else {
                return nil
            }
            return (index, etendue.proximite)
        }
        if let devant = touchees.max(by: { $0.1 < $1.1 }) {
            return devant.0
        }
        guard bulle.opacity > 0, bulle.frame.contains(point) else { return nil }
        return pastilleBulle
    }

    /// Aperçus ouverts, seule la pastille tenue compte sous la bande de la barre : une autre que la loupe y
    /// étend n'est ni survolée ni cliquée, la souris visant là ce qui est sous Top Dock (`Apercus.passage`) ;
    /// la loupe se referme et elle remonte.
    private func compteSousLaBarre(_ index: Int) -> Bool {
        pastilleTenue.map { $0 == index } ?? true
    }

    /// Ce que la loupe ajoute sous la bande de la barre, en coordonnées de la vue : les pastilles étendues
    /// qui y comptent et la bulle du titre.
    var zonesVague: [CGRect] {
        guard let couche = contenu.layer else { return [] }
        let formes = ordre.indices.compactMap { index -> CGRect? in
            guard compteSousLaBarre(index), let calques = pastilles[ordre[index]], calques.etendue != nil else {
                return nil
            }
            return couche.convert(calques.cadreForme, from: calques.fond)
        }
        return bulle.opacity > 0 ? formes + [bulle.frame] : formes
    }
}

/// Place à prévoir de chaque côté de la fenêtre pour la loupe, et la rangée qui l'a donnée.
struct DebordementsLoupe {
    /// Ce dont le calcul dépend : la forme de la rangée et les réglages de la loupe, pas sa place dans la vue (une
    /// rangée seulement décalée garde ses débordements), ni la pastille où la loupe agit (toutes y sont actives).
    struct Cle: Equatable {
        var taille: CGFloat
        var ecart: CGFloat
        var agrandissement: CGFloat
        var rayon: CGFloat
        /// Depuis le bord gauche de la première pastille.
        var pastilles: [PastilleVague]

        init(_ vague: VagueLoupe, _ pastilles: [PastilleVague]) {
            taille = vague.taille
            ecart = vague.ecart
            agrandissement = vague.loupe.agrandissementMax
            rayon = vague.loupe.rayonLogos
            let origine = pastilles.first { $0.largeur > 0 }?.debut ?? 0
            self.pastilles = pastilles.map { pastille in
                var relative = pastille
                relative.debut -= origine
                return relative
            }
        }
    }

    var cle: Cle
    var place: (gauche: CGFloat, droite: CGFloat)
}
