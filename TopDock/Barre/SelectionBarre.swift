import CoreGraphics

/// Élément de la barre qu'on peut choisir : une fenêtre (son logo) ou un bureau (sa pastille).
enum ElementSelection: Hashable, Sendable {
    case fenetre(CGWindowID)
    case bureau(UInt64)
}

/// Sélection multiple dans la barre (⌘ + clic, ⇧ + clic). Logique pure, testée directement.
///
/// - Elle est d'un seul genre : des fenêtres ou des bureaux. Choisir un élément de l'autre genre
///   remplace la sélection (les actions groupées n'ont de sens que pour l'un ou l'autre).
/// - ⌘ ajoute ou retire un élément et en fait l'ancre ; ⇧ ajoute tout ce qui est entre l'ancre et
///   l'élément, sur la même pastille (logos) ou la même barre (pastilles), sans rien retirer ni
///   déplacer l'ancre ; sans ancre à cet endroit, ⇧ ajoute l'élément seul et en fait l'ancre.
/// - Un groupe se choisit en détail tant que la sélection reste dedans ; dès qu'elle touche autre chose,
///   il devient une unité : pris en entier (`prendreGroupesEntiers`), et retiré en entier.
/// - Chaque élément est gardé par son identifiant (fenêtre, bureau), avec son écran et, pour une
///   fenêtre, son bureau, relus à chaque rafraîchissement (`actualiser`) : un élément disparu est retiré.
struct SelectionBarre: Equatable, Sendable {
    struct FenetreChoisie: Equatable, Sendable {
        let id: CGWindowID
        var bureau: UInt64
        var ecran: String
    }

    struct BureauChoisi: Equatable, Sendable {
        let id: UInt64
        var ecran: String
    }

    enum Genre: Equatable, Sendable {
        case fenetres
        case bureaux
    }

    /// Dans l'ordre où ils ont été choisis.
    private(set) var fenetres: [FenetreChoisie] = []
    private(set) var bureaux: [BureauChoisi] = []
    /// Dernier élément choisi au ⌘ (ou au ⇧ sans ancre) : le départ d'une extension au ⇧.
    private(set) var ancre: ElementSelection?

    var estVide: Bool {
        fenetres.isEmpty && bureaux.isEmpty
    }

    var nombre: Int {
        fenetres.count + bureaux.count
    }

    var genre: Genre? {
        if !fenetres.isEmpty {
            return .fenetres
        }
        return bureaux.isEmpty ? nil : .bureaux
    }

    /// Écrans couverts par la sélection.
    var ecrans: Set<String> {
        Set(fenetres.map(\.ecran) + bureaux.map(\.ecran))
    }

    var elements: Set<ElementSelection> {
        Set(fenetres.map { .fenetre($0.id) } + bureaux.map { .bureau($0.id) })
    }

    func contient(fenetre id: CGWindowID) -> Bool {
        fenetres.contains { $0.id == id }
    }

    func contient(bureau id: UInt64) -> Bool {
        bureaux.contains { $0.id == id }
    }

    func contient(_ element: ElementSelection) -> Bool {
        switch element {
        case let .fenetre(id): contient(fenetre: id)
        case let .bureau(id): contient(bureau: id)
        }
    }

    // MARK: - ⌘ et ⇧

    /// ⌘ + clic sur un logo : la fenêtre entre dans la sélection, ou en sort. `groupe` : les fenêtres de
    /// son groupe ; pris avec autre chose, il sort tout entier.
    mutating func basculer(fenetre id: CGWindowID, bureau: UInt64, ecran: String, groupe: [CGWindowID] = []) {
        bureaux.removeAll()
        if contient(fenetre: id) {
            let avecAutreChose = fenetres.contains { !groupe.contains($0.id) }
            let sortants = avecAutreChose && !groupe.isEmpty ? groupe : [id]
            fenetres.removeAll { sortants.contains($0.id) }
        } else {
            fenetres.append(FenetreChoisie(id: id, bureau: bureau, ecran: ecran))
        }
        ancre = .fenetre(id)
    }

    /// ⇧ + clic sur un logo : ajoute les logos de `logos` (ceux de sa pastille, de gauche à droite)
    /// entre l'ancre et celui-ci ; l'ancre doit être sur cette pastille.
    mutating func etendre(jusqua id: CGWindowID, bureau: UInt64, ecran: String, logos: [CGWindowID]) {
        bureaux.removeAll()
        guard case let .fenetre(depart) = ancre, let debut = logos.firstIndex(of: depart),
              let fin = logos.firstIndex(of: id)
        else {
            ajouter(FenetreChoisie(id: id, bureau: bureau, ecran: ecran))
            ancre = .fenetre(id)
            return
        }
        for logo in logos[min(debut, fin) ... max(debut, fin)] {
            ajouter(FenetreChoisie(id: logo, bureau: bureau, ecran: ecran))
        }
    }

    /// ⌘ + clic sur une pastille : le bureau entre dans la sélection, ou en sort.
    mutating func basculer(bureau id: UInt64, ecran: String) {
        fenetres.removeAll()
        if let rang = bureaux.firstIndex(where: { $0.id == id }) {
            bureaux.remove(at: rang)
        } else {
            bureaux.append(BureauChoisi(id: id, ecran: ecran))
        }
        ancre = .bureau(id)
    }

    /// ⇧ + clic sur une pastille : ajoute les bureaux de `ordre` (ceux de sa barre, de gauche à
    /// droite) entre l'ancre et celui-ci ; l'ancre doit être sur cette barre.
    mutating func etendre(jusquaBureau id: UInt64, ecran: String, ordre: [UInt64]) {
        fenetres.removeAll()
        guard case let .bureau(depart) = ancre, let debut = ordre.firstIndex(of: depart),
              let fin = ordre.firstIndex(of: id)
        else {
            ajouter(BureauChoisi(id: id, ecran: ecran))
            ancre = .bureau(id)
            return
        }
        for bureau in ordre[min(debut, fin) ... max(debut, fin)] {
            ajouter(BureauChoisi(id: bureau, ecran: ecran))
        }
    }

    /// Un groupe touché par la sélection et qui n'en est pas toute l'étendue est pris en entier. `groupe`
    /// donne les fenêtres du groupe d'une fenêtre choisie (vide hors groupe).
    mutating func prendreGroupesEntiers(groupe: (FenetreChoisie) -> [CGWindowID]) {
        for choisie in fenetres {
            let membres = groupe(choisie)
            guard !membres.isEmpty, fenetres.contains(where: { !membres.contains($0.id) }) else { continue }
            for id in membres {
                ajouter(FenetreChoisie(id: id, bureau: choisie.bureau, ecran: choisie.ecran))
            }
        }
    }

    mutating func vider() {
        fenetres.removeAll()
        bureaux.removeAll()
        ancre = nil
    }

    private mutating func ajouter(_ fenetre: FenetreChoisie) {
        guard !contient(fenetre: fenetre.id) else { return }
        fenetres.append(fenetre)
    }

    private mutating func ajouter(_ bureau: BureauChoisi) {
        guard !contient(bureau: bureau.id) else { return }
        bureaux.append(bureau)
    }

    // MARK: - Rafraîchissement

    /// Garde ce qui existe encore : une fenêtre d'après son identifiant (`fenetres` donne son bureau
    /// actuel : une fenêtre déplacée reste choisie), un bureau d'après le sien (`bureaux` donne les
    /// écrans qui le montrent ; plusieurs quand les écrans partagent leurs bureaux, l'écran déjà
    /// connu est alors gardé). Vrai si la sélection a changé.
    @discardableResult
    mutating func actualiser(fenetres bureauDe: [CGWindowID: UInt64], bureaux ecransDe: [UInt64: Set<String>]) -> Bool {
        let avant = self
        func ecran(_ actuel: String, bureau: UInt64) -> String? {
            guard let ecrans = ecransDe[bureau], !ecrans.isEmpty else { return nil }
            return ecrans.contains(actuel) ? actuel : ecrans.min()
        }
        fenetres = fenetres.compactMap { choisie in
            guard let bureau = bureauDe[choisie.id], let ecran = ecran(choisie.ecran, bureau: bureau) else {
                return nil
            }
            return FenetreChoisie(id: choisie.id, bureau: bureau, ecran: ecran)
        }
        bureaux = bureaux.compactMap { choisi in
            ecran(choisi.ecran, bureau: choisi.id).map { BureauChoisi(id: choisi.id, ecran: $0) }
        }
        // L'ancre peut être un élément retiré au ⌘ : elle reste tant qu'il existe.
        switch ancre {
        case let .fenetre(id) where bureauDe[id] == nil: ancre = nil
        case let .bureau(id) where ecransDe[id] == nil: ancre = nil
        default: break
        }
        return self != avant
    }

    // MARK: - Textes

    /// Annonce VoiceOver : « 3 fenêtres sélectionnées », « 1 bureau sélectionné », « Sélection vidée »
    /// (une clé par phrase, variantes du pluriel dans le catalogue).
    var annonce: String {
        switch genre {
        case .fenetres:
            String(
                localized: "\(fenetres.count) fenêtres sélectionnées",
                comment: "VoiceOver: count of selected windows; plural variations"
            )
        case .bureaux:
            String(
                localized: "\(bureaux.count) bureaux sélectionnés",
                comment: "VoiceOver: count of selected desktops (Spaces); plural variations"
            )
        case nil:
            String(localized: "Sélection vidée", comment: "VoiceOver: the selection was cleared")
        }
    }

    /// « 1 bureau », « 3 bureaux » (variantes du pluriel dans le catalogue ; « 0 bureau » en français).
    static func bureaux(_ nombre: Int) -> String {
        String(localized: "\(nombre) bureaux", comment: "Count of desktops (Spaces); plural variations")
    }

    // MARK: - Bureaux à fermer

    /// Bureau où se réfugier avant de fermer `eviter` : `depart` s'il n'en fait pas partie, sinon le
    /// plus proche parmi `numerotes` qui n'en fait pas partie (à gauche d'abord, à distance égale) ;
    /// `nil` si tous seraient fermés.
    static func refuge(depuis depart: UInt64, parmi numerotes: [UInt64], eviter: Set<UInt64>) -> UInt64? {
        guard eviter.contains(depart) else { return depart }
        guard let rang = numerotes.firstIndex(of: depart) else {
            return numerotes.first { !eviter.contains($0) }
        }
        for distance in 1 ..< max(numerotes.count, 1) {
            for candidat in [rang - distance, rang + distance] where numerotes.indices.contains(candidat) {
                if !eviter.contains(numerotes[candidat]) {
                    return numerotes[candidat]
                }
            }
        }
        return nil
    }
}
