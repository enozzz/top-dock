import AppKit

// MARK: - Rattachement des barres à tous les bureaux

/// Une barre doit être sur tous les bureaux de son écran. Le serveur de fenêtres peut pourtant n'en
/// garder qu'un (fenêtre créée pendant que les bureaux d'un écran se reconstruisent, au réveil ou au
/// branchement) : sur les autres, la barre n'est jamais affichée, alors que le contrôleur la croit
/// visible. À chaque rafraîchissement, on vérifie, et on répare avec retenue :
/// - un manque n'est pris au sérieux que vu deux fois de suite (le serveur peut être en train de
///   ranger la fenêtre) ;
/// - d'abord le comportement « sur tous les bureaux » est réappliqué, puis la fenêtre est recréée à
///   sa place, jamais sous la souris, pendant un survol ou un menu ouvert ;
/// - après chaque tentative, la barre n'est revérifiée qu'après un délai qui double (2, 4, 8, 16 s) ;
///   au-delà de `tentativesMax`, on s'arrête jusqu'au réarmement (écrans changés, réveil, bureau
///   ajouté ou supprimé).
extension BarresController {
    /// État de la réparation d'une barre.
    struct Reparation: Equatable {
        /// Manques vus de suite depuis la dernière tentative.
        var manquesVus = 0
        /// Date du premier de ces manques : le second ne compte qu'au moins `ecartManques` plus tard.
        var premierManque: Date?
        /// Tentatives faites (la première réapplique le comportement, les suivantes recréent).
        var tentatives = 0
        /// Pas de vérification avant cette date (délai après une tentative).
        var prochaineVerification: Date = .distantPast
        /// Bureaux numérotés de l'écran lors de la dernière vérification (un changement réarme).
        var bureaux: [UInt64] = []

        var limiteAtteinte: Bool {
            tentatives >= BarresController.tentativesMax
        }
    }

    /// Tentatives au plus : une réapplication du comportement, puis trois recréations.
    nonisolated static let tentativesMax = 4
    /// Écart minimal entre les deux manques vus avant de réparer.
    static let ecartManques: TimeInterval = 1
    /// Délai avant de revérifier une barre après la première tentative (il double ensuite).
    static let delaiReparation: TimeInterval = 2

    /// Vérifie que chaque barre visible est sur tous les bureaux numérotés de son écran (voir plus haut).
    func verifierRattachements(espaces: [BureauxEcran]) {
        let maintenant = horloge()
        for identifiant in barres.keys.sorted() {
            guard var barre = barres[identifiant], barre.visible else { continue }
            let numerotes = espaces.pour(identifiant)?.numerotes.map(\.id) ?? []
            if numerotes != barre.reparation.bureaux {
                // Bureau ajouté ou supprimé : tout est réarmé.
                barre.reparation = Reparation(bureaux: numerotes)
            }
            defer { barres[identifiant] = barre }
            guard maintenant >= barre.reparation.prochaineVerification, !barre.reparation.limiteAtteinte else {
                continue
            }
            guard !manquants(barre.panel, attendus: Set(numerotes)).isEmpty else {
                barre.reparation = Reparation(bureaux: numerotes)
                continue
            }
            if barre.reparation.manquesVus == 0 {
                barre.reparation.premierManque = maintenant
                barre.reparation.manquesVus = 1
            } else if let premier = barre.reparation.premierManque,
                      maintenant.timeIntervalSince(premier) >= Self.ecartManques
            {
                barre.reparation.manquesVus = 2
            }
            guard barre.reparation.manquesVus >= 2 else { continue }
            if barre.reparation.tentatives == 0 {
                dependances.rattachement.rattacher(barre.panel)
            } else {
                guard peutRecreer(barre) else { continue }
                barres[identifiant] = barre
                remplacerPanneau(identifiant, espaces: espaces)
                barre = barres[identifiant] ?? barre
            }
            barre.reparation.tentatives += 1
            barre.reparation.manquesVus = 0
            barre.reparation.premierManque = nil
            let delai = Self.delaiReparation * pow(2, Double(barre.reparation.tentatives - 1))
            barre.reparation.prochaineVerification = maintenant.addingTimeInterval(delai)
        }
    }

    /// Réarme la réparation de toutes les barres (écrans changés, réveil).
    func rearmerRattachements() {
        for identifiant in barres.keys {
            barres[identifiant]?.reparation = Reparation()
        }
    }

    /// Une fenêtre recréée sous la souris perdrait son suivi, et un menu ouvert est attaché à l'ancienne.
    private func peutRecreer(_ barre: Barre) -> Bool {
        survol == nil && !menuOuvert && !Self.contient(barre.panel.frame, dependances.ecrans.souris)
    }

    /// Bureaux attendus où la fenêtre n'est pas. Une lecture vide (fenêtre inconnue du serveur,
    /// erreur) ne compte pas : on ne répare pas à l'aveugle.
    private func manquants(_ panel: BarrePanel, attendus: Set<UInt64>) -> Set<UInt64> {
        guard let numero = panel.numeroServeur else { return [] }
        let lus = dependances.espaces.bureaux(deLaFenetre: numero)
        guard !lus.isEmpty else { return [] }
        return attendus.subtracting(lus)
    }

    /// Recrée la fenêtre d'une barre directement à son cadre (le serveur de fenêtres la rattache
    /// alors à tous les bureaux de son écran), avec la même disposition et les mêmes couleurs, sans
    /// animation. L'ancienne fenêtre n'est retirée qu'au tour suivant, une fois la nouvelle affichée :
    /// pas de clignotement.
    func remplacerPanneau(_ identifiant: String, espaces: [BureauxEcran]) {
        guard var barre = barres[identifiant], let disposition = barre.disposition else { return }
        let ancien = barre.panel
        barre.finAnimation?.cancel()
        barre.finAnimation = nil
        barre.glissement = nil
        barre.loupeOuverte = false
        barre.loupeDemandee = false
        oublierRetrait(&barre)
        let panel = nouveauPanneau(identifiant, cadre: barre.cadre)
        panel.vue.accessibilite.reprendre(ancien.vue.accessibilite)
        ancien.vue.arreterHorloges()
        mesurePlus.arreter(ecran: identifiant)
        ancien.vue.retirerAccessibilite()
        barre.panel = panel
        panel.vue.hauteurBarre = barre.ecran.hauteurBarreMenus
        panel.vue.fondVisible = fondFlou(barre)
        panel.vue.appliquer(
            disposition,
            contenus: barre.contenus,
            parametres: parametresMiseEnPage(de: identifiant),
            decalage: 0,
            anime: false
        )
        barres[identifiant] = barre
        // Créée entière : le fondu la coupe de nouveau, et le masquage automatique la garde cachée.
        placerFenetre(barre)
        poserMasquage(identifiant)
        relancerAnimationMasquage(identifiant)
        colorer(identifiant, espaces: espaces, anime: false)
        panel.orderFrontRegardless()
        Task { @MainActor in ancien.orderOut(nil) }
        remplacementsDeFenetre += 1
        // Aperçus ouverts sous elle : la nouvelle fenêtre tient leur pastille et masque la bulle.
        reprendreApercus(identifiant)
        GardeMasquage.journal.notice("Barre \(identifiant, privacy: .public) recréée : non rattachée à ses bureaux")
        // Nouveau numéro de fenêtre : l'interception doit le connaître.
        publierZones()
    }

    /// Lignes de `--diagnostic` : bureaux de chaque barre visible, et ceux de son écran.
    func lignesRattachement() -> [String] {
        let espaces = dependances.espaces.lire()
        var lignes = barres.keys.sorted().compactMap { identifiant -> String? in
            guard let barre = barres[identifiant], barre.visible else { return nil }
            let numero = barre.panel.numeroServeur ?? 0
            let lus = dependances.espaces.bureaux(deLaFenetre: numero).sorted()
            let attendus = (espaces.pour(identifiant)?.numerotes.map(\.id) ?? []).sorted()
            var etat = Set(attendus).isSubset(of: lus) ? "rattachée" : "NON rattachée"
            if barre.reparation.limiteAtteinte {
                etat += ", limite des réparations atteinte"
            }
            return "Barre \(identifiant) : fenêtre \(numero), bureaux \(lus) pour \(attendus), \(etat)"
        }
        lignes.append("Fenêtres de barre recréées depuis le lancement : \(remplacementsDeFenetre)")
        return lignes
    }
}

// MARK: - Écran débranché

extension BarresController {
    /// Écran débranché : sa barre s'en va, même pendant un survol (qui s'arrête s'il était dessus).
    func retirerBarres(horsDe ecrans: [Ecran]) {
        let vus = Set(ecrans.map(\.identifiant))
        for (identifiant, barre) in barres where !vus.contains(identifiant) {
            GardeMasquage.journal.notice("Barre \(identifiant, privacy: .public) retirée : écran absent ou masqué")
            gardeMasquage.manques[identifiant] = nil
            masquage.oublier(identifiant)
            barre.finAnimation?.cancel()
            barre.finRetrait?.cancel()
            barre.panel.vue.poignee = nil
            barre.panel.orderOut(nil)
            barre.panel.vue.arreterHorloges()
            mesurePlus.arreter(ecran: identifiant)
            barre.panel.vue.retirerAccessibilite()
            arreterGeste(surEcran: identifiant)
            oublierSelection(ecran: identifiant)
            barres[identifiant] = nil
            if etatZones.tirage?.ecran == identifiant {
                abandonnerTirage()
            }
            fermerApercus(sur: identifiant)
            demanderZones()
            if survol?.ecran == identifiant {
                survol = nil
                finSurvol?()
            }
        }
    }
}
