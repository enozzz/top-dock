import AppKit

// MARK: - Fenêtres ouvertes depuis la barre

/// Une fenêtre ouverte depuis la barre (app de l'étagère, icône placée, « Nouvelle fenêtre ») entre dans sa pastille
/// et dans les aperçus dès qu'elle paraît, sans attendre la fin du survol : c'est la suite d'une action dans la barre,
/// pas un changement venu d'ailleurs. Rien d'autre ne bouge : l'élément sous la souris reste où il est, et l'icône de
/// l'étagère reste dans l'étagère jusqu'à la sortie (un second clic au même endroit n'ouvrirait pas une autre app).
extension BarresController {
    /// Une fenêtre de l'app `bundle` vient d'être demandée : elle est cherchée plus souvent que l'index ne lit, le
    /// temps d'arriver.
    func attendreOuverture(de bundle: String) {
        guard actif else { return }
        // Une app qui allait être quittée sert encore.
        annulerFermeture(app: bundle)
        ouvertures.attendues.attendre(bundle, fenetres: toutesLesFenetresLues, maintenant: horloge())
        noter(.survol, "ouverture de \(bundle) demandée depuis la barre")
        let attendre = dependances.attendre
        ouvertures.lectures?.cancel()
        ouvertures.lectures = Task { [weak self] in
            for duree in OuverturesAttendues.lectures {
                try? await attendre(duree)
                guard let self, !Task.isCancelled, actif else { return }
                dependances.index.rafraichir()
            }
        }
    }

    /// Fenêtres de l'index, réduites comprises.
    private var toutesLesFenetresLues: [Fenetre] {
        let index = dependances.index
        return index.fenetresParBureau.values.flatMap(\.self) + index.fenetresReduites.values.flatMap(\.self)
    }

    /// Disposition figée (survol, souris sur la barre ou les aperçus) : les fenêtres demandées depuis la barre qui
    /// viennent d'arriver entrent quand même dans leur pastille, sur chaque écran qui la montre.
    /// Menu ouvert, rien ne change dessous : elles entrent à sa fermeture (`montrerOuverturesApresMenu`).
    func montrerOuvertures(espaces: [BureauxEcran]) {
        let maintenant = horloge()
        let apps = ouvertures.attendues.apps(maintenant: maintenant)
        guard !apps.isEmpty, !menuOuvert else { return }
        verifierAttentePlacee()
        let arrivees = ouvertures.attendues.arrivees(toutesLesFenetresLues, maintenant: maintenant)
        for identifiant in barres.keys.sorted() {
            // Une barre qu'un geste tient ne change pas sous la souris : la fin du geste la redispose.
            guard reglages(de: identifiant).logosAffiches, !gesteEnCours, etatZones.tirage?.ecran != identifiant,
                  var barre = barres[identifiant], barre.visible, let disposition = barre.disposition,
                  disposition.pastilles.count == barre.contenus.count
            else {
                continue
            }
            let recues = recevoir(arrivees, dans: barre.contenus, identifiant: identifiant, espaces: espaces)
            let contenus = appsLancees(apps, dans: recues.contenus)
            guard contenus != barre.contenus else { continue }
            barre.contenus = contenus
            barres[identifiant] = barre
            poserOuvertures(recues.rangs, disposition: disposition, identifiant: identifiant)
            actualiserGeometrieGeste(ecran: identifiant)
            if !recues.rangs.isEmpty {
                noter(.survol, "fenêtre ouverte depuis la barre : pastille(s) \(recues.rangs) de \(identifiant) à jour")
                accueillirDansLesApercus(identifiant)
            }
        }
    }

    /// Menu refermé, la souris encore sur une barre ou les aperçus : les fenêtres arrivées pendant qu'il était ouvert.
    func montrerOuverturesApresMenu() {
        guard actif, survol != nil || sourisSurBarreOuApercus(),
              !ouvertures.attendues.apps(maintenant: horloge()).isEmpty
        else {
            return
        }
        let espaces = dependances.espaces.lire()
        montrerOuvertures(espaces: espaces)
        colorer(espaces: espaces)
    }

    /// Une des fenêtres `arrivees` est sur un bureau que montrent ces pastilles (« Icônes seules », sans numéro : tous
    /// ceux de l'écran, ou de tous les écrans). Sinon, rien à recalculer.
    private func montrables(_ arrivees: Set<CGWindowID>, dans contenus: [ContenuPastille]) -> Bool {
        let index = dependances.index
        let bureaux = Set([index.fenetresParBureau, index.fenetresReduites].joined().compactMap { bureau, fenetres in
            fenetres.contains { arrivees.contains($0.id) } ? bureau : nil
        })
        return contenus.contains { !$0.etagere && ($0.numero == 0 || bureaux.contains($0.bureau)) }
    }

    /// Les pastilles `contenus` de cette barre avec les fenêtres `arrivees`, et le rang de celles qui en reçoivent.
    private func recevoir(
        _ arrivees: Set<CGWindowID>,
        dans contenus: [ContenuPastille],
        identifiant: String,
        espaces: [BureauxEcran]
    ) -> (contenus: [ContenuPastille], rangs: [Int]) {
        let montrees = Set(contenus.flatMap { $0.toutesLesFenetres.map(\.id) })
        guard !arrivees.isSubset(of: montrees), montrables(arrivees, dans: contenus),
              let bureaux = espaces.pour(identifiant)
        else {
            return (contenus, [])
        }
        let affiche = bureauCourant(identifiant, espaces: espaces) ?? bureaux.actif
        let neuves = self.contenus(
            bureaux,
            affiche: affiche,
            tousLesBureaux: contenus.count(where: { !$0.horsRangee }) > 1,
            ecran: identifiant
        ) + contenusAutresEcrans(ecran: identifiant, survol: true, espaces: espaces)
        var recus = contenus
        var rangs: [Int] = []
        for (rang, contenu) in contenus.enumerated() where !contenu.etagere {
            guard let neuve = neuves.first(where: { Self.memePastille($0, contenu) }),
                  let complete = contenu.recevant(arrivees, de: neuve, groupeDe: etatGroupes.groupeDe)
            else {
                continue
            }
            recus[rang] = complete
            rangs.append(rang)
        }
        guard !rangs.isEmpty else { return (contenus, []) }
        // Reposés de zéro : celui de « la plus récente » passe à la fenêtre qui arrive, l'ancienne le perd.
        for rang in recus.indices {
            recus[rang].badges = [:]
        }
        return (avecBadges(recus, affiche: affiche), rangs)
    }

    /// Les apps demandées dans l'étagère, avec leur processus : une app éteinte y prend le point d'une app ouverte.
    private func appsLancees(_ apps: Set<String>, dans contenus: [ContenuPastille]) -> [ContenuPastille] {
        guard let source = dependances.appsOuvertes, let rang = contenus.firstIndex(where: \.etagere) else {
            return contenus
        }
        var lancees = contenus
        lancees[rang].fenetres = contenus[rang].fenetres.map { app in
            guard apps.contains(app.bundle), let pid = source.pid(de: app.bundle), pid != app.pid else { return app }
            return Fenetre(id: app.id, pid: pid, bundle: app.bundle)
        }
        return lancees
    }

    /// Les logos des pastilles `rangs` se resserrent pour les nouveaux ; sous la souris, avec « Élargir la barre pour
    /// tout montrer », elles s'élargissent dans la place vide de l'écran.
    private func poserOuvertures(_ rangs: [Int], disposition: DispositionBarre, identifiant: String) {
        guard var barre = barres[identifiant] else { return }
        // Après un clic, la souris est encore sur la barre sans survol en cours : ce qu'elle vise ne bouge pas non
        // plus.
        ouvertures.enPose = true
        defer { ouvertures.enPose = false }
        let parametres = parametresMiseEnPage(de: identifiant)
        let logos = barre.contenus.map(\.fenetres.count)
        var nouvelle = disposition
        for rang in rangs {
            nouvelle.pastilles[rang].logos = parametres.disposerLogos(logos[rang], dans: nouvelle.pastilles[rang])
        }
        if defilementPermis(identifiant), survol != nil || Self.contient(barre.cadre, dependances.ecrans.souris) {
            let zone = barre.ecran.zoneBarre(a: disposition.x)
            for rang in rangs {
                nouvelle = parametres
                    .deployer(nouvelle, rang: rang, logos: logos, zone: zone, prendre: false) ?? nouvelle
            }
        }
        guard nouvelle.largeur == disposition.largeur else {
            appliquerExtension(nouvelle, identifiant: identifiant)
            return
        }
        barre.disposition = nouvelle
        // Par `animer` : ce qui est sous la souris ne bouge pas (`Ancrage`).
        barre.finAnimation?.cancel()
        animer(&barre, vers: barre.cadre, ignorer: false)
        barres[identifiant] = barre
    }

    /// Aperçus ouverts depuis cette barre : la fenêtre arrivée y prend sa place, celui sous la souris ne bouge pas.
    /// `identifiant` : seulement si c'est cette barre ; `nil`, celle d'où ils sont ouverts.
    func accueillirDansLesApercus(_ identifiant: String? = nil) {
        guard let apercus, let ouverts = apercus.ouverts, identifiant ?? ouverts.ecran.identifiant
            == ouverts.ecran.identifiant, let barre = barres[ouverts.ecran.identifiant], let logo = logoElargi(
                ouverts,
                barre: barre
            )
        else {
            return
        }
        apercus.accueillir(logo)
    }
}

/// Fenêtres demandées depuis la barre, et les lectures qui guettent leur arrivée.
struct EtatOuvertures {
    var attendues = OuverturesAttendues()
    var lectures: Task<Void, Never>?
    /// Une fenêtre arrivée entre dans sa pastille à cet instant (`BarresController.ancrer`).
    var enPose = false

    mutating func oublier() {
        lectures?.cancel()
        self = EtatOuvertures()
    }
}
