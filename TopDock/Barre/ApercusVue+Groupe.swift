import AppKit

/// Fond du panneau et densité de l'écran, pour les calques d'un aperçu groupé.
struct ApparenceApercu: Equatable {
    var sombre: Bool
    var contraste: Bool
    var echelle: CGFloat
}

/// Ce que l'aperçu d'un groupe ajoute au panneau des miniatures : le cadre commun (le bureau en
/// réduction, sous les fenêtres superposées), la légende sous lui (titre de la fenêtre survolée, sinon
/// le nombre de fenêtres) et, dans l'en-tête, le bouton « Modifier le groupe » (SF Symbol `pencil`), qui
/// ouvre le renommage et la palette des couleurs. Invisible pour les miniatures d'une app.
@MainActor
final class EnteteGroupeApercu {
    let fondCommun: CALayer
    /// Voile sombre sur le fond d'un bureau réduit que la souris ne vise pas, ou dont elle vise une fenêtre.
    let voile: CALayer
    let legende = CATextLayer()
    let crayon: CALayer
    /// Le bouton vu par VoiceOver (« Modifier le groupe »), présent seulement quand le crayon l'est.
    let bouton = BoutonEditionGroupe()
    /// Texte de la légende quand aucune fenêtre n'est survolée.
    private(set) var legendeParDefaut = ""
    private(set) var visible = false
    /// Le crayon est montré (pas pour un bureau réduit).
    private(set) var avecCrayon = true
    /// Place de la légende sous le cadre commun, et celle qu'elle a (sous les fenêtres écartées).
    private var cadreLegende = CGRect.null
    private var cadreLegendeActuel = CGRect.null

    static let coteCrayon: CGFloat = 16
    nonisolated static let libelle = String(
        localized: "Modifier le groupe",
        comment: "Edit a window group (name and color)"
    )

    init(ressorts: Ressorts) {
        fondCommun = .barre(ressorts)
        voile = .barre(ressorts)
        crayon = .barre(ressorts)
        voile.backgroundColor = .black
        voile.opacity = 0
        voile.cornerRadius = 6
        fondCommun.addSublayer(voile)
        fondCommun.cornerRadius = 6
        fondCommun.opacity = 0
        legende.delegate = ressorts
        legende.fontSize = 11
        legende.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        legende.alignmentMode = .center
        legende.truncationMode = .end
        legende.opacity = 0
        crayon.contentsGravity = .resizeAspect
        crayon.opacity = 0
    }

    /// Ajoute les calques au contenu du panneau (le cadre commun sous les miniatures).
    func installer(dans parent: CALayer) {
        fondCommun.zPosition = -1
        for calque in [fondCommun, legende, crayon] {
            parent.addSublayer(calque)
        }
    }

    func contient(_ calque: CALayer) -> Bool {
        calque === fondCommun || calque === legende || calque === crayon
    }

    /// Cadre du crayon, élargi pour le clic (coordonnées du panneau), s'il est montré.
    var zoneCrayon: CGRect? {
        visible && avecCrayon ? crayon.frame.insetBy(dx: -6, dy: -4) : nil
    }

    /// Montre le cadre commun, la légende et le crayon d'après la disposition (`largeur` : celle du
    /// panneau), ou les cache si ce n'est pas l'aperçu d'un groupe.
    func afficher(
        _ disposition: DispositionApercus,
        legende texte: String?,
        largeur: CGFloat,
        apparence: ApparenceApercu
    ) {
        guard let texte else {
            cacher()
            return
        }
        let (sombre, contraste, echelle) = (apparence.sombre, apparence.contraste, apparence.echelle)
        guard let commun = disposition.cadreCommun, let cadreLegende = disposition.legende else {
            // Groupe en miniatures côte à côte : seulement le crayon, dans l'en-tête à son nom.
            visible = true
            legendeParDefaut = texte
            cadreLegende = .null
            cadreLegendeActuel = .null
            changerCalques(anime: false) {
                fondCommun.opacity = 0
                legende.opacity = 0
                poserCrayon(largeur: largeur, apparence: apparence)
            }
            return
        }
        visible = true
        legendeParDefaut = texte
        changerCalques(anime: false) {
            fondCommun.frame = commun
            voile.frame = fondCommun.bounds
            fondCommun.backgroundColor = sombre ? CGColor(gray: 1, alpha: 0.08) : CGColor(gray: 0, alpha: 0.06)
            fondCommun.borderWidth = 1
            fondCommun.borderColor = CGColor(gray: sombre ? 1 : 0, alpha: contraste ? 0.6 : 0.18)
            fondCommun.opacity = 1
            legende.frame = cadreLegende
            self.cadreLegende = cadreLegende
            cadreLegendeActuel = cadreLegende
            legende.contentsScale = echelle
            legende.string = texte
            legende.foregroundColor = CGColor(gray: sombre ? 1 : 0, alpha: contraste ? 1 : 0.85)
            legende.opacity = 1
            poserCrayon(largeur: largeur, apparence: apparence)
        }
    }

    /// Le crayon à droite de l'en-tête, pour cette largeur du panneau.
    func recalerCrayon(largeur: CGFloat) {
        crayon.frame.origin.x = largeur - 12 - Self.coteCrayon
    }

    /// Le crayon à droite de l'en-tête.
    private func poserCrayon(largeur: CGFloat, apparence: ApparenceApercu) {
        let cote = Self.coteCrayon
        crayon.frame = CGRect(x: largeur - 12 - cote, y: 7, width: cote, height: cote)
        crayon.contentsScale = apparence.echelle
        crayon.contents = Self.imageCrayon(sombre: apparence.sombre, contraste: apparence.contraste)
        crayon.opacity = 1
    }

    /// La légende passe sous les fenêtres écartées (`bas` : leur bas), ou revient sous le cadre commun.
    func placerLegende(sous bas: CGFloat?) {
        guard visible, !cadreLegende.isNull else { return }
        var cadre = cadreLegende
        if let bas {
            cadre.origin.y = max(cadreLegende.minY, bas + 6)
        }
        guard cadre != cadreLegendeActuel else { return }
        cadreLegendeActuel = cadre
        changerCalques(anime: true) { legende.frame = cadre }
    }

    /// Bas de la légende, à sa place d'arrivée (`nil` sans légende).
    var basLegende: CGFloat? {
        visible && !cadreLegendeActuel.isNull ? cadreLegendeActuel.maxY : nil
    }

    /// Souris sur le crayon : un fond discret le met en évidence.
    func survoler(_ dessus: Bool) {
        let fond = dessus && visible ? CGColor(gray: 0.5, alpha: 0.25) : nil
        guard crayon.backgroundColor != fond else { return }
        changerCalques(anime: true) {
            crayon.backgroundColor = fond
            crayon.cornerRadius = 4
        }
    }

    /// Fond d'écran sous les fenêtres d'un bureau réduit, ou aucun.
    func poserFond(_ image: CGImage?) {
        changerCalques(anime: false) {
            fondCommun.contents = image
            fondCommun.contentsGravity = .resizeAspectFill
            fondCommun.masksToBounds = image != nil
        }
    }

    /// Bouton « Modifier le groupe » montré ou non (bureau réduit).
    func montrerCrayon(_ montre: Bool) {
        avecCrayon = montre
        changerCalques(anime: false) { crayon.opacity = visible && montre ? 1 : 0 }
    }

    func cacher() {
        visible = false
        cadreLegende = .null
        cadreLegendeActuel = .null
        fondCommun.contents = nil
        crayon.backgroundColor = nil
        changerCalques(anime: false) {
            for calque in [fondCommun, legende, crayon, voile] {
                calque.opacity = 0
            }
            crayon.contents = nil
        }
    }

    /// Voile sombre du fond du bureau réduit, d'opacité `opacite`, en fondu de `duree`.
    func assombrir(_ opacite: CGFloat, duree: CFTimeInterval) {
        fondre(voile, vers: Float(opacite), duree: duree)
    }

    /// Titre de la fenêtre survolée dans la légende, ou le texte par défaut.
    func montrerLegende(_ titre: String?) {
        guard visible else { return }
        let texte = titre ?? legendeParDefaut
        guard legende.string as? String != texte else { return }
        changerCalques(anime: false) { legende.string = texte }
    }

    var texteLegende: String {
        visible ? legende.string as? String ?? "" : ""
    }

    private static func imageCrayon(sombre: Bool, contraste: Bool) -> NSImage? {
        let couleur = NSColor(white: sombre ? 1 : 0, alpha: contraste ? 1 : 0.75)
        return NSImage(systemSymbolName: "pencil", accessibilityDescription: libelle)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .semibold).applying(.init(paletteColors: [couleur])))
    }
}

/// « Modifier le groupe » vu par VoiceOver : un bouton qui ouvre le renommage et la palette.
final class BoutonEditionGroupe: NSAccessibilityElement {
    var appui: (() -> Void)?
    /// Cadre en coordonnées de l'écran, lu à chaque demande.
    var cadreLu: (() -> CGRect)?

    override init() {
        super.init()
        setAccessibilityRole(.button)
        setAccessibilityLabel(EnteteGroupeApercu.libelle)
        setAccessibilityHelp(String(
            localized: "Renomme le groupe et choisit sa couleur",
            comment: "VoiceOver help of the group edit button"
        ))
    }

    override func accessibilityPerformPress() -> Bool {
        guard let appui else { return false }
        appui()
        return true
    }

    override func accessibilityFrame() -> NSRect {
        cadreLu?() ?? super.accessibilityFrame()
    }
}

extension ApercusVue {
    /// En-tête au nom du groupe, et, pour un groupe, cadre commun, légende et bouton « Modifier ».
    func afficherEntete(_ contenuPanneau: ContenuApercus, contraste: Bool, sombre: Bool, echelle: CGFloat) {
        let disposition = contenuPanneau.disposition
        changerCalques(anime: false) {
            if let nom = contenuPanneau.entete {
                entete.string = nom
                entete.contentsScale = echelle
                // Pleine opacité avec « Augmenter le contraste ».
                let alpha: CGFloat = contraste ? 1 : sombre ? 0.85 : 0.8
                entete.foregroundColor = CGColor(gray: sombre ? 1 : 0, alpha: alpha)
                // Place du bouton « Modifier le groupe » à droite, et autant à gauche : le nom reste centré.
                let crayon = contenuPanneau.legende != nil && contenuPanneau.edition
                let reserve: CGFloat = crayon ? 18 + EnteteGroupeApercu.coteCrayon : 12
                entete.frame = CGRect(x: reserve, y: 8, width: max(0, bounds.width - 2 * reserve), height: 16)
                entete.opacity = 1
            } else {
                entete.opacity = 0
            }
        }
        groupe.afficher(
            disposition,
            legende: contenuPanneau.legende,
            largeur: bounds.width,
            apparence: ApparenceApercu(sombre: sombre, contraste: contraste, echelle: echelle)
        )
        groupe.poserFond(contenuPanneau.fond)
        blocs.afficher(disposition.groupesInclus, sombre: sombre, contraste: contraste, echelle: echelle)
        separateurs.afficher(disposition.separateursEcrans, sombre: sombre, contraste: contraste)
        groupe.montrerCrayon(contenuPanneau.edition)
        removeAllToolTips()
        if let zone = groupe.zoneCrayon {
            addToolTip(zone, owner: EnteteGroupeApercu.libelle as NSString, userData: nil)
        }
    }

    /// Largeur du panneau changée : l'en-tête reste centré, le crayon à droite.
    func recalerEntete() {
        guard entete.opacity > 0 else { return }
        changerCalques(anime: false) {
            entete.frame.size.width = max(0, bounds.width - 2 * entete.frame.minX)
            groupe.recalerCrayon(largeur: bounds.width)
        }
    }
}
