import Foundation
import ObjectiveC

/// Briques communes aux opérations du pont de SkyLight (envoi des fenêtres, `PontSkyLight` ; bureaux,
/// `PontBureauxSkyLight`) : classe, initialiseur et exécution de chaque opération, vérifiés (classe, parenté,
/// signature) avant tout appel. Une version de macOS qui en retire ou en change un rend la résolution en
/// échec, sans plantage ni appel.
enum RuntimePont {
    typealias Allouer = @convention(c) (AnyClass, Selector) -> UnsafeMutableRawPointer?
    typealias MethodeAsynchrone = @convention(c) (UnsafeMutableRawPointer, Selector) -> Void
    typealias FonctionAsynchrone = @convention(c) (UnsafeMutableRawPointer) -> Void
    typealias MethodeSynchrone = @convention(c) (UnsafeMutableRawPointer, Selector) -> UnsafeMutableRawPointer?
    /// Le nom décoré d'une fonction ne dit pas ce qu'elle rend : son résultat n'est jamais lu.
    typealias FonctionSynchrone = @convention(c) (UnsafeMutableRawPointer) -> Void

    static let image = "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"
    static let baseAsynchrone = "SLSAsynchronousBridgedWindowManagementOperation"
    static let baseSynchrone = "SLSSynchronousBridgedWindowManagementOperation"
    /// Exécute l'opération ; rend le résultat d'une opération synchrone.
    static let methode = "performWithWMBridgeDelegate"
    static let signatureAsynchrone = "v16@0:8"
    static let signatureSynchrone = "@16@0:8"
    /// Les fonctions internes qui font de même que la méthode : leur nom décoré dit aussi leur paramètre
    /// (un pointeur vers une opération).
    static let symboleAsynchrone = "__ZL54SLSPerformAsynchronousBridgedWindowManagementOperation"
        + "P47SLSAsynchronousBridgedWindowManagementOperation"
    static let symboleSynchrone = "__ZL54_SLSPerformSynchronousBridgedWindowManagementOperation"
        + "P46SLSSynchronousBridgedWindowManagementOperation"

    /// Une opération : sa classe, la base dont elle descend (synchrone ou non) et son initialiseur.
    struct Operation: Sendable {
        let classe: String
        let base: String
        let initialiseur: String
        /// Encodage de l'initialiseur (objet rendu ; objet, sélecteur, puis les paramètres).
        let signature: String
    }

    /// Les points d'entrée vérifiés d'une opération. Immuables : partageables entre fils.
    struct Points: @unchecked Sendable {
        let classe: AnyClass
        let base: AnyClass
        let selecteur: Selector
        /// L'initialiseur, à convertir au type de sa signature.
        let initialiser: IMP
        private let allouer: Allouer

        fileprivate init(classe: AnyClass, base: AnyClass, selecteur: Selector, initialiser: IMP, allouer: Allouer) {
            self.classe = classe
            self.base = base
            self.selecteur = selecteur
            self.initialiser = initialiser
            self.allouer = allouer
        }

        /// Alloue puis initialise (`initialiser` reçoit l'objet alloué et le sélecteur) ; `init` consomme
        /// l'objet alloué (et le libère s'il échoue), et rend un objet retenu, à rendre par
        /// `Unmanaged.release()`.
        func instance(
            _ initialiser: (UnsafeMutableRawPointer, Selector) -> UnsafeMutableRawPointer?
        ) -> UnsafeMutableRawPointer? {
            guard let alloue = allouer(classe, sel_registerName("alloc")) else { return nil }
            return initialiser(alloue, selecteur)
        }

        /// Une adresse dans l'image qui définit l'opération (son initialiseur ; une méthode héritée, comme
        /// `init`, serait celle d'une autre bibliothèque) : SkyLight.
        var adresseImage: UnsafeRawPointer {
            unsafeBitCast(initialiser, to: UnsafeRawPointer.self)
        }
    }

    /// Exécution d'une opération asynchrone : sa méthode, sinon la fonction interne.
    enum ExecutionAsynchrone: @unchecked Sendable {
        case methode(MethodeAsynchrone)
        case fonction(FonctionAsynchrone)

        func executer(_ operation: UnsafeMutableRawPointer) {
            switch self {
            case let .methode(executer): executer(operation, sel_registerName(RuntimePont.methode))
            case let .fonction(executer): executer(operation)
            }
        }
    }

    /// Exécution d'une opération synchrone : sa méthode, qui rend un objet (signature vérifiée) ; sinon la
    /// fonction interne, dont le résultat n'est pas lu.
    enum ExecutionSynchrone: @unchecked Sendable {
        case methode(MethodeSynchrone)
        case fonction(FonctionSynchrone)

        /// Le résultat, non retenu pour l'appelant (rendu à la réserve d'autorelease : à lire avant qu'elle
        /// se vide) ; `nil` par la fonction interne.
        func executer(_ operation: UnsafeMutableRawPointer) -> UnsafeMutableRawPointer? {
            switch self {
            case let .methode(executer):
                return executer(operation, sel_registerName(RuntimePont.methode))
            case let .fonction(executer):
                executer(operation)
                return nil
            }
        }
    }

    /// SkyLight est déjà chargé par AppKit ; l'ouvrir ne fait que le garantir.
    static func charger() {
        _ = dlopen(image, RTLD_LAZY)
    }

    /// Classe, parenté, `alloc` et initialiseur d'une opération.
    static func points(_ operation: Operation) -> Result<Points, RaisonPont> {
        guard let classe = objc_getClass(operation.classe) as? AnyClass,
              let base = objc_getClass(operation.base) as? AnyClass,
              descend(classe, de: base), let metaclasse = object_getClass(classe)
        else {
            return .failure(.classe)
        }
        let initSel = sel_registerName(operation.initialiseur)
        let allocSel = sel_registerName("alloc")
        guard signature(classe, initSel) == operation.signature,
              class_getInstanceMethod(metaclasse, allocSel) != nil,
              let allouer = class_getMethodImplementation(metaclasse, allocSel),
              let initialiser = class_getMethodImplementation(classe, initSel)
        else {
            return .failure(.initialiseur)
        }
        return .success(Points(
            classe: classe,
            base: base,
            selecteur: initSel,
            initialiser: initialiser,
            allouer: unsafeBitCast(allouer, to: Allouer.self)
        ))
    }

    /// La méthode de la base de l'opération si elle a la signature attendue ; sinon la fonction interne.
    static func executionAsynchrone(_ points: Points) -> ExecutionAsynchrone? {
        if let methode = methode(points.base, signatureAsynchrone) {
            return .methode(unsafeBitCast(methode, to: MethodeAsynchrone.self))
        }
        return SymboleLocal.chercher(symboleAsynchrone, dansImageDe: points.adresseImage)
            .map { .fonction(unsafeBitCast($0, to: FonctionAsynchrone.self)) }
    }

    /// La méthode de la base de l'opération si elle a la signature attendue (elle rend un objet) ; sinon la
    /// fonction interne.
    static func executionSynchrone(_ points: Points) -> ExecutionSynchrone? {
        if let methode = methode(points.base, signatureSynchrone) {
            return .methode(unsafeBitCast(methode, to: MethodeSynchrone.self))
        }
        return SymboleLocal.chercher(symboleSynchrone, dansImageDe: points.adresseImage)
            .map { .fonction(unsafeBitCast($0, to: FonctionSynchrone.self)) }
    }

    private static func methode(_ base: AnyClass, _ attendue: String) -> IMP? {
        let sel = sel_registerName(methode)
        guard signature(base, sel) == attendue else { return nil }
        return class_getMethodImplementation(base, sel)
    }

    static func signature(_ classe: AnyClass, _ sel: Selector) -> String? {
        guard let methode = class_getInstanceMethod(classe, sel), let types = method_getTypeEncoding(methode) else {
            return nil
        }
        return String(cString: types)
    }

    static func descend(_ classe: AnyClass, de base: AnyClass) -> Bool {
        var courante: AnyClass? = classe
        while let une = courante {
            if une == base {
                return true
            }
            courante = class_getSuperclass(une)
        }
        return false
    }
}
