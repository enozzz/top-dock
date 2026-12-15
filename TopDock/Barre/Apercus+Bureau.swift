import AppKit
import ImageIO

// MARK: - Bureau réduit

/// Aperçu du bureau réduit : l'écran sans la barre de menus, avec son fond, et toutes les fenêtres de la pastille
/// posées à leur place, superposées (le mécanisme des groupes, écart des fenêtres compris).
extension Apercus {
    /// Côté le plus grand de l'image du fond gardée (pixels) : assez pour le cadre commun en Retina.
    nonisolated static let coteFond = 1200

    /// Les pastilles ont changé : le bureau réduit suit les fenêtres de sa pastille, nouvelles comprises,
    /// et se ferme s'il n'en reste aucune.
    func actualiserBureau(_ ouvert: LogoSurvole, contenus: [ContenuPastille]) {
        guard var groupe = ouvert.groupe else { return }
        guard let contenu = contenus.first(where: { $0.bureau == ouvert.contenu.bureau }) else {
            fermerEtSortir()
            return
        }
        // Une pastille sans icônes ne dit rien de ses fenêtres : l'aperçu reste tel qu'il est.
        guard !(contenu.fenetres.isEmpty && ouvert.contenu.fenetres.isEmpty) else { return }
        // Toutes les fenêtres, celles des icônes réunies comprises, comme à l'ouverture (`ApercuGroupe.bureau`).
        let toutes = contenu.toutesLesFenetres
        guard let premiere = toutes.first else {
            fermerEtSortir()
            return
        }
        guard Set(toutes.map(\.id)) != Set(groupe.fenetres.map(\.fenetre.id)) else { return }
        groupe.fenetres = toutes.map { FenetreDuGroupe(fenetre: $0, bureau: contenu.bureau) }
        if let montree = reel.fenetre, !toutes.contains(where: { $0.id == montree }) {
            cacherReel()
        }
        var logo = ouvert
        logo.groupe = groupe
        logo.contenu = contenu
        if !toutes.contains(logo.fenetre) {
            logo.fenetre = premiere
        }
        ouvrir(logo)
    }

    /// Fond d'écran de ce bureau, réduit et sans la bande de la barre de menus, s'il est déjà connu ; il est relu à
    /// part à chaque ouverture (un fond changé entre-temps suit) et posé dans le cadre commun dès qu'il arrive : le
    /// panneau s'ouvre sans l'attendre, et rien n'est lu sur le fil principal.
    func fondBureau(_ ecran: Ecran, bureau: UInt64) -> CGImage? {
        let cle = "\(ecran.identifiant) \(bureau)"
        let urlConnue = urlsFonds[cle].flatMap(\.self)
        let connu = urlConnue.flatMap { fonds[$0] }
        let resoudre = dependances.urlFond
        // Repli : le fond que donne `NSWorkspace`, seulement juste pour le bureau affiché.
        let affiche = dependances.bureauAffiche(ecran.identifiant, bureau) ? dependances.urlFondEcran(ecran) : nil
        let identifiant = ecran.identifiant
        Task { [weak self] in
            let url = await Task.detached(priority: .userInitiated) { resoudre(identifiant, bureau) }.value ?? affiche
            guard let self else { return }
            urlsFonds[cle] = url
            guard let url else { return }
            let image: CGImage
            if let deja = fonds[url] {
                image = deja
            } else {
                guard !fondsEnLecture.contains(url) else {
                    // Plusieurs bureaux ont souvent le même fond : ils reçoivent la même lecture.
                    fondsAttendus[url, default: []].append(bureau)
                    return
                }
                fondsEnLecture.insert(url)
                let lue = await Task.detached(priority: .userInitiated) { Self.lireFond(url) }.value
                fondsEnLecture.remove(url)
                let attendus = fondsAttendus.removeValue(forKey: url) ?? []
                guard let lue else { return }
                if fonds.count >= 8 {
                    fonds.removeAll()
                    fondsRognes.removeAll()
                }
                fonds[url] = lue.image
                image = lue.image
                // Chacun sur son écran, sans sa barre de menus ; le bureau seul ouvert entre-temps aussi.
                for attendu in attendus {
                    let sonEcran = caseMontree(attendu).flatMap { self.ecran($0.ecran) } ?? ecran
                    panel.vue.blocs.poserFond(fondSansBarre(image, url: url, ecran: sonEcran), bureau: attendu)
                    if let seul = ecranDuBureauSeul(attendu), let sonEcran = self.ecran(seul) {
                        panel.vue.groupe.poserFond(fondSansBarre(image, url: url, ecran: sonEcran))
                    }
                }
            }
            // Bureau montré parmi d'autres : le fond de sa case (rien s'il n'y en a plus ; le même recadrage, s'il
            // y est déjà, n'est pas recopié).
            panel.vue.blocs.poserFond(fondSansBarre(image, url: url, ecran: ecran), bureau: bureau)
            // Toujours ce bureau en miniature : le fond arrive (ou change).
            if ecranDuBureauSeul(bureau) == identifiant, image !== connu {
                panel.vue.groupe.poserFond(fondSansBarre(image, url: url, ecran: ecran))
            }
        }
        guard let connu, let urlConnue else { return nil }
        return fondSansBarre(connu, url: urlConnue, ecran: ecran)
    }

    /// Écran du bureau seul ouvert en miniature, si c'est ce bureau.
    private func ecranDuBureauSeul(_ bureau: UInt64) -> String? {
        guard let ouverts, ouverts.groupe?.bureauEntier == true, ouverts.contenu.bureau == bureau else { return nil }
        return ouverts.contenu.ecranAutre ?? ouverts.ecran.identifiant
    }

    /// Image du fond réduite (un fond dynamique ou très grand ne coûte qu'une vignette).
    nonisolated static func lireFond(_ url: URL) -> ImageFond? {
        let url = FondsBureaux.image(de: url) ?? url
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: coteFond,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map(ImageFond.init)
    }
}

/// Image du fond lue hors du fil principal (une `CGImage` est immuable).
struct ImageFond: @unchecked Sendable {
    let image: CGImage
}

extension ApercuGroupe {
    /// Bureau réduit d'une pastille : un identifiant fixe par bureau, pour reconnaître le même aperçu
    /// d'un logo à l'autre de la pastille.
    static func bureau(_ contenu: ContenuPastille, nom: String) -> ApercuGroupe {
        let octets = withUnsafeBytes(of: contenu.bureau.bigEndian, Array.init)
        let id = UUID(uuid: (
            0xB0, 0xEE, 0, 0, 0, 0, 0, 0,
            octets[0], octets[1], octets[2], octets[3], octets[4], octets[5], octets[6], octets[7]
        ))
        return ApercuGroupe(
            id: id,
            nom: nom,
            fenetres: contenu.toutesLesFenetres.map { FenetreDuGroupe(fenetre: $0, bureau: contenu.bureau) },
            bureauEntier: true
        )
    }
}
