import AppKit

/// Survol des zones de la barre de menus (voir `BarresController+Zones`).
struct EtatZones {
    /// Une zone de la barre de menus sous la souris.
    struct Zone: Equatable {
        let ecran: String
        let cote: CoteBarre
    }

    /// Place retenue par chaque barre à sa dernière disposition, recouvrement compris.
    var places: [String: PlaceBarre] = [:]
    /// Points recouverts par chaque barre (0 de chaque côté : rien).
    var recouverts: [String: (gauche: CGFloat, droite: CGFloat)] = [:]
    /// Côté dégagé sur chaque écran.
    var degagees: [String: CoteBarre] = [:]
    /// Zone sous la souris (écoutée seulement tant qu'une barre recouvre quelque chose).
    var survolee: Zone?
    var entree: Task<Void, Never>?
    var sortie: Task<Void, Never>?
    var mesure: Task<Void, Never>?
    var ecoute = false
    /// La souris est écoutée pour les zones (et pas pour le seul masquage automatique).
    var pourZones = false
    /// Dernier point de la souris, et dernier moment où elle allait vite (la pause repart de là).
    var dernierPoint: (point: CGPoint, date: Date)?
    var derniereVitesse = Date.distantPast
    /// Tentatives de `differerRetour` de suite, menu ouvert.
    var attentesMenu = 0
    /// Mode « fondu » (`BarresController+Fondu`) : zone libre de chaque écran concerné, fondu qui n'est pas au
    /// repos, et fin de sa transition.
    var zonesFondu: [String: ZoneFondu] = [:]
    var phasesFondu: [String: PhaseFondu] = [:]
    var transitionsFondu: [String: Task<Void, Never>] = [:]
    /// Bords en train de glisser : la fenêtre couvre leur ancienne et leur nouvelle place jusqu'à la fin.
    var bordsOuverts: [String: ZoneFondu] = [:]
    var finsBords: [String: Task<Void, Never>] = [:]
    /// Étendues de chaque barre à sa dernière disposition au repos (`aSaPosition`) : où est le point qu'aligne sa
    /// position, pour la retenir quand on déplace la barre (`BarresController+Deplacement`).
    var etenduesRepos: [String: EtenduesBarre] = [:]
    /// Endroit de resize tiré à la souris (`BarresController+Endroits`).
    var tirage: TirageEndroit?
    /// Prochaine image du tirage (au plus une par image), et bureaux de l'écran lus au début.
    var imageTirage: Task<Void, Never>?
    var bureauxTirage: BureauxEcran?
    /// Un glissement du tirage reçu depuis le dernier tour du filet, et ce filet (un seul à la fois).
    var signeTirage = false
    var filetTirage: Task<Void, Never>?
    /// Dernier clic sur un endroit de resize : le suivant, assez tôt, est un double-clic.
    var clicEndroit: ClicEndroit?
    /// Pastilles des autres écrans que la barre de chaque écran peut montrer, relevées avec elles
    /// (`avecAutresEcrans`) : leur place ne se retient que si elles y sont toutes (`ReglesResize`).
    var nombreEcrans: [String: Int] = [:]
    /// Ce que l'étagère de chaque écran, ajustée à ses apps sous sa place posée, a cédé à la partie à sa gauche à sa
    /// dernière disposition au repos (`BarresController+Parties`).
    var cessionsEtagere: [String: CessionEtagere] = [:]
    var reposEtendus: [String: ClosedRange<CGFloat>] = [:] // Barre au repos changée pendant un survol.

    /// Pause sur la zone, souris ralentie, avant de la dégager : une souris en route vers une pastille
    /// traverse les menus sans faire reculer la barre.
    static let delaiEntree: Duration = .milliseconds(150)
    /// La même en fondu : la barre ne bouge pas, une souris qui passe ne dérange rien. Sauf juste après un survol,
    /// le temps qu'il finisse (`degager` ne fait rien pendant un survol).
    static let delaiEntreeFondu: Duration = .milliseconds(50)
    /// Au-delà, la souris est en route (même seuil que `ChargementCible`).
    static let vitesseEnRoute: CGFloat = 120
    /// La même en fondu : une souris qui ralentit vers un menu n'a pas à s'arrêter.
    static let vitesseEnRouteFondu: CGFloat = 400
    /// Bande neutre le long de la barre : tout près d'elle, on la vise.
    static let bandeNeutre: CGFloat = 24
    /// La même en fondu, là où le bord de la barre est le vrai : là où elle est coupée, aucune, ce qui est à côté
    /// de la fenêtre est déjà un menu ou une icône.
    static let bandeNeutreFondu: CGFloat = 12
    /// Pause après la sortie : le temps d'aller d'un menu ouvert à ses éléments.
    static let delaiSortie: Duration = .milliseconds(400)
    /// Un menu reste ouvert : il est relu à ce rythme, jusqu'à sa fermeture.
    static let delaiMenuOuvert: Duration = .milliseconds(500)
    /// Mesures de suite au plus après un dégagement : si des icônes touchent la barre, la mesure suppose
    /// d'abord qu'elles vont jusqu'à son bord gauche, et seule la suivante voit le vrai bord.
    static let mesuresMax = 3
    /// Fin du recul de la barre : les icônes dégagées sont remesurées.
    static let delaiMesure: Duration = .milliseconds(450)
    /// Un menu ouvert ne retient la zone que 30 s (une fenêtre posée là pour de bon ne la bloque pas).
    static let attentesMenuMax = 60
    /// Couches des menus et des panneaux ouverts depuis la barre de menus (Centre de contrôle, icônes).
    static let couchesMenus = 25 ..< 1000
    /// Un menu ouvert part de la barre de menus : son haut est à moins de cette distance de son bas.
    static let ecartMenu: CGFloat = 60
}

// MARK: - Zones de la barre de menus

/// La barre de menus compte trois zones : les menus, Top Dock, les icônes. Hors survol, la barre peut passer
/// sur les deux côtés qui l'y autorisent, juste ce qu'il faut pour ce qui compte plus qu'eux (`ReglagesZones`,
/// ordre d'importance). Survoler la partie encore visible d'un côté recouvert le dégage entièrement ; une fois
/// la souris partie (et les menus refermés), la priorité reprend.
extension BarresController {
    /// Place de la barre sur cet écran : la place stricte, avec ce que l'ordre d'importance permet de
    /// recouvrir. Un côté dégagé n'est pas recouvert, et l'autre ne recouvre pas plus pour autant.
    func placeRecouvrante(_ contenus: [ContenuPastille], affiche: UInt64, ecran: Ecran) -> PlaceBarre {
        let identifiant = ecran.identifiant
        let stricte = dependances.miseEnPage.place(pour: ecran)
        let zones = reglages(de: identifiant).zones
        var place = stricte
        let parametres = parametresMiseEnPage(de: identifiant)
        let menus = zones.recouvrement.recouvreMenus
        let icones = zones.recouvrement.recouvreIcones
        // Fondu : ni les menus ni les icônes ne comptent, la barre s'efface sur eux au lieu de les éviter, ou passe
        // devant jusqu'à ce qu'un survol les dégage.
        let fondu = zoneFondu(zones, stricte: stricte, degagee: etatZones.degagees[identifiant])
        zoneFonduChangee(identifiant, de: etatZones.zonesFondu[identifiant], a: fondu)
        etatZones.zonesFondu[identifiant] = fondu
        if fondu != nil {
            place = stricte.sansMenusNiIcones
        } else if menus || icones {
            place = stricte.recouvrant(
                gauche: menus ? DemandeRecouvrement(
                    voulue: largeurVoulue(.menusVisibles, contenus, affiche: affiche, ecran: identifiant),
                    limite: zones.limiteMenus
                ) : nil,
                droite: icones ? DemandeRecouvrement(
                    voulue: largeurVoulue(.iconesVisibles, contenus, affiche: affiche, ecran: identifiant),
                    limite: zones.limiteIcones
                ) : nil,
                cedeEnPremier: reglages(de: identifiant).coteCedantEnPremier,
                marges: (parametres.margeNormale, parametres.margeReduite)
            )
        }
        etatZones.places[identifiant] = place
        // Dans `disposer`, une fois sa place connue (`noterRecouvertsFondu`).
        guard fondu == nil else { return place }
        place = place.degagee(etatZones.degagees[identifiant], stricte: stricte)
        etatZones.places[identifiant] = place
        etatZones.recouverts[identifiant] = (
            place.recouvert(.gauche, par: stricte),
            place.recouvert(.droite, par: stricte)
        )
        return place
    }

    /// La barre connue, ce qu'elle recouvre vraiment : une place qui passe sur les menus ou les icônes (un bord
    /// posé loin) ne les recouvre pas tant que la barre, centrée, n'y arrive pas.
    func bornerRecouverts(_ identifiant: String, cadre: NSRect, ecran: Ecran) {
        guard let recouverts = etatZones.recouverts[identifiant] else { return }
        let stricte = dependances.miseEnPage.place(pour: ecran)
        let gauche = cadre.minX - ecran.cadre.minX
        let droite = cadre.maxX - ecran.cadre.minX
        etatZones.recouverts[identifiant] = (
            min(recouverts.gauche, max(0, stricte.finMenus - gauche)),
            min(recouverts.droite, max(0, droite - (stricte.largeurEcran - stricte.debutIcones)))
        )
    }

    /// Zone du mode « fondu » de ces réglages : un côté où Top Dock passe devant ne s'efface pas, sauf dégagé.
    private func zoneFondu(_ zones: ReglagesZones, stricte: PlaceBarre, degagee: CoteBarre?) -> ZoneFondu? {
        guard zones.chevauchement == .fondu else { return nil }
        let menus = zones.recouvrirMenus ? zones.limiteMenus : nil
        let icones = zones.recouvrirIcones ? zones.limiteIcones : nil
        // Sans la place de dégager ce côté, il ne se dégage pas : Top Dock ne saute pas vers la place stricte.
        return ZoneFondu(
            stricte: stricte,
            devant: (degagee == .gauche ? nil : menus, degagee == .droite ? nil : icones)
        )
            ?? ZoneFondu(stricte: stricte, devant: (menus, icones))
    }

    /// Largeur de barre que veut ce qui passe avant ce côté dans l'ordre d'importance.
    private func largeurVoulue(
        _ cote: ElementImportance,
        _ contenus: [ContenuPastille],
        affiche: UInt64,
        ecran identifiant: String
    ) -> CGFloat {
        let avant = reglages(de: identifiant).avantCote(cote)
        let parametres = parametresMiseEnPage(de: identifiant)
        let placees = avant.contains(.iconesPlacees)
        var supplement: CGFloat = 0
        if avant.contains(.ecransAutres) {
            supplement += CGFloat(contenusAutresEcrans(ecran: identifiant).count)
                * (parametres.largeurMinPastille + parametres.ecartPastilles)
        }
        let etagereIci = reglages.porteeEtagere == .parEcran || ecranPrincipal == nil
            || ecranPrincipal == identifiant
        if avant.contains(.appsSansFenetre), etagereIci, let etagere = contenuEtagere(ecran: identifiant) {
            // Sa place entière : ce qu'elle ne prend pas va à la partie à sa gauche (`ajusterEtagere`).
            supplement += parametres.placeEtagere(etagere.fenetres.count) + parametres.ecartPastilles
        }
        return parametres.largeurVoulue(
            logos: contenus.map { $0.fenetres.count - (placees ? 0 : $0.placees.count) },
            besoins: BesoinsBarre(
                iconesActif: avant.contains(.iconesBureauCourant),
                autres: avant.contains(.autresBureaux),
                confort: reglages.pastillesConfort,
                supplement: supplement
            )
        )
    }

    /// Place où le tirage d'un endroit peut emmener la barre : la sienne, et, d'un côté que Top Dock peut recouvrir,
    /// jusqu'à la limite (`placeMaximale`) seulement si la place y suit la largeur de la barre : elle remplit déjà
    /// sa place (elle recouvre pour sa largeur), et ce côté cède avant l'autre, ou l'autre ne cède plus rien. Le
    /// recouvrement est fait pour la largeur, jamais pour la position : une barre lâchée plus loin y serait ramenée.
    /// Sans effet.
    func placeDuTirage(_ barre: Barre) -> PlaceBarre {
        let identifiant = barre.ecran.identifiant
        let maximale = placeMaximale(barre.ecran)
        guard etatZones.zonesFondu[identifiant] == nil, let actuelle = etatZones.places[identifiant] else {
            return maximale
        }
        let marge = parametresMiseEnPage(de: identifiant).margeNormale
        let ecran = barre.ecran.cadre.minX
        guard barre.cadreRepos.minX - ecran <= actuelle.bordGauche(marge: marge) + 1,
              barre.cadreRepos.maxX - ecran >= actuelle.bordDroit(marge: marge) - 1
        else {
            return actuelle
        }
        let premier = reglages(de: identifiant).coteCedantEnPremier
        var place = actuelle
        if premier == .gauche || actuelle.debutIcones <= maximale.debutIcones + 0.5 {
            place.finMenus = min(place.finMenus, maximale.finMenus)
        }
        if premier == .droite || actuelle.finMenus <= maximale.finMenus + 0.5 {
            place.debutIcones = min(place.debutIcones, maximale.debutIcones)
        }
        return place
    }

    /// La plus grande place que la barre de l'écran peut prendre : les menus et les icônes recouverts jusqu'à leur
    /// limite quand c'est permis, sans côté dégagé. Sans effet.
    private func placeMaximale(_ ecran: Ecran) -> PlaceBarre {
        let identifiant = ecran.identifiant
        let stricte = dependances.miseEnPage.place(pour: ecran)
        guard etatZones.zonesFondu[identifiant] == nil else { return stricte.sansMenusNiIcones }
        let zones = reglages(de: identifiant).zones
        guard zones.recouvrement.recouvreMenus || zones.recouvrement.recouvreIcones else { return stricte }
        let parametres = parametresMiseEnPage(de: identifiant)
        let tout = { (limite: CGFloat) in DemandeRecouvrement(voulue: stricte.largeurEcran, limite: limite) }
        return stricte.recouvrant(
            gauche: zones.recouvrement.recouvreMenus ? tout(zones.limiteMenus) : nil,
            droite: zones.recouvrement.recouvreIcones ? tout(zones.limiteIcones) : nil,
            cedeEnPremier: reglages(de: identifiant).coteCedantEnPremier,
            marges: (parametres.margeNormale, parametres.margeReduite)
        )
    }

    /// Pourquoi une barre sans place se cache : un côté dégagé ne peut pas attendre une seconde mesure.
    func raisonSansPlace(_ identifiant: String) -> GardeMasquage.Raison {
        etatZones.degagees[identifiant] == nil ? .placeManquante : .zoneDegagee
    }

    /// Une barre recouvre les icônes de droite : ce qu'une sonde y lit est notre fenêtre, pas le bord des icônes.
    func recouvreIcones(_ identifiant: String) -> Bool {
        (etatZones.recouverts[identifiant]?.droite ?? 0) > 0
    }

    /// La souris n'est écoutée que tant qu'une barre recouvre quelque chose ou qu'une zone est dégagée, ou que le
    /// masquage automatique vaut pour une barre (`ecouteMasquage`) : un seul moniteur pour les deux.
    func suivreSourisZones() {
        let pourZones = actif && (!etatZones.degagees.isEmpty || barres.contains { identifiant, barre in
            barre.visible && etatZones.recouverts[identifiant].map { $0.gauche > 0 || $0.droite > 0 } ?? false
        })
        if !pourZones, etatZones.survolee != nil || etatZones.entree != nil {
            etatZones.survolee = nil
            etatZones.entree?.cancel()
            etatZones.entree = nil
        }
        etatZones.pourZones = pourZones
        let utile = pourZones || ecouteMasquage
        guard utile != etatZones.ecoute, let souris = dependances.sourisZones else { return }
        etatZones.ecoute = utile
        if utile {
            souris.demarrer { [weak self] point in self?.sourisDansLesZones(point) }
        } else {
            souris.arreter()
        }
    }

    /// Mouvement de la souris (coordonnées du haut) : seule une entrée ou une sortie de zone fait quelque chose, et le
    /// masquage automatique y lit le bord haut et le départ de la souris.
    func sourisDansLesZones(_ point: CGPoint) {
        suivreSourisMasquage(point)
        // Écoutée pour le seul masquage : rien n'est recouvert ni dégagé.
        guard etatZones.pourZones else { return }
        let zone = zone(sous: point)
        noterVitesse(
            point,
            seuil: zone.flatMap { etatZones.zonesFondu[$0.ecran] } == nil
                ? EtatZones.vitesseEnRoute : EtatZones.vitesseEnRouteFondu
        )
        guard zone != etatZones.survolee else { return }
        etatZones.survolee = zone
        etatZones.entree?.cancel()
        etatZones.entree = nil
        if let zone {
            etatZones.sortie?.cancel()
            etatZones.sortie = nil
            etatZones.attentesMenu = 0
            guard etatZones.degagees[zone.ecran] != zone.cote else { return }
            differerDegagement(zone)
        } else if !etatZones.degagees.isEmpty {
            differerRetour(attente: EtatZones.delaiSortie)
        }
    }

    private func noterVitesse(_ point: CGPoint, seuil: CGFloat) {
        let maintenant = horloge()
        if let dernier = etatZones.dernierPoint {
            let duree = maintenant.timeIntervalSince(dernier.date)
            let distance = hypot(point.x - dernier.point.x, point.y - dernier.point.y)
            if duree > 0, distance / duree > seuil {
                etatZones.derniereVitesse = maintenant
            }
        }
        etatZones.dernierPoint = (point, maintenant)
    }

    /// Zone recouverte (ou dégagée) sous la souris : dans la bande de la barre de menus, à côté de la barre.
    private func zone(sous point: CGPoint) -> EtatZones.Zone? {
        // Les écrans gardés par les barres : `dependances.ecrans` relit macOS, pas à chaque mouvement.
        guard let ecran = barres.values.lazy.map(\.ecran).first(where: { ecran in
            point.y - ecran.cadreHaut.minY < ecran.hauteurBarreMenus && ecran.cadreHaut.contains(point)
        }) else {
            return nil
        }
        let identifiant = ecran.identifiant
        let degagee = etatZones.degagees[identifiant]
        // Cachée par le masquage automatique, la barre ne recouvre rien.
        guard let barre = barres[identifiant], barre.visible, !masqueeAuto(identifiant) else {
            return degagee.map { EtatZones.Zone(ecran: identifiant, cote: $0) }
        }
        let recouverts = etatZones.recouverts[identifiant] ?? (0, 0)
        let x = point.x - ecran.cadreHaut.minX
        // Déjà dégagée, la zone va jusqu'à la barre ; sinon, tout près d'elle, on vise la barre.
        // Fondue, ce qu'on voit de la barre : au-delà, ce sont les menus et les icônes. Des bords en train de
        // glisser comptent à l'arrivée : une souris qui file vers les menus révélés ne les recouvre pas.
        let visible = coupeArrivee(barre.cadre, barre: barre)
        let gauche = visible.minX - ecran.cadre.minX
        let droite = visible.maxX - ecran.cadre.minX
        let neutres = bandesNeutres(barre, visible: visible)
        if degagee == .gauche ? x < gauche : (recouverts.gauche > 0 && x < gauche - neutres.gauche) {
            return EtatZones.Zone(ecran: identifiant, cote: .gauche)
        }
        if degagee == .droite ? x > droite : (recouverts.droite > 0 && x > droite + neutres.droite) {
            return EtatZones.Zone(ecran: identifiant, cote: .droite)
        }
        return nil
    }

    private func bandesNeutres(_ barre: Barre, visible: NSRect) -> (gauche: CGFloat, droite: CGFloat) {
        guard etatZones.zonesFondu[barre.ecran.identifiant] != nil else {
            return (EtatZones.bandeNeutre, EtatZones.bandeNeutre)
        }
        let bande = EtatZones.bandeNeutreFondu
        return (visible.minX > barre.cadre.minX ? 0 : bande, visible.maxX < barre.cadre.maxX ? 0 : bande)
    }

    private func differerDegagement(_ zone: EtatZones.Zone) {
        let attendre = dependances.attendre
        let fondu = etatZones.zonesFondu[zone.ecran] != nil && survol == nil
        let pause = fondu ? EtatZones.delaiEntreeFondu : EtatZones.delaiEntree
        etatZones.entree = Task { [weak self] in
            var attente = pause
            // La pause repart tant que la souris est en route.
            while true {
                do {
                    try await attendre(attente)
                } catch {
                    return
                }
                guard let self, !Task.isCancelled else { return }
                let calme = horloge().timeIntervalSince(etatZones.derniereVitesse)
                let reste = pause / .seconds(1) - calme
                guard reste > 0 else { break }
                attente = .milliseconds(max(10, Int(reste * 1000)))
            }
            self?.etatZones.entree = nil
            self?.degager(zone)
        }
    }

    private func degager(_ zone: EtatZones.Zone) {
        // Barre figée (survol, geste, glissement d'une fenêtre, sélection, menu) : la souris est occupée ailleurs.
        guard survol == nil, !gesteEnCours, !glissementFenetreEnCours(), !selectionFigee, !tirageEnCours,
              !menuOuvert
        else {
            // Le prochain mouvement dans la zone réessaie (une souris qui vient de quitter une pastille).
            etatZones.survolee = nil
            if !etatZones.degagees.isEmpty {
                differerRetour(attente: EtatZones.delaiSortie)
            }
            return
        }
        // Mission Control cache la barre de menus : rien à y dégager, et la fenêtre de la barre, coupée, y bondirait
        // (`BarresController+MissionControl`). La souris qui sort de la zone puis y revient réessaie.
        guard !dependances.fenetres.missionControlAffiche() else {
            noter(.survol, "zone \(zone.cote.rawValue) de \(zone.ecran) gardée : Mission Control affiché")
            return
        }
        etatZones.degagees[zone.ecran] = zone.cote
        noter(.survol, "zone \(zone.cote.rawValue) de \(zone.ecran) dégagée")
        rafraichir()
        guard zone.cote == .droite else { return }
        remesurerIcones(zone)
    }

    /// Les icônes étaient sous la barre : elles ont pu changer sans être vues. Remesurées une fois la barre
    /// en place, jamais pendant un survol ou un geste, ni une fois la zone rendue.
    private func remesurerIcones(_ zone: EtatZones.Zone) {
        let attendre = dependances.attendre
        etatZones.mesure?.cancel()
        etatZones.mesure = Task { [weak self] in
            for _ in 0 ..< EtatZones.mesuresMax {
                do {
                    try await attendre(EtatZones.delaiMesure)
                } catch {
                    return
                }
                guard let self, !Task.isCancelled, actif, survol == nil, !gesteEnCours,
                      etatZones.degagees[zone.ecran] == zone.cote,
                      dependances.miseEnPage.mesurerIcones()
                else {
                    return
                }
            }
        }
    }

    /// Barres masquées (pause, veille, écrans changés) : plus rien de recouvert ni de dégagé, rien en attente.
    func oublierZones() {
        [etatZones.entree, etatZones.sortie, etatZones.mesure].forEach { $0?.cancel() }
        etatZones.entree = nil
        etatZones.sortie = nil
        etatZones.mesure = nil
        etatZones.degagees.removeAll()
        etatZones.recouverts.removeAll()
        etatZones.places.removeAll()
        etatZones.attentesMenu = 0
        etatZones.tirage = nil
        etatZones.imageTirage?.cancel()
        etatZones.imageTirage = nil
        oublierFondus()
        suivreSourisZones()
    }

    /// Une zone dégagée reste dégagée tant qu'un menu est ouvert : la souris descendue dans un menu n'a pas fini.
    private func differerRetour(attente: Duration) {
        guard etatZones.sortie == nil else { return }
        let attendre = dependances.attendre
        etatZones.sortie = Task { [weak self] in
            do {
                try await attendre(attente)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            etatZones.sortie = nil
            guard etatZones.survolee == nil else { return }
            if etatZones.attentesMenu < EtatZones.attentesMenuMax, menuOuvertSurUneZone() {
                etatZones.attentesMenu += 1
                differerRetour(attente: EtatZones.delaiMenuOuvert)
                return
            }
            etatZones.attentesMenu = 0
            noter(.survol, "zones rendues à la barre")
            etatZones.degagees.removeAll()
            rafraichir()
            suivreSourisZones()
        }
    }

    /// Un menu ou un panneau ouvert depuis la barre de menus d'un écran dégagé : une fenêtre d'une autre app, au
    /// niveau des menus, sous la barre de menus et moins large que l'écran. Lue une fois par attente.
    private func menuOuvertSurUneZone() -> Bool {
        let ecrans = barres.values.map(\.ecran).filter { etatZones.degagees[$0.identifiant] != nil }
        let moi = ProcessInfo.processInfo.processIdentifier
        return dependances.fenetres.lireAffichage().fenetres.contains { fenetre in
            // Nos fenêtres sont sous la couche des menus, sauf le menu de notre icône.
            let notrePanneau = fenetre.pid == moi && fenetre.couche < Int(NSWindow.Level.popUpMenu.rawValue)
            guard !notrePanneau, EtatZones.couchesMenus.contains(fenetre.couche), fenetre.cadre.height > 40 else {
                return false
            }
            return ecrans.contains { ecran in
                ecran.cadreHaut.intersects(fenetre.cadre) && fenetre.cadre.width < ecran.cadreHaut.width
                    && fenetre.cadre.minY - ecran.cadreHaut.minY < ecran.hauteurBarreMenus + EtatZones.ecartMenu
            }
        }
    }

    /// Lignes de `--diagnostic` : `Zones <écran> : menus recouverts sur N pt, icônes sur N pt, dégagée
    /// <gauche | droite | aucune>`, seulement sur un écran où quelque chose est recouvert ou dégagé.
    func lignesZones() -> [String] {
        barres.keys.sorted().compactMap { identifiant -> String? in
            let recouverts = etatZones.recouverts[identifiant] ?? (0, 0)
            let degagee = etatZones.degagees[identifiant]
            guard recouverts.gauche > 0 || recouverts.droite > 0 || degagee != nil else { return nil }
            return "Zones \(identifiant) : menus recouverts sur \(Int(recouverts.gauche)) pt, icônes sur "
                + "\(Int(recouverts.droite)) pt, dégagée \(degagee?.rawValue ?? "aucune")"
        }
    }
}
