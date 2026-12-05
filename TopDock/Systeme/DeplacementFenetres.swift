import CoreGraphics
import Foundation
import MachO
import ObjectiveC

/// Envoie des fenêtres (de n'importe quelle app) sur un autre bureau, sans changer le bureau affiché.
protocol DeplacementFenetres: Sendable {
    /// Ce macOS sait le faire. Faux : ni cible de dépôt sur une autre pastille, ni menu « Déplacer vers ».
    var disponible: Bool { get }
    /// Pourquoi l'envoi n'est pas possible (ligne de diagnostic), `nil` s'il l'est.
    var indisponibilite: String? { get }
    /// Envoie les fenêtres sur `bureau`, puis attend que macOS les y dise ; le bilan dit lesquelles y sont.
    func deplacer(_ fenetres: [CGWindowID], vers bureau: UInt64) async -> BilanDeplacement
}

extension DeplacementFenetres {
    var indisponibilite: String? {
        disponible ? nil : "pont introuvable"
    }
}

/// Ce qu'un envoi a donné, fenêtre par fenêtre.
struct BilanDeplacement: Equatable, Sendable {
    /// Arrivées sur le bureau visé (et parties de leur bureau).
    var deplacees: [CGWindowID] = []
    /// Déjà sur ce bureau seulement : rien à faire.
    var dejaLa: [CGWindowID] = []
    /// Pas envoyées : sur plusieurs bureaux (« Tous les bureaux »), sur aucun (fermée), en plein écran, ou
    /// vers un bureau qui n'est pas un bureau ordinaire. Une fenêtre réduite, que macOS rattache encore à
    /// son bureau, n'est pas proposée par la barre.
    var ecartees: [CGWindowID] = []
    /// Envoyées, mais pas vues sur le bureau visé à temps : elles n'ont pas bougé, ou macOS a refusé.
    var echouees: [CGWindowID] = []
    /// Envoyées, encore en route quand l'attente a été interrompue (barres masquées, app qui quitte) :
    /// ni arrivées, ni en échec.
    var enRoute: [CGWindowID] = []
    /// Cet envoi a coupé l'envoi pour la session : macOS ignore les demandes (`Disjoncteur`).
    var coupe = false

    /// Chaque fenêtre demandée est sur le bureau visé.
    var complet: Bool {
        ecartees.isEmpty && echouees.isEmpty && enRoute.isEmpty
    }

    /// Fenêtres qui ne sont pas sur le bureau visé (hors celles encore en route).
    var restees: Int {
        ecartees.count + echouees.count
    }
}

/// La demande elle-même, à macOS (remplacée dans les tests).
protocol PontDeplacement: Sendable {
    var disponible: Bool { get }
    /// Pourquoi le pont manque (ligne de diagnostic), `nil` s'il est là.
    var indisponibilite: String? { get }
    /// Demande l'envoi (asynchrone côté macOS) ; faux si la demande n'a pas pu être faite.
    func demander(_ fenetres: [CGWindowID], vers bureau: UInt64) -> Bool
}

extension PontDeplacement {
    var indisponibilite: String? {
        disponible ? nil : "pont introuvable"
    }
}

/// Envoi par le pont de SkyLight (`PontSkyLight`), confirmé par la lecture des bureaux de chaque fenêtre :
/// la demande ne rend rien d'utile, seule la lecture dit si la fenêtre est arrivée (et partie de son
/// bureau : y être aussi en serait une copie, pas un envoi).
struct DeplacementParPont: DeplacementFenetres {
    let pont: PontDeplacement
    let espaces: SourceEspaces
    /// Coupe l'envoi quand macOS ignore les demandes.
    let disjoncteur = Disjoncteur()
    /// Attente entre deux lectures (pilotée dans les tests).
    var attendre: @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    /// Une fenêtre pas vue sur le bureau visé au-delà de ce délai a échoué.
    var delaiConfirmation: Duration = .milliseconds(500)
    var pas: Duration = .milliseconds(10)

    static func systeme(espaces: SourceEspaces) -> DeplacementParPont {
        DeplacementParPont(pont: PontSkyLight(), espaces: espaces)
    }

    var disponible: Bool {
        pont.disponible && !disjoncteur.coupe
    }

    var indisponibilite: String? {
        if let raison = pont.indisponibilite {
            return raison
        }
        return disjoncteur.coupe ? "demandes sans effet, refusées par macOS" : nil
    }

    func deplacer(_ fenetres: [CGWindowID], vers bureau: UInt64) async -> BilanDeplacement {
        var bilan = BilanDeplacement()
        var aEnvoyer: [CGWindowID] = []
        // Seulement d'un bureau numéroté de Mission Control vers un autre : une fenêtre en plein écran a son
        // propre bureau, qu'elle ne quitte pas ainsi.
        let ordinaires = Set(espaces.lire().flatMap(\.numerotes).map(\.id))
        for fenetre in Self.sansDoublons(fenetres) {
            let bureaux = espaces.bureaux(deLaFenetre: fenetre)
            if bureaux == [bureau] {
                bilan.dejaLa.append(fenetre)
            } else if bureaux.count == 1, let depart = bureaux.first, ordinaires.contains(depart),
                      ordinaires.contains(bureau)
            {
                aEnvoyer.append(fenetre)
            } else {
                bilan.ecartees.append(fenetre)
            }
        }
        guard !aEnvoyer.isEmpty, disponible else {
            bilan.echouees = aEnvoyer
            return bilan
        }
        guard pont.demander(aEnvoyer, vers: bureau) else {
            bilan.echouees = aEnvoyer
            bilan.coupe = disjoncteur.noter(arrivees: 0)
            return bilan
        }
        var attendues = aEnvoyer
        var ecoule = Duration.zero
        var interrompu = false
        while true {
            let arrivees = attendues.filter { espaces.bureaux(deLaFenetre: $0) == [bureau] }
            bilan.deplacees += arrivees
            attendues.removeAll { arrivees.contains($0) }
            guard !attendues.isEmpty, ecoule < delaiConfirmation else { break }
            // Interrompue (barres masquées, app qui quitte) : l'attente s'arrête après cette dernière lecture.
            guard !Task.isCancelled else {
                interrompu = true
                break
            }
            await attendre(pas)
            ecoule += pas
        }
        if interrompu {
            bilan.enRoute = attendues
        } else {
            bilan.echouees = attendues
            bilan.coupe = disjoncteur.noter(arrivees: bilan.deplacees.count)
        }
        // Dans l'ordre demandé, quel que soit l'ordre d'arrivée.
        bilan.deplacees.sort { aEnvoyer.firstIndex(of: $0) ?? 0 < aEnvoyer.firstIndex(of: $1) ?? 0 }
        return bilan
    }

    private static func sansDoublons(_ fenetres: [CGWindowID]) -> [CGWindowID] {
        var vues = Set<CGWindowID>()
        return fenetres.filter { vues.insert($0).inserted }
    }
}

/// Coupe l'envoi pour la session quand macOS ignore les demandes : une version qui refuse le pont aux
/// apps tierces accepte la demande sans rien faire. `seuil` envois de suite sans aucune arrivée suffisent ;
/// une seule arrivée remet le compte à zéro. Partagé entre fils.
final class Disjoncteur: @unchecked Sendable {
    static let seuil = 2
    private let verrou = NSLock()
    private var echecs = 0
    private var _coupe = false

    var coupe: Bool {
        verrou.withLock { _coupe }
    }

    /// Un envoi demandé vient de finir avec `arrivees` fenêtres arrivées. Vrai s'il vient de couper.
    func noter(arrivees: Int) -> Bool {
        verrou.withLock {
            guard !_coupe else { return false }
            echecs = arrivees == 0 ? echecs + 1 : 0
            _coupe = echecs >= Self.seuil
            return _coupe
        }
    }

    /// Remet le pont en jeu (« Réessayer » des Préférences).
    func rearmer() {
        verrou.withLock {
            echecs = 0
            _coupe = false
        }
    }
}

// MARK: - Pont de SkyLight

/// Depuis macOS 26.4, SkyLight confie les opérations sur les bureaux au gestionnaire de fenêtres du
/// système par un « pont » : une opération `SLSBridgedMoveWindowsToManagedSpaceOperation` (fenêtres,
/// bureau), exécutée par SkyLight. Le système fait lui-même l'envoi, ce que la protection de l'intégrité du
/// système (SIP) n'empêche pas, contrairement à l'ancienne fonction `SLSMoveWindowsToManagedSpace` (sans
/// effet depuis macOS 14.5). Adapté de WhichSpace (`WindowSpaceMove.c`, github.com/gechr/WhichSpace),
/// © 2015 George Christou, licence MIT.
///
/// L'opération est exécutée par sa méthode `performWithWMBridgeDelegate` ; à défaut, par la fonction
/// interne de SkyLight qui fait de même, cherchée dans sa table des symboles chargée en mémoire. Chaque
/// point d'entrée est vérifié (classe, parenté, signature) : une version de macOS qui en retire ou en change
/// un rend `disponible` faux, sans plantage ni appel. Une version qui refuse le pont aux apps tierces
/// l'accepte sans rien faire : `Disjoncteur`.
struct PontSkyLight: PontDeplacement {
    var disponible: Bool {
        Self.resolution.disponible
    }

    var indisponibilite: String? {
        Self.resolution.raison?.rawValue
    }

    func demander(_ fenetres: [CGWindowID], vers bureau: UInt64) -> Bool {
        guard case let .success(resolution) = Self.resolution, !fenetres.isEmpty else { return false }
        return resolution.demander(fenetres, vers: bureau)
    }

    /// Résolue au premier usage (moins d'une milliseconde), puis gardée.
    private static let resolution = ResolutionPont.resoudre()
}

/// Ce qui manque au pont (ligne de diagnostic).
enum RaisonPont: String, Error {
    case classe = "classe de l'opération introuvable"
    case initialiseur = "initialiseur absent ou inattendu"
    case execution = "exécution introuvable"
}

extension Result where Failure == RaisonPont {
    var disponible: Bool {
        if case .success = self {
            true
        } else {
            false
        }
    }

    var raison: RaisonPont? {
        if case let .failure(raison) = self {
            raison
        } else {
            nil
        }
    }
}

/// Les points d'entrée du pont, résolus une fois (`RuntimePont`). Immuable après sa création : partageable
/// entre fils.
final class ResolutionPont: @unchecked Sendable {
    private typealias Initialiser = @convention(c) (UnsafeMutableRawPointer, Selector, CFArray, UInt64)
        -> UnsafeMutableRawPointer?

    static let classe = "SLSBridgedMoveWindowsToManagedSpaceOperation"
    /// Fenêtres (tableau, un objet), puis bureau (entier 64 bits non signé).
    static let operation = RuntimePont.Operation(
        classe: classe,
        base: RuntimePont.baseAsynchrone,
        initialiseur: "initWithWindows:spaceID:",
        signature: "@32@0:8@16Q24"
    )

    private let points: RuntimePont.Points
    private let execution: RuntimePont.ExecutionAsynchrone

    private init(points: RuntimePont.Points, execution: RuntimePont.ExecutionAsynchrone) {
        self.points = points
        self.execution = execution
    }

    static func resoudre() -> Result<ResolutionPont, RaisonPont> {
        RuntimePont.charger()
        switch RuntimePont.points(operation) {
        case let .failure(raison):
            return .failure(raison)
        case let .success(points):
            guard let execution = RuntimePont.executionAsynchrone(points) else { return .failure(.execution) }
            return .success(ResolutionPont(points: points, execution: execution))
        }
    }

    /// La fonction interne, repli de la méthode, cherchée dans l'image de SkyLight.
    static func fonctionInterne() -> UnsafeMutableRawPointer? {
        guard case let .success(points) = RuntimePont.points(operation) else { return nil }
        return SymboleLocal.chercher(RuntimePont.symboleAsynchrone, dansImageDe: points.adresseImage)
    }

    func demander(_ fenetres: [CGWindowID], vers bureau: UInt64) -> Bool {
        // Numéros de fenêtres en entiers 32 bits signés, comme les attend le serveur de fenêtres.
        let liste = fenetres.map { NSNumber(value: Int32(bitPattern: $0)) } as CFArray
        let initialiser = unsafeBitCast(points.initialiser, to: Initialiser.self)
        return autoreleasepool {
            guard let operation = points.instance({ initialiser($0, $1, liste, bureau) }) else { return false }
            execution.executer(operation)
            Unmanaged<AnyObject>.fromOpaque(operation).release()
            return true
        }
    }
}

/// Recherche d'un symbole local (non exporté, invisible à `dlsym`) dans la table des symboles d'une image
/// chargée. Chaque lecture est bornée, et l'adresse rendue tombe dans le `__TEXT` de l'image : une
/// disposition inattendue rend `nil`, jamais une lecture hors de l'image ni un appel ailleurs.
enum SymboleLocal {
    /// Dans l'image qui contient `adresse` (une fonction de cette image).
    static func chercher(_ nom: String, dansImageDe adresse: UnsafeRawPointer) -> UnsafeMutableRawPointer? {
        var info = Dl_info()
        guard dladdr(adresse, &info) != 0, let base = info.dli_fbase else { return nil }
        return chercher(nom) { $0 == UnsafeRawPointer(base) }
    }

    /// Dans l'image dont le chemin finit par `suffixe`.
    static func chercher(_ nom: String, dansImage suffixe: String) -> UnsafeMutableRawPointer? {
        chercher(nom) { _ in false } chemin: { $0.hasSuffix(suffixe) }
    }

    private static func chercher(
        _ nom: String,
        entete voulue: (UnsafeRawPointer) -> Bool,
        chemin: (String) -> Bool = { _ in false }
    ) -> UnsafeMutableRawPointer? {
        // Un pointeur de fonction nu ne s'appelle pas sur arm64e (il y doit être signé).
        #if _ptrauth(_arm64e)
            return nil
        #else
            for rang in 0 ..< _dyld_image_count() {
                guard let entete = _dyld_get_image_header(rang) else { continue }
                let nomImage = _dyld_get_image_name(rang).map { String(cString: $0) } ?? ""
                guard voulue(UnsafeRawPointer(entete)) || chemin(nomImage) else { continue }
                return chercher(nom, entete: entete, glissement: _dyld_get_image_vmaddr_slide(rang))
            }
            return nil
        #endif
    }

    private static func chercher(
        _ nom: String,
        entete: UnsafePointer<mach_header>,
        glissement: Int
    ) -> UnsafeMutableRawPointer? {
        let brut = UnsafeRawPointer(entete)
        guard entete.pointee.magic == MH_MAGIC_64 else { return nil }
        let entete64 = brut.load(as: mach_header_64.self)
        guard let lues = commandes(brut, entete: entete64) else { return nil }
        let (linkedit, texte, symtab) = (lues.linkedit, lues.texte, lues.symtab)
        // Adresses de __LINKEDIT une fois chargée, glissement compris (signé).
        let debutLinkedit = Int(bitPattern: UInt(linkedit.vmaddr)) &+ glissement
        guard debutLinkedit > 0, UInt64(debutLinkedit) >= linkedit.fileoff,
              linkedit.vmsize < UInt64(Int.max), linkedit.fileoff < UInt64(Int.max),
              texte.vmsize < UInt64(Int.max)
        else {
            return nil
        }
        let finLinkedit = debutLinkedit + Int(linkedit.vmsize)
        let base = debutLinkedit - Int(linkedit.fileoff)
        let tailleSymboles = Int(symtab.nsyms) * MemoryLayout<nlist_64>.stride
        let table = base + Int(symtab.symoff)
        let chaines = base + Int(symtab.stroff)
        guard symtab.nsyms > 0, symtab.strsize > 0, table >= debutLinkedit, table + tailleSymboles <= finLinkedit,
              chaines >= debutLinkedit, chaines + Int(symtab.strsize) <= finLinkedit,
              let pointeurTable = UnsafeRawPointer(bitPattern: table),
              let pointeurChaines = UnsafeRawPointer(bitPattern: chaines)
        else {
            return nil
        }
        let debutTexte = Int(bitPattern: UInt(texte.vmaddr)) &+ glissement
        let zoneTexte = debutTexte ..< debutTexte + Int(texte.vmsize)
        let voulu = Array(nom.utf8)
        for rang in 0 ..< Int(symtab.nsyms) {
            let entree = pointeurTable.load(fromByteOffset: rang * MemoryLayout<nlist_64>.stride, as: nlist_64.self)
            let decalage = Int(entree.n_un.n_strx)
            // Un symbole défini dans une section (pas une entrée de débogage) ; le nom et son zéro final
            // tiennent dans la table des chaînes.
            guard entree.n_value != 0, Int32(entree.n_type) & N_STAB == 0,
                  Int32(entree.n_type) & N_TYPE == N_SECT, decalage > 0,
                  decalage + voulu.count < Int(symtab.strsize), egal(voulu, pointeurChaines + decalage)
            else {
                continue
            }
            let adresse = Int(bitPattern: UInt(entree.n_value)) &+ glissement
            return zoneTexte.contains(adresse) ? UnsafeMutableRawPointer(bitPattern: adresse) : nil
        }
        return nil
    }

    /// Les trois commandes de chargement dont la recherche a besoin.
    private struct Commandes {
        let linkedit: segment_command_64
        let texte: segment_command_64
        let symtab: symtab_command
    }

    /// Commandes `__LINKEDIT`, `__TEXT` et `LC_SYMTAB`, lues dans la zone que l'en-tête déclare.
    private static func commandes(_ brut: UnsafeRawPointer, entete: mach_header_64) -> Commandes? {
        var linkedit: segment_command_64?
        var texte: segment_command_64?
        var symtab: symtab_command?
        let taille = Int(entete.sizeofcmds)
        var decalage = 0
        let debut = brut + MemoryLayout<mach_header_64>.size
        for _ in 0 ..< entete.ncmds {
            guard decalage + MemoryLayout<load_command>.size <= taille else { return nil }
            let commande = (debut + decalage).load(as: load_command.self)
            let longueur = Int(commande.cmdsize)
            guard longueur >= MemoryLayout<load_command>.size, decalage + longueur <= taille else { return nil }
            if commande.cmd == UInt32(LC_SEGMENT_64), longueur >= MemoryLayout<segment_command_64>.size {
                let segment = (debut + decalage).load(as: segment_command_64.self)
                switch nomSegment(segment) {
                case SEG_LINKEDIT: linkedit = segment
                case SEG_TEXT: texte = segment
                default: break
                }
            } else if commande.cmd == UInt32(LC_SYMTAB), longueur >= MemoryLayout<symtab_command>.size {
                symtab = (debut + decalage).load(as: symtab_command.self)
            }
            decalage += longueur
        }
        guard let linkedit, let texte, let symtab else { return nil }
        return Commandes(linkedit: linkedit, texte: texte, symtab: symtab)
    }

    private static func nomSegment(_ segment: segment_command_64) -> String {
        withUnsafeBytes(of: segment.segname) { octets in
            String(bytes: octets.prefix { $0 != 0 }, encoding: .utf8) ?? ""
        }
    }

    /// Les octets de `voulu`, suivis d'un zéro, à `chaine`.
    private static func egal(_ voulu: [UInt8], _ chaine: UnsafeRawPointer) -> Bool {
        for (rang, octet) in voulu.enumerated() where chaine.load(fromByteOffset: rang, as: UInt8.self) != octet {
            return false
        }
        return chaine.load(fromByteOffset: voulu.count, as: UInt8.self) == 0
    }
}
