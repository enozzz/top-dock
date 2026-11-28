import AppKit

/// Palette des couleurs d'un groupe, dans la fenêtre « Modifier le groupe » : « Couleur : » puis une
/// pastille par couleur (« automatique » d'abord), celle du groupe cerclée. Un clic choisit aussitôt
/// (le fond du groupe change dans la barre) ; la fenêtre annulée remet la couleur d'avant. VoiceOver :
/// un groupe de boutons radio « Couleur du groupe », chacun nommé (« Bleu », « Automatique »).
@MainActor
final class PaletteCouleursGroupe: NSView {
    /// Reçoit chaque couleur choisie.
    var choix: (@MainActor (CouleurGroupe) -> Void)?
    var choisie: CouleurGroupe = .automatique {
        didSet { actualiser() }
    }

    private(set) var boutons: [CouleurGroupe: NSButton] = [:]
    static let cote: CGFloat = 18
    static let pas: CGFloat = 24
    static let largeurEtiquette: CGFloat = 64

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.radioGroup)
        setAccessibilityLabel(String(localized: "Couleur du groupe", comment: "VoiceOver label of the color palette"))
        let texte = String(localized: "Couleur :", comment: "Label before the group color palette")
        let etiquette = NSTextField(labelWithString: texte)
        etiquette.frame = NSRect(x: 0, y: 3, width: Self.largeurEtiquette, height: 18)
        etiquette.setAccessibilityElement(false)
        addSubview(etiquette)
        for (rang, couleur) in CouleurGroupe.allCases.enumerated() {
            let bouton = NSButton(frame: NSRect(
                x: Self.largeurEtiquette + CGFloat(rang) * Self.pas,
                y: 3,
                width: Self.cote,
                height: Self.cote
            ))
            bouton.isBordered = false
            bouton.imagePosition = .imageOnly
            bouton.title = ""
            bouton.target = self
            bouton.action = #selector(choisir(_:))
            bouton.tag = rang
            bouton.toolTip = couleur.nom
            bouton.setAccessibilityLabel(couleur.nom)
            bouton.setAccessibilityRole(.radioButton)
            addSubview(bouton)
            boutons[couleur] = bouton
        }
        actualiser()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) n'est pas pris en charge")
    }

    override func accessibilityChildren() -> [Any]? {
        CouleurGroupe.allCases.compactMap { boutons[$0] }
    }

    @objc private func choisir(_ bouton: NSButton) {
        guard CouleurGroupe.allCases.indices.contains(bouton.tag) else { return }
        let couleur = CouleurGroupe.allCases[bouton.tag]
        choisie = couleur
        choix?(couleur)
    }

    /// Choisit une couleur comme un clic (tests, VoiceOver).
    func cliquer(_ couleur: CouleurGroupe) {
        guard let bouton = boutons[couleur] else { return }
        choisir(bouton)
    }

    /// Clair ou sombre a changé : « automatique » (et les couleurs système) suivent.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        actualiser()
    }

    private func actualiser() {
        let sombre = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let contraste = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        for (couleur, bouton) in boutons {
            let cochee = couleur == choisie
            bouton.image = Self.pastille(
                couleur.echantillon(sombre: sombre),
                cochee: cochee,
                automatique: couleur == .automatique,
                contraste: contraste
            )
            bouton.setAccessibilityValue(cochee ? 1 : 0)
        }
    }

    /// Rond de la couleur, cerclé quand il est choisi (plus épais avec « Augmenter le contraste ») ;
    /// « automatique » : le symbole `circle.lefthalf.filled` (clair et sombre à la fois).
    private static func pastille(_ couleur: NSColor, cochee: Bool, automatique: Bool, contraste: Bool) -> NSImage {
        let symbole = automatique
            ? NSImage(systemSymbolName: "circle.lefthalf.filled", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .regular)
                .applying(.init(paletteColors: [.labelColor])))
            : nil
        let image = NSImage(size: NSSize(width: cote, height: cote), flipped: false) { cadre in
            let rond = cadre.insetBy(dx: 3, dy: 3)
            if let symbole {
                symbole.draw(in: rond)
            } else {
                couleur.setFill()
                NSBezierPath(ovalIn: rond).fill()
            }
            if cochee {
                NSColor.labelColor.setStroke()
                let anneau = NSBezierPath(ovalIn: cadre.insetBy(dx: contraste ? 1.25 : 1, dy: contraste ? 1.25 : 1))
                anneau.lineWidth = contraste ? 2.5 : 1.5
                anneau.stroke()
            }
            return true
        }
        image.isTemplate = false
        return image
    }
}
