import AppKit
import Foundation

/// Mur au bord du panneau des aperçus posé contre le bord de l'écran : la souris partie du panneau qui le pousse
/// doucement s'y arrête, même si un autre écran le prolonge ; lancée assez vite vers lui, elle passe sans être
/// retenue, et arrive où le geste l'envoie. Il n'arrête que l'horizontale : contre lui, elle monte et descend
/// librement, comme au bord d'un écran ; au-dessus et en dessous du panneau, elle passe. Coordonnées globales du
/// haut, comme celles des événements de macOS. Pur.
struct MurSouris: Equatable, Sendable {
    /// Au-delà d'un tel saut que l'événement n'annonce pas, la souris a été posée ailleurs par une autre app (pas de
    /// mouvement entre les deux) : elle n'est pas ramenée.
    static let sautMax: CGFloat = 600
    /// Temps où un curseur rendu compte encore : un grand saut reste alors un mouvement de la souris, l'événement
    /// annonçant aussi ce retour, et ne permettant plus d'en juger. Pas encore vu après ce temps, il ne viendra plus.
    static let suiteRetour: TimeInterval = 0.1
    /// Vitesses vers le mur (pt/s) qui le franchissent, de la force la plus faible à la plus forte (sans le mur
    /// complet). Traverser un écran d'un geste ordinaire dépasse déjà 5000 pt/s : un mur fort doit demander bien
    /// plus, un coup sec, sinon une souris simplement pressée le passe sans le vouloir.
    static let vitesses: ClosedRange<CGFloat> = 400 ... 60000
    /// Languette disparue au bout de la course : il ne reste que cette part de la force, un geste ordinaire passe.
    static let resteFin: CGFloat = 1 / 3

    /// Le panneau, son haut en `minY`.
    var corps: CGRect
    /// Vitesse (pt/s) qui franchit le mur de chaque côté : `nil` sans mur, l'infini pour un mur complet.
    var gauche: CGFloat?
    var droite: CGFloat?

    /// Vitesse qui franchit le mur pour une force de 0 (aucun mur, `nil`) à 1 (mur complet, l'infini), d'un geste
    /// lent à un geste très vif ; `fin` : languette disparue, le mur faiblit.
    static func seuil(force: CGFloat, fin: Bool = false) -> CGFloat? {
        guard force > 0 else { return nil }
        let reste = fin ? min(force, 1) * resteFin : force
        return reste >= 1 ? .infinity : vitesses.lowerBound * pow(vitesses.upperBound / vitesses.lowerBound, reste)
    }

    /// Où la souris reste si elle passe de `avant` à `point` à la vitesse horizontale `vitesse` (pt/s, positive
    /// vers la droite) ; `nil` si elle passe. Seule une souris partie du panneau est retenue : une souris qui arrive
    /// d'ailleurs à sa hauteur n'est pas attirée.
    func retenir(_ point: CGPoint, depuis avant: CGPoint, vitesse: CGFloat = 0) -> CGPoint? {
        guard point.y >= corps.minY, point.y <= corps.maxY, dedans(avant) else { return nil }
        if let gauche, point.x < corps.minX, -vitesse < gauche {
            return CGPoint(x: corps.minX + 1, y: point.y)
        }
        if let droite, point.x >= corps.maxX, vitesse < droite {
            return CGPoint(x: corps.maxX - 2, y: point.y)
        }
        return nil
    }

    /// Déplacement horizontal d'un mouvement, de la position `avant` de macOS à `point` ; `nil` : un saut, la souris
    /// posée ailleurs par une autre app. `annonce` : celui que l'événement annonce (nul pour un mouvement imité).
    /// `borne` : la position d'avant n'est pas sûre (mur à peine posé), et l'écart peut valoir bien plus que le
    /// mouvement : l'annonce le borne, sinon la souris paraîtrait plus vive qu'elle n'est, et passerait. Sinon, l'écart
    /// est exact, alors que l'annonce compte aussi le retour du curseur.
    /// `sautPossible` : faux juste après un curseur rendu.
    static func deplacement(
        de avant: CGPoint?,
        a point: CGPoint,
        annonce: CGVector,
        borne: Bool = false,
        sautPossible: Bool = true
    ) -> CGFloat? {
        guard let avant else { return annonce.dx }
        let dx = point.x - avant.x
        let parcours = hypot(dx, point.y - avant.y)
        if sautPossible, parcours > sautMax, hypot(annonce.dx, annonce.dy) < parcours / 2 {
            return nil
        }
        guard borne, annonce.dx != 0 else { return dx }
        // Annoncé en points entiers : un point d'écart n'est qu'un arrondi.
        return abs(dx) > abs(annonce.dx) + 1 ? annonce.dx : dx
    }

    /// La souris passe le mur avec force : de `avant`, sur le panneau, à `point`, au-delà d'un côté qui a un mur.
    func franchi(_ point: CGPoint, depuis avant: CGPoint) -> Bool {
        guard point.y >= corps.minY, point.y <= corps.maxY, dedans(avant) else { return false }
        return (gauche != nil && point.x < corps.minX) || (droite != nil && point.x >= corps.maxX)
    }

    private func dedans(_ point: CGPoint) -> Bool {
        point.x >= corps.minX && point.x < corps.maxX && point.y >= corps.minY && point.y <= corps.maxY
    }

    /// Ses côtés, pour le journal et `--diagnostic`.
    var cotes: String {
        func texte(_ nom: String, _ seuil: CGFloat?) -> String? {
            seuil.map { $0.isFinite ? "\(nom) \(Int($0.rounded())) pt/s" : "\(nom) complet" }
        }
        return [texte("gauche", gauche), texte("droite", droite)].compactMap(\.self).joined(separator: ", ")
    }
}

/// Ce que le mur a fait depuis le lancement, pour le journal et `--diagnostic`.
struct BilanMur: Equatable, Sendable {
    /// Mouvements retenus.
    var retenues = 0
    /// Fois où la souris l'a passé avec assez de force, et sa vitesse la dernière fois (pt/s).
    var passees = 0
    var vitessePassage: CGFloat = 0
    /// La plus vive des souris retenues par le mur posé en dernier (pt/s).
    var vitesseRetenue: CGFloat = 0

    /// Depuis `avant`, le mur posé : fois retenue et plus vive retenue, puis passage en force.
    func texte(depuis avant: BilanMur) -> String {
        var texte = "souris retenue \(retenues - avant.retenues) fois"
        if retenues > avant.retenues {
            texte += " (au plus \(Int(vitesseRetenue)) pt/s)"
        }
        if passees > avant.passees {
            texte += ", passée en force à \(Int(vitessePassage)) pt/s"
        }
        return texte
    }
}

/// Pose le mur sur le chemin de la souris, ou l'enlève.
@MainActor
protocol PoseurMurSouris: AnyObject {
    /// Pose `mur` (`nil` : l'enlève), la souris en `souris` (coordonnées du haut) ; vrai si le tap le tient, faux
    /// sans mur ou si macOS refuse le tap (rien n'arrête alors la souris).
    func poser(_ mur: MurSouris?, souris: CGPoint) -> Bool
    /// Le tap tient-il encore le mur posé ? Faux s'il a été perdu (port invalidé par macOS, tap coupé).
    var tient: Bool { get }
    /// La souris pousse contre le mur, son dernier mouvement retenu : macOS peut encore la donner au-delà, le temps
    /// que son curseur soit rendu.
    var pousse: Bool { get }
    var bilan: BilanMur { get }
    var ligneDiagnostic: String { get }
}

/// Le mur dans le flux des événements de la souris : un CGEventTap actif, placé avant les apps (et avant l'écoute de
/// la souris de Top Dock, `EcouteSouris`), arrête la souris qui le franchit avant que quiconque la voie de l'autre
/// côté. L'événement repart avec la position retenue, et le curseur y est rendu aussitôt (`RetourCurseur`) : aucune
/// fenêtre de l'autre écran ne reçoit la souris ni un clic, et le focus entre écrans ne la voit pas passer. Lancée
/// assez vite, la souris passe : l'événement repart tel quel, elle arrive où le geste l'envoie.
///
/// Ramenée après coup, sur le fil principal, la souris passait sur l'autre écran le temps de quelques images, puis
/// revenait, à chaque mouvement contre le bord : le focus sautait d'un écran à l'autre, et les barres avec lui.
///
/// Créé au premier mur et gardé ensuite, coupé sans mur : aucun rappel tant qu'il n'y en a pas. Perdu (port invalidé
/// par macOS, Accessibilité retirée puis rendue), il est recréé au mur suivant.
final class MurSourisSysteme: @unchecked Sendable {
    private let verrou = NSLock()
    private var mur: MurSouris?
    /// Dernière position vue par le tap, retenue comprise.
    private var avant: CGPoint?
    /// Position du curseur pour macOS au dernier événement vu, avant toute retenue (les curseurs rendus par Top Dock
    /// compris, vus dans l'ordre où macOS les applique) : le mouvement suivant part de là.
    private var vu: CGPoint?
    /// Poussée en cours : le dernier mouvement a été retenu, son curseur rendu peut encore arriver.
    private var poussee = false
    /// Quand un curseur a été rendu pour la dernière fois.
    private var dernierRetour: TimeInterval = -.infinity
    /// Curseurs rendus que le tap n'a pas encore vus passer.
    private var retoursEnRoute = 0
    /// Aucun mouvement vu depuis la pose : la souris a pu bouger, ou être ramenée sur le panneau, depuis qu'elle a
    /// été lue.
    private var premierMouvement = true
    private var compte = BilanMur()
    /// Vitesse de la souris, d'après ses mouvements réels (pas les curseurs rendus par Top Dock).
    private var elan = ElanSouris()
    /// Fois où macOS a coupé le tap faute de réponse à temps : il est aussitôt remis.
    private var coupures = 0
    private var fil: FilPort?
    private var actif = false
    private var refuse = false
    private let ramener: @Sendable (CGPoint) -> Void

    /// `ramener` : rend le curseur à la position retenue (les tests le remplacent).
    init(ramener: (@Sendable (CGPoint) -> Void)? = nil) {
        let retour = RetourCurseur()
        self.ramener = ramener ?? { retour.ramener($0) }
    }

    @MainActor
    func poser(_ mur: MurSouris?, souris: CGPoint) -> Bool {
        let port = armer(mur, souris: souris)
        guard mur != nil else {
            if let port {
                activer(port, false)
            }
            return false
        }
        if let port, CFMachPortIsValid(port) {
            if !verrou.withLock({ actif }) {
                activer(port, true)
            }
            return true
        }
        // Port invalidé par macOS : le fil est arrêté, un nouveau tap est demandé.
        if let ancien = verrou.withLock({ () -> FilPort? in
            defer { fil = nil }
            return fil
        }) {
            ancien.fermer()
        }
        guard let port = ouvrir() else { return false }
        activer(port, true)
        return true
    }

    /// Active ou coupe le tap ; coupé, un rappel qui le remettait en marche (après une coupure de macOS) le recoupe.
    private func activer(_ port: CFMachPort, _ actif: Bool) {
        verrou.withLock { self.actif = actif }
        CGEvent.tapEnable(tap: port, enable: actif)
    }

    /// Le mur que suivent les rappels du tap, sans toucher au tap (les tests s'en servent seuls) : posé, la souris
    /// part de `souris` ; déplacé, elle part de la dernière position vue. Rend le port du tap s'il est ouvert.
    @discardableResult
    func armer(_ mur: MurSouris?, souris: CGPoint) -> CFMachPort? {
        verrou.withLock {
            if self.mur == nil || mur == nil {
                avant = mur == nil ? nil : souris
                // Sans mur, le tap ne voyait plus rien : la dernière position vue ne dit plus d'où part la souris.
                vu = avant
                poussee = false
                dernierRetour = -.infinity
                retoursEnRoute = 0
                premierMouvement = true
                elan = ElanSouris()
                compte.vitesseRetenue = mur == nil ? compte.vitesseRetenue : 0
            }
            self.mur = mur
            return fil?.port
        }
    }

    var tient: Bool {
        guard let port = verrou.withLock({ mur == nil ? nil : fil?.port }) else { return false }
        return CFMachPortIsValid(port) && CGEvent.tapIsEnabled(tap: port)
    }

    var pousse: Bool {
        verrou.withLock { poussee }
    }

    var bilan: BilanMur {
        verrou.withLock { compte }
    }

    var ligneDiagnostic: String {
        let (mur, compte, coupures, ouvert, refuse) = verrou.withLock {
            (mur, compte, coupures, fil != nil, refuse)
        }
        let etat = refuse ? "tap REFUSÉ (souris ramenée après coup)" : ouvert ? "tap" : "pas encore posé"
        let pose = mur.map { "posé à \($0.cotes)" } ?? "aucun"
        let passage = compte.passees > 0 ? " (dernière à \(Int(compte.vitessePassage)) pt/s)" : ""
        return "Mur des aperçus : \(pose), \(etat), souris retenue \(compte.retenues) fois, "
            + "passée en force \(compte.passees) fois\(passage), tap coupé par macOS \(coupures) fois"
    }

    /// Le tap, en tête de la session : avant les apps (la fenêtre qui reçoit l'événement est choisie après lui) et
    /// avant l'écoute de Top Dock. Créé coupé : il n'agit qu'une fois sur son fil. `nil` si macOS le refuse ; un mur
    /// suivant redemande (l'Accessibilité peut avoir été donnée entre-temps).
    @MainActor
    private func ouvrir() -> CFMachPort? {
        let types: [CGEventType] = [
            .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
            .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp,
        ]
        let masque = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: masque,
            callback: rappelMurSouris,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        )
        if let port {
            CGEvent.tapEnable(tap: port, enable: false)
        }
        // Le mur est retenu par le fil jusqu'à sa fin : aucun rappel ne peut le voir libéré.
        guard let port, let fil = FilPort(port: port, retenu: self, nom: "Top Dock — mur des aperçus") else {
            verrou.withLock { refuse = true }
            return nil
        }
        verrou.withLock {
            self.fil = fil
            refuse = false
        }
        return port
    }

    /// Appelé sur le fil du tap pour chaque événement de la souris : la position où il repart, `nil` s'il passe tel
    /// quel. Un mouvement retenu rend aussi le curseur ; un clic retenu (curseur pas encore rendu) vise le panneau.
    /// `instant` : en secondes ; `annonce` : déplacement annoncé par l'événement ; `propre` : posté par Top Dock (un
    /// curseur rendu).
    func recevoir(
        _ type: CGEventType,
        _ point: CGPoint,
        instant: TimeInterval = 0,
        annonce: CGVector = .zero,
        propre: Bool = false
    ) -> CGPoint? {
        switch type {
        case .mouseMoved:
            let rendu = verrou.withLock {
                let rendu = bouger(point, instant: instant, annonce: annonce, propre: propre)
                if rendu != nil {
                    retoursEnRoute += 1
                    dernierRetour = instant
                }
                return rendu
            }
            if let rendu {
                ramener(rendu)
            }
            return rendu
        case .leftMouseDown, .leftMouseUp, .otherMouseDown, .otherMouseUp, .rightMouseDown, .rightMouseUp:
            return verrou.withLock {
                let saute = MurSouris.deplacement(de: vu, a: point, annonce: .zero) == nil
                vu = point
                guard let mur, !saute else {
                    avant = point
                    return nil
                }
                let retenu = avant.flatMap { mur.retenir(point, depuis: $0) }
                avant = retenu ?? point
                return retenu
            }
        case .leftMouseDragged, .otherMouseDragged, .rightMouseDragged:
            // Un bouton enfoncé passe : la souris suivie, pour ne pas la ramener ensuite d'où elle est partie.
            verrou.withLock {
                vu = point
                avant = point
                poussee = false
            }
            return nil
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // Coupé par Top Dock lui-même, le tap reçoit aussi `tapDisabledByUserInput` : seul le délai compte.
            remettre(compter: type == .tapDisabledByTimeout)
            return nil
        default:
            return nil
        }
    }

    /// Un mouvement, sous le verrou : où il repart et où rendre le curseur, `nil` s'il passe tel quel. Sa vitesse est
    /// celle que la souris a vraiment : depuis la position où macOS l'avait, pas depuis la position retenue que les
    /// apps ont vue.
    private func bouger(_ point: CGPoint, instant: TimeInterval, annonce: CGVector, propre: Bool) -> CGPoint? {
        let precedent = vu
        vu = point
        // Un curseur rendu : seule sa position compte, déjà retenue.
        guard !propre else {
            retoursEnRoute = max(0, retoursEnRoute - 1)
            return nil
        }
        let retourRecent = instant - dernierRetour <= MurSouris.suiteRetour
        if !retourRecent {
            retoursEnRoute = 0
        }
        let borne = premierMouvement
        premierMouvement = false
        let deplacement = MurSouris.deplacement(
            de: precedent,
            a: point,
            annonce: annonce,
            borne: borne,
            sautPossible: !retourRecent
        )
        elan.noter(dx: deplacement ?? 0, a: instant)
        guard let mur, let depart = avant, let deplacement else {
            avant = point
            poussee = false
            return nil
        }
        // Tant que macOS n'a pas pris le curseur rendu, il compte la souris plus loin qu'elle n'est, de tout ce que le
        // mur a retenu : elle part d'où elle a été laissée, de ce seul mouvement, sinon elle sauterait d'autant.
        let decalee = poussee || retoursEnRoute > 0
        let vise = decalee
            ? CGPoint(x: depart.x + deplacement, y: depart.y + point.y - (precedent ?? depart).y)
            : point
        let vitesse = elan.vitesse(a: instant)
        if let retenu = mur.retenir(vise, depuis: depart, vitesse: vitesse) {
            avant = retenu
            poussee = true
            compte.retenues += 1
            compte.vitesseRetenue = max(compte.vitesseRetenue, abs(vitesse))
            return retenu
        }
        avant = vise
        poussee = false
        if mur.franchi(vise, depuis: depart) {
            compte.passees += 1
            compte.vitessePassage = abs(vitesse)
        }
        // Libérée juste après une retenue (passée en force, ou repartie vers le panneau), elle pourrait être ramenée au
        // mur par le curseur rendu, s'il arrive après ce mouvement : elle est rendue là où elle va.
        return decalee ? vise : nil
    }

    /// Tap coupé par macOS : remis s'il doit l'être, puis recoupé si le mur a été retiré entre-temps.
    private func remettre(compter: Bool) {
        guard let port = verrou.withLock({ () -> CFMachPort? in
            if compter {
                coupures += 1
            }
            // Le tap n'a pas vu arriver les curseurs rendus pendant la coupure.
            retoursEnRoute = 0
            return actif ? fil?.port : nil
        }) else {
            return
        }
        CGEvent.tapEnable(tap: port, enable: true)
        if !verrou.withLock({ actif }) {
            CGEvent.tapEnable(tap: port, enable: false)
        }
    }
}

/// Appelé par macOS sur le fil du mur pour chaque événement de la souris : franchi, l'événement repart à la position
/// retenue.
private func rappelMurSouris(
    _: CGEventTapProxy,
    type: CGEventType,
    evenement: CGEvent,
    reference: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let reference else { return Unmanaged.passUnretained(evenement) }
    let mur = Unmanaged<MurSourisSysteme>.fromOpaque(reference).takeUnretainedValue()
    let propre = evenement.getIntegerValueField(.eventSourceUnixProcessID) == Int64(getpid())
    let annonce = CGVector(
        dx: evenement.getDoubleValueField(.mouseEventDeltaX),
        dy: evenement.getDoubleValueField(.mouseEventDeltaY)
    )
    let instant = InstantEvenement.secondes(evenement.timestamp, maintenant: ProcessInfo.processInfo.systemUptime)
    if let retenu = mur.recevoir(type, evenement.location, instant: instant, annonce: annonce, propre: propre) {
        evenement.location = retenu
    }
    return Unmanaged.passUnretained(evenement)
}

/// Hors de la déclaration de la classe : son fil de tap n'est pas celui de l'interface.
extension MurSourisSysteme: PoseurMurSouris {}
