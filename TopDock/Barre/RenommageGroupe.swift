import AppKit

/// Une demande de nom en cours (la fenêtre « Modifier le groupe »).
@MainActor
protocol DemandeNom: AnyObject {
    /// Groupe renommé.
    var groupe: UUID { get }
    /// La remet devant et lui donne le clavier, le champ prêt. Appelé par le contrôleur à l'ouverture
    /// (une fois le suivi du menu terminé) et quand le même groupe est demandé de nouveau.
    func ramener()
    /// Termine la demande : `nil` annule. Une seule réponse.
    func finir(_ nom: String?)
    /// Numéro de la fenêtre au serveur de fenêtres (`nil` tant qu'elle n'y existe pas).
    var numeroFenetre: CGWindowID? { get }
    /// État lu pour `--diagnostic` : « panneau à l'écran x … y … l … h …, fenêtre N, clé oui, sur le
    /// bureau affiché oui ».
    var etat: String { get }
    /// Montre la palette des couleurs du groupe, `actuelle` cochée ; `choisir` reçoit chaque choix.
    func proposerCouleurs(_ actuelle: CouleurGroupe, choisir: @escaping @MainActor (CouleurGroupe) -> Void)
    /// Place la fenêtre à l'endroit de `cadre` (le panneau des aperçus, coordonnées d'AppKit).
    func placer(pres cadre: CGRect)
}

extension DemandeNom {
    func proposerCouleurs(_: CouleurGroupe, choisir _: @escaping @MainActor (CouleurGroupe) -> Void) {}
    func placer(pres _: CGRect) {}
}

/// Petite fenêtre « Modifier le groupe » : un champ et deux boutons, dans un panneau non activant
/// (l'app au premier plan le reste ; le panneau prend le clavier sans activer Top Dock). Retour valide ;
/// Échap, « Annuler » et la case de fermeture annulent ; le contrôleur la ferme sans rien changer quand
/// un autre groupe est demandé, quand son groupe disparaît ou quand les barres sont masquées.
///
/// Clavier : `demander` la montre sans la rendre clé ; le contrôleur appelle `ramener` une fois le
/// suivi du menu contextuel terminé (pendant le suivi, la fin du menu rend le clavier à l'app au
/// premier plan, et la frappe partirait chez elle). Perdre le clavier ne la ferme pas (validée ainsi,
/// elle se refermait avant d'avoir été vue, constaté sur macOS 27) : tant qu'elle ne l'a pas,
/// l'invite « Cliquez dans le champ pour taper » est montrée et le panneau redescend au niveau normal
/// (il ne couvre plus l'app où l'on est allé) ; il remonte au niveau flottant quand il le reprend.
/// VoiceOver est conduit au champ quand le panneau a vraiment le clavier (`windowDidBecomeKey`) ;
/// sinon « Modifier le groupe : fenêtre ouverte en haut de l'écran » est annoncé.
///
/// ⌘X, ⌘C, ⌘V, ⌘A, ⌘Z et ⇧⌘Z marchent dans le champ (Top Dock n'a pas de menu Édition). Nom borné à 60
/// caractères. Placée en haut de l'écran de la barre, sous la barre de menus.
///
/// Sur tous les bureaux (`.canJoinAllSpaces`), comme les autres panneaux de Top Dock. Avec
/// `.moveToActiveSpace`, le panneau, montré sans que Top Dock soit activé (app accessoire, panneau non
/// activant), n'est déplacé vers le bureau affiché qu'à l'activation de l'app : le serveur de fenêtres
/// pouvait le poser sur un autre bureau, et il n'était jamais à l'écran (constaté sur macOS 27,
/// CGWindowList ne montrait que les barres). La ligne `Renommage :` de `--diagnostic` dit ses bureaux.
@MainActor
final class RenommageGroupe: NSObject, DemandeNom, NSWindowDelegate, NSTextFieldDelegate {
    let groupe: UUID
    private let panneau: NSPanel
    let champ: NSTextField
    /// « Cliquez dans le champ pour taper », montrée tant que le panneau n'a pas le clavier.
    let invite = NSTextField(labelWithString: RenommageGroupe.texteInvite)
    private var reponse: (@MainActor (String?) -> Void)?
    /// Le champ sera annoncé à VoiceOver la prochaine fois que le panneau prendra le clavier.
    private var annonceAttendue = true
    /// Annonce VoiceOver (remplacée dans les tests).
    var annoncer: @MainActor (String) -> Void = EtatGeste.annonceVoiceOver
    /// Palette des couleurs du groupe (`proposerCouleurs`), une pastille par couleur.
    let palette = PaletteCouleursGroupe()

    static let largeur: CGFloat = 320
    static let hauteur: CGFloat = 160
    static let annonce = String(
        localized: "Modifier le groupe, champ Nom du groupe, puis couleur",
        comment: "VoiceOver: the group edit window opened; name field, then color palette"
    )
    static let annonceSansClavier = String(
        localized: "Modifier le groupe : fenêtre ouverte en haut de l'écran",
        comment: "VoiceOver: the group edit window opened at the top of the screen, without keyboard focus"
    )
    static let texteInvite = String(
        localized: "Cliquez dans le champ pour taper",
        comment: "Hint under the group name field: click it to type"
    )
    /// Sur tous les bureaux, et au-dessus d'une app en plein écran.
    static let comportement: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

    /// Ouvre la fenêtre, sans le clavier (`ramener` le lui donne) ; `reponse` reçoit le nom saisi, ou
    /// `nil` si c'est annulé.
    static func demander(
        _ groupe: UUID,
        _ actuel: String,
        ecran: Ecran?,
        reponse: @escaping @MainActor (String?) -> Void
    ) -> DemandeNom? {
        let fenetre = RenommageGroupe(groupe: groupe, actuel, reponse: reponse)
        fenetre.montrer(sur: ecran)
        return fenetre
    }

    init(groupe: UUID, _ actuel: String, reponse: @escaping @MainActor (String?) -> Void) {
        self.groupe = groupe
        self.reponse = reponse
        panneau = PanneauRenommage(
            contentRect: NSRect(x: 0, y: 0, width: Self.largeur, height: Self.hauteur),
            styleMask: [.titled, .closable, .nonactivatingPanel, .utilityWindow],
            backing: .buffered,
            defer: true
        )
        champ = NSTextField(string: String(actuel.prefix(EtatGroupes.longueurNom)))
        super.init()
        panneau.title = String(localized: "Modifier le groupe", comment: "Edit a window group (name and color)")
        panneau.isFloatingPanel = true
        panneau.level = .floating
        panneau.hidesOnDeactivate = false
        panneau.isReleasedWhenClosed = false
        panneau.collectionBehavior = Self.comportement
        panneau.delegate = self
        construire()
    }

    private func construire() {
        guard let contenu = panneau.contentView else { return }
        let texte = String(localized: "Nom du groupe :", comment: "Label above the group name field")
        let etiquette = NSTextField(labelWithString: texte)
        etiquette.frame = NSRect(x: 16, y: 124, width: Self.largeur - 32, height: 18)
        champ.frame = NSRect(x: 16, y: 98, width: Self.largeur - 32, height: 22)
        let nom = String(localized: "Nom du groupe", comment: "Placeholder and VoiceOver label of the group name field")
        champ.placeholderString = nom
        champ.setAccessibilityLabel(nom)
        champ.lineBreakMode = .byTruncatingTail
        champ.delegate = self
        // Aucune action sur le champ : un NSTextField l'envoie aussi à la fin de l'édition (clavier perdu
        // à la fermeture du menu), ce qui validait le nom actuel sans geste (constaté sur macOS 27).
        // Seuls Retour (`control(_:textView:doCommandBy:)`) et le bouton « Renommer » valident.
        champ.target = nil
        champ.action = nil
        champ.cell?.sendsActionOnEndEditing = false
        invite.frame = NSRect(x: 16, y: 78, width: Self.largeur - 32, height: 16)
        palette.frame = NSRect(x: 16, y: 46, width: Self.largeur - 32, height: 24)
        palette.isHidden = true
        invite.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        invite.textColor = .secondaryLabelColor
        let annuler = NSButton(
            title: String(localized: "Annuler", comment: "Button"),
            target: self,
            action: #selector(annuler)
        )
        annuler.keyEquivalent = "\u{1b}"
        annuler.frame = NSRect(x: Self.largeur - 196, y: 10, width: 88, height: 28)
        let valider = NSButton(
            title: String(localized: "OK", comment: "Button"),
            target: self,
            action: #selector(valider)
        )
        valider.keyEquivalent = "\r"
        valider.frame = NSRect(x: Self.largeur - 104, y: 10, width: 88, height: 28)
        [etiquette, champ, invite, palette, annuler, valider].forEach(contenu.addSubview)
    }

    /// Montrée devant, sans le clavier : pendant le suivi d'un menu, il ne tiendrait pas.
    private func montrer(sur ecran: Ecran?) {
        let cadre = ecran?.cadre ?? NSScreen.main?.frame ?? .zero
        panneau.setFrameOrigin(Self.origine(dans: cadre, barreMenus: ecran?.hauteurBarreMenus ?? 24))
        panneau.orderFrontRegardless()
        rattacherSiAilleurs()
    }

    /// Origine du panneau (coordonnées d'AppKit) : centré en haut de `cadre`, sous la barre de menus.
    static func origine(dans cadre: CGRect, barreMenus: CGFloat) -> NSPoint {
        NSPoint(
            x: (cadre.midX - largeur / 2).rounded(),
            y: (cadre.maxY - barreMenus - hauteur - 80).rounded()
        )
    }

    /// Le serveur de fenêtres peut ne laisser une fenêtre « sur tous les bureaux » que sur un seul
    /// (voir `RattachementBureaux`) : absente du bureau affiché, elle y est rattachée de nouveau.
    private func rattacherSiAilleurs() {
        guard panneau.isVisible, !panneau.isOnActiveSpace else { return }
        RattachementAppKit().rattacher(panneau)
    }

    func proposerCouleurs(_ actuelle: CouleurGroupe, choisir: @escaping @MainActor (CouleurGroupe) -> Void) {
        palette.choisie = actuelle
        palette.choix = choisir
        palette.isHidden = false
    }

    /// Centrée sur le panneau des aperçus, son haut au sien, gardée dans l'écran qui le porte.
    func placer(pres cadre: CGRect) {
        let ecran = NSScreen.screens.first { $0.frame.intersects(cadre) }?.visibleFrame ?? cadre
        let x = min(max(ecran.minX + 8, cadre.midX - Self.largeur / 2), ecran.maxX - 8 - panneau.frame.width)
        let haut = min(cadre.maxY, ecran.maxY)
        panneau.setFrameTopLeftPoint(NSPoint(x: x.rounded(), y: haut.rounded()))
    }

    func ramener() {
        annonceAttendue = true
        panneau.level = .floating
        panneau.makeKeyAndOrderFront(nil)
        rattacherSiAilleurs()
        champ.selectText(nil)
        // Clé : `windowDidBecomeKey` a conduit VoiceOver au champ. Sinon, dire où elle est.
        if annonceAttendue, !panneau.isKeyWindow {
            annoncer(Self.annonceSansClavier)
        }
    }

    /// Le panneau est affiché (tests).
    var visible: Bool {
        panneau.isVisible
    }

    /// Niveau du panneau (tests).
    var niveau: NSWindow.Level {
        panneau.level
    }

    /// Comportement du panneau entre les bureaux (tests).
    var comportementPanneau: NSWindow.CollectionBehavior {
        panneau.collectionBehavior
    }

    var numeroFenetre: CGWindowID? {
        panneau.numeroServeur
    }

    var etat: String {
        guard panneau.isVisible else { return "panneau PAS à l'écran" + (reponse == nil ? " (fini)" : "") }
        // Coordonnées du haut, comme les lignes « Pastille » et CGWindowList.
        let hauteurPrincipal = NSScreen.screens.first?.frame.height ?? 0
        let cadre = panneau.frame
        let valeurs = [cadre.minX, hauteurPrincipal - cadre.maxY, cadre.width, cadre.height]
            .map { String(format: "%.0f", $0) }
        return "panneau à l'écran x \(valeurs[0]) y \(valeurs[1]) l \(valeurs[2]) h \(valeurs[3]), "
            + "fenêtre \(numeroFenetre.map(String.init) ?? "?"), clé \(panneau.isKeyWindow ? "oui" : "non"), "
            + "sur le bureau affiché \(panneau.isOnActiveSpace ? "oui" : "non")"
    }

    @objc private func valider() {
        finir(champ.stringValue)
    }

    @objc private func annuler() {
        finir(nil)
    }

    func windowWillClose(_: Notification) {
        finir(nil)
    }

    /// Le panneau a le clavier : l'invite se cache, il repasse devant, VoiceOver va au champ (une fois
    /// par `ramener`, puis à la première prise du clavier).
    func windowDidBecomeKey(_: Notification) {
        invite.isHidden = true
        panneau.level = .floating
        guard annonceAttendue else { return }
        annonceAttendue = false
        NSAccessibility.post(element: champ, notification: .focusedUIElementChanged)
        annoncer(Self.annonce)
    }

    /// Le panneau perd le clavier : rien n'est validé ni fermé ; l'invite revient et il redescend au
    /// niveau normal.
    func windowDidResignKey(_: Notification) {
        invite.isHidden = false
        panneau.level = .normal
    }

    /// Retour dans le champ valide (un vrai geste) ; le reste suit son cours habituel.
    func control(_: NSControl, textView _: NSTextView, doCommandBy commande: Selector) -> Bool {
        guard commande == #selector(NSResponder.insertNewline(_:)) else { return false }
        valider()
        return true
    }

    /// Le champ ne dépasse pas la longueur d'un nom.
    func controlTextDidChange(_: Notification) {
        borner()
    }

    func borner() {
        guard champ.stringValue.count > EtatGroupes.longueurNom else { return }
        champ.stringValue = String(champ.stringValue.prefix(EtatGroupes.longueurNom))
    }

    func finir(_ nom: String?) {
        guard let reponse else { return }
        self.reponse = nil
        palette.choix = nil
        panneau.delegate = nil
        champ.delegate = nil
        panneau.orderOut(nil)
        reponse(nom)
    }

    /// Raccourcis d'édition, sans menu Édition : l'action envoyée au premier répondant (le champ).
    static func actionEdition(touche: String, modificateurs: NSEvent.ModifierFlags) -> Selector? {
        let mods = modificateurs.intersection([.command, .shift, .option, .control])
        switch (touche.lowercased(), mods) {
        case ("x", [.command]): return #selector(NSText.cut(_:))
        case ("c", [.command]): return #selector(NSText.copy(_:))
        case ("v", [.command]): return #selector(NSText.paste(_:))
        case ("a", [.command]): return #selector(NSText.selectAll(_:))
        case ("z", [.command]): return Selector(("undo:"))
        case ("z", [.command, .shift]): return Selector(("redo:"))
        default: return nil
        }
    }
}

/// Panneau qui peut prendre le clavier sans activer Top Dock, et qui sait couper, copier, coller, tout
/// sélectionner, annuler et rétablir.
private final class PanneauRenommage: NSPanel {
    override var canBecomeKey: Bool {
        true
    }

    override func performKeyEquivalent(with evenement: NSEvent) -> Bool {
        if evenement.type == .keyDown,
           let action = RenommageGroupe.actionEdition(
               touche: evenement.charactersIgnoringModifiers ?? "",
               modificateurs: evenement.modifierFlags
           ),
           NSApp.sendAction(action, to: nil, from: self)
        {
            return true
        }
        return super.performKeyEquivalent(with: evenement)
    }
}
