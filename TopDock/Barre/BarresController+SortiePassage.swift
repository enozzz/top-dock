import AppKit

// MARK: - Souris tenue dans le passage

/// Ce que le contrôleur garde de la souris dans le passage : l'attente, son écoute, et la tâche qui guette son
/// échéance.
struct GuetPassage {
    var attente = AttentePassage()
    var ecoute = false
    var tache: Task<Void, Never>?
    /// Fermetures par le passage depuis le lancement, et la dernière (pour `--diagnostic`).
    var sorties = 0
    var derniere: SortiePassage?
}

/// Une fermeture par le passage : quand, après combien de temps dans le passage (ms), et si la souris était allée
/// sur les aperçus avant.
struct SortiePassage {
    let instant: Date
    let duree: Int
    let apresPanneau: Bool
}

/// Souris tenue dans le passage entre une barre et ses aperçus ouverts (`Apercus.passage`) : Top Dock se referme
/// comme à une sortie, et laisse la place à ce qui est dessous (`AttentePassage` dit quand). Un appui dans le
/// passage, lui, referme aussitôt (`traverser`).
extension BarresController {
    /// Aperçus ouverts, changés ou refermés : la souris est écoutée tant qu'ils ont un passage, et l'attente
    /// oubliée à leur fermeture.
    func suivreSourisPassage() {
        guard actif, apercus?.cadrePassage != nil else {
            arreterGuetPassage()
            return
        }
        if !guetPassage.ecoute, let souris = dependances.sourisPassage {
            guetPassage.ecoute = true
            souris.demarrer { [weak self] _ in self?.sourisDansLePassage() }
        }
        // Le passage a pu venir sous une souris immobile (panneau redimensionné).
        sourisDansLePassage()
    }

    /// Mouvement de la souris, ou tour du filet : l'attente suit sa place, et son échéance est guettée.
    func sourisDansLePassage() {
        // Un menu ouvert depuis la barre ou les aperçus peut pendre sous la frise : ce n'est pas une sortie.
        if !menuOuvert {
            apercus?.rattraperSortieSousLaFrise()
        }
        lireSourisPassage()
        guetterSortiePassage()
    }

    /// Plus de passage : rien n'est guetté ni écouté, et l'attente est oubliée avec les aperçus.
    private func arreterGuetPassage() {
        if apercus?.ouverts == nil {
            guetPassage.attente.oublier()
        } else {
            guetPassage.attente.sortir()
        }
        guetPassage.tache?.cancel()
        guetPassage.tache = nil
        if guetPassage.ecoute {
            guetPassage.ecoute = false
            dependances.sourisPassage?.arreter()
        }
    }

    private func lireSourisPassage() {
        let souris = dependances.ecrans.souris
        // Le passage a pu disparaître sans changement des aperçus vu : l'attente ne garde pas une échéance périmée.
        guard actif, let lieu = lieuPassage(souris) else {
            arreterGuetPassage()
            return
        }
        // Menu ouvert depuis la barre : une interaction voulue, comme une visite des aperçus (seul le séjour comptera
        // ensuite), et aucune échéance armée pendant qu'il est ouvert ; objet glissé, bord tiré : aucune non plus (le
        // filet relirait sinon la souris quatre fois par seconde pour rien).
        let retenue = gesteEnCours || tirageEnCours || glissementFenetre.decideur.enCours
        let vu: AttentePassage.Lieu = menuOuvert ? .panneau : retenue ? .ailleurs : lieu
        guetPassage.attente.suivre(vu, point: souris, a: horloge())
    }

    /// Lieu de `souris` (coordonnées d'AppKit) par rapport au passage des aperçus ouverts (`nil` sans passage) : le
    /// bord haut du panneau est au panneau, celui du passage à la barre.
    func lieuPassage(_ souris: CGPoint) -> AttentePassage.Lieu? {
        guard let apercus, let passage = apercus.cadrePassage else { return nil }
        if apercus.dansLaForme(souris) {
            return .panneau
        }
        guard souris.x >= passage.minX, souris.x < passage.maxX, souris.y >= passage.minY, souris.y < passage.maxY,
              !surUneBarreAuDessusDuPassage(souris)
        else {
            return .ailleurs
        }
        return .passage
    }

    /// La souris est sur une barre : sa bande, ou la pastille tenue qui descend dans le passage (elle y reste une
    /// pastille), ou juste sous elle, entre elle et le panneau : le chemin naturel de ses logos vers les miniatures,
    /// qu'une descente lente ne doit pas voir se refermer.
    private func surUneBarreAuDessusDuPassage(_ souris: CGPoint) -> Bool {
        barres.values.contains { barre in
            guard barre.visible else { return false }
            let vue = barre.panel.vue
            if let colonne = colonneTenue(barre), souris.x >= colonne.minX, souris.x < colonne.maxX {
                return true
            }
            guard Self.contient(barre.panel.frame, souris) else { return false }
            let point = vue.convert(barre.panel.convertPoint(fromScreen: souris), from: nil)
            return point.y <= vue.hauteurBarre || vue.pastilleEtendue(sous: point) != nil
        }
    }

    /// Forme de la pastille tenue de `barre` à l'écran (coordonnées d'AppKit), s'il y en a une.
    private func colonneTenue(_ barre: Barre) -> CGRect? {
        let vue = barre.panel.vue
        guard let tenue = vue.pastilleTenue, let couche = vue.contenu.layer,
              let calques = vue.ordre[safe: tenue].flatMap({ vue.pastilles[$0] })
        else {
            return nil
        }
        let forme = couche.convert(calques.cadreForme, from: calques.fond)
        return barre.panel.convertToScreen(vue.convert(forme, to: nil))
    }

    /// Une seule attente à la fois : elle relit l'échéance à son réveil, qu'un arrêt repris a pu repousser.
    private func guetterSortiePassage() {
        guard guetPassage.attente.echeance != nil else {
            guetPassage.tache?.cancel()
            guetPassage.tache = nil
            return
        }
        guard guetPassage.tache == nil else { return }
        let attendre = dependances.attendre
        guetPassage.tache = Task { [weak self] in
            while !Task.isCancelled, let reste = self?.restePassage() {
                guard reste > 0 else {
                    self?.echeancePassage()
                    return
                }
                do {
                    try await attendre(.milliseconds(max(1, Int((reste * 1000).rounded(.up)))))
                } catch {
                    return
                }
            }
        }
    }

    /// Temps jusqu'à l'échéance (s) ; `nil` s'il n'y en a plus, et l'attente s'arrête.
    private func restePassage() -> TimeInterval? {
        guard let echeance = guetPassage.attente.echeance else {
            guetPassage.tache = nil
            return nil
        }
        return echeance.timeIntervalSince(horloge())
    }

    private func echeancePassage() {
        guetPassage.tache = nil
        // Relue : la souris a pu bouger sans que le moniteur le dise.
        lireSourisPassage()
        guard guetPassage.attente.echue(a: horloge()) else {
            guetterSortiePassage()
            return
        }
        // Menu ouvert par-dessus le passage, objet glissé, bouton enfoncé : rien ne se ferme (un filet de plus que la
        // lecture de la souris). L'attente repart de la prochaine lecture (mouvement ou filet).
        guard actif, !menuOuvert, !gesteEnCours, !tirageEnCours, !glissementFenetreEnCours(),
              dependances.sourisPassage?.boutonsEnfonces != true
        else {
            guetPassage.attente.sortir()
            return
        }
        sortirParLePassage()
    }

    /// Comme une sortie de la barre : aperçus et loupe refermés, retour au bureau de départ d'un survol, et d'un
    /// autre écran visité. Tout de suite : `sortir` attendrait que la fenêtre de la barre, gardée agrandie le temps
    /// que la pastille tenue remonte, ne couvre plus la souris ; un appui dans cet intervalle irait à une fenêtre
    /// du bureau survolé, puis l'écran reviendrait au bureau de départ sous lui.
    private func sortirParLePassage() {
        guard let ecran = apercus?.ouverts?.ecran.identifiant else { return }
        let duree = guetPassage.attente.entree.map { Int(horloge().timeIntervalSince($0) * 1000) } ?? 0
        let apresPanneau = guetPassage.attente.panneauVisite
        noter(
            .survol,
            "souris tenue \(duree) ms entre la barre de \(ecran) et ses aperçus (\(Self.texteVisite(apresPanneau))) : "
                + "aperçus et loupe refermés"
        )
        guetPassage.sorties += 1
        guetPassage.derniere = SortiePassage(instant: horloge(), duree: duree, apresPanneau: apresPanneau)
        guetPassage.attente.oublier()
        fermerApercus()
        for (identifiant, barre) in barres where barre.panel.vue.loupeActive || barre.loupeOuverte {
            refermerLoupe(identifiant)
        }
        oublierPastilleSurvolee()
        finirVisiteAutreEcran()
        verificationSortie?.cancel()
        verificationSortie = nil
        if let survol {
            terminerSortie(survol)
        }
        // Le reste de la sortie (sélection, disposition retenue, barre défilée) attend, lui, que la souris ait
        // quitté la fenêtre de la barre.
        sortir()
    }

    private static func texteVisite(_ apresPanneau: Bool) -> String {
        apresPanneau ? "après les aperçus" : "avant les aperçus"
    }

    /// Ligne de `--diagnostic` : `Sortie par le passage : aucune | N, dernière il y a X ms, après Y ms dans le
    /// passage (avant | après les aperçus)`.
    func ligneSortiePassage() -> String {
        guard let derniere = guetPassage.derniere else { return "Sortie par le passage : aucune" }
        let ilYA = Int(horloge().timeIntervalSince(derniere.instant) * 1000)
        return "Sortie par le passage : \(guetPassage.sorties), dernière il y a \(ilYA) ms, après \(derniere.duree) ms "
            + "dans le passage (\(Self.texteVisite(derniere.apresPanneau)))"
    }
}
