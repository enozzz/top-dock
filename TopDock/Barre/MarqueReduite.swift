import AppKit

/// Marques dessinées dans l'image d'un logo : nombre de fenêtres d'une icône réunie, fenêtre réduite.
struct MarquesLogos {
    struct Marque: Equatable {
        var nombre = 1
        var reduite = false
        var contraste = false
        var badge: String?
        /// Fenêtres secondaires rattachées (`MarqueSecondaires`).
        var secondaires = 0

        func composer(_ icone: NSImage?) -> NSImage? {
            let pile = BadgeNombre.compose(icone, nombre: nombre, contraste: contraste)
            let estompee = reduite ? MarqueReduite.compose(pile, contraste: contraste) : pile
            let marquee = secondaires > 0
                ? MarqueSecondaires.compose(estompee, nombre: secondaires, contraste: contraste) : estompee
            // Un badge large (« 99+ ») s'arrête avant la marque des secondaires, en haut à gauche.
            let largeur = secondaires > 0 ? 64 - MarqueSecondaires.largeur(secondaires) - 2 : nil
            return badge.map { BadgeApp.compose(marquee, texte: $0, contraste: contraste, largeurMax: largeur) }
                ?? marquee
        }
    }

    var nombres: [CGWindowID: Int] = [:]
    var reduites: Set<CGWindowID> = []
    var badges: [CGWindowID: String] = [:]
    var secondaires: [CGWindowID: Int] = [:]

    init(
        nombres: [CGWindowID: Int] = [:],
        reduites: Set<CGWindowID> = [],
        badges: [CGWindowID: String] = [:],
        secondaires: [CGWindowID: Int] = [:]
    ) {
        self.nombres = nombres
        self.reduites = reduites
        self.badges = badges
        self.secondaires = secondaires
    }

    init(_ contenu: ContenuPastille) {
        var secondaires: [CGWindowID: Int] = [:]
        if !contenu.secondaires.isEmpty {
            for fenetre in contenu.fenetres {
                let nombre = contenu.secondairesDuLogo(fenetre).count
                if nombre > 0 {
                    secondaires[fenetre.id] = nombre
                }
            }
        }
        self.init(
            nombres: contenu.reunies.mapValues(\.count),
            reduites: contenu.reduites,
            badges: contenu.badges,
            secondaires: secondaires
        )
    }

    /// Marque d'un logo, `nil` s'il n'en a aucune (l'icône seule).
    func marque(_ id: CGWindowID, contraste: Bool) -> Marque? {
        let marque = Marque(
            nombre: nombres[id] ?? 1,
            reduite: reduites.contains(id),
            contraste: contraste,
            badge: badges[id],
            secondaires: secondaires[id] ?? 0
        )
        return marque.nombre > 1 || marque.reduite || marque.badge != nil || marque.secondaires > 0 ? marque : nil
    }
}

/// Fenêtre réduite dans le Dock : son logo reste dans la pastille de son bureau, estompé de moitié, avec
/// un petit trait de réduction dans une pastille neutre en bas à gauche (gris foncé, trait blanc), comme
/// le bouton jaune des fenêtres sans sa couleur ; liseré blanc avec « Augmenter le contraste ».
enum MarqueReduite {
    static let opacite: Float = 0.55
    /// Côté de la pastille, en part du côté du logo.
    static let part: CGFloat = 0.42

    static func compose(_ icone: NSImage?, contraste: Bool) -> NSImage? {
        guard let icone else { return nil }
        return NSImage(size: NSSize(width: 64, height: 64), flipped: false) { cadre in
            icone.draw(in: cadre)
            let cote = (cadre.width * part).rounded()
            let rond = NSRect(x: cadre.minX, y: cadre.minY, width: cote, height: cote)
            let forme = NSBezierPath(ovalIn: rond)
            NSColor(white: 0.22, alpha: 0.95).setFill()
            forme.fill()
            if contraste {
                NSColor.white.setStroke()
                forme.lineWidth = max(1.5, cote * 0.08)
                forme.stroke()
            }
            let trait = NSBezierPath()
            trait.move(to: NSPoint(x: rond.minX + cote * 0.28, y: rond.midY))
            trait.line(to: NSPoint(x: rond.maxX - cote * 0.28, y: rond.midY))
            trait.lineWidth = max(2, cote * 0.12)
            trait.lineCapStyle = .round
            NSColor.white.setStroke()
            trait.stroke()
            return true
        }
    }
}

/// Badge rouge d'une app, comme dans le Dock : son texte (un nombre, « 99+ », un point…) en blanc sur
/// rouge, en haut à droite du logo ; liseré blanc avec « Augmenter le contraste ».
enum BadgeApp {
    /// Hauteur du badge, en part du côté du logo.
    static let part: CGFloat = 0.5

    /// `largeurMax` : place laissée au badge (une autre marque en haut à gauche), sur un logo de 64.
    static func compose(_ icone: NSImage?, texte: String, contraste: Bool, largeurMax: CGFloat? = nil) -> NSImage? {
        guard let icone else { return nil }
        return NSImage(size: NSSize(width: 64, height: 64), flipped: false) { cadre in
            icone.draw(in: cadre)
            let hauteur = (cadre.height * part).rounded()
            let police = NSFont.systemFont(ofSize: hauteur * 0.66, weight: .semibold)
            let attributs: [NSAttributedString.Key: Any] = [.font: police, .foregroundColor: NSColor.white]
            let mesure = (texte as NSString).size(withAttributes: attributs)
            let largeur = min(largeurMax ?? cadre.width, cadre.width, max(hauteur, mesure.width + hauteur * 0.45))
            let badge = NSRect(x: cadre.maxX - largeur, y: cadre.maxY - hauteur, width: largeur, height: hauteur)
            let forme = NSBezierPath(roundedRect: badge, xRadius: hauteur / 2, yRadius: hauteur / 2)
            NSColor.systemRed.setFill()
            forme.fill()
            if contraste {
                NSColor.white.setStroke()
                forme.lineWidth = max(1.5, hauteur * 0.08)
                forme.stroke()
            }
            let point = NSPoint(x: badge.midX - mesure.width / 2, y: badge.midY - mesure.height / 2)
            (texte as NSString).draw(at: point, withAttributes: attributs)
            return true
        }
    }
}

/// Fenêtres secondaires rattachées au logo (dialogue, palette, Coup d'œil) : « +1 », « +2 »… en haut à
/// gauche, dans une pastille claire au liseré foncé (texte foncé) : rien de commun avec le nombre gris foncé
/// d'une icône réunie (en bas à droite) ni avec le badge rouge d'une app ; liseré plus épais avec
/// « Augmenter le contraste ».
enum MarqueSecondaires {
    /// Hauteur de la pastille, en part du côté du logo.
    static let part: CGFloat = 0.34

    static func texte(_ nombre: Int) -> String {
        "+" + BadgeNombre.texte(nombre)
    }

    private static func attributs(hauteur: CGFloat) -> [NSAttributedString.Key: Any] {
        [
            .font: NSFont.systemFont(ofSize: hauteur * 0.68, weight: .bold),
            .foregroundColor: NSColor(white: 0.12, alpha: 1),
        ]
    }

    /// Largeur de la pastille sur un logo de 64.
    static func largeur(_ nombre: Int) -> CGFloat {
        let hauteur = (64 * part).rounded()
        let mesure = (texte(nombre) as NSString).size(withAttributes: attributs(hauteur: hauteur))
        return min(64, max(hauteur, mesure.width + hauteur * 0.5))
    }

    static func compose(_ icone: NSImage?, nombre: Int, contraste: Bool) -> NSImage? {
        guard let icone else { return nil }
        return NSImage(size: NSSize(width: 64, height: 64), flipped: false) { cadre in
            icone.draw(in: cadre)
            let hauteur = (cadre.height * part).rounded()
            let attributs = attributs(hauteur: hauteur)
            let texte = texte(nombre) as NSString
            let mesure = texte.size(withAttributes: attributs)
            let pastille = NSRect(x: cadre.minX, y: cadre.maxY - hauteur, width: largeur(nombre), height: hauteur)
            let forme = NSBezierPath(
                roundedRect: pastille.insetBy(dx: 1, dy: 1),
                xRadius: hauteur / 2,
                yRadius: hauteur / 2
            )
            NSColor(white: 0.96, alpha: 0.96).setFill()
            forme.fill()
            NSColor(white: 0.12, alpha: contraste ? 1 : 0.55).setStroke()
            forme.lineWidth = contraste ? max(1.5, hauteur * 0.1) : 1
            forme.stroke()
            texte.draw(
                at: NSPoint(x: pastille.midX - mesure.width / 2, y: pastille.midY - mesure.height / 2),
                withAttributes: attributs
            )
            return true
        }
    }
}
