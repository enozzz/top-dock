import AppKit

// MARK: - Contenu des pastilles

extension BarresController {
    /// Une pastille par bureau numéroté (ou celle du bureau `affiche` seule, réglage), avec ses logos
    /// (ou ceux du bureau `affiche` seul, réglage « Icônes de »). `tousLesBureaux` : toutes les
    /// pastilles, même avec « Bureau courant seul » (révélées au survol).
    /// « Icônes seules » : une seule pastille, sans numéro, rattachée au bureau affiché, avec les fenêtres
    /// de tous les bureaux de l'écran (celles du bureau affiché d'abord, chacune une fois) ou du bureau
    /// affiché seul (« Icônes de »).
    private func contenuUnique(
        _ bureaux: BureauxEcran,
        affiche: UInt64,
        groupeDe: [CGWindowID: UUID],
        propres: Reglages
    ) -> ContenuPastille {
        let ordre = propres.iconesDe == .tousLesBureaux
            ? [affiche] + bureaux.numerotes.map(\.id).filter { $0 != affiche }
            : [affiche]
        var vues = Set<CGWindowID>()
        // Icônes seules unifiées : après celles de l'écran, les fenêtres des autres écrans.
        let ailleurs = reglages.porteeIconesSeules == .unifie
            ? dependances.espaces.lire().filter { $0.identifiant != bureaux.identifiant }.flatMap { autre in
                propres.iconesDe == .tousLesBureaux ? autre.numerotes.map(\.id) : [autre.actif]
            }
            : []
        let fenetres = (ordre + ailleurs).flatMap { fenetresAvecReduites($0) }.filter { vues.insert($0.id).inserted }
        // Les icônes placées sur les bureaux montrés, une fois chacune.
        let numeros = Set(ordre.compactMap { id in bureaux.numerotes.firstIndex { $0.id == id }.map { $0 + 1 } })
        let placees = gardeesVisibles(courant: true, ecran: bureaux.identifiant, bureau: affiche)
            ? iconesPlacees(ecran: bureaux.identifiant) { numeros.contains($0) } : []
        return marquerReduites(contenu(
            bureau: affiche,
            numero: 0,
            fenetres: fenetres,
            groupeDe: groupeDe,
            placees: placees,
            propres: propres
        ))
    }

    /// Fenêtres d'un bureau, suivies de celles qui en ont été réduites dans le Dock (réglage), corrigées des
    /// envois de la barre que l'index n'a pas encore vus.
    func fenetresAvecReduites(_ bureau: UInt64) -> [Fenetre] {
        let index = dependances.index
        let reduites = reglages.fenetresReduites ? index.fenetresReduites[bureau] ?? [] : []
        return avecEnvois((index.fenetresParBureau[bureau] ?? []) + reduites, bureau: bureau)
    }

    /// Les logos de fenêtres réduites de la pastille, pour leur état propre (`CalquesPastille`).
    func marquerReduites(_ contenu: ContenuPastille) -> ContenuPastille {
        guard reglages.fenetresReduites else { return contenu }
        let reduites = Set(dependances.index.fenetresReduites.values.joined().map(\.id))
        guard !reduites.isEmpty else { return contenu }
        var marque = contenu
        marque.reduites = reduites.intersection(contenu.toutesLesFenetres.map(\.id))
        return marque
    }

    /// Icônes placées sur les bureaux de cet écran dont le numéro convient, une par app.
    func iconesPlacees(ecran: String, numero: (Int) -> Bool) -> [IconePlacee] {
        var vues = Set<String>()
        return (dependances.apps?.placees ?? []).filter { icone in
            guard case let .bureau(ecranPlace, numeroPlace) = icone.lieu, ecranPlace == ecran, numero(numeroPlace)
            else {
                return false
            }
            return vues.insert(icone.bundle).inserted
        }
    }

    /// Pastille et ses logos : ordonnés, réunis par app (réglage, `ReunionApps`), les logos d'un même
    /// groupe côte à côte. `fenetres` : dans l'ordre d'usage récent de l'index.
    func contenu(
        bureau: UInt64,
        numero: Int,
        fenetres reelles: [Fenetre],
        groupeDe reels: [CGWindowID: UUID],
        placees: [IconePlacee] = [],
        propres: Reglages
    ) -> ContenuPastille {
        let montrees = placeesMontrees(placees, fenetres: reelles, groupeDe: reels)
        let fenetres = reelles + montrees.map(\.fenetre)
        var groupeDe = reels
        for montree in montrees {
            if case let .groupe(groupe) = montree.icone.lieu {
                groupeDe[montree.fenetre.id] = groupe
            }
        }
        let ordonnees = Self.aLaPlaceDesGardees(
            ordonner(fenetres),
            gardees: reglages.gardeesRestent == .jamais ? [] : placees.map(\.bundle)
        )
        let lieux = Dictionary(montrees.map { ($0.fenetre.id, $0.icone) }) { premier, _ in premier }
        let ouvertes = Set(montrees.filter(\.ouverte).map(\.fenetre.id))
        let secondaires = dependances.index.secondaires.filter { id, _ in reelles.contains { $0.id == id } }
        guard propres.regrouperParApp, fenetres.count > 1 else {
            return ContenuPastille(
                bureau: bureau,
                numero: numero,
                fenetres: OrdreGroupes.regrouper(ordonnees, groupeDe: groupeDe),
                placees: lieux,
                placeesOuvertes: ouvertes,
                secondaires: secondaires
            )
        }
        let recence = Dictionary(fenetres.enumerated().map { ($0.element.id, $0.offset) }) { premier, _ in premier }
        let reunion = ReunionApps.reunir(
            ordonnees,
            recence: recence,
            groupeDe: groupeDe,
            groupesDabord: propres.plusImportant(.groupes, que: .regrouperParApp),
            dansLesGroupes: reglages.regrouperDansLesGroupes
        )
        return ContenuPastille(
            bureau: bureau,
            numero: numero,
            fenetres: OrdreGroupes.regrouper(reunion.fenetres, groupeDe: reunion.groupeDe),
            reunies: reunion.reunies,
            horsGroupes: reunion.horsGroupes,
            placees: lieux,
            placeesOuvertes: ouvertes,
            secondaires: secondaires
        )
    }

    /// « Garder leur place même ouvertes » : les fenêtres d'une app gardée sur ce bureau prennent la place
    /// de son icône gardée (après les autres, dans l'ordre des apps gardées) au lieu de la leur ; l'icône
    /// gardée ne s'y ajoute pas (pas de doublon). Pur.
    nonisolated static func aLaPlaceDesGardees(_ fenetres: [Fenetre], gardees: [String]) -> [Fenetre] {
        guard !gardees.isEmpty else { return fenetres }
        let ensemble = Set(gardees)
        let autres = fenetres.filter { !ensemble.contains($0.bundle) }
        let fusionnees = gardees.flatMap { bundle in fenetres.filter { $0.bundle == bundle } }
        var vues = Set<CGWindowID>()
        return (autres + fusionnees).filter { vues.insert($0.id).inserted }
    }

    /// Bureau de cet écran où se trouve une fenêtre (« Icônes seules » : sa pastille unique mêle tous
    /// les bureaux), `nil` si elle n'y est pas. `espaces` : les bureaux déjà lus, sinon lus ici.
    func bureauDe(
        _ fenetre: CGWindowID,
        ecran identifiant: String,
        espaces: [BureauxEcran]? = nil
    ) -> UInt64? {
        let secondaires = dependances.index.secondaires
        return (espaces ?? dependances.espaces.lire()).pour(identifiant)?.numerotes.first { bureau in
            fenetresAvecReduites(bureau.id).contains { logo in
                logo.id == fenetre || secondaires[logo.id]?.contains { $0.id == fenetre } == true
            }
        }?.id
    }

    /// « Cacher les bureaux vides » : les bureaux de cet écran sans pastille. Ni fenêtre, ni fenêtre réduite
    /// montrée, ni icône placée ; jamais celui qu'on regarde ni celui d'où vient le survol (une barre sans
    /// aucun bureau numéroté à montrer, sur un bureau plein écran, les garde tous). Le glissement d'une fenêtre
    /// vers la barre les ramène tous (`GlissementFenetre.videsRevenus`).
    func bureauxCaches(_ bureaux: BureauxEcran, affiche: UInt64, propres: Reglages) -> Set<UInt64> {
        guard propres.cacherBureauxVides, propres.contenu != .iconesSeules, !glissementFenetre.videsRevenus else {
            return []
        }
        var gardes: Set<UInt64> = [affiche, bureaux.actif]
        if let survol, survol.ecran == bureaux.identifiant {
            gardes.formUnion([survol.origine, survol.vu])
        }
        let vides = bureaux.numerotes.enumerated().filter { rang, bureau in
            !gardes.contains(bureau.id) && fenetresAvecReduites(bureau.id).isEmpty
                && iconesPlacees(ecran: bureaux.identifiant) { $0 == rang + 1 }.isEmpty
        }
        return vides.count < bureaux.numerotes.count ? Set(vides.map(\.element.id)) : []
    }

    func contenus(
        _ bureaux: BureauxEcran,
        affiche: UInt64,
        tousLesBureaux: Bool = false,
        ecran: String
    ) -> [ContenuPastille] {
        let propres = reglages(de: ecran)
        // Les logos d'un même groupe côte à côte.
        let groupeDe = dependances.groupes?.etat.groupeDe ?? [:]
        if propres.contenu == .iconesSeules {
            return [contenuUnique(bureaux, affiche: affiche, groupeDe: groupeDe, propres: propres)]
        }
        let caches = bureauxCaches(bureaux, affiche: affiche, propres: propres)
        return bureaux.numerotes.enumerated().compactMap { rang, bureau -> ContenuPastille? in
            // « Seulement le bureau courant » : sa pastille seule, avec son vrai numéro.
            guard tousLesBureaux || propres.bureauxMontres == .tous || bureau.id == affiche,
                  !caches.contains(bureau.id)
            else {
                return nil
            }
            let logos = propres.logosAffiches && (propres.iconesDe == .tousLesBureaux || bureau.id == affiche)
            return marquerReduites(contenu(
                bureau: bureau.id,
                numero: rang + 1,
                fenetres: logos ? fenetresAvecReduites(bureau.id) : [],
                groupeDe: groupeDe,
                placees: logos
                    && gardeesVisibles(courant: bureau.id == affiche, ecran: bureaux.identifiant, bureau: bureau.id)
                    ? iconesPlacees(ecran: bureaux.identifiant) { $0 == rang + 1 } : [],
                propres: propres
            ))
        }
    }
}

// MARK: - Ordre des logos

extension BarresController {
    /// Logos dans l'ordre du réglage : le plus récent d'abord (ordre de l'index) ; regroupés par app
    /// dans l'ordre alphabétique des apps, de A à Z ou de Z à A (le plus récent d'abord dans chaque
    /// app) ; ou dans l'ordre d'ouverture des fenêtres (macOS numérote les fenêtres dans l'ordre de leur
    /// création), la plus ancienne ou la plus récente d'abord.
    func ordonner(_ fenetres: [Fenetre]) -> [Fenetre] {
        // Même une app seule sur son bureau : celle qui arrive ensuite se placera à sa droite.
        if reglages.ordreLogos == .personnalise {
            dependances.apps?.completerOrdre(fenetres.map(\.bundle))
        }
        guard fenetres.count > 1 else { return fenetres }
        switch reglages.ordreLogos {
        case .recent:
            return fenetres
        case .ouvertureAncienne:
            return fenetres.sorted { $0.id < $1.id }
        case .ouvertureRecente:
            return fenetres.sorted { $0.id > $1.id }
        case .parApp, .parAppInverse:
            return parApp(fenetres, inverse: reglages.ordreLogos == .parAppInverse)
        case .personnalise:
            return OrdreApps.trier(
                fenetres,
                ordre: dependances.apps?.ordre ?? [],
                rangees: dependances.apps?.ordreFenetres ?? []
            )
        }
    }

    private func parApp(_ fenetres: [Fenetre], inverse: Bool) -> [Fenetre] {
        // Un nom par fenêtre, lu avant le tri (le tri compare chaque fenêtre plusieurs fois).
        let noms = Dictionary(fenetres.map { ($0.id, nomApp($0)) }) { premier, _ in premier }
        func nom(_ fenetre: Fenetre) -> String {
            noms[fenetre.id] ?? fenetre.bundle
        }
        // Tri stable : le rang dans l'index départage deux fenêtres de la même app.
        return fenetres.enumerated().sorted { gauche, droite in
            let ordre = nom(gauche.element).localizedStandardCompare(nom(droite.element))
            if ordre != .orderedSame {
                return ordre == (inverse ? .orderedDescending : .orderedAscending)
            }
            if gauche.element.pid != droite.element.pid {
                return inverse ? gauche.element.pid > droite.element.pid : gauche.element.pid < droite.element.pid
            }
            return gauche.offset < droite.offset
        }.map(\.element)
    }
}
