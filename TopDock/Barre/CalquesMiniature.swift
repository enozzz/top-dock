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
    private(set) var capture: CaptureFenetre?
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
        for calque in [surbrillance, image, icone, titre, indice, anneau] {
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
    /// de l'appelant anime).
    func poser(cellule: CGRect, image cadreImage: CGRect, superposee: Bool) {
        cadre.frame = cellule
        let local = cadreImage.offsetBy(dx: -cellule.minX, dy: -cellule.minY)
        image.frame = local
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
