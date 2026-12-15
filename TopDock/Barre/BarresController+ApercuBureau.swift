import AppKit

// MARK: - Bureau en miniature

/// Réglage « Bureau en miniature » : au survol d'une pastille, son bureau en réduction (l'écran avec son
/// fond et toutes ses fenêtres) ; le logo survolé y passe sa fenêtre devant. Remplace alors les aperçus
/// par logo (fenêtres de l'app, groupe).
extension BarresController {
    /// Souris sur la pastille `index` (sur le logo de `id`, ou sur son fond), ou hors des pastilles.
    func survolerPastilleApercu(identifiant: String, index: Int?, fenetre id: CGWindowID?) {
        guard let apercus else { return }
        // Comme pour un logo ; sur le fond d'une pastille, le verrou d'après une action tombe dès que la
        // souris a bougé (0 n'est le numéro d'aucune fenêtre).
        // Délai avant le survol : pas de bureau en miniature avant lui, `differerEntree` le redemande à son terme.
        guard actif, entreeDifferee == nil, reglages(de: identifiant).apercus, !apercusVerrouilles(fenetre: id ?? 0),
              !menuOuvert,
              !glissementFenetreEnCours(), !selectionFigee, !operationExclusive, !geste.decideur.attendRelachement,
              let index, let barre = barres[identifiant], barre.visible, index < barre.contenus.count,
              let apercu = apercuBureau(
                  barre.contenus[index],
                  vide: reglages.reglagesApercus(courant: pastilleCourante(identifiant, index)).bureauxVides
              ),
              reglages(de: identifiant).apercusPermis(courant: pastilleCourante(identifiant, index))
        else {
            apercus.survoler(nil, loupe: false)
            return
        }
        let contenu = barre.contenus[index]
        let survolee = id.flatMap { id in apercu.fenetres.first { $0.fenetre.id == id }?.fenetre }
        // Sur le fond : la fenêtre déjà ouverte de ce bureau, sinon la première (aucune n'est passée devant).
        let ouverte = apercus.ouverts?.groupe?.id == apercu.id ? apercus.ouverts?.fenetre : nil
        guard let fenetre = survolee ?? ouverte ?? apercu.fenetres.first?.fenetre else { return }
        let courant = pastilleCourante(identifiant, index)
        reglerApercus(apercus, courant: courant)
        let zone = barre.panel.vue.zonesPastilles[safe: index]
        var survole = LogoSurvole(
            ecran: barre.ecran,
            contenu: contenu,
            fenetre: fenetre,
            // Centré sous la pastille, d'où que la souris y entre.
            ancre: zone.map { barre.panel.frame.minX + $0.midX } ?? dependances.ecrans.souris.x,
            haut: hautApercus(barre),
            pont: barre.cadre.minY,
            groupe: apercu,
            ecartMax: hauteurLoupe(barre, avecBulle: false),
            marque: survolee != nil
        )
        let memePastille = apercus.ouverts?.contenu.bureau == contenu.bureau
        survole.appVisee = survolee?.bundle ?? (memePastille ? apercus.ouverts?.appVisee : nil)
        mettreCoteACote(&survole, identifiant: identifiant, profil: reglages.reglagesApercus(courant: courant))
        apercus.survoler(survole, loupe: barre.panel.vue.loupeActive, trajet: barre.panel.suiviLogos.trajet)
    }

    /// Clic sur le fond d'un aperçu de bureau : comme un clic sur sa pastille (on reste sur ce bureau, le focus
    /// va à sa fenêtre la plus en avant). Sans pastille dans sa barre : son bureau, puis sa fenêtre la plus
    /// en avant. `identifiant` : l'écran de la barre d'où vient l'aperçu.
    func cliquerBureauApercu(_ place: CaseBureau, identifiant: String) {
        guard !refuserPendantOperation() else { return }
        // Un autre écran que celui du survol : le survol revient d'abord à son bureau de départ.
        if let survol, survol.ecran != place.ecran {
            sortir()
        }
        for ecran in [place.ecran, identifiant] {
            guard let barre = barres[ecran], barre.visible, let index = barre.contenus.firstIndex(where: {
                $0.bureau == place.bureau && !$0.etagere && !($0.horsRangee && $0.ecranAutre == nil)
            }) else { continue }
            cliquer(identifiant: ecran, index: index)
            return
        }
        if let fenetre = dependances.index.fenetresParBureau[place.bureau]?.first {
            rejoindreEtAfficher(fenetre, bureau: place.bureau)
        } else {
            retenir(place.bureau, ecran: place.ecran)
            dependances.bascule.aller(vers: place.bureau, ecran: place.ecran)
        }
    }

    /// Le bureau de la pastille suivi des autres bureaux du réglage, chacun en miniature, côte à côte, dans
    /// l'ordre réel des bureaux et des écrans. Sans autre bureau à montrer, il reste seul.
    func mettreCoteACote(_ survole: inout LogoSurvole, identifiant: String, profil: ReglagesApercus) {
        guard let apercu = survole.groupe else { return }
        let ailleurs = fenetresAilleurs(
            survole.fenetre,
            contenu: survole.contenu,
            ecran: identifiant,
            profil: profil,
            app: survole.appVisee,
            espaces: espacesDuSurvol
        )
        guard !ailleurs.isEmpty else { return }
        let ici = survole.contenu
        survole.groupe = nil
        survole.quoi = .toutes
        survole.ailleurs = ailleurs
        let ecran = ici.ecranAutre ?? identifiant
        survole.ailleursAvant = ailleursAvant(ailleurs, bureau: ici.bureau, ecran: ecran, espaces: espacesDuSurvol)
        survole.fenetresIci = apercu.fenetres.map(\.fenetre)
        var caseIci = ApercuGroupe.caseBureau(
            CaseBureau(bureau: ici.bureau, ecran: ici.ecranAutre ?? identifiant),
            nom: apercu.nom,
            fenetres: apercu.fenetres.map(\.fenetre),
            plans: apercu.plans
        )
        caseIci.groupesFenetres = apercu.groupesFenetres
        caseIci.couleursGroupes = apercu.couleursGroupes
        survole.groupesInclus = [caseIci] + casesBureaux(ailleurs)
        survole.couleursInclus = couleursGroupes(survole.groupesInclus)
    }

    /// Bureau en miniature d'une pastille : toutes ses fenêtres, la plus récente devant, y compris celles
    /// d'une pastille sans icônes (le bureau en miniature s'en passe) ; s'il n'en a aucune, `nil`, ou son
    /// fond seul avec `vide` (`ReglagesApercus.bureauxVides`).
    func apercuBureau(_ contenu: ContenuPastille, vide: Bool) -> ApercuGroupe? {
        let lues = dependances.index.fenetresParBureau[contenu.bureau] ?? []
        guard !contenu.fenetres.isEmpty || !lues.isEmpty || vide else { return nil }
        var apercu = ApercuGroupe.bureau(
            contenu,
            nom: String(localized: "Bureau \(contenu.numero)", comment: "Menu section: desktop number")
        )
        if contenu.fenetres.isEmpty {
            let fenetres = lues.isEmpty ? [.bureauVide(contenu.bureau)] : lues
            apercu.fenetres = fenetres.map { FenetreDuGroupe(fenetre: $0, bureau: contenu.bureau) }
        }
        apercu.plans = lues.map(\.id)
        numeroterGroupes(&apercu, fenetres: contenu.toutesLesFenetres)
        return apercu
    }

    /// Groupes d'un bureau en miniature, numérotés dans l'ordre de `fenetres` (celui des logos), avec leur
    /// couleur : ses fenêtres groupées y partagent un cadre, passent devant ensemble et s'écartent d'un bloc.
    func numeroterGroupes(_ apercu: inout ApercuGroupe, fenetres: [Fenetre]) {
        var numeros: [UUID: Int] = [:]
        for fenetre in fenetres {
            guard let groupe = etatGroupes.groupeDe[fenetre.id] else { continue }
            let numero = numeros[groupe] ?? numeros.count
            numeros[groupe] = numero
            apercu.groupesFenetres[fenetre.id] = numero
        }
        for (groupe, numero) in numeros {
            apercu.couleursGroupes[numero] = etatGroupes.couleurs[groupe] ?? .automatique
        }
    }

    /// Aperçus réglés pour la pastille de `logo` (bureau courant ou non), comme à son survol.
    func reglerApercus(_ apercus: Apercus, pour logo: LogoSurvole) {
        reglerApercus(apercus, courant: pastilleCourante(logo.ecran.identifiant, logo.contenu))
    }

    /// Bureau affiché sur cet écran, ou demandé par le survol en cours (le changement est presque
    /// instantané) : demandé à chaque capture, d'après les bureaux gardés pour le survol (`espacesDuSurvol`).
    func bureauAfficheOuVu(_ ecran: String, _ bureau: UInt64) -> Bool {
        if survol?.ecran == ecran, survol?.vu == bureau {
            return true
        }
        if visiteAutreEcran?.ecran == ecran, visiteAutreEcran?.vu == bureau {
            return true
        }
        return espacesDuSurvol().pour(ecran)?.actif == bureau
    }
}
