import AppKit

// MARK: - Loupe sur toutes les pastilles

extension BarreVue {
    /// Loupe sur toutes les pastilles (ou sur la pastille survolée, quand le survol affiche son bureau) :
    /// la pastille de la loupe devient celle entrée par la bande de la barre, sans fermer la loupe ni
    /// redemander la taille de la fenêtre.
    func deplacerLoupe(vers index: Int?, point: NSPoint) {
        guard loupe.surToutes, let index, index != pastilleLoupe, point.y <= hauteurBarre else { return }
        pastilleLoupe = index
    }

    /// La rangée a changé (pastilles révélées à gauche au début d'un survol, retour au repos) : la loupe et le
    /// survol restent sur les mêmes pastilles, à leur nouveau rang. Une pastille partie n'en a plus.
    func suivreRangs(depuis ancien: [UInt64]) {
        let nouveauRang = { [ordre] (rang: Int?) -> Int? in
            rang.flatMap { ancien[safe: $0] }.flatMap(ordre.firstIndex(of:))
        }
        pastilleLoupe = nouveauRang(pastilleLoupe)
        pastilleTenue = nouveauRang(pastilleTenue)
        pastilleBulle = nouveauRang(pastilleBulle)
        survolee = nouveauRang(survolee)
        boutonAjout.garder(nouveauRang(boutonAjout.gardee), signaler: false)
    }

    /// Pastille à l'abscisse `x`. Pendant un glissement, les pastilles qui entrent sont déjà à leur place dans la
    /// rangée et
    /// les zones affichées se chevauchent : celle déjà survolée (`retenue`) reste tant que la souris est dans la
    /// sienne.
    static func pastille(sous x: CGFloat, zones: [ClosedRange<CGFloat>], retenue: Int?) -> Int? {
        if let retenue, zones.indices.contains(retenue), zones[retenue].contains(x) {
            return retenue
        }
        return zones.firstIndex { $0.contains(x) }
    }

    /// La souris est toujours dans la vue : un changement de bureau fait signaler à macOS une sortie de la
    /// barre (présente sur tous les bureaux) sans que la souris l'ait quittée ; la loupe ne se ferme pas.
    var sourisToujoursDessus: Bool {
        guard let fenetre = window else { return false }
        return bounds.contains(convert(fenetre.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil))
    }

    /// Loupe telle qu'elle s'affiche : réduite pendant sa montée (`LissageLoupe`).
    var loupeAffichee: Loupe {
        guard loupeLissee, !ressorts.animationsReduites else { return loupe }
        var affichee = loupe
        affichee.agrandissementMax = lissageLoupe.agrandissement(loupe.agrandissementMax)
        return affichee
    }

    /// Point de la souris tel que la loupe le suit.
    func pointAffiche(_ point: NSPoint) -> NSPoint {
        guard loupeLissee, !ressorts.animationsReduites, let pointeur = lissageLoupe.pointeur else { return point }
        return NSPoint(x: pointeur, y: point.y)
    }

    /// Une image de plus vers la souris immobile (`LissageLoupe`). La rangée bouge encore sous elle : le survol
    /// passe à la pastille qu'elle y voit, s'il le faut.
    func continuerLoupe() {
        guard let point = pointLoupe else {
            arreterHorlogeMouvements()
            return
        }
        viserPlusGarde(point)
        if let index = pastilleSurvolable(a: point) ?? pastilleGardeeSurLePlus(point) {
            // Comme `suivre` : le survol, la pastille gardée et la teinte du « + », au point de la loupe.
            let visee = suivreLoupeVisee(point, pastille: index)
            let dessus = surLePlus(pointLoupe ?? point)
            let signale = noterSurvol(visee, surPlus: dessus)
            let pointVu = pointLoupe ?? point
            let surPlus = signale ? surLePlus(pointVu) : dessus
            noterGardee(visee, point: pointVu, dessus: surPlus)
            boutonAjout.survoler(surPlus)
        } else if surLePlus(point) {
            // Sur le « + » sans pastille gardée : la rangée finit de s'étirer, rien ne descend.
            suivreLoupe(point, pastille: nil)
            boutonAjout.survoler(true)
        } else {
            arreterHorlogeMouvements()
        }
    }
}
