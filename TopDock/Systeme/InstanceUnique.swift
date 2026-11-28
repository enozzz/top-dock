import AppKit

/// Une seule instance de Top Dock à la fois : deux interceptions des clics actives avaleraient chaque
/// clic deux fois et deux barres se superposeraient (vu après `make install` puis un `open` rapproché).
enum InstanceUnique {
    /// Une instance de l'app en marche.
    struct Instance: Equatable {
        let pid: pid_t
        let lancement: Date?
    }

    /// Vrai si une autre instance, lancée avant `moi`, tourne déjà : c'est à `moi` de quitter. Deux
    /// instances lancées ensemble ne quittent pas toutes les deux : seule la plus récente s'en va
    /// (à date égale ou inconnue, celle dont le numéro de processus est le plus grand).
    static func autreInstanceAvant(_ moi: Instance, parmi instances: [Instance]) -> Bool {
        instances.contains { autre in
            guard autre.pid != moi.pid else { return false }
            if let sienne = autre.lancement, let mienne = moi.lancement, sienne != mienne {
                return sienne < mienne
            }
            return autre.pid < moi.pid
        }
    }

    /// Vrai si une autre instance de cette app (même identifiant de paquet) tourne déjà. Les hôtes des
    /// tests unitaires ne comptent pas, et un hôte de test ne quitte jamais : tests et app installée
    /// tournent côte à côte.
    @MainActor
    static func autreInstanceEnMarche(_ bundle: Bundle = .main) -> Bool {
        guard let identifiant = bundle.bundleIdentifier, !estHoteDeTest else { return false }
        let courante = NSRunningApplication.current
        let moi = Instance(pid: courante.processIdentifier, lancement: courante.launchDate)
        let instances = NSRunningApplication.runningApplications(withBundleIdentifier: identifiant)
            .filter { !$0.isTerminated }
            .filter { $0.processIdentifier == moi.pid || compteCommeInstance(pid: $0.processIdentifier) }
            .map { Instance(pid: $0.processIdentifier, lancement: $0.launchDate) }
        return autreInstanceAvant(moi, parmi: instances)
    }

    /// Un autre processus de l'app compte, sauf s'il est un hôte de test. Environnement illisible : il
    /// compte s'il est encore en vie (prudence), pas s'il vient de se terminer.
    static func compteCommeInstance(
        pid: pid_t,
        environnement lire: (pid_t) -> [String]? = environnement(de:),
        vivant: (pid_t) -> Bool = { kill($0, 0) == 0 }
    ) -> Bool {
        guard let variables = lire(pid) else { return vivant(pid) }
        return !estHoteDeTest(environnement: variables)
    }

    // MARK: - Hôtes de test

    /// Variables que XCTest donne à l'hôte des tests (lancé par xcodebuild ou Xcode).
    static let variablesXCTest = ["XCTestConfigurationFilePath", "XCTestSessionIdentifier"]

    /// Vrai si ce processus est l'hôte des tests unitaires (seule définition, utilisée aussi au lancement).
    static var estHoteDeTest: Bool {
        estHoteDeTest(environnement: ProcessInfo.processInfo.environment.map { "\($0.key)=\($0.value)" })
    }

    /// Vrai si l'environnement (lignes `CLE=valeur`) est celui d'un hôte de test.
    static func estHoteDeTest(environnement: [String]) -> Bool {
        environnement.contains { ligne in
            variablesXCTest.contains { ligne.hasPrefix($0 + "=") }
        }
    }

    /// Vrai si le processus est un hôte de test. Environnement illisible : faux (il compte comme une
    /// instance, l'instance unique reste prudente).
    static func estHoteDeTest(pid: pid_t) -> Bool {
        environnement(de: pid).map { estHoteDeTest(environnement: $0) } ?? false
    }

    /// Environnement d'un processus du même utilisateur, lu par `sysctl(KERN_PROCARGS2)` (comme `ps -E`).
    static func environnement(de pid: pid_t) -> [String]? {
        var mib: [Int32] = [CTL_KERN, KERN_ARGMAX]
        var argmax: Int32 = 0
        var taille = MemoryLayout<Int32>.size
        guard sysctl(&mib, 2, &argmax, &taille, nil, 0) == 0, argmax > 0 else { return nil }
        var octets = [UInt8](repeating: 0, count: Int(argmax))
        mib = [CTL_KERN, KERN_PROCARGS2, pid]
        taille = octets.count
        guard sysctl(&mib, 3, &octets, &taille, nil, 0) == 0 else { return nil }
        return analyserArguments(Array(octets.prefix(taille)))
    }

    /// Environnement dans le résultat de `KERN_PROCARGS2` : nombre d'arguments (Int32), chemin de
    /// l'exécutable, zéros de remplissage, arguments, puis variables jusqu'à une chaîne vide.
    static func analyserArguments(_ octets: [UInt8]) -> [String]? {
        let tailleArgc = MemoryLayout<Int32>.size
        guard octets.count >= tailleArgc else { return nil }
        let argc = octets.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        guard argc >= 0 else { return nil }
        var position = tailleArgc
        // Chemin de l'exécutable, puis les zéros d'alignement qui le suivent, tous sautés comme le fait
        // `ps` : leur nombre varie selon le noyau. Limite : un premier argument vide serait sauté avec
        // eux, et la première variable lue comme un argument ; sans conséquence ici, l'app est toujours
        // lancée avec son chemin en premier argument.
        while position < octets.count, octets[position] != 0 {
            position += 1
        }
        while position < octets.count, octets[position] == 0 {
            position += 1
        }
        func chaine() -> String? {
            guard position < octets.count else { return nil }
            let debut = position
            while position < octets.count, octets[position] != 0 {
                position += 1
            }
            // Variable illisible en UTF-8 : remplacée, sans finir la liste (seule une chaîne vide la finit).
            let texte = String(bytes: octets[debut ..< position], encoding: .utf8) ?? "?"
            position += 1
            return texte
        }
        for _ in 0 ..< argc {
            guard chaine() != nil else { return nil }
        }
        var variables: [String] = []
        while let variable = chaine(), !variable.isEmpty {
            variables.append(variable)
        }
        return variables
    }
}
