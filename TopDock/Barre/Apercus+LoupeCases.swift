import AppKit

// MARK: - Loupe des bureaux côte à côte

/// La case du bureau visé grossit (`LoupeCases`, réglage) : celui de la pastille survolée, la souris sur la barre ;
/// sur les aperçus, celui sous la souris (le dernier, entre deux). Le grossissement passe d'une case à l'autre amorti
/// comme le suivi de la rangée (`LoupeCases.amortie`), sur la même horloge d'images (`avancerSuivi` : une seule pose
/// par image), aussitôt avec « Réduire les animations » : une case qui glisse pour entrer entière finit de grossir
/// en même temps ; rien ne tourne au repos. Le panneau ouvert garde la profondeur de l'encoche du plus grand
/// grossissement des deux réglages d'aperçus, borné à l'écran (`loupeOuverte`) : sa fenêtre ne change pas de hauteur
/// d'une case ni d'une pastille à l'autre, et aucune case grossie n'y est coupée.
extension Apercus {
    /// Grossissement de la case visée (réglage), au plus celui de la profondeur du panneau ouvert ; `nil` s'il est
    /// coupé.
    var loupeCases: CGFloat? {
        guard let facteur = visee.loupeBureaux, let loupeOuverte else { return nil }
        return min(facteur, loupeOuverte)
    }

    /// La rangée entière posée avec son bord gauche à `origine`, cases grossies comprises, et découpée par
    /// `bornes` ; le panneau descend de la profondeur de l'encoche, que la vue laisse transparente hors des encoches.
    func decouper(
        _ rangee: DispositionApercus,
        origine: CGFloat,
        bornes: ClosedRange<CGFloat>
    ) -> DispositionApercus {
        let grossie = casesGrossies.appliquer(rangee)
        var decoupee = grossie.rangee.decoupee(
            origine: origine + grossie.decalage,
            bornes: bornes,
            marge: DispositionApercus.Parametres.standard.marge
        )
        let profondeur = loupeOuverte.map { LoupeCases.profondeur(rangee, facteur: $0) } ?? 0
        let vue = panel.vue
        guard profondeur > 0 else {
            vue.hauteurFrise = nil
            vue.encoches = [:]
            return decoupee
        }
        vue.hauteurFrise = decoupee.panneau.height
        vue.encoches = encoches(rangee, decoupee: decoupee)
        decoupee.panneau.origin.y -= profondeur
        decoupee.panneau.size.height += profondeur
        return decoupee
    }

    /// Verre de l'encoche de chaque case grossie (repère de la vue) : la case et sa marge, la même sous elle que
    /// sous les autres. Une case coupée par le bord de l'écran : son encoche s'arrête au bord du panneau.
    private func encoches(_ rangee: DispositionApercus, decoupee: DispositionApercus) -> [UInt64: CGRect] {
        let marge = DispositionApercus.Parametres.standard.marge
        let hauteur = rangee.panneau.height
        let largeur = decoupee.panneau.width
        var encoches: [UInt64: CGRect] = [:]
        for bureau in casesGrossies.facteurs.keys {
            guard let avant = rangee.groupesInclus.first(where: { $0.bureau == bureau })?.cadre,
                  let apres = decoupee.groupesInclus.first(where: { $0.bureau == bureau })?.cadre
            else {
                continue
            }
            let gauche = max(0, apres.minX - marge)
            let droite = min(largeur, apres.maxX + marge)
            guard droite > gauche else { continue }
            let bas = apres.maxY + hauteur - avant.maxY
            encoches[bureau] = CGRect(x: gauche, y: apres.minY, width: droite - gauche, height: bas - apres.minY)
        }
        return encoches
    }

    /// Bureau dont la case doit grossir : sur les aperçus, celui que la souris désigne ; sinon celui de la pastille
    /// survolée. `nil` sans case à grossir.
    private var caseVoulue: UInt64? {
        guard loupeCases != nil, let rangee, let ouverts else { return nil }
        let vise = panel.vue.sourisDedans ? bureauDesigne ?? caseVisee ?? ouverts.contenu.bureau : ouverts.contenu
            .bureau
        return rangee.groupesInclus.contains { $0.bureau == vise } ? vise : nil
    }

    /// À l'ouverture : la profondeur de l'encoche, et la case du bureau visé déjà grossie (panneau refait sous la
    /// souris : celle d'avant).
    func preparerCases(_ logo: LogoSurvole, rangee: DispositionApercus?) {
        let reglee = [loupeBureauxMax, visee.loupeBureaux].compactMap(\.self).max()
        loupeOuverte = rangee.flatMap { rangee in
            reglee.flatMap {
                LoupeCases.borne(
                    $0,
                    rangee: rangee,
                    haut: logo.haut,
                    visible: dependances.cadreVisible(logo.ecran),
                    bord: DispositionApercus.Parametres.standard.bordEcran
                )
            }
        }
        guard let loupeCases, let rangee else {
            casesGrossies = .aucune
            caseVisee = nil
            return
        }
        let gardee = panel.vue.sourisDedans ? caseVisee : nil
        let vise = [gardee, logo.contenu.bureau].compactMap(\.self)
            .first { bureau in rangee.groupesInclus.contains { $0.bureau == bureau } }
        caseVisee = vise
        casesGrossies = LoupeCases.aucune.avancee(vers: vise, facteur: loupeCases, fraction: 1)
    }

    /// La pastille survolée, ou le bureau désigné sur les aperçus, a pu changer : le grossissement y passe.
    func viserCase() {
        guard rangee != nil, ouverts != nil else { return }
        let vise = caseVoulue
        let facteur = loupeCases ?? 1
        guard vise != caseVisee || !casesGrossies.arrivee(vise: vise, facteur: facteur) else { return }
        if vise != caseVisee {
            journal?("aperçus : case grossie " + (vise.map { "du bureau \($0)" } ?? "aucune"))
        }
        caseVisee = vise
        guard !dependances.ressorts.animationsReduites, panel.isVisible else {
            casesGrossies = casesGrossies.avancee(vers: vise, facteur: facteur, fraction: 1)
            // L'interception des appuis suit l'encoche, comme à l'arrivée d'un grossissement amorti.
            if reposerCases() {
                changement?()
            }
            return
        }
        demarrerHorloge()
    }

    /// Les cases ont le grossissement voulu : plus rien à amortir.
    var casesArrivees: Bool {
        casesGrossies.arrivee(vise: caseVisee, facteur: loupeCases ?? 1)
    }

    /// Une image du grossissement (horloge de la rangée) ; vrai si les cases ont changé.
    func avancerCases(_ duree: CFTimeInterval) -> Bool {
        guard !casesArrivees else { return false }
        casesGrossies = casesGrossies.amortie(vers: caseVisee, facteur: loupeCases ?? 1, duree: duree)
        return true
    }

    /// Cases reposées : la fenêtre grossie suit sa case (sa place dans l'encoche), et les icônes posées leurs
    /// fenêtres, sans animation (une image à la fois).
    func suivreCases() {
        panel.vue.appliquerVisee(anime: false)
        recalerIcones(duree: 0)
    }

    /// La rangée reposée avec ses cases grossies. Faux sans rangée.
    private func reposerCases() -> Bool {
        guard poserRangee(origineRangee) else { return false }
        suivreCases()
        return true
    }

    /// Panneau fermé ou sans rangée : plus rien de grossi, plus d'horloge.
    func oublierCases() {
        arreterHorloge()
        casesGrossies = .aucune
        caseVisee = nil
        loupeOuverte = nil
    }

    /// Sous la frise, hors des encoches, la fenêtre du panneau est transparente : macOS donne la souris à ce qui est
    /// dessous, et la vue ne la voit pas partir par là. L'écoute de la souris (à chaque mouvement, tant qu'il y a un
    /// passage) et le filet la lui montrent partie (sortie ordinaire : grâce, fenêtre retenue sans clic), qu'elle soit
    /// encore dans la bande ou déjà plus bas : la bande se traverse plus vite qu'un tour du filet.
    func rattraperSortieSousLaFrise() {
        let souris = dependances.ecrans.souris
        guard ouverts != nil, panel.isVisible, panel.vue.sourisDedans, panel.vue.hauteurFrise != nil,
              souris.y < basFrise, !contient(souris)
        else {
            return
        }
        journal?("aperçus : souris sortie sous la frise")
        panel.vue.sortir()
    }

    /// Bas de la frise à l'écran (coordonnées d'AppKit) : sous lui, seules les encoches sont au panneau.
    var basFrise: CGFloat {
        panel.corps.minY + panel.vue.profondeurEncoches
    }

    /// `point` (coordonnées d'AppKit) est sur ce que le panneau montre : sa frise ou une encoche.
    func dansLaForme(_ point: CGPoint) -> Bool {
        panel.isVisible && panel.vue.formeEcran.contains { BarresController.contient($0, point) }
    }

    /// Bas du panneau à l'abscisse `x` (coordonnées d'AppKit) : celui d'une encoche, sinon celui de la frise.
    func basSous(_ x: CGFloat) -> CGFloat {
        let formes = panel.vue.formeEcran.filter { x >= $0.minX && x < $0.maxX }
        return formes.map(\.minY).min() ?? basFrise
    }

    /// Ce que le panneau montre, en coordonnées du haut (l'interception des appuis) : sous la frise, hors des
    /// encoches, la fenêtre transparente laisse l'appui à ce qui est dessous.
    var formeClic: [CGRect] {
        guard let ouverts, panel.isVisible else { return [] }
        let haut = Self.hautPrincipal(ouverts.ecran)
        return panel.vue.formeEcran.map { CGRect(x: $0.minX, y: haut - $0.maxY, width: $0.width, height: $0.height) }
    }
}
