import ApplicationServices
import CoreGraphics

/// Port d'un CGEventTap, sur un fil qui ne fait que ça. Il exige l'Accessibilité.
final class PortCGEventTap: PortInterception, @unchecked Sendable {
    private let fil: FilPort

    private init(fil: FilPort) {
        self.fil = fil
    }

    static func creer(_ etat: EtatInterception) -> PortInterception? {
        // Les glissements ne sont avalés qu'après un appui avalé (glisser-déposer dans la barre).
        let types: [CGEventType] = [
            .leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown, .rightMouseUp,
            .otherMouseDown, .otherMouseUp,
        ]
        let masque = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: masque,
            callback: rappelInterception,
            userInfo: Unmanaged.passUnretained(etat).toOpaque()
        ),
            // L'état est retenu par le fil jusqu'à sa fin : aucun rappel ne peut le voir libéré.
            let fil = FilPort(port: port, retenu: etat)
        else {
            return nil
        }
        CGEvent.tapEnable(tap: port, enable: true)
        return PortCGEventTap(fil: fil)
    }

    var actif: Bool {
        CGEvent.tapIsEnabled(tap: fil.port)
    }

    func activer() {
        CGEvent.tapEnable(tap: fil.port, enable: true)
    }

    func fermer() {
        CGEvent.tapEnable(tap: fil.port, enable: false)
        fil.fermer()
    }

    /// Ce qu'est la fenêtre `numero` sous la souris en `point` (qui n'est pas une barre de `nos`). Lu sur
    /// le fil de l'interception, seulement pour un appui dans une zone de pastille.
    @Sendable
    static func decrire(_ numero: Int, en point: CGPoint, nos: Set<Int>) -> FenetreSous {
        decrire(
            numero,
            description: numero > 0 ? descriptionSeule(numero) : nil,
            en: point,
            nous: (ProcessInfo.processInfo.processIdentifier, nos)
        ) {
            (fenetresAffichees(), bornesEcrans())
        }
    }

    /// Suite pure de `decrire` : `fenetre`, la description de la fenêtre `numero` ; `lireListe` (fenêtres
    /// affichées de l'avant vers l'arrière, bornes des écrans) n'est appelée que si elle est nécessaire.
    nonisolated static func decrire(
        _ numero: Int,
        description fenetre: FenetreVisible?,
        en point: CGPoint,
        nous: (pid: pid_t, fenetres: Set<Int>),
        lireListe: () -> (fenetres: [FenetreVisible], ecrans: [CGRect])
    ) -> FenetreSous {
        let seule = numero > 0 ? decrireDescription(fenetre) ?? .autre("fenêtre \(numero) sans description") : .inconnue
        // Mission Control montre sa bande des bureaux en haut de l'écran, sous la barre : un appui hors de la barre
        // n'est jamais avalé. Sa détection lit toute la liste des fenêtres (jusqu'à 30 ms) : seulement si l'appui
        // serait avalé, si la fenêtre est inconnue (aucun numéro, ou le curseur d'un enregistrement de l'écran),
        // ou si c'est une fenêtre de Mission Control (la barre est peut-être devant elle).
        guard doitLireLaListe(seule, fenetre: fenetre) else { return seule }
        let (liste, ecrans) = lireListe()
        return decrireSous(seule: seule, en: point, parmi: liste, ecrans: ecrans, nous: nous)
    }

    /// La liste des fenêtres est lue pour un appui qui serait avalé, quand la fenêtre est inconnue, ou quand
    /// c'est une fenêtre de Mission Control (`fenetre`, sa description). Pur.
    nonisolated static func doitLireLaListe(_ seule: FenetreSous, fenetre: FenetreVisible?) -> Bool {
        seule.acceptee || seule == .inconnue || fenetre?.deMissionControl == true
    }

    /// Suite de `decrire` une fois la liste lue (de l'avant vers l'arrière) ; `nous` : notre processus et
    /// les numéros de nos barres. Pur.
    nonisolated static func decrireSous(
        seule: FenetreSous,
        en point: CGPoint,
        parmi liste: [FenetreVisible],
        ecrans: [CGRect],
        nous: (pid: pid_t, fenetres: Set<Int>)
    ) -> FenetreSous {
        if missionControlActif(liste, ecrans: ecrans) {
            // La barre reste devant Mission Control (couche plus haute) : un appui sur elle lui revient, comme
            // ailleurs ; ailleurs, c'est la bande des bureaux de Mission Control.
            let devant = fenetreAuPoint(point, parmi: liste, notrePid: nous.pid, nos: nous.fenetres)
            return devant == .notre ? .notreDevantMissionControl : .autre("Mission Control")
        }
        guard seule == .inconnue else { return seule }
        // Constaté : à y = 0 (et avec des clics simulés), macOS ne donne aucune
        // fenêtre sous la souris. On cherche alors la fenêtre la plus en avant au point du clic.
        return fenetreAuPoint(point, parmi: liste, notrePid: nous.pid, nos: nous.fenetres)
    }

    /// Description de la seule fenêtre `numero` (rapide) ; `nil` sans description.
    private static func descriptionSeule(_ numero: Int) -> FenetreVisible? {
        guard let id = CGWindowID(exactly: numero) else { return nil }
        let pointeurs = [UnsafeRawPointer(bitPattern: UInt(id))]
        let tableau = pointeurs.withUnsafeBufferPointer { tampon in
            CFArrayCreate(nil, UnsafeMutablePointer(mutating: tampon.baseAddress), 1, nil)
        }
        guard let tableau, let infos = CGWindowListCreateDescriptionFromArray(tableau) as? [[String: Any]] else {
            return nil
        }
        return infos.compactMap(FenetreVisible.init).first
    }

    /// Ce qu'est une fenêtre d'après sa description ; `nil` sans description. Le curseur que le Window
    /// Server dessine pendant un enregistrement de l'écran est `.inconnue` : on regarde dessous. Pur.
    nonisolated static func decrireDescription(_ fenetre: FenetreVisible?) -> FenetreSous? {
        guard let fenetre else { return nil }
        if fenetre.estCurseur {
            return .inconnue
        }
        return estBarreDeMenus(couche: fenetre.couche, proprietaire: fenetre.proprietaire)
            ? .barreDeMenus
            : .autre(fenetre.texte)
    }

    /// Fenêtres affichées, de l'avant vers l'arrière.
    private static func fenetresAffichees() -> [FenetreVisible] {
        let infos = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        return infos.compactMap(FenetreVisible.init)
    }

    /// Fenêtre la plus en avant (`liste` va de l'avant vers l'arrière) qui contient `point` (coordonnées
    /// du haut, celles de `CGEvent.location`) et n'est pas transparente : une des nôtres (notre
    /// processus ou `nos`), la barre de menus, une autre fenêtre, ou `.inconnue` s'il n'y en a aucune.
    nonisolated static func fenetreAuPoint(
        _ point: CGPoint,
        parmi liste: [FenetreVisible],
        notrePid: pid_t,
        nos: Set<Int>
    ) -> FenetreSous {
        guard let devant = liste.first(where: {
            FiltreClics.contient($0.cadre, point) && $0.alpha > 0 && !$0.estCurseur
        }) else {
            return .inconnue
        }
        if devant.pid == notrePid || nos.contains(devant.numero) {
            return .notre
        }
        if estBarreDeMenus(couche: devant.couche, proprietaire: devant.proprietaire) {
            return .barreDeMenus
        }
        return .autre(devant.texte)
    }

    /// Mission Control affiché. Jusqu'à macOS 26, règle d'ISS
    /// (`iss_is_mission_control_detected_in_window_list`) : des fenêtres du Dock en couche 18, et plus
    /// encore en couche 20 (pas plus qu'en couche 18 : App Exposé). Sinon (relevé sur
    /// macOS 27.0.1 : deux fenêtres de WindowManager en couche 19 pour deux écrans), des
    /// fenêtres de WindowManager en couche 19 qui recouvrent chacune exactement un écran entier, au
    /// moins une par écran actif. La fenêtre « Dock » en couche 20 ne compte pas : c'est la barre du
    /// Dock (niveau `.dockWindow`), toujours là quand le Dock n'est pas masqué. `ecrans` : bornes des
    /// écrans actifs, en coordonnées du haut (`CGDisplayBounds`, comme `kCGWindowBounds`).
    nonisolated static func missionControlActif(_ liste: [FenetreVisible], ecrans: [CGRect]) -> Bool {
        let dock = liste.filter { $0.proprietaire == "Dock" }
        let couche18 = dock.count { $0.couche == 18 }
        if couche18 > 0 {
            return dock.count { $0.couche == 20 } > couche18
        }
        let pleinEcran = liste.filter { $0.proprietaire == "WindowManager" && $0.couche == 19 }
        guard !pleinEcran.isEmpty, !ecrans.isEmpty else { return false }
        return pleinEcran.allSatisfy { ecrans.contains($0.cadre) }
            && ecrans.allSatisfy { ecran in pleinEcran.contains { $0.cadre == ecran } }
    }

    /// Mission Control ou App Exposé affiché, règle large de la mesure de la place libre
    /// (`MiseEnPage`) : la barre de menus est alors cachée et ce que l'accessibilité lit en haut de
    /// l'écran (bande des bureaux, vignettes) n'est ni un menu ni une icône. Vrai dès qu'une fenêtre du
    /// Dock est en couche 18 (jusqu'à macOS 26 : Mission Control et App Exposé, règle d'ISS sans la
    /// comparaison avec la couche 20), ou qu'une fenêtre de WindowManager en couche 19 recouvre
    /// exactement un écran entier (macOS 27, même sur un seul des écrans). Contient
    /// `missionControlActif`. Les bandes de Stage Manager et la barre du Dock (couche 20) n'y comptent pas.
    nonisolated static func vueDEnsembleAffichee(_ liste: [FenetreVisible], ecrans: [CGRect]) -> Bool {
        liste.contains { fenetre in
            (fenetre.proprietaire == "Dock" && fenetre.couche == 18)
                || (fenetre.proprietaire == "WindowManager" && fenetre.couche == 19 && ecrans.contains(fenetre.cadre))
        }
    }

    /// Bornes des écrans actifs, en coordonnées du haut.
    nonisolated static func bornesEcrans() -> [CGRect] {
        var nombre: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &nombre) == .success, nombre > 0 else { return [] }
        var ecrans = [CGDirectDisplayID](repeating: 0, count: Int(nombre))
        guard CGGetActiveDisplayList(nombre, &ecrans, &nombre) == .success else { return [] }
        return ecrans.prefix(Int(nombre)).map(CGDisplayBounds)
    }

    /// La barre de menus de macOS : couche du menu principal (24) ou de la barre d'état (25), tenue
    /// par le Window Server.
    nonisolated static func estBarreDeMenus(couche: Int, proprietaire: String) -> Bool {
        let couches = [CGWindowLevelKey.mainMenuWindow, .statusWindow].map { Int(CGWindowLevelForKey($0)) }
        return couches.contains(couche) && proprietaire == "Window Server"
    }
}

/// Une fenêtre de la liste de CGWindowList.
struct FenetreVisible: Equatable {
    /// Couche du curseur (`CGWindowLevelForKey(.cursorWindow)`).
    static let coucheCurseur = Int(CGWindowLevelForKey(.cursorWindow))

    let numero: Int
    let pid: pid_t
    let couche: Int
    let proprietaire: String
    /// En coordonnées du haut (`kCGWindowBounds`).
    let cadre: CGRect
    let alpha: Double

    init(numero: Int, pid: pid_t, couche: Int, proprietaire: String, cadre: CGRect, alpha: Double = 1) {
        self.numero = numero
        self.pid = pid
        self.couche = couche
        self.proprietaire = proprietaire
        self.cadre = cadre
        self.alpha = alpha
    }

    /// Lit un dictionnaire de CGWindowList ; `nil` sans numéro ni cadre.
    init?(_ info: [String: Any]) {
        guard let numero = (info[kCGWindowNumber as String] as? NSNumber)?.intValue,
              let bornes = info[kCGWindowBounds as String] as? NSDictionary,
              let cadre = CGRect(dictionaryRepresentation: bornes)
        else {
            return nil
        }
        self.init(
            numero: numero,
            pid: (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value ?? 0,
            couche: (info[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0,
            proprietaire: info[kCGWindowOwnerName as String] as? String ?? "?",
            cadre: cadre,
            alpha: (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
        )
    }

    /// Le curseur que le Window Server dessine dans une fenêtre pendant un enregistrement de l'écran
    /// (constaté avec `screencapture -v` : sous la souris à chaque appui). Il ne reçoit
    /// jamais les clics : la fenêtre sous lui compte.
    var estCurseur: Bool {
        couche == Self.coucheCurseur && proprietaire == "Window Server"
    }

    /// Une fenêtre de Mission Control : de WindowManager en couche 19 (macOS 27), du Dock en couche 18 ou 20
    /// (jusqu'à macOS 26 ; la couche 20 est aussi celle de la barre du Dock).
    var deMissionControl: Bool {
        (proprietaire == "WindowManager" && couche == 19) || (proprietaire == "Dock" && (couche == 18 || couche == 20))
    }

    /// Pour le diagnostic.
    var texte: String {
        "\(proprietaire), couche \(couche)"
    }
}

/// Fil qui fait tourner la source d'un port de macOS jusqu'à sa fermeture. Il retient le port et
/// `retenu` jusqu'à sa fin : un rappel en cours ne peut jamais voir l'un d'eux libéré.
final class FilPort: @unchecked Sendable {
    let port: CFMachPort
    private let verrou = NSLock()
    private var boucle: CFRunLoop?
    private let fin = DispatchSemaphore(value: 0)

    init?(port: CFMachPort, retenu: AnyObject?, nom: String = "Top Dock — interception des clics") {
        // Sans source, le tap créé ne sert à rien : invalidé, il ne reste pas actif dans macOS.
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
            CFMachPortInvalidate(port)
            return nil
        }
        self.port = port
        let contexte = ContexteFil(source: source, retenu: retenu)
        let pret = DispatchSemaphore(value: 0)
        let fil = Thread { [self] in
            let boucle = CFRunLoopGetCurrent()
            CFRunLoopAddSource(boucle, contexte.source, .commonModes)
            verrou.withLock { self.boucle = boucle }
            pret.signal()
            // Rend la main à `fermer` (arrêt de la boucle), ou quand la source est retirée.
            CFRunLoopRun()
            withExtendedLifetime(contexte) {}
            fin.signal()
        }
        fil.name = nom
        fil.qualityOfService = .userInteractive
        fil.start()
        // La boucle est connue avant le premier `fermer` (attente de l'ordre de la microseconde).
        pret.wait()
    }

    /// Retire la source et arrête la boucle : le fil se termine.
    func fermer() {
        CFMachPortInvalidate(port)
        guard let boucle = verrou.withLock({ boucle }) else { return }
        CFRunLoopStop(boucle)
        CFRunLoopWakeUp(boucle)
    }

    /// Attend la fin du fil (pour les tests) ; faux s'il tourne encore après `delai`.
    func attendreFin(_ delai: TimeInterval) -> Bool {
        fin.wait(timeout: .now() + delai) == .success
    }
}

/// Ce que le fil retient jusqu'à sa fin.
private final class ContexteFil: @unchecked Sendable {
    let source: CFRunLoopSource
    let retenu: AnyObject?

    init(source: CFRunLoopSource, retenu: AnyObject?) {
        self.source = source
        self.retenu = retenu
    }
}

/// Appelé par macOS sur le fil de l'interception pour chaque clic : `nil` avale l'événement.
private func rappelInterception(
    _: CGEventTapProxy,
    type: CGEventType,
    evenement: CGEvent,
    reference: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let reference else { return Unmanaged.passUnretained(evenement) }
    let etat = Unmanaged<EtatInterception>.fromOpaque(reference).takeUnretainedValue()
    let avale = etat.traiter(
        type,
        en: evenement.location,
        fenetre: Int(evenement.getIntegerValueField(.mouseEventWindowUnderMousePointer)),
        controle: type == .leftMouseDown && evenement.flags.contains(.maskControl),
        modificateurs: type == .leftMouseDown ? ModificateursClic(evenement.flags) : [],
        option: (type == .leftMouseDown || type == .leftMouseDragged) && evenement.flags.contains(.maskAlternate),
        numeroBouton: evenement.getIntegerValueField(.mouseEventButtonNumber)
    )
    return avale ? nil : Unmanaged.passUnretained(evenement)
}
