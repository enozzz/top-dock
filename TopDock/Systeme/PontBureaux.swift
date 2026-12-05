import CoreGraphics
import Foundation
import ObjectiveC

/// Créer, fermer et ranger les bureaux sans ouvrir Mission Control, par le pont de SkyLight (macOS 26.4 et
/// plus), comme l'envoi des fenêtres (`PontSkyLight`).
protocol PontBureaux: Sendable {
    /// Les opérations existent sur ce macOS, avec les signatures attendues.
    var disponible: Bool { get }
    /// Pourquoi le pont manque (ligne de diagnostic), `nil` s'il est là.
    var indisponibilite: String? { get }
    /// La création rend le bureau créé (par la méthode du pont) ; faux par le repli, dont la réponse n'est pas
    /// lue.
    var creationRendLeBureau: Bool { get }
    /// Le rangement (facultatif) existe aussi sur ce macOS.
    var rangementDisponible: Bool { get }
    /// Crée un bureau à la fin de ceux de l'écran `ecran` (identifiant des bureaux de l'écran, « Main »
    /// quand les écrans partagent les mêmes bureaux) ; rend le bureau que macOS dit avoir créé, `nil` s'il
    /// n'en dit rien. Attend la réponse du système (quelques millisecondes) : par `FilePont`, jamais sur le
    /// fil principal.
    func creer(ecran: String) -> UInt64?
    /// Demande la fermeture du bureau (asynchrone côté macOS, qui envoie ses fenêtres sur le bureau affiché
    /// de son écran) ; faux si la demande n'a pas pu être faite.
    func fermer(_ bureau: UInt64) -> Bool
    /// Demande que le bureau passe au rang `rang` (à partir de 0) parmi les bureaux de l'écran `ecran`
    /// (asynchrone côté macOS) ; faux si la demande n'a pas pu être faite.
    func deplacer(_ bureau: UInt64, ecran: String, rang: Int) -> Bool
}

/// Les opérations `SLSBridgedSpaceCreateOperation`, `SLSBridgedSpaceDestroyOperation` et
/// `SLSBridgedMoveManagedSpaceToDisplayIndexOperation` du pont, exécutées comme l'envoi des fenêtres
/// (`RuntimePont` : méthode `performWithWMBridgeDelegate`, sinon fonction interne de SkyLight). Une version
/// de macOS qui retire ou change la création ou la fermeture rend `disponible` faux, sans plantage ni appel ;
/// le rangement est facultatif (sans lui, les bureaux ne se rangent pas). Une version qui refuse le pont aux apps
/// tierces accepte les demandes sans rien faire : l'appelant le constate en relisant les bureaux
/// (`GestionParPont`). Seule une app (un processus avec `NSApplication`) est servie : un outil en ligne de
/// commande sans elle reçoit `nil` à la création, sans que rien ne soit créé.
struct PontBureauxSkyLight: PontBureaux {
    var disponible: Bool {
        Self.resolution.disponible
    }

    var indisponibilite: String? {
        Self.resolution.raison?.rawValue
    }

    var creationRendLeBureau: Bool {
        guard case let .success(resolution) = Self.resolution else { return false }
        return resolution.creationRendLeBureau
    }

    var rangementDisponible: Bool {
        guard case let .success(resolution) = Self.resolution else { return false }
        return resolution.rangementDisponible
    }

    func creer(ecran: String) -> UInt64? {
        guard case let .success(resolution) = Self.resolution else { return nil }
        return resolution.creer(ecran: ecran)
    }

    func fermer(_ bureau: UInt64) -> Bool {
        guard case let .success(resolution) = Self.resolution else { return false }
        return resolution.fermer(bureau)
    }

    func deplacer(_ bureau: UInt64, ecran: String, rang: Int) -> Bool {
        guard case let .success(resolution) = Self.resolution, let index = UInt32(exactly: rang) else { return false }
        return resolution.deplacer(bureau, ecran: ecran, index: index)
    }

    /// Résolue au premier usage, puis gardée.
    private static let resolution = ResolutionPontBureaux.resoudre()
}

/// Les points d'entrée des opérations sur les bureaux, résolus une fois. Immuable après sa création :
/// partageable entre fils.
final class ResolutionPontBureaux: @unchecked Sendable {
    private typealias InitCreation = @convention(c) (UnsafeMutableRawPointer, Selector, UInt32, CFDictionary)
        -> UnsafeMutableRawPointer?
    private typealias InitFermeture = @convention(c) (UnsafeMutableRawPointer, Selector, UInt64)
        -> UnsafeMutableRawPointer?
    private typealias InitDeplacement = @convention(c) (UnsafeMutableRawPointer, Selector, UInt64, CFString, UInt32)
        -> UnsafeMutableRawPointer?
    private typealias LireBureau = @convention(c) (UnsafeMutableRawPointer, Selector) -> UInt64

    /// Création : synchrone, elle rend un résultat qui porte le bureau créé. Options, puis valeurs
    /// (`type` 0 : un bureau ordinaire ; `Display Identifier` : l'écran).
    static let creation = RuntimePont.Operation(
        classe: "SLSBridgedSpaceCreateOperation",
        base: RuntimePont.baseSynchrone,
        initialiseur: "initWithOptions:values:",
        signature: "@28@0:8I16@20"
    )
    /// Fermeture : le bureau (entier 64 bits non signé).
    static let fermeture = RuntimePont.Operation(
        classe: "SLSBridgedSpaceDestroyOperation",
        base: RuntimePont.baseAsynchrone,
        initialiseur: "initWithSpaceID:",
        signature: "@24@0:8Q16"
    )
    /// Déplacement : le bureau, l'écran (chaîne), puis le rang voulu (entier 32 bits non signé).
    static let deplacement = RuntimePont.Operation(
        classe: "SLSBridgedMoveManagedSpaceToDisplayIndexOperation",
        base: RuntimePont.baseAsynchrone,
        initialiseur: "initWithSpaceID:displayIdentifier:index:",
        signature: "@36@0:8Q16@24I32"
    )
    /// Résultat d'une création, et sa propriété qui dit le bureau créé.
    static let classeResultat = "SLSBridgedWindowManagementOperationSpaceIDResult"
    static let lectureBureau = "spaceID"
    static let signatureLecture = "Q16@0:8"

    private let creation: RuntimePont.Points
    private let fermeture: RuntimePont.Points
    /// Facultatif : son absence ne retire ni la création ni la fermeture.
    private let deplacement: RuntimePont.Points?
    private let classeResultat: AnyClass
    private let lire: LireBureau
    private let synchrone: RuntimePont.ExecutionSynchrone
    private let asynchrone: RuntimePont.ExecutionAsynchrone

    private init() throws(RaisonPont) {
        RuntimePont.charger()
        creation = try RuntimePont.points(Self.creation).get()
        fermeture = try RuntimePont.points(Self.fermeture).get()
        deplacement = try? RuntimePont.points(Self.deplacement).get()
        let sel = sel_registerName(Self.lectureBureau)
        guard let resultat = objc_getClass(Self.classeResultat) as? AnyClass,
              RuntimePont.signature(resultat, sel) == Self.signatureLecture,
              let lire = class_getMethodImplementation(resultat, sel)
        else {
            throw .classe
        }
        classeResultat = resultat
        self.lire = unsafeBitCast(lire, to: LireBureau.self)
        guard let synchrone = RuntimePont.executionSynchrone(creation),
              let asynchrone = RuntimePont.executionAsynchrone(fermeture)
        else {
            throw .execution
        }
        self.synchrone = synchrone
        self.asynchrone = asynchrone
    }

    static func resoudre() -> Result<ResolutionPontBureaux, RaisonPont> {
        do throws(RaisonPont) {
            return try .success(ResolutionPontBureaux())
        } catch {
            return .failure(error)
        }
    }

    // MARK: - Opérations

    var creationRendLeBureau: Bool {
        if case .methode = synchrone {
            true
        } else {
            false
        }
    }

    func creer(ecran: String) -> UInt64? {
        let valeurs = ["type": NSNumber(value: 0), "Display Identifier": ecran as NSString] as CFDictionary
        let initialiser = unsafeBitCast(creation.initialiser, to: InitCreation.self)
        // Le résultat n'est pas retenu pour l'appelant (rendu à la réserve d'autorelease) : lu avant qu'elle se
        // vide, l'opération rendue avant aussi.
        return autoreleasepool {
            guard let operation = creation.instance({ initialiser($0, $1, 0, valeurs) }) else { return nil }
            defer { Unmanaged<AnyObject>.fromOpaque(operation).release() }
            guard let resultat = synchrone.executer(operation),
                  let classe = object_getClass(Unmanaged<AnyObject>.fromOpaque(resultat).takeUnretainedValue()),
                  RuntimePont.descend(classe, de: classeResultat)
            else {
                return nil
            }
            let bureau = lire(resultat, sel_registerName(Self.lectureBureau))
            return bureau == 0 ? nil : bureau
        }
    }

    func fermer(_ bureau: UInt64) -> Bool {
        let initialiser = unsafeBitCast(fermeture.initialiser, to: InitFermeture.self)
        return executer(fermeture) { initialiser($0, $1, bureau) }
    }

    var rangementDisponible: Bool {
        deplacement != nil
    }

    func deplacer(_ bureau: UInt64, ecran: String, index: UInt32) -> Bool {
        guard let deplacement else { return false }
        let initialiser = unsafeBitCast(deplacement.initialiser, to: InitDeplacement.self)
        return executer(deplacement) { initialiser($0, $1, bureau, ecran as CFString, index) }
    }

    /// Opération asynchrone : allouée, initialisée, exécutée, puis rendue (SkyLight la garde le temps qu'il
    /// lui faut).
    private func executer(
        _ points: RuntimePont.Points,
        _ initialiser: (UnsafeMutableRawPointer, Selector) -> UnsafeMutableRawPointer?
    ) -> Bool {
        autoreleasepool {
            guard let operation = points.instance(initialiser) else { return false }
            asynchrone.executer(operation)
            Unmanaged<AnyObject>.fromOpaque(operation).release()
            return true
        }
    }
}

// MARK: - File des appels

/// Les appels au pont des bureaux, l'un après l'autre sur une file à part : un appel que macOS fait attendre
/// (gestionnaire de fenêtres occupé ou relancé) n'occupe aucun fil des tâches, et n'est attendu que le délai
/// donné ; ceux qui attendent derrière lui sont abandonnés à leur délai. L'un après l'autre aussi parce que
/// SkyLight prépare sa voie de repli au premier appel, sans verrou.
enum FilePont {
    private static let file = DispatchQueue(label: "io.github.enozzz.topdock.pont-bureaux", qos: .userInitiated)

    /// La réponse de `appel`, `nil` s'il n'est pas revenu dans `delai` (il peut encore aboutir).
    static func executer<T: Sendable>(delai: Duration, _ appel: @escaping @Sendable () -> T) async -> T? {
        let reponse = ReponseUnique<T>()
        let nanosecondes = Int((delai / .nanoseconds(1)).rounded(.up))
        return await withCheckedContinuation { continuation in
            reponse.attendre(continuation)
            let auDelai = DispatchWorkItem { reponse.rendre(nil) }
            reponse.armer(auDelai)
            file.async {
                // Resté derrière un appel bloqué jusqu'à son délai : abandonné, jamais lancé plus tard (une
                // création que l'on a dite en échec ne doit pas avoir lieu).
                guard reponse.enAttente else { return }
                reponse.rendre(appel())
            }
            DispatchQueue.global(qos: .userInitiated)
                .asyncAfter(deadline: .now() + .nanoseconds(nanosecondes), execute: auDelai)
        }
    }
}

/// La première de deux réponses (l'appel ou le délai) reprend l'attente et désarme le délai ; l'autre est
/// ignorée.
private final class ReponseUnique<T: Sendable>: @unchecked Sendable {
    private let verrou = NSLock()
    private var continuation: CheckedContinuation<T?, Never>?
    private var delai: DispatchWorkItem?

    func attendre(_ continuation: CheckedContinuation<T?, Never>) {
        verrou.withLock { self.continuation = continuation }
    }

    /// Le délai, annulé dès la première réponse.
    func armer(_ delai: DispatchWorkItem) {
        verrou.withLock { self.delai = delai }
    }

    /// Personne n'a encore répondu.
    var enAttente: Bool {
        verrou.withLock { continuation != nil }
    }

    func rendre(_ valeur: T?) {
        let (continuation, delai) = verrou.withLock {
            let enCours = (self.continuation, self.delai)
            self.continuation = nil
            self.delai = nil
            return enCours
        }
        delai?.cancel()
        continuation?.resume(returning: valeur)
    }
}
