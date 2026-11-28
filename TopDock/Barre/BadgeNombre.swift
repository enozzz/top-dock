import AppKit

/// Icône réunie (« Regrouper les fenêtres d'une même app ») : l'icône devant une pile de ses copies,
/// décalées vers le haut et la droite (une copie pour deux fenêtres, deux au-delà), opaques et assombries
/// pour qu'aucune transparence ne se mélange. À partir de trois fenêtres, leur nombre en petit, dans une
/// pastille neutre en bas à droite (gris foncé, texte blanc : rien qui ressemble à une notification) ;
/// avec « Augmenter le contraste », un liseré blanc la détache. Dessiné dans l'image du logo : la pile
/// grossit avec la loupe et s'estompe avec lui.
enum BadgeNombre {
    /// Décalage de chaque copie de la pile, en part du côté du logo.
    static let decalage: CGFloat = 0.12
    /// Hauteur de la pastille du nombre, en part du côté du logo.
    static let part: CGFloat = 0.36
    /// Nombre de fenêtres à partir duquel le nombre s'affiche.
    static let nombreMontre = 3

    /// Texte du nombre : le nombre, « 99+ » au-delà.
    static func texte(_ nombre: Int) -> String {
        nombre > 99 ? "99+" : "\(nombre)"
    }

    /// Copies dessinées derrière l'icône.
    static func copies(_ nombre: Int) -> Int {
        min(max(0, nombre - 1), 2)
    }

    /// Le logo en pile ; `nil` sans logo, l'icône seule sous deux fenêtres.
    static func compose(_ icone: NSImage?, nombre: Int, contraste: Bool) -> NSImage? {
        guard let icone, nombre > 1 else { return icone }
        let taille = NSSize(width: 64, height: 64)
        return NSImage(size: taille, flipped: false) { cadre in
            let pas = (cadre.width * decalage).rounded()
            let copies = copies(nombre)
            let cote = cadre.width - CGFloat(copies) * pas
            // De la copie du fond (en haut à droite) à l'icône (en bas à gauche).
            for rang in stride(from: copies, through: 0, by: -1) {
                let place = NSRect(x: CGFloat(rang) * pas, y: CGFloat(rang) * pas, width: cote, height: cote)
                icone.draw(in: place)
                if rang > 0 {
                    assombrir(icone, dans: place, part: 0.28 * CGFloat(rang))
                }
            }
            if nombre >= nombreMontre {
                dessiner(texte(nombre), dans: cadre, contraste: contraste)
            }
            return true
        }
    }

    /// Assombrit la copie déjà dessinée en `place`, seulement là où elle est opaque.
    private static func assombrir(_ icone: NSImage, dans place: NSRect, part: CGFloat) {
        let masque = NSImage(size: place.size, flipped: false) { cadre in
            icone.draw(in: cadre)
            NSColor(white: 0, alpha: part).setFill()
            cadre.fill(using: .sourceAtop)
            return true
        }
        masque.draw(in: place)
    }

    private static func dessiner(_ texte: String, dans cadre: NSRect, contraste: Bool) {
        let hauteur = (cadre.height * part).rounded()
        let police = NSFont.systemFont(ofSize: hauteur * 0.7, weight: .semibold)
        let attributs: [NSAttributedString.Key: Any] = [.font: police, .foregroundColor: NSColor.white]
        let mesure = (texte as NSString).size(withAttributes: attributs)
        let largeur = min(cadre.width, max(hauteur, mesure.width + hauteur * 0.5))
        let pastille = NSRect(x: cadre.maxX - largeur, y: cadre.minY, width: largeur, height: hauteur)
        let forme = NSBezierPath(roundedRect: pastille, xRadius: hauteur / 2, yRadius: hauteur / 2)
        NSColor(white: 0.22, alpha: 0.92).setFill()
        forme.fill()
        if contraste {
            NSColor.white.setStroke()
            forme.lineWidth = max(1.5, hauteur * 0.08)
            forme.stroke()
        }
        let point = NSPoint(x: pastille.midX - mesure.width / 2, y: pastille.midY - mesure.height / 2)
        (texte as NSString).draw(at: point, withAttributes: attributs)
    }
}
