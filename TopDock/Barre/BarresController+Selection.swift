import AppKit

/// État de la sélection multiple (gardé par `BarresController`).
@MainActor
struct EtatSelection {
    var contenu = SelectionBarre()
    /// ⌘ et ⇧ de l'appui retenu par le glisser-déposer : le clic rendu au relâchement les garde.
    var modificateursAppui: ModificateursClic = []
    /// Éléments dont VoiceOver connaît l'état (comparés au changement suivant).
    var signales: Set<ElementSelection> = []
    /// Échéance unique qui vide la sélection : lancée à la sortie des barres et des aperçus (annulée au
    /// retour), ou au dernier changement fait par VoiceOver. Rien d'autre ne tourne.
    var echeance: Task<Void, Never>?
    /// La souris a quitté les barres et les aperçus : la barre est revenue au repos, la sélection et
    /// ses repères restent jusqu'à l'échéance.
    var dehors = false
    /// Écrans dont la barre porte des repères (les autres n'ont rien à retirer).
    var marquees: Set<String> = []
    /// Écrans dont la barre a été étendue pour la sélection depuis la dernière entrée.
    var etendues: Set<String> = []
    /// Dernier changement fait par VoiceOver (action « Sélectionner ») : ni disposition figée, ni
    /// surveillance d'Échap, ni filet ; vidée par « Désélectionner », un clic, ou au bout de 60 s.
    var parAccessibilite = false
    /// Menu des actions groupées.
    let menu = MenuSelection()

    /// Souris partie des barres plus longtemps : la sélection est vidée.
    static let expiration: Duration = .seconds(8)
    /// Sélection faite par VoiceOver, sans nouveau changement.
    static let expirationVoiceOver: Duration = .seconds(60)
}

// MARK: - Sélection multiple

/// ⌘ + clic sur un logo ou une pastille l'ajoute à la sélection ou l'en retire ; ⇧ + clic l'étend
/// (`SelectionBarre`). La souris sur les barres : pas de prévisualisation au survol, la barre reste
/// étendue (disposition figée, comme pendant un survol), pas d'aperçus, Échap est surveillé. La souris
/// partie, la barre revient au repos (la sélection et ses repères restent) et la sélection est vidée
/// au bout de 8 s, sauf retour. Un clic simple, Échap ou un appui ailleurs la vident aussi. Les actions
/// groupées sont dans `BarresController+ActionsSelection`.
extension BarresController {
    var selectionActive: Bool {
        !selection.contenu.estVide
    }

    /// La disposition reste figée : sélection faite à la souris, souris sur les barres.
    var selectionFigee: Bool {
        selectionActive && !selection.parAccessibilite && !selection.dehors
    }

    /// Branche la sélection sur une barre (à la création de sa fenêtre).
    func brancherSelection(_ vue: BarreVue, identifiant: String) {
        vue.clicModifie = { [weak self] point, modificateurs in
            guard let self, let barre = barres[identifiant] else { return false }
            let origine = origineHaut(barre)
            let haut = CGPoint(x: origine.x + point.x, y: origine.y + point.y)
            return selectionnerAuClic(haut, modificateurs: modificateurs)
        }
        // Retour sur un écart ou le « + » : l'échéance est annulée comme sur une pastille. Mission Control est lu à
        // l'arrivée, avant que la vue n'ouvre la loupe.
        vue.presence = { [weak self] in
            guard let self, sourisSurUneBarre() else { return }
            noterArriveeSurUneBarre()
            retourSurLesBarres()
        }
        vue.survolEnCours = { [weak self] in
            guard let self else { return false }
            return survol != nil || apercus?.ouvert == true
        }
        vue.accessibilite.selectionne = { [weak self] bureau, fenetre in
            guard let self else { return false }
            return fenetre.map { selection.contenu.contient(fenetre: $0) } ?? selection.contenu.contient(bureau: bureau)
        }
        vue.accessibilite.basculerSelection = { [weak self] bureau, fenetre, choisir in
            self?.choisirAccessible(identifiant: identifiant, bureau: bureau, fenetre: fenetre, choisir) ?? false
        }
        // Thème du fond changé : les logos ont repris leur opacité, le cadre change de teinte.
        let apparenceChangee = vue.fond.apparenceChangee
        vue.fond.apparenceChangee = { [weak self] in
            apparenceChangee?()
            self?.marquerSelection(identifiant)
        }
    }

    // MARK: Clics

    /// Clic gauche sur une barre (coordonnées du haut). Avec ⌘ ou ⇧ sur un logo ou une pastille : la
    /// sélection change, et rien d'autre (ni bascule, ni focus). Un clic simple vide la sélection puis
    /// suit son chemin habituel (faux) ; avec ⌘ ou ⇧ hors d'un élément (« + »), il la vide aussi.
    func selectionnerAuClic(_ point: CGPoint, modificateurs: ModificateursClic) -> Bool {
        guard !modificateurs.isEmpty, let prise = prise(en: point), let barre = barres[prise.ecran] else {
            // La disposition n'est pas reprise tout de suite : le clic vise ce qui est sous la souris.
            viderSelection(redisposer: false)
            return false
        }
        // ⌘ l'emporte sur ⇧ : ⌘⇧ + clic ajoute ou retire, comme dans le Finder.
        let etendre = !modificateurs.contains(.commande)
        switch prise {
        case let .logo(ecran, _, bureau, fenetre):
            if etendre {
                let logos = barre.panel.vue.calques(du: bureau)?.montrees.map(\.fenetre.id) ?? []
                selection.contenu.etendre(jusqua: fenetre.id, bureau: bureau, ecran: ecran, logos: logos)
                prendreGroupesEntiers()
            } else {
                basculerFenetre(fenetre.id, bureau: bureau, ecran: ecran)
            }
        case let .pastille(ecran, _, bureau):
            if etendre {
                selection.contenu.etendre(jusquaBureau: bureau, ecran: ecran, ordre: barre.contenus.map(\.bureau))
            } else {
                selection.contenu.basculer(bureau: bureau, ecran: ecran)
            }
        }
        selection.parAccessibilite = false
        retourSurLesBarres()
        fermerApercus()
        // Repère posé d'abord, à la taille actuelle : il suit ensuite l'élargissement.
        selectionChangee(annoncer: true)
        actualiserFondus()
        etendrePourSelection(identifiant: prise.ecran, ancre: prise.index)
        return true
    }

    /// La fenêtre entre dans la sélection ou en sort, selon les règles des groupes (`SelectionBarre`).
    func basculerFenetre(_ id: CGWindowID, bureau: UInt64, ecran: String) {
        selection.contenu.basculer(fenetre: id, bureau: bureau, ecran: ecran, groupe: membresDuGroupe(id))
        prendreGroupesEntiers()
    }

    private func prendreGroupesEntiers() {
        selection.contenu.prendreGroupesEntiers { membresDuGroupe($0.id) }
    }

    /// Toutes les fenêtres du groupe de celle-ci, logos cachés (« +2 ») compris : la sélection agit sur
    /// elles comme un groupe jeté seul (vide hors groupe).
    private func membresDuGroupe(_ id: CGWindowID) -> [CGWindowID] {
        guard dependances.groupes != nil else { return [] }
        return etatGroupes.groupe(de: id)?.ids ?? []
    }

    /// Clic rendu au relâchement d'un appui retenu : avec les touches tenues à l'appui.
    func clicRetenu(_ point: CGPoint) -> ClicIntercepte {
        ClicIntercepte(bouton: .gauche, point: point, modificateurs: selection.modificateursAppui)
    }

    /// Entrée refusée pendant la sélection : la barre de cet écran s'étend quand même (une fois par
    /// entrée), pour que tout ce qui était coupé puisse être choisi.
    func etendrePourSelection(identifiant: String, ancre: Int) {
        guard selectionFigee, !selection.etendues.contains(identifiant), survol?.ecran != identifiant else { return }
        selection.etendues.insert(identifiant)
        etendre(identifiant: identifiant, ancre: ancre)
    }

    // MARK: Changements

    /// Vide la sélection. `redisposer` : la barre reprend sa disposition tout de suite (sinon, au
    /// rafraîchissement que l'action en cours demandera) ; `annoncer` : « Sélection vidée » pour
    /// VoiceOver (Échap, « Tout désélectionner »).
    func viderSelection(redisposer: Bool = true, annoncer: Bool = false) {
        guard selectionActive else { return }
        selection.contenu.vider()
        selectionChangee(annoncer: annoncer, redisposer: redisposer)
    }

    /// Sans animation ni annonce (barres masquées).
    func oublierSelection() {
        selection.contenu.vider()
        selection.echeance?.cancel()
        selection.echeance = nil
        selection.dehors = false
        selection.etendues.removeAll()
        selection.signales.removeAll()
        // Barres masquées, pas retirées : rien ne doit trembler à leur retour.
        marquerToutesLesBarres()
        selection.marquees.removeAll()
        selection.parAccessibilite = false
    }

    /// Barre d'un écran retirée (écran débranché ou masqué) : elle n'a plus rien d'étendu ni de marqué.
    func oublierSelection(ecran identifiant: String) {
        selection.etendues.remove(identifiant)
        selection.marquees.remove(identifiant)
    }

    /// Après chaque changement : repères, VoiceOver, échéance, surveillance d'Échap. Vide, la barre
    /// reprend sa disposition (figée pendant la sélection).
    func selectionChangee(annoncer: Bool, redisposer: Bool = true) {
        let elements = selection.contenu.elements
        let changes = elements.symmetricDifference(selection.signales)
        selection.signales = elements
        for identifiant in barres.keys.sorted() {
            marquerSelection(identifiant)
            barres[identifiant]?.panel.vue.signalerSelectionAccessible(changes)
        }
        if annoncer {
            geste.annoncer(selection.contenu.annonce)
        }
        defer { surveillerSouris() }
        if selectionActive {
            if selection.parAccessibilite {
                // VoiceOver ne déplace pas la souris : ni Échap avalé, ni filet ; une échéance de 60 s.
                arreterSurveillanceSaufGeste()
                programmerExpiration(EtatSelection.expirationVoiceOver)
            } else {
                surveiller()
            }
            return
        }
        selection.echeance?.cancel()
        selection.echeance = nil
        selection.dehors = false
        selection.etendues.removeAll()
        selection.parAccessibilite = false
        arreterSurveillanceSaufGeste()
        if redisposer {
            rafraichir(force: true)
        }
    }

    /// Repères de la barre d'un écran (après chaque coloration, qui remet l'opacité des logos).
    func marquerSelection(_ identifiant: String) {
        guard let barre = barres[identifiant], selectionActive || selection.marquees.contains(identifiant) else {
            return
        }
        let contenu = selection.contenu
        barre.panel.vue.marquerSelection(
            fenetres: Set(contenu.fenetres.map(\.id)),
            bureaux: Set(contenu.bureaux.map(\.id)),
            contraste: dependances.apparence.couleurs.accessibilite.contrasteAugmente
        )
        if selectionActive {
            selection.marquees.insert(identifiant)
        } else {
            selection.marquees.remove(identifiant)
        }
    }

    func marquerToutesLesBarres() {
        for identifiant in barres.keys.sorted() {
            marquerSelection(identifiant)
        }
    }

    /// Les fenêtres et les bureaux ont pu changer : la sélection garde ce qui existe encore (fenêtre
    /// déplacée suivie, fenêtre fermée ou bureau supprimé retirés), d'après l'index et les bureaux des
    /// barres visibles. Une barre cachée (app en plein écran, écran masqué) ne compte pas : ses éléments
    /// sont retirés. Rien sans sélection.
    func actualiserSelection(espaces: [BureauxEcran]) {
        guard selectionActive else { return }
        var bureauDe: [CGWindowID: UInt64] = [:]
        var ecransDe: [UInt64: Set<String>] = [:]
        let index = dependances.index.fenetresParBureau
        for (identifiant, barre) in barres where barre.visible {
            for bureau in espaces.pour(identifiant)?.numerotes ?? [] {
                ecransDe[bureau.id, default: []].insert(identifiant)
                for fenetre in index[bureau.id] ?? [] {
                    bureauDe[fenetre.id] = bureau.id
                }
            }
        }
        guard selection.contenu.actualiser(fenetres: bureauDe, bureaux: ecransDe) else { return }
        // Appelé pendant une coloration : la disposition est reprise juste après, pas ici.
        selectionChangee(annoncer: false, redisposer: false)
        if !selectionActive {
            Task { [weak self] in self?.rafraichir(force: true) }
        }
    }

    // MARK: Sortie et retour

    /// Souris partie des barres et des aperçus (sortie d'une pastille, aperçus refermés, filet du
    /// survol) : la barre revient au repos, la sélection reste, et l'échéance de 8 s part. Rien pendant
    /// un menu, un geste ou un rangement.
    func verifierSortieSelection() {
        guard selectionFigee, !menuOuvert, !geste.decideur.attendRelachement, !operationEnCours,
              !sourisSurBarreOuApercus()
        else {
            return
        }
        selection.dehors = true
        selection.etendues.removeAll()
        programmerExpiration(EtatSelection.expiration)
        surveillerSouris()
        actualiserZonesEchap()
        // Un survol en cours se termine lui-même et redispose les barres.
        if survol == nil {
            rafraichir(force: true)
        }
    }

    /// Souris revenue sur une barre : l'échéance est annulée, la barre se figera de nouveau.
    func retourSurLesBarres() {
        guard selectionActive, selection.dehors else { return }
        selection.dehors = false
        selection.echeance?.cancel()
        selection.echeance = nil
        surveillerSouris()
        actualiserZonesEchap()
    }

    /// Échéance unique qui vide la sélection (remplace la précédente).
    func programmerExpiration(_ duree: Duration) {
        selection.echeance?.cancel()
        let attendre = dependances.attendre
        selection.echeance = Task { [weak self] in
            do {
                try await attendre(duree)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            selection.echeance = nil
            viderSelection()
        }
    }

    // MARK: Échap

    /// Où Échap est avalé : partout pendant un geste ou un rangement ; pendant la seule sélection,
    /// seulement la souris sur une barre ou sur les aperçus (ailleurs il passe, et vide la sélection).
    func actualiserZonesEchap() {
        guard let echap = dependances.depot?.echap else { return }
        guard !geste.decideur.attendRelachement, !operationEnCours else {
            echap.definirZones(nil)
            return
        }
        var zones = barres.keys.sorted().compactMap { identifiant -> CGRect? in
            guard let barre = barres[identifiant], barre.visible else { return nil }
            return CGRect(origin: origineHaut(barre), size: barre.panel.frame.size)
        }
        var apercus = ZonesClic()
        ajouterZonesApercus(&apercus)
        zones += apercus.cadres
        echap.definirZones(zones)
    }

    /// La surveillance d'Échap s'arrête à la fin d'un geste, sauf si une sélection à la souris l'attend
    /// encore (elle n'avale plus Échap que sur les barres).
    func arreterSurveillanceSaufSelection() {
        guard !selectionActive || selection.parAccessibilite else {
            actualiserZonesEchap()
            return
        }
        dependances.depot?.echap.arreter()
    }

    /// Plus de sélection à surveiller : la surveillance s'arrête, sauf pendant un geste ou un rangement.
    func arreterSurveillanceSaufGeste() {
        guard !geste.decideur.attendRelachement, !operationEnCours else { return }
        dependances.depot?.echap.arreter()
    }

    /// Échap vu par la surveillance, hors geste et rangement : la sélection est vidée. Vrai si traité.
    func echapSelection() -> Bool {
        guard selectionActive else { return false }
        viderSelection(annoncer: true)
        return true
    }

    /// Vrai appui ailleurs que sur les barres (ni geste, ni rangement, ni menu) : la sélection est vidée.
    func appuiHorsSelection() {
        guard selectionActive, !menuOuvert, !geste.decideur.attendRelachement, !operationEnCours else { return }
        viderSelection()
    }

    /// Un menu contextuel s'ouvre : la surveillance s'arrête, même pendant une opération, pour qu'Échap
    /// ferme le menu (et n'arrête rien) ; elle reprend à sa fermeture si une sélection à la souris ou une
    /// opération l'attend encore.
    func suspendreSurveillancePourMenu() {
        dependances.depot?.echap.arreter()
    }

    func reprendreSurveillanceApresMenu() {
        guard operationEnCours || (selectionActive && !selection.parAccessibilite) else { return }
        surveiller()
    }

    // MARK: Diagnostic

    /// « Sélection : fenêtres 12, 34 », « Sélection : bureaux 5 », « Sélection : aucune »
    /// (`--diagnostic`).
    func ligneSelection() -> String {
        let contenu = selection.contenu
        switch contenu.genre {
        case .fenetres: return "Sélection : fenêtres " + contenu.fenetres.map { String($0.id) }.joined(separator: ", ")
        case .bureaux: return "Sélection : bureaux " + contenu.bureaux.map { String($0.id) }.joined(separator: ", ")
        case nil: return "Sélection : aucune"
        }
    }

    /// « Cadres de sélection A : bureau 1 logos 10, 12 ; tremblement 10, 12 » (écrans marqués, `--diagnostic`).
    func lignesCadresSelection() -> [String] {
        selection.marquees.sorted().compactMap { identifiant in
            guard let vue = barres[identifiant]?.panel.vue else { return nil }
            var parties: [String] = []
            var tremblants: [CGWindowID] = []
            for bureau in vue.ordre {
                guard let calques = vue.calques(du: bureau) else { continue }
                tremblants += calques.logosTremblants
                parties += calques.cadresSelection.values.map(\.logos).sorted { ($0.first ?? 0) < ($1.first ?? 0) }
                    .map {
                        "bureau \(bureau) logos " + $0.map(String.init).joined(separator: ", ")
                    }
            }
            parties += vue.cadresBureaux.values.map {
                "pastilles " + $0.bureaux.map(String.init).joined(separator: ", ")
            }.sorted()
            guard !parties.isEmpty else { return nil }
            let tremblement = tremblants.sorted().map(String.init).joined(separator: ", ")
            return "Cadres de sélection \(identifiant) : " + parties.joined(separator: " ; ")
                + " ; tremblement " + (tremblement.isEmpty ? "aucun" : tremblement)
        }
    }

    // MARK: VoiceOver

    /// Actions « Sélectionner » et « Désélectionner » : comme un ⌘ + clic, sans changer la
    /// disposition ; la souris peut être ailleurs (la sélection ne se vide pas à sa sortie).
    func choisirAccessible(identifiant: String, bureau: UInt64, fenetre: CGWindowID?, _ choisir: Bool) -> Bool {
        guard actif, let barre = barres[identifiant],
              let contenu = barre.contenus.first(where: { $0.bureau == bureau })
        else {
            return false
        }
        if let fenetre {
            guard contenu.fenetres.contains(where: { $0.id == fenetre }) else { return false }
            if selection.contenu.contient(fenetre: fenetre) != choisir {
                basculerFenetre(fenetre, bureau: bureau, ecran: identifiant)
            }
        } else if selection.contenu.contient(bureau: bureau) != choisir {
            selection.contenu.basculer(bureau: bureau, ecran: identifiant)
        }
        selection.parAccessibilite = true
        selection.dehors = false
        selectionChangee(annoncer: true)
        return true
    }

    /// « Sélectionner » du menu habituel d'un logo ou d'une pastille : comme un ⌘ + clic.
    func selectionnerDepuisMenu(identifiant: String, bureau: UInt64, fenetre: CGWindowID?) {
        guard actif, let barre = barres[identifiant] else { return }
        if let fenetre {
            guard barre.contenus.contains(where: { $0.bureau == bureau && $0.fenetres.contains { $0.id == fenetre } })
            else {
                return
            }
            if !selection.contenu.contient(fenetre: fenetre) {
                basculerFenetre(fenetre, bureau: bureau, ecran: identifiant)
            }
        } else if barre.contenus.contains(where: { $0.bureau == bureau }), !selection.contenu.contient(bureau: bureau) {
            selection.contenu.basculer(bureau: bureau, ecran: identifiant)
        }
        selection.parAccessibilite = false
        selectionChangee(annoncer: true)
        // La souris est peut-être déjà partie pendant le menu.
        verifierSortieSelection()
    }
}
