import AppKit
@testable import TopDock

// Doublures de la bascule, de la création et de la fermeture des bureaux, de Mission Control et des menus des apps.

extension EspacesFactices {
    /// Ajoute un bureau utilisateur à la fin de ceux d'un écran (comme Mission Control).
    func ajouterBureau(_ id: UInt64, ecran: String) {
        ecrans = ecrans.map { bureaux in
            guard bureaux.identifiant == ecran else { return bureaux }
            let tous = bureaux.tous + [Bureau(id: id, genre: .utilisateur)]
            return BureauxEcran(identifiant: ecran, tous: tous, actif: bureaux.actif)
        }
    }

    /// Retire un bureau d'un écran.
    func retirerBureau(_ id: UInt64, ecran: String) {
        ecrans = ecrans.map { bureaux in
            guard bureaux.identifiant == ecran else { return bureaux }
            return BureauxEcran(identifiant: ecran, tous: bureaux.tous.filter { $0.id != id }, actif: bureaux.actif)
        }
    }
}

/// Mission Control factice : note les demandes et, s'il est relié aux bureaux factices, les change
/// comme macOS.
@MainActor
final class GestionBureauxFactice: GestionBureaux {
    struct Fermeture: Equatable {
        let rang: Int
        let nombre: Int
        let ecran: String
    }

    struct Rangement: Equatable {
        let bureau: UInt64
        let rang: Int
        let ecran: String
    }

    var autorise = true
    /// Voie, suivie comme `GestionMissionControl` : réussite → disponible ; `.indisponible` depuis une
    /// voie inconnue → indisponible (depuis une voie disponible : `.missionControlMuet`) ; indisponible,
    /// plus aucune demande n'ouvre Mission Control.
    var voie = VoieBureaux.inconnue
    var sourceArbre: ProcessusMC?
    var reessais = 0
    /// Demandes qui ont ouvert Mission Control.
    var creations: [String] = []
    var fermetures: [Fermeture] = []
    /// Rangements demandés (pont seulement : `rangementPossible`).
    var rangements: [Rangement] = []
    var rangementPossible = false
    var rangementCoupe = false
    var fenetresVersBureauAffiche = false
    /// Erreur renvoyée à la prochaine demande.
    var erreur: ErreurBureaux?
    /// Bureaux changés par les demandes (`nil` : macOS ne change rien).
    var espaces: EspacesFactices?
    var prochainBureau: UInt64 = 100
    /// Attente pendant la création (Mission Control ouvert), pilotée par le test.
    var pendantCreation: (@MainActor () async -> Void)?
    /// Attente pendant la fermeture (Mission Control ouvert), pilotée par le test.
    var pendantFermeture: (@MainActor () async -> Void)?
    /// Attente pendant un rangement, pilotée par le test.
    var pendantRangement: (@MainActor () async -> Void)?

    func reessayer() {
        reessais += 1
        voie = .inconnue
    }

    func creer(ecran: String) async throws(ErreurBureaux) {
        try verifier()
        creations.append(ecran)
        await pendantCreation?()
        try noter(erreur)
        espaces?.ajouterBureau(prochainBureau, ecran: ecran)
        prochainBureau += 1
    }

    func fermer(rang: Int, nombre: Int, ecran: String) async throws(ErreurBureaux) {
        try verifier()
        fermetures.append(Fermeture(rang: rang, nombre: nombre, ecran: ecran))
        await pendantFermeture?()
        try noter(erreur)
        if let espaces, let bureau = espaces.lire().pour(ecran)?.tous[rang] {
            espaces.retirerBureau(bureau.id, ecran: ecran)
        }
    }

    func ranger(_ bureau: UInt64, rang: Int, ecran: String) async throws(ErreurBureaux) {
        guard rangementPossible else { throw .pontSansEffet }
        rangements.append(Rangement(bureau: bureau, rang: rang, ecran: ecran))
        await pendantRangement?()
        if let erreur {
            throw erreur
        }
        espaces?.rangerBureau(bureau, rang: rang, ecran: ecran)
    }

    private func verifier() throws(ErreurBureaux) {
        guard autorise else { throw .sansAccessibilite }
        guard voie != .indisponible else { throw .indisponible }
    }

    private func noter(_ erreur: ErreurBureaux?) throws(ErreurBureaux) {
        switch erreur {
        case nil:
            voie = .disponible
        case .indisponible? where voie == .inconnue:
            voie = .indisponible
        case .indisponible?:
            throw .missionControlMuet
        default:
            break
        }
        if let erreur {
            throw erreur
        }
    }
}

/// Arbre de Mission Control factice. `basculer` ouvre ou ferme Mission Control, qui ne se montre
/// qu'après `retardOuverture` lectures de `ouvert` ou de `ecrans` ; ses écrans et la barre des bureaux
/// sont réglés par le test, et les actions réussies changent la liste comme Mission Control.
final class ArbreFactice: ArbreMissionControl, @unchecked Sendable {
    private let verrou = NSLock()
    private var _ouvert = false
    private var _attente = 0
    private var _ecrans: [UInt32?] = [1]
    private var _arbreVisible = true
    private var _barre = BarreBureauxMC(ajout: [kAXPressAction], bureaux: [[ArbreMissionControlAX.actionRetrait]])
    private var _resultats: [ResultatActionMC] = []
    private var _lecturesAvantAjout = 0
    private var _disparaitSurRefus = false
    private var _lecturesAvantRetrait = 0
    private var _sansEffet = false
    private var _refuseFermeture = false
    private var _bascules = 0
    private var _appuis = 0
    private var _retraits: [Int] = []
    private var _reussis = 0
    private var _lecturesOuvert = 0
    private var _ecransLus: [Int] = []
    /// Lectures avant que Mission Control se montre après une bascule.
    var retardOuverture: Int {
        get { verrou.withLock { _attente } }
        set { verrou.withLock { _attente = newValue } }
    }

    private var _retard = 0

    init(bureaux: Int = 3, ouvert: Bool = false) {
        _ouvert = ouvert
        _barre.bureaux = Array(repeating: [ArbreMissionControlAX.actionRetrait], count: bureaux)
    }

    private func lire<T>(_ lecture: () -> T) -> T {
        verrou.withLock(lecture)
    }

    /// `AXDisplayID` des écrans montrés.
    var ecransMontres: [UInt32?] {
        get { lire { _ecrans } }
        set { verrou.withLock { _ecrans = newValue } }
    }

    /// Faux : Mission Control s'affiche sans arbre d'accessibilité.
    var arbreVisible: Bool {
        get { lire { _arbreVisible } }
        set { verrou.withLock { _arbreVisible = newValue } }
    }

    var barreBureaux: BarreBureauxMC {
        get { lire { _barre } }
        set { verrou.withLock { _barre = newValue } }
    }

    /// Réponses des prochaines actions (ensuite : réussie).
    var resultats: [ResultatActionMC] {
        get { lire { _resultats } }
        set { verrou.withLock { _resultats = newValue } }
    }

    /// Lectures de la barre avant que le bouton d'ajout apparaisse.
    var lecturesAvantAjout: Int {
        get { lire { _lecturesAvantAjout } }
        set { verrou.withLock { _lecturesAvantAjout = newValue } }
    }

    /// Un retrait refusé fait quand même disparaître le bureau.
    var disparaitSurRefus: Bool {
        get { lire { _disparaitSurRefus } }
        set { verrou.withLock { _disparaitSurRefus = newValue } }
    }

    /// Lectures de la barre avant que `AXRemoveDesktop` soit proposé.
    var lecturesAvantRetrait: Int {
        get { lire { _lecturesAvantRetrait } }
        set { verrou.withLock { _lecturesAvantRetrait = newValue } }
    }

    /// Les actions réussies ne changent pas la liste (Mission Control lent à se mettre à jour).
    var sansEffet: Bool {
        get { lire { _sansEffet } }
        set { verrou.withLock { _sansEffet = newValue } }
    }

    /// Mission Control ne se ferme plus.
    var refuseFermeture: Bool {
        get { lire { _refuseFermeture } }
        set { verrou.withLock { _refuseFermeture = newValue } }
    }

    var bascules: Int {
        lire { _bascules }
    }

    /// Processus montré comme source de l'arbre une fois des écrans lus.
    var source: ProcessusMC? {
        lire { _ecransVus ? .windowManager : nil }
    }

    private var _ecransVus = false

    var appuis: Int {
        lire { _appuis }
    }

    var retraits: [Int] {
        lire { _retraits }
    }

    var reussis: Int {
        lire { _reussis }
    }

    var lecturesOuvert: Int {
        lire { _lecturesOuvert }
    }

    /// Rangs des écrans dont la barre a été lue.
    var ecransLus: [Int] {
        lire { _ecransLus }
    }

    /// Mission Control vraiment ouvert (même pas encore montré).
    var vraimentOuvert: Bool {
        lire { _ouvert }
    }

    private func montre() -> Bool {
        guard _ouvert else { return false }
        if _retard > 0 {
            _retard -= 1
            return false
        }
        return true
    }

    var ouvert: Bool {
        verrou.withLock {
            _lecturesOuvert += 1
            return montre()
        }
    }

    func basculer() {
        verrou.withLock {
            _bascules += 1
            guard !(_ouvert && _refuseFermeture) else { return }
            _ouvert.toggle()
            _retard = _ouvert ? _attente : 0
        }
    }

    func ecrans() -> [UInt32?]? {
        verrou.withLock {
            guard montre(), _arbreVisible else { return nil }
            if let reste = _fermeApres {
                // L'utilisateur referme Mission Control après ces lectures.
                guard reste > 0 else {
                    _ouvert = false
                    _fermeApres = nil
                    return nil
                }
                _fermeApres = reste - 1
            }
            if _sansEcran > 0 {
                _sansEcran -= 1
                return []
            }
            _ecransVus = _ecransVus || !_ecrans.isEmpty
            return _ecrans
        }
    }

    private var _sansEcran = 0
    private var _fermeApres: Int?

    /// Lectures pendant lesquelles le groupe `mc` est montré vide (le Dock lent à le remplir).
    var lecturesSansEcran: Int {
        get { lire { _sansEcran } }
        set { verrou.withLock { _sansEcran = newValue } }
    }

    /// Mission Control refermé par l'utilisateur après ce nombre de lectures de l'arbre.
    var fermeParLUtilisateurApres: Int? {
        get { lire { _fermeApres } }
        set { verrou.withLock { _fermeApres = newValue } }
    }

    func barre(ecran: Int) -> BarreBureauxMC? {
        verrou.withLock {
            _ecransLus.append(ecran)
            guard _ouvert, _ecrans.indices.contains(ecran) else { return nil }
            var barre = _barre
            if _lecturesAvantAjout > 0 {
                _lecturesAvantAjout -= 1
                barre.ajout = nil
            }
            if _lecturesAvantRetrait > 0 {
                _lecturesAvantRetrait -= 1
                barre.bureaux = barre.bureaux?.map { _ in [] }
            }
            return barre
        }
    }

    private func prochainResultat() -> ResultatActionMC {
        _resultats.isEmpty ? .reussie : _resultats.removeFirst()
    }

    func appuyerAjout(ecran _: Int) -> ResultatActionMC {
        verrou.withLock {
            _appuis += 1
            let resultat = prochainResultat()
            if resultat == .reussie {
                _reussis += 1
                if !_sansEffet {
                    _barre.bureaux?.append([ArbreMissionControlAX.actionRetrait])
                }
            }
            return resultat
        }
    }

    func retirer(bureau: Int, ecran _: Int) -> ResultatActionMC {
        verrou.withLock {
            _retraits.append(bureau)
            let resultat = prochainResultat()
            if resultat == .reussie || (_disparaitSurRefus && resultat != .passagere) {
                if resultat == .reussie {
                    _reussis += 1
                }
                if !_sansEffet {
                    _barre.bureaux?.remove(at: bureau)
                }
            }
            return resultat
        }
    }
}

/// Menus d'apps factices : un dictionnaire de menus par rang, et ce qui a été lu et activé.
final class MenusAppsFactices: MenusApps, @unchecked Sendable {
    private let verrou = NSLock()
    private var _autorise = true
    private var _menus: [Int: [ElementMenuApp]]? = [:]
    private var _sousMenus: [[Int]: [ElementMenuApp]] = [:]
    private var _lus: [Int] = []
    private var _barresLues = 0
    private var _actives: [CheminMenu] = []
    private var _commandesN: [pid_t] = []

    var autorise: Bool {
        get { verrou.withLock { _autorise } }
        set { verrou.withLock { _autorise = newValue } }
    }

    /// Menus par rang ; `nil` : barre de menus illisible.
    var menus: [Int: [ElementMenuApp]]? {
        get { verrou.withLock { _menus } }
        set { verrou.withLock { _menus = newValue } }
    }

    /// Sous-menus, par chemin (rang du menu puis rangs des éléments).
    var sousMenus: [[Int]: [ElementMenuApp]] {
        get { verrou.withLock { _sousMenus } }
        set { verrou.withLock { _sousMenus = newValue } }
    }

    var lus: [Int] {
        verrou.withLock { _lus }
    }

    var barresLues: Int {
        verrou.withLock { _barresLues }
    }

    var actives: [CheminMenu] {
        verrou.withLock { _actives }
    }

    var commandesN: [pid_t] {
        verrou.withLock { _commandesN }
    }

    private struct BarreFactice: BarreMenusApp {
        let parent: MenusAppsFactices
        let menus: [Int: [ElementMenuApp]]

        func elements(menu: Int) -> [ElementMenuApp] {
            parent.verrou.withLock { parent._lus.append(menu) }
            return menus[menu] ?? []
        }

        func sousElements(menu: Int, elements: [Int]) -> [ElementMenuApp] {
            parent.sousMenus[[menu] + elements] ?? []
        }
    }

    func barre(pid _: pid_t) -> (any BarreMenusApp)? {
        verrou.withLock { _barresLues += 1 }
        return menus.map { BarreFactice(parent: self, menus: $0) }
    }

    func titre(menu: Int, elements: [Int], pid _: pid_t) -> String? {
        if elements.count > 1 {
            let sous = sousMenus[[menu] + elements.dropLast()] ?? []
            return elements.last.flatMap { sous.indices.contains($0) ? sous[$0].titre : nil }
        }
        let liste = menus?[menu] ?? []
        return elements.first.flatMap { liste.indices.contains($0) ? liste[$0].titre : nil }
    }

    /// Journal commun avec les actions (`ActionsFactices.journal`), pour vérifier l'ordre.
    var journal: JournalActions? {
        get { verrou.withLock { _journal } }
        set { verrou.withLock { _journal = newValue } }
    }

    private var _journal: JournalActions?

    func activer(_ chemin: CheminMenu, pid: pid_t) -> Bool {
        verrou.withLock { _actives.append(chemin) }
        journal?.noter(.menu(pid))
        return true
    }

    func envoyerCommandeN(pid: pid_t) {
        verrou.withLock { _commandesN.append(pid) }
        journal?.noter(.menu(pid))
    }
}

@MainActor
final class CommutateurFactice: Commutateur {
    var disponible = true
    var envois: [Int] = []
    /// Écran visé par chaque envoi.
    var ecransVises: [String] = []
    var fleches: [(Int, Int)] = []
    var oublis = 0
    /// Résultat imposé (sinon : envoyé).
    var resultat: ResultatBascule = .envoye
    /// Appelé à chaque envoi (pour simuler l'arrivée sur le bureau).
    var apresEnvoi: ((Int) -> Void)?

    func preparer() -> Bool {
        disponible
    }

    func allerA(index: Int, ecran: Ecran) -> ResultatBascule {
        envois.append(index)
        ecransVises.append(ecran.identifiant)
        apresEnvoi?(index)
        return resultat
    }

    func oublierPredictions() {
        oublis += 1
    }

    func reinitialiserPredictions() {}

    /// Appelé à chaque Ctrl + flèche (pour simuler l'arrivée sur le bureau).
    var apresFleches: ((Int, Int) -> Void)?

    func fleches(de depart: Int, vers arrivee: Int) {
        fleches.append((depart, arrivee))
        apresFleches?(depart, arrivee)
    }
}
