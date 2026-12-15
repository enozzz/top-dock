import AppKit

/// Calques d'une miniature : surbrillance, image (capture ou icône de l'app), titre et indice
/// discret d'une capture ancienne (petite horloge dans le coin).
@MainActor
final class CalquesMiniature {
    let cadre: CALayer
    let surbrillance: CALayer
    let image: CALayer
    let titre = CATextLayer()
    let indice: CALayer
    /// Anneau de la couleur d'accent : fenêtre retenue par le mode sans clic.
    let anneau: CALayer
    /// Icône de l'app, au centre, tant qu'il n'y a pas de capture.
    let icone: CALayer
    /// Voile sombre sur l'image : la fenêtre n'est pas visée (`EffetsVisee`).
    let voile: CALayer
    private(set) var capture: CaptureFenetre?
    /// Cadres posés (ceux de la disposition), avant le grossissement.
    private struct Pose {
        let cellule: CGRect
        let image: CGRect
        let superposee: Bool
    }

    private var pose: Pose?
    /// Cadre que la loupe d'un bureau en miniature donne à la fenêtre (`LoupeFenetres` : grossie si elle est
    /// visée, reculée sinon), et l'image posée pour laquelle il a été calculé.
    private var loupe: CadreLoupe?

    /// Cadre donné par la loupe, l'image posée pour laquelle il a été calculé, et s'il est grossi.
    private struct CadreLoupe: Equatable {
        var pour: CGRect
        var cadre: CGRect
        var grossie: Bool
    }

    /// Fond du panneau sombre (couleurs du liseré).
    private var sombre = true

    /// Nouvelle densité de l'écran.
    func changerEchelle(_ echelle: CGFloat) {
        for calque in [icone, image, titre, indice] {
            calque.contentsScale = echelle
        }
    }

    init(ressorts: Ressorts, echelle: CGFloat, sombre: Bool) {
        cadre = .barre(ressorts)
        surbrillance = .barre(ressorts)
        image = .barre(ressorts)
        indice = .indiceAncienne(ressorts, echelle: echelle)
        icone = .barre(ressorts)
        voile = .barre(ressorts)
        anneau = .barre(ressorts)
        anneau.borderWidth = 3
        anneau.borderColor = NSColor.controlAccentColor.cgColor
        anneau.opacity = 0
        anneau.zPosition = 2
        icone.preparerCommeLogo()
        icone.contentsScale = echelle
        surbrillance.backgroundColor = sombre ? CGColor(gray: 1, alpha: 0.16) : CGColor(gray: 0, alpha: 0.1)
        surbrillance.cornerRadius = 8
        surbrillance.opacity = 0
        image.contentsGravity = .resizeAspect
        image.cornerRadius = 6
        image.masksToBounds = true
        image.contentsScale = echelle
        image.backgroundColor = CGColor(gray: 0.5, alpha: 0.12)
        titre.delegate = ressorts
        titre.contentsScale = echelle
        titre.fontSize = 11
        titre.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        titre.alignmentMode = .center
        titre.truncationMode = .end
        titre.foregroundColor = sombre ? CGColor(gray: 1, alpha: 0.9) : CGColor(gray: 0, alpha: 0.85)
        voile.backgroundColor = .black
        voile.opacity = 0
        for calque in [surbrillance, image, icone, voile, titre, indice, anneau] {
            cadre.addSublayer(calque)
        }
    }

    /// `superposee` : fenêtre d'un groupe posée dans le cadre commun (sans titre, que la légende donne ;
    /// la surbrillance est un liseré autour de l'image, qui reste à sa place dans la superposition).
    func placer(cellule: CGRect, image cadreImage: CGRect, superposee: Bool = false, sombre: Bool = true) {
        self.sombre = sombre
        changerCalques(anime: false) { poser(cellule: cellule, image: cadreImage, superposee: superposee) }
    }

    /// Cadres des calques, sans transaction : `placer`, ou une fenêtre écartée en glissant (la transaction
    /// de l'appelant anime). Le cadre donné par la loupe suit l'image (la rangée glisse) jusqu'à ce qu'elle
    /// soit recalculée.
    func poser(cellule: CGRect, image cadreImage: CGRect, superposee: Bool) {
        pose = Pose(cellule: cellule, image: cadreImage, superposee: superposee)
        if let ancienne = loupe, superposee {
            let cadre = Self.suivre(ancienne.cadre, de: ancienne.pour, vers: cadreImage)
            loupe = CadreLoupe(pour: cadreImage, cadre: cadre, grossie: ancienne.grossie)
            appliquer(cellule: cadre, image: cadre, superposee: true)
        } else {
            loupe = nil
            appliquer(cellule: cellule, image: cadreImage, superposee: superposee)
        }
    }

    /// Cadre affiché de la fenêtre grossie (repère du panneau), `nil` sans grossissement.
    var cadreGrossi: CGRect? {
        loupe?.grossie == true ? loupe?.cadre : nil
    }

    /// Cadre que donne la loupe (grossi ou reculé), `nil` sans loupe.
    var cadreLoupe: CGRect? {
        loupe?.cadre
    }

    /// Cadre affiché de l'image : celui que donne la loupe, sinon celui posé.
    var cadreAffiche: CGRect? {
        loupe?.cadre ?? pose?.image
    }

    /// Cadre que la loupe donne à la fenêtre (`nil` : sa place posée), dans la transaction de l'appelant. Seule
    /// une fenêtre superposée (posée dans son bureau) en a un.
    func deformer(_ cadre: CGRect?, grossie: Bool) {
        guard let pose, pose.superposee, let cadre, cadre != pose.image else {
            guard loupe != nil, let pose else { return }
            loupe = nil
            appliquer(cellule: pose.cellule, image: pose.image, superposee: pose.superposee)
            return
        }
        let voulue = CadreLoupe(pour: pose.image, cadre: cadre, grossie: grossie)
        guard loupe != voulue else { return }
        loupe = voulue
        appliquer(cellule: cadre, image: cadre, superposee: true)
    }

    /// `cadre`, calculé pour l'image `pour`, rapporté à l'image `vers` : il la suit comme une partie d'elle.
    private static func suivre(_ cadre: CGRect, de pour: CGRect, vers: CGRect) -> CGRect {
        guard pour != vers, pour.width > 0, pour.height > 0 else { return cadre }
        let echelle = CGSize(width: vers.width / pour.width, height: vers.height / pour.height)
        return CGRect(
            x: vers.minX + (cadre.minX - pour.minX) * echelle.width,
            y: vers.minY + (cadre.minY - pour.minY) * echelle.height,
            width: cadre.width * echelle.width,
            height: cadre.height * echelle.height
        )
    }

    private func appliquer(cellule: CGRect, image cadreImage: CGRect, superposee: Bool) {
        cadre.frame = cellule
        let local = cadreImage.offsetBy(dx: -cellule.minX, dy: -cellule.minY)
        image.frame = local
        voile.frame = local
        titre.frame = CGRect(x: 0, y: cellule.height - 16, width: cellule.width, height: 16)
        titre.isHidden = superposee
        let coteIndice = superposee ? min(18, local.width / 3, local.height / 3) : 18
        indice.frame = CGRect(
            x: local.maxX - coteIndice - 4,
            y: local.minY + 4,
            width: coteIndice,
            height: coteIndice
        )
        indice.cornerRadius = coteIndice / 2
        anneau.frame = local.insetBy(dx: -3, dy: -3)
        anneau.cornerRadius = superposee ? 5 : 8
        let cote = min(48, local.width, local.height)
        icone.frame = CGRect(x: local.midX - cote / 2, y: local.midY - cote / 2, width: cote, height: cote)
        voile.cornerRadius = superposee ? 3 : 6
        if superposee {
            image.cornerRadius = 3
            surbrillance.frame = local.insetBy(dx: -1.5, dy: -1.5)
            surbrillance.backgroundColor = nil
            surbrillance.borderWidth = 2
            surbrillance.borderColor = sombre ? CGColor(gray: 1, alpha: 0.9) : CGColor(gray: 0, alpha: 0.75)
            surbrillance.cornerRadius = 4
            surbrillance.zPosition = 1
        } else {
            surbrillance.frame = CGRect(origin: .zero, size: cellule.size).insetBy(dx: -5, dy: -5)
        }
    }

    func remplir(_ element: ElementApercu) {
        changerCalques(anime: false) {
            titre.string = element.titre
            icone.contents = element.icone
        }
        if let capture = element.capture {
            montrer(capture, anime: false)
        }
    }

    func montrer(_ capture: CaptureFenetre, anime: Bool) {
        self.capture = capture
        changerCalques(anime: anime) {
            image.backgroundColor = nil
            image.contents = capture.image
            icone.opacity = 0
            indice.opacity = capture.ancienne ? 1 : 0
        }
    }
}

extension CALayer {
    /// Petite horloge sur fond sombre : l'image est peut-être ancienne (bureau non affiché).
    static func indiceAncienne(_ ressorts: Ressorts, echelle: CGFloat) -> CALayer {
        let indice = CALayer.barre(ressorts)
        indice.contentsGravity = .center
        indice.contentsScale = echelle
        indice.backgroundColor = CGColor(gray: 0, alpha: 0.45)
        indice.cornerRadius = 9
        indice.opacity = 0
        let description = String(localized: "Capture ancienne", comment: "Clock badge: the preview image is outdated")
        indice.contents = NSImage(systemSymbolName: "clock", accessibilityDescription: description)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold).applying(.init(paletteColors: [.white])))
        return indice
    }
}
