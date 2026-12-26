import AppKit

// MARK: - Portée des aperçus

/// Portée des aperçus (`ReglagesApercus.quoi` × `.ou`) : les fenêtres choisies (de la même app, ou toutes)
/// sur les autres bureaux de l'écran, le bureau affiché de chaque écran ou tous les bureaux de tous les
/// écrans suivent celles du bureau du logo, chacune avec son bureau avant son titre ; un bureau non affiché
/// garde l'horloge des captures anciennes. Un clic va sur son bureau, puis la met devant. Aucun aperçu sans
/// icône : seules comptent les fenêtres dont cette barre montre le logo à cet instant.
extension BarresController {
    /// Fenêtres de l'app de `fenetre` hors de la pastille, dans l'ordre des écrans puis des bureaux. `pastilles` :
    /// celles à considérer comme montrées, par défaut celles de la barre. `app` : l'app de l'icône survolée, pour
    /// ne garder que ses bureaux (`ReglagesApercus.bureauxMemeApp`). `espaces` : où lire les bureaux s'il le faut
    /// (ceux gardés pendant un survol, `espacesDuSurvol`), sinon lus ici.
    func fenetresAilleurs(
        _ fenetre: Fenetre,
        contenu: ContenuPastille,
        ecran identifiant: String,
        profil: ReglagesApercus,
        pastilles: [ContenuPastille]? = nil,
        app: String? = nil,
        espaces lecture: (() -> [BureauxEcran])? = nil
    ) -> [FenetreAilleurs] {
        // Des bureaux côte à côte : chacun en entier.
        let quoi: Reglages.QuoiApercus = profil.bureauxCoteACote ? .toutes : profil.quoi
        let ou = profil.ou
        guard ou != .bureau, quoi != .fenetre, !contenu.etagere, contenu.placees[fenetre.id] == nil,
              let barre = barres[identifiant]
        else {
            return []
        }
        let ici = Set(contenu.toutesLesFenetres.map(\.id))
        // Les logos que la barre montre, pastilles révélées par le survol comprises.
        let vues = (pastilles ?? barre.contenus).filter { !$0.etagere }
        let montrees = Set(vues.flatMap { $0.toutesLesFenetres.map(\.id) })
        let ecrans = dependances.ecrans.ecrans.map(\.identifiant)
        let espaces = lecture?() ?? dependances.espaces.lire()
        // L'écran de la pastille survolée : une pastille d'un autre écran y prend ses voisines.
        let sonEcran = contenu.ecranAutre ?? identifiant
        let cotes = cotesEcrans(sonEcran)
        let portee = ou == .bureauxDeLEcran ? [sonEcran] : cotes.gauche + [sonEcran] + cotes.droite
        let index = dependances.index.fenetresParBureau
        var dejaVues = ici
        let appVoulue = profil.bureauxCoteACote && profil.bureauxMemeApp ? app : nil
        let vides = bureauxVidesEnRangee(identifiant, profil: profil)
        return portee.flatMap { ecran -> [FenetreAilleurs] in
            guard let bureaux = espaces.pour(ecran) else { return [] }
            let numeroEcran = (ecrans.firstIndex(of: ecran) ?? 0) + 1
            return bureaux.numerotes.enumerated().flatMap { rang, bureau -> [FenetreAilleurs] in
                // Bureaux affichés : celui de chaque écran.
                guard ou != .bureauxAffiches || bureau.id == bureaux.actif else { return [] }
                let libelle = Self.libelleAilleurs(bureau: rang + 1, ecran: ecran == identifiant ? nil : numeroEcran)
                let fenetres = fenetresDansLOrdre(bureau.id, ecran: ecran, index: index)
                    .filter { montrees.contains($0.id) }
                    .filter { (quoi == .toutes || $0.bundle == fenetre.bundle) && dejaVues.insert($0.id).inserted }
                // Un bureau vide : seulement si sa pastille est dans la barre, comme une fenêtre son logo.
                // Bureaux partagés : chaque écran rend les mêmes, une fois chacun.
                let vide = vides && bureau.id != contenu.bureau && fenetresAvecReduites(bureau.id).isEmpty
                    && vues.contains { $0.bureau == bureau.id }
                    && dejaVues.insert(Fenetre.bureauVide(bureau.id).id).inserted
                guard appVoulue == nil || fenetres.contains(where: { $0.bundle == appVoulue }) else { return [] }
                return (vide ? [.bureauVide(bureau.id)] : fenetres)
                    .map { FenetreAilleurs(fenetre: $0, bureau: bureau.id, ecran: ecran, libelle: libelle) }
            }
        }
    }

    /// Bureaux de chaque écran pour les aperçus d'un survol : lus une fois, puis gardés (`EspacesSurvol`).
    func espacesDuSurvol() -> [BureauxEcran] {
        espacesSurvol.lire(maintenant: horloge()) { dependances.espaces.lire() }
    }

    /// Des bureaux vides entrent dans la rangée. Une barre sans logos sur ses autres bureaux n'en met aucun en
    /// rangée, les vides pas plus que les autres.
    func bureauxVidesEnRangee(_ identifiant: String, profil: ReglagesApercus) -> Bool {
        let propres = reglages(de: identifiant)
        return profil.bureauxVides && profil.bureauxCoteACote && propres.logosAffiches
            && propres.iconesDe == .tousLesBureaux
    }

    /// Les groupes parmi les fenêtres d'ailleurs (`sauf` : ceux déjà comptés) : au moins deux de leurs
    /// fenêtres sont montrées, et « Aperçu des groupes » s'applique à eux comme à ceux du bureau.
    func groupesAilleurs(_ ailleurs: [FenetreAilleurs], sauf connus: [ApercuGroupe]) -> [ApercuGroupe] {
        let index = dependances.index.fenetresParBureau
        var vus = Set(connus.map(\.id))
        return ailleurs.compactMap { loin -> ApercuGroupe? in
            guard let groupe = etatGroupes.groupe(de: loin.fenetre.id), vus.insert(groupe.id).inserted else {
                return nil
            }
            let membres = ailleurs.filter { groupe.contient($0.fenetre.id) }
            guard membres.count > 1 else { return nil }
            return ApercuGroupe(
                id: groupe.id,
                nom: groupe.nom,
                fenetres: membres.map { FenetreDuGroupe(fenetre: $0.fenetre, bureau: $0.bureau) },
                plans: Set(membres.map(\.bureau)).flatMap { index[$0] ?? [] }.map(\.id).filter { groupe.contient($0) }
            )
        }
    }

    /// Chaque bureau de ces fenêtres en une case, côte à côte, à son nom.
    func casesBureaux(_ ailleurs: [FenetreAilleurs]) -> [ApercuGroupe] {
        let index = dependances.index.fenetresParBureau
        var vus = Set<UInt64>()
        return ailleurs.compactMap { loin -> ApercuGroupe? in
            guard vus.insert(loin.bureau).inserted else { return nil }
            let fenetres = ailleurs.filter { $0.bureau == loin.bureau }.map(\.fenetre)
            var apercu = ApercuGroupe.caseBureau(
                CaseBureau(bureau: loin.bureau, ecran: loin.ecran),
                nom: loin.libelle,
                fenetres: fenetres,
                plans: (index[loin.bureau] ?? []).map(\.id)
            )
            numeroterGroupes(&apercu, fenetres: fenetres)
            return apercu
        }
    }

    /// Groupes montrés parmi les fenêtres d'un logo, et ses fenêtres propres : un logo groupé suivi de
    /// fenêtres d'ailleurs garde son groupe, en une case parmi elles.
    func inclure(
        _ ailleurs: [FenetreAilleurs],
        dans survole: inout LogoSurvole,
        barre: Barre,
        profil: ReglagesApercus
    ) {
        var inclus: [ApercuGroupe] = []
        if let groupe = survole.groupe {
            guard !ailleurs.isEmpty else { return }
            survole.groupe = nil
            survole.fenetresIci = groupe.fenetres.map(\.fenetre)
            inclus = [groupe]
        } else if profil.quoi != .fenetre {
            inclus = groupesDuBureau(survole.contenu, barre: barre)
        }
        inclus += profil.bureauxCoteACote ? casesBureaux(ailleurs) : groupesAilleurs(ailleurs, sauf: inclus)
        survole.groupesInclus = inclus
        survole.couleursInclus = couleursGroupes(inclus)
    }

    /// Couleur de chaque groupe, par son rang dans `groupes`.
    func couleursGroupes(_ groupes: [ApercuGroupe]) -> [Int: CouleurGroupe] {
        Dictionary(uniqueKeysWithValues: groupes.enumerated().map { rang, groupe in
            (rang, etatGroupes.couleurs[groupe.id] ?? .automatique)
        })
    }

    /// Combien de fenêtres d'ailleurs (dans l'ordre des écrans puis des bureaux) viennent d'écrans placés à
    /// gauche de celui-ci ou de bureaux de cet écran placés avant `bureau` : celles du logo prennent place
    /// après elles. `espaces` : où lire les bureaux (ceux gardés pendant un survol), sinon lus ici.
    func ailleursAvant(
        _ ailleurs: [FenetreAilleurs],
        bureau: UInt64,
        ecran: String,
        espaces lecture: (() -> [BureauxEcran])? = nil
    ) -> Int {
        let gauche = Set(cotesEcrans(ecran).gauche)
        let numerotes = (lecture?() ?? dependances.espaces.lire()).pour(ecran)?.numerotes ?? []
        let rang = numerotes.firstIndex { $0.id == bureau } ?? 0
        let rangs = Dictionary(numerotes.enumerated().map { ($1.id, $0) }) { premier, _ in premier }
        return ailleurs.prefix {
            gauche.contains($0.ecran) || $0.ecran == ecran && (rangs[$0.bureau] ?? Int.max) < rang
        }.count
    }

    /// Écrans de part et d'autre de celui-ci, d'après leur disposition réelle (`CotesEcrans`).
    func cotesEcrans(_ identifiant: String) -> CotesEcrans {
        let ecrans = dependances.ecrans.ecrans
        guard let ici = ecrans.first(where: { $0.identifiant == identifiant }) else {
            return CotesEcrans(gauche: [], droite: ecrans.map(\.identifiant))
        }
        return CotesEcrans(ici: ici, autres: ecrans.filter { $0.identifiant != identifiant })
    }

    /// Fenêtres d'un bureau dans l'ordre de ses logos, comme sa pastille les montre (tri, groupes, icônes
    /// réunies) ; celles que la pastille ne montre pas, ou toutes sans pastille, suivent dans l'ordre de
    /// l'index.
    func fenetresDansLOrdre(_ bureau: UInt64, ecran: String, index: [UInt64: [Fenetre]]) -> [Fenetre] {
        let lues = index[bureau] ?? []
        guard let contenu = barres[ecran]?.contenus.first(where: { $0.bureau == bureau && !$0.etagere }) else {
            return lues
        }
        // Fermées pendant ce survol, elles gardent leur place, estompées.
        let presentes = Set(lues.map(\.id)).union(fermetures.parties)
        let rangees = contenu.toutesLesFenetres.filter { contenu.placees[$0.id] == nil && presentes.contains($0.id) }
        let vues = Set(rangees.map(\.id))
        return rangees + lues.filter { !vues.contains($0.id) }
    }

    /// « Bureau 3 », ou « Écran 2 · Bureau 1 » pour un autre écran.
    nonisolated static func libelleAilleurs(bureau: Int, ecran: Int?) -> String {
        let surBureau = String(localized: "Bureau \(bureau)", comment: "Menu section: desktop number")
        guard let ecran else { return surBureau }
        return String(
            localized: "Écran \(ecran) · \(surBureau)",
            comment: "Preview label: display number, then desktop"
        )
    }

    /// Une fenêtre d'un autre bureau ou d'un autre écran : son bureau d'abord, puis elle devant.
    func rejoindreEtAfficher(_ fenetre: Fenetre, bureau: UInt64, enTete: Bool = false) {
        guard !refuserPendantOperation(),
              let ecran = dependances.espaces.lire().first(where: { $0.numerotes.contains { $0.id == bureau } })
        else {
            apercus?.arreterRelais()
            return
        }
        annulerFermeture(app: fenetre.bundle)
        noterClicAvantFermetures()
        finirVisiteAutreEcran(resteSur: ecran.identifiant)
        retenir(bureau, ecran: ecran.identifiant)
        dependances.bascule.aller(vers: bureau, ecran: ecran.identifiant)
        // Fenêtre d'un groupe : tout le groupe, une fois son bureau arrivé. Pas de `cliquer` sur la barre de
        // son écran : le survol en cours sur celle-ci doit pouvoir ramener son propre écran à la sortie.
        if let groupe = etatGroupes.groupe(de: fenetre.id), barres[ecran.identifiant] != nil {
            premierPlanGroupe(
                groupe.id,
                identifiant: ecran.identifiant,
                fenetre: fenetre.id,
                enTete: enTete ? fenetre.id : nil,
                garderSelection: false,
                validerBureau: false
            )
            return
        }
        let actions = dependances.actions
        let jeton = actions.jetonPremierPlan
        apres(.milliseconds(350)) { actions.mettreAuPremierPlan(fenetre, jeton: jeton) }
    }
}

/// Autres écrans de part et d'autre d'un écran, comme ils sont disposés dans les réglages de macOS : les
/// aperçus d'un écran à gauche passent à gauche de ceux de l'écran de la barre, ceux d'un écran à droite à
/// sa droite, les plus loin aux bouts. Un écran empilé (décalé de moins d'un quart de largeur) n'a pas de
/// côté : celui du dessus passe à gauche, celui du dessous à droite, l'ordre de lecture. Logique pure.
struct CotesEcrans: Equatable {
    var gauche: [String]
    var droite: [String]

    init(gauche: [String], droite: [String]) {
        self.gauche = gauche
        self.droite = droite
    }

    init(ici: Ecran, autres: [Ecran]) {
        let aGauche: (Ecran) -> Bool = { autre in
            let ecart = autre.cadre.midX - ici.cadre.midX
            guard abs(ecart) < min(autre.cadre.width, ici.cadre.width) / 4 else { return ecart < 0 }
            return autre.cadre.midY > ici.cadre.midY
        }
        // De gauche à droite ; à la même abscisse, du haut vers le bas.
        let tries = autres.sorted { ($0.cadre.midX, -$0.cadre.midY) < ($1.cadre.midX, -$1.cadre.midY) }
        gauche = tries.filter(aGauche).map(\.identifiant)
        droite = tries.filter { !aGauche($0) }.map(\.identifiant)
    }
}
