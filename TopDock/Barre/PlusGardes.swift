import AppKit

/// Les « + » des bureaux que la souris a quittés pendant ce survol (bureaux unifiés) :
/// chaque écran dont la barre montre les bureaux garde le sien, après leur dernière pastille, jusqu'à la fin du
/// survol (`DispositionBarre.placesAjoutGardees`). Le « + » de la barre (`BoutonAjout`) est celui des bureaux sous
/// la souris : il passe de l'un à l'autre sans rien déplacer, et la souris arrivée sur l'un de ceux-ci le fait
/// venir à sa place (`vise`), ce qui n'en change que la teinte. Un « + » qui partait refermait sa place, et la
/// barre avançait de sa largeur à chaque aller-retour ; une place laissée vide faisait un trou.
@MainActor
final class PlusGardes {
    private let ressorts: Ressorts
    private let rangee: CALayer
    /// Le « + » de la barre : ceux-ci sont au même niveau que lui dans la rangée.
    private let actif: BoutonAjout
    /// Un « + » par bureau de la pastille suivie, gardé une fois créé (caché hors survol).
    private(set) var boutons: [UInt64: BoutonAjout] = [:]
    /// Vue de la barre, pour les infobulles.
    weak var vue: NSView?
    /// Clic sur le « + » qui suit ce bureau.
    var clic: ((UInt64) -> Void)?
    /// La souris arrive sur le « + » qui suit ce bureau : le « + » de la barre vient à sa place.
    var vise: ((UInt64) -> Void)?
    /// Grisé, d'après l'écran des bureaux qu'il suit (16 bureaux, opération en cours).
    var griser: ((ContenuPastille) -> Bool)?
    private var etat: EtatCouleurs?

    init(ressorts: Ressorts, rangee: CALayer, actif: BoutonAjout) {
        self.ressorts = ressorts
        self.rangee = rangee
        self.actif = actif
    }

    /// Les « + » affichés, du premier au dernier de la rangée.
    var visibles: [BoutonAjout] {
        boutons.values.filter(\.visible).sorted { ($0.place?.x ?? 0) < ($1.place?.x ?? 0) }
    }

    /// Les « + » de `disposition`, aux pastilles `contenus`. `ancien` : le bureau que suivait le « + » de la barre
    /// juste avant et ce qu'il montrait, d'où part celui qui le remplace à sa place. Celui d'un bureau que le « + » de
    /// la barre suit maintenant s'efface d'un coup sous lui. Ceux des bureaux sortis de la barre, déjà effacés, sont
    /// retirés : rien ne s'accumule au fil des bureaux créés et fermés.
    func placer(
        _ disposition: DispositionBarre,
        contenus: [ContenuPastille],
        parametres: ParametresMiseEnPage,
        anime: Bool,
        ancien: (bureau: UInt64, relais: RelaisPlus)?
    ) {
        let presents = Set(contenus.map(\.bureau))
        for (bureau, bouton) in boutons where !bouton.visible && !presents.contains(bureau) {
            bouton.retirer()
            boutons[bureau] = nil
        }
        // Celui qui apparaît sans en remplacer un autre sort de derrière sa pastille, à sa place dans la rangée.
        let affichee = (largeur: disposition.largeur, bordPastille: CGFloat?.none)
        let places = parametres.boutonsGardes(disposition)
        var voulus: Set<UInt64> = []
        for place in places {
            guard let contenu = contenus[safe: place.apres] else { continue }
            voulus.insert(contenu.bureau)
            let bouton = boutons[contenu.bureau] ?? creer(contenu.bureau)
            bouton.grise = griser?(contenu) ?? false
            // Effacés ensemble (`BarreVue.plusEstompes`), même celui qui revient.
            bouton.estompe = actif.estompe
            var seul = disposition
            seul.boutonAjout = place
            seul.placesAjoutGardees = []
            bouton.placer(
                seul,
                suivie: contenu,
                parametres: parametres,
                affichee: affichee,
                anime: anime,
                depuis: contenu.bureau == ancien?.bureau ? ancien?.relais : nil
            )
        }
        let actif = disposition.boutonAjout.flatMap { contenus[safe: $0.apres]?.bureau }
        for (bureau, bouton) in boutons where !voulus.contains(bureau) && bouton.visible {
            var sans = disposition
            sans.boutonAjout = nil
            bouton.placer(
                sans,
                suivie: nil,
                parametres: parametres,
                affichee: affichee,
                anime: anime,
                cede: bureau == actif
            )
        }
    }

    private func creer(_ bureau: UInt64) -> BoutonAjout {
        let bouton = BoutonAjout(ressorts: ressorts, rangee: rangee, sous: actif.decoupe)
        bouton.vue = vue
        bouton.clic = { [weak self] in self?.clic?(bureau) }
        if let etat {
            bouton.colorer(etat)
        }
        boutons[bureau] = bouton
        return bouton
    }

    func colorer(_ etat: EtatCouleurs) {
        self.etat = etat
        boutons.values.forEach { $0.colorer(etat) }
    }

    /// Comme le « + » de la barre (`BoutonAjout.estompe`).
    func estomper(_ estompe: Bool) {
        boutons.values.forEach { $0.estompe = estompe }
    }

    /// Bureau suivi par le « + » sous `point` (coordonnées de la vue).
    func bureau(sous point: NSPoint, hauteur: CGFloat) -> UInt64? {
        boutons.first { $0.value.visible && $0.value.contient(point, hauteur: hauteur) }?.key
    }

    /// Clic à `point` : vrai s'il était pour l'un d'eux (le clic est alors traité).
    func cliquer(a point: NSPoint, hauteur: CGFloat) -> Bool {
        visibles.contains { $0.cliquer(a: point, hauteur: hauteur) }
    }

    /// Zones sensibles des « + » affichés (coordonnées de la vue).
    func zones(hauteur: CGFloat) -> [CGRect] {
        visibles.compactMap { $0.zone(hauteur: hauteur) }
    }

    /// Début de la zone du « + » qui suit la dernière pastille, s'il en est un (`BoutonAjout.finZonesPastilles`).
    func finZonesPastilles(rangeeAffichee largeur: CGFloat) -> CGFloat? {
        visibles.first(where: \.dernier)?.finZonesPastilles(rangeeAffichee: largeur)
    }

    func placerInfobulles(hauteur: CGFloat) {
        boutons.values.forEach { $0.placerInfobulle(hauteur: hauteur) }
    }
}

/// Ce que montre un « + » (cadres du modèle, vague de la loupe), repris par celui qui prend sa place
/// (`BoutonAjout.placer(depuis:)`).
struct RelaisPlus: Equatable {
    var decoupe: CGRect
    var fond: CGRect
    var decalage: CGFloat
    var elargissement: CGFloat
}
