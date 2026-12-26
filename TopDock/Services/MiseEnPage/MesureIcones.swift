import AppKit

/// Largeur des icônes de droite de chaque écran, sondée par l'accessibilité sur la barre de menus de
/// cet écran (macOS cache certaines icônes derrière des menus longs : elle peut différer d'un écran à
/// l'autre). Utilisée par `MiseEnPage`.
///
/// Garanties : la largeur retenue n'est jamais plus petite que la vraie, sauf pendant une mesure
/// impossible (barre étendue devant les icônes), où la borne de l'icône de Top Dock la remplace.
/// Moins de place est prise tout de suite ; la place gagnée attend un autre changement.
@MainActor
final class MesureIcones {
    /// Marge comptée à gauche de la dernière icône trouvée.
    nonisolated static let marge: CGFloat = 10
    /// Mesures sautées au plus entre deux balayages complets sans icône trouvée.
    static let espacementMaxBalayages = 12
    /// Sondes au plus, et durée au plus, par écran et par mesure : au-delà, la mesure s'arrête sur
    /// ce qu'elle a trouvé (repris à la suivante depuis ce bord), complétée par la borne.
    static let sondesMaxParDefaut = 30
    static let dureeMax: TimeInterval = 0.015
    /// Sondes « illisibles » de suite, sans aucune vraie icône, après lesquelles on cesse d'y voir
    /// des icônes (écran dont l'accessibilité ne répond pas du tout).
    static let rienMax = 6

    /// Largeur des icônes, par écran.
    private(set) var debut: [String: CGFloat] = [:]
    /// Place gagnée à droite, par écran, prise seulement avec un autre changement.
    private(set) var attente: [String: CGFloat] = [:]
    /// La dernière mesure est tombée sur une fenêtre de Top Dock qui cache les icônes.
    private(set) var masquees = false
    /// La dernière mesure s'est arrêtée au plafond sur un écran : la suivante reprend depuis le bord
    /// trouvé (à relancer au tour suivant plutôt que d'attendre le filet).
    private(set) var incomplete = false
    /// La dernière mesure est tombée sur la bande des bureaux de Mission Control : rien de retenu.
    private(set) var missionControlVu = false
    /// Sondes au plus par écran et par mesure.
    var sondesMax = MesureIcones.sondesMaxParDefaut
    /// Bilan de la dernière sonde de chaque écran, pour `--diagnostic` (ligne `Sonde des icônes …`).
    private(set) var bilans: [String: String] = [:]
    /// Écrans dont au moins une mesure est allée au bout (bord trouvé, milieu atteint ou aucune icône).
    /// Avant, `MiseEnPage.place` réserve au moins la place prudente, et rien n'est supposé sous la barre :
    /// une mesure interrompue ne met pas la barre sur des icônes pas encore sondées et ne la cache pas
    /// (constaté : accessibilité lente au démarrage, 1 à 3 sondes par mesure, place
    /// trouvée de 402 à 994 pt en 90 s, barre sur les icônes, puis cachée sur le second écran).
    private(set) var completes: Set<String> = []
    /// Écrans dont la largeur est supposée (icônes sous la barre, ou jusqu'à la limite) : la mesure suivante la
    /// remplace directement, même plus étroite, et elle n'est pas gardée pour le lancement suivant.
    private(set) var supposees: Set<String> = []
    /// Parmi elles, celles supposées sur toute la largeur (`reserverToute`) : seules à céder à une supposition plus
    /// étroite. En mode fondu, la barre posée sur les icônes ne recule pas, et elles n'en redescendaient jamais
    /// (plus de place pour dégager ce côté au survol) ; une autre supposition qui baisserait ferait des allers et
    /// retours à chaque survol. Leur bord est inconnu : chaque mesure repart de la droite (une marche arrêtée au
    /// plafond reprend où elle s'est arrêtée), jusqu'à ce qu'il le soit.
    private var entieres: Set<String> = []
    /// Largeur depuis laquelle reprendre une mesure arrêtée au plafond.
    private var reprises: [String: CGFloat] = [:]
    private var balayagesVides: [String: Int] = [:]
    /// Points illisibles de suite comptés comme icônes au bord gauche trouvé, par écran : la mesure
    /// suivante, repartie de ce bord, continue de les compter (`RegleIllisibles.bornees`).
    private var illisiblesAuBord: [String: Int] = [:]
    private var mesuresAvantBalayage: [String: Int] = [:]

    private let accessibilite: AccessibiliteSysteme
    private let horloge: () -> Date

    init(accessibilite: AccessibiliteSysteme, horloge: @escaping () -> Date = Date.init) {
        self.accessibilite = accessibilite
        self.horloge = horloge
    }

    /// Ce qu'il faut savoir pour sonder un écran.
    struct Contexte {
        /// Largeur que couvrent à coup sûr les icônes (icône de Top Dock), s'il y en a une.
        var borne: CGFloat?
        /// Apps sûrement au fond de cet écran : l'app au premier plan, sur l'écran de ses menus seulement
        /// (ailleurs, ses icônes répondent comme son fond de barre et doivent compter comme des icônes).
        var fonds: Set<pid_t> = []
        /// App dont les menus ont été lus sur cet écran, prise seulement si le bord gauche de la barre
        /// est illisible (elle peut être périmée : la barre change avant la mesure des menus).
        var repli: pid_t?
        /// Cadres des barres de Top Dock non étendues, en coordonnées du haut (`nil` pendant un survol).
        var barres: [CGRect]?
        /// Place au repos de la barre de cet écran quand elle recouvre les icônes exprès (pas dans `barres`).
        var recouvrante: CGRect?
        /// Ce que vaut un point illisible sur cet écran (`RegleIllisibles`).
        var illisibles = RegleIllisibles.icones
        /// Largeur des menus mesurée sur cet écran, depuis son bord gauche : les icônes ne vont pas plus
        /// loin. Sans elle, la sonde s'arrête au milieu de l'écran.
        var finMenus: CGFloat?
    }

    /// Ce que vaut un point illisible (`SondeBarreMenus.rien`) après une vraie icône.
    enum RegleIllisibles {
        /// Une icône, sans limite (de vraies icônes ne répondent pas sur un écran sans focus).
        case icones
        /// Top Dock au premier plan, écran de ses menus : jamais une icône. Il n'a pas de menus, un point
        /// illisible y est le fond de sa barre (les icônes de l'écran du focus répondent toutes).
        case jamais
        /// Top Dock au premier plan, autre écran : une icône, mais `rienMax` de suite au plus, d'une mesure
        /// à l'autre (sa barre d'app peut y être illisible aussi).
        case bornees
    }

    /// Mesure les icônes de chaque écran ; vrai si une largeur retenue a changé.
    func mesurer(_ ecrans: [Ecran], contexte: (Ecran) -> Contexte) -> Bool {
        masquees = false
        incomplete = false
        missionControlVu = false
        accessibilite.commencerMesure()
        var change = false
        for ecran in ecrans {
            change = mesurer(ecran, contexte: contexte(ecran)) || change
        }
        return change
    }

    func prendreAttente() {
        for (identifiant, largeur) in attente {
            debut[identifiant] = largeur
        }
        attente.removeAll()
    }

    /// `noterBorne` changerait la place : au-delà de la place connue, et de plus de 4 points (`noter`) si elle a
    /// été mesurée. L'icône de Top Dock bouge souvent d'un point ou deux, sans rien changer.
    func borneChangerait(_ borne: CGFloat?, ecran identifiant: String) -> Bool {
        guard let borne else { return false }
        guard let actuelle = debut[identifiant], !supposees.contains(identifiant) else {
            return borne > debut[identifiant] ?? 0
        }
        return borne > actuelle + 4
    }

    /// Aucune icône sondée : la borne est prise si elle dépasse la place connue.
    func noterBorne(_ borne: CGFloat?, ecran identifiant: String) -> Bool {
        guard let borne, borne > debut[identifiant] ?? 0 else { return false }
        return noter(largeur: borne, ecran: identifiant)
    }

    /// Moins de place : prise tout de suite. Place gagnée : prise seulement avec un autre changement.
    /// Retour à la largeur actuelle : l'attente éventuelle est oubliée.
    func noter(largeur: CGFloat, ecran identifiant: String) -> Bool {
        guard let actuelle = debut[identifiant], !supposees.contains(identifiant) else {
            supposees.remove(identifiant)
            entieres.remove(identifiant)
            attente[identifiant] = nil
            guard debut[identifiant] != largeur else { return false }
            debut[identifiant] = largeur
            return true
        }
        guard abs(largeur - actuelle) > 4 else {
            attente[identifiant] = nil
            return false
        }
        if largeur > actuelle {
            debut[identifiant] = largeur
            attente[identifiant] = nil
            return true
        }
        attente[identifiant] = largeur
        return false
    }

    // MARK: - Sonde d'un écran

    /// Fin d'une marche des sondes.
    private struct Marche {
        var sondes = 0
        var plafond = false
        var masquee = false
        /// Une sonde est tombée sur la bande des bureaux de Mission Control (ou App Exposé).
        var missionControl = false
        /// Bord gauche de notre barre, quand des icônes y touchent (elles ont pu pousser dessous).
        var bordBarre: CGFloat?
        /// Notre fenêtre trouvée juste après une icône, dans la place au repos d'une barre qui recouvre les icônes
        /// exprès (pas donnée à la sonde) : les icônes vont au moins jusque-là.
        var fenetreApresIcone: CGFloat?
        var precedente: Bool?
        var vraieIcone = false
        var rienDeSuite = 0
        /// `rienDeSuite` à la dernière sonde comptée comme icône (le bord gauche trouvé).
        var rienAuBord = 0
        /// Apps du fond de la barre : celles du contexte, celle lue au bord gauche de la barre (lue au
        /// premier besoin, elle dit ce qui est affiché maintenant, même si les menus n'ont pas encore été
        /// remesurés), et toute app dont un menu a été trouvé.
        var fonds: Set<pid_t> = []
        var bordLu = false
        /// La marche part d'un bord connu ; dernière abscisse sondée.
        var depuisUnBord = false
        var dernierX: CGFloat?
        var premierX: CGFloat?
        /// Ce que chaque sonde a vu, regroupé par suites (`i×12 e503×4 p`), pour le bilan.
        var vu: [(code: String, fois: Int)] = []

        mutating func noter(_ sonde: SondeBarreMenus) {
            let code = switch sonde {
            case .icone: "i"
            case let .element(pid): "e\(pid)"
            case .rien: "r"
            case .fenetre: "f"
            case let .menu(pid): "m\(pid)"
            case .notrePanneau: "p"
            case .missionControl: "c"
            }
            if let dernier = vu.last, dernier.code == code {
                vu[vu.count - 1].fois += 1
            } else {
                vu.append((code, 1))
            }
        }
    }

    private func mesurer(_ ecran: Ecran, contexte: Contexte) -> Bool {
        let identifiant = ecran.identifiant
        // Une mesure arrêtée au plafond reprend là où elle s'est arrêtée. Icônes supposées sur toute la largeur :
        // de la droite, jamais depuis cette largeur (la marche partirait du bord gauche de l'écran et chercherait la
        // première icône vers la droite, à travers les menus et la fenêtre de la barre ; arrêtée au plafond dans la
        // fenêtre, sa reprise y tombait d'abord, ne concluait rien, et la suivante recommençait à gauche, sans fin).
        let connu = reprises[identifiant]
            ?? (entieres.contains(identifiant) ? 0 : attente[identifiant] ?? debut[identifiant] ?? 0)
        // Sans bord connu, un balayage complet coûte des dizaines de sondes : après un échec, on espace. Pas pour
        // des icônes supposées sur toute la largeur : la barre resterait cachée (ou recouvrirait tout) d'autant.
        if connu <= 0, !entieres.contains(identifiant), let reste = mesuresAvantBalayage[identifiant], reste > 0 {
            mesuresAvantBalayage[identifiant] = reste - 1
            bilans[identifiant] = "sautée (balayage espacé)"
            return noterBorne(contexte.borne, ecran: identifiant)
        }
        let cadre = ecran.cadreHaut
        let comptes = connu > 0 ? illisiblesAuBord[identifiant] ?? 0 : 0
        let limite = Self.limiteGauche(cadre, finMenus: contexte.finMenus, encoche: ecran.encoche)
        let (gauche, marche) = marcher(cadre, limite: limite, connu: connu, contexte: contexte, dejaComptes: comptes)
        bilans[identifiant] = Self.bilan(cadre, limite: limite, gauche: gauche, marche: marche)
        // Mission Control (ou App Exposé) pas encore vu dans CGWindowList : rien n'est sûr, rien n'est
        // retenu ni oublié (reprise et départ de la droite restent) ; la mesure est refaite.
        guard !marche.missionControl else {
            missionControlVu = true
            return false
        }
        illisiblesAuBord[identifiant] = gauche == nil ? nil : marche.rienAuBord
        reprises[identifiant] = nil
        if marche.masquee {
            return masquee(cadre, identifiant: identifiant, fenetre: marche.fenetreApresIcone, borne: contexte.borne)
        }
        let borne = contexte.borne ?? 0
        if let bordBarre = marche.bordBarre {
            guard completes.contains(identifiant) else { return noterBorne(contexte.borne, ecran: identifiant) }
            // Écran à encoche : tout supposer viderait le côté droit et ferait traverser la barre.
            let bord = ecran.encoche == nil ? bordBarre : max(bordBarre, (marche.dernierX ?? bordBarre) - 16)
            return supposerJusquA(bord, cadre: cadre, identifiant: identifiant, borne: borne)
        }
        if marche.plafond {
            return interrompue(cadre, identifiant: identifiant, gauche: gauche, marche: marche, borne: contexte.borne)
        }
        // Première mesure complète : la place prudente cède, même si la largeur retenue ne change pas.
        let premiere = completes.insert(identifiant).inserted
        guard let gauche, marche.vraieIcone else {
            if connu <= 0 {
                let vides = (balayagesVides[identifiant] ?? 0) + 1
                balayagesVides[identifiant] = vides
                mesuresAvantBalayage[identifiant] = min(Self.espacementMaxBalayages, 1 << min(vides, 4))
            }
            return noterBorne(contexte.borne, ecran: identifiant) || premiere
        }
        balayagesVides[identifiant] = nil
        mesuresAvantBalayage[identifiant] = nil
        if gauche < limite + 16 {
            // Icônes jusqu'à l'encoche : le côté droit est plein, le côté gauche reste libre.
            let toute = ecran.encoche == nil ? cadre.width : cadre.maxX - limite
            return reserverToute(toute, identifiant: identifiant) || premiere
        }
        return noter(largeur: max(cadre.maxX - gauche + Self.marge, borne), ecran: identifiant) || premiere
    }

    /// Sondes de la barre de menus d'un écran, du bord connu (ou de la droite) vers la gauche.
    /// `dejaComptes` : points illisibles de suite déjà comptés au bord connu par la mesure précédente.
    private func marcher(
        _ cadre: CGRect,
        limite: CGFloat,
        connu: CGFloat,
        contexte: Contexte,
        dejaComptes: Int
    ) -> (CGFloat?, Marche) {
        let y = cadre.minY + 10
        let accessibilite = accessibilite
        let horloge = horloge
        let depart = horloge()
        var marche = Marche()
        marche.fonds = contexte.fonds
        // Parti d'un bord connu : il y a des icônes.
        marche.depuisUnBord = connu > 0
        marche.vraieIcone = connu > 0
        // La première sonde tombe sur le bord connu : s'il était illisible, elle le recompte.
        marche.rienDeSuite = max(0, dejaComptes - 1)
        let gauche = MiseEnPage.bordGaucheIcones(
            connu: connu,
            droite: cadre.maxX,
            // Les icônes ne passent pas l'encoche : la première se cherche à sa droite.
            milieu: max(cadre.midX, limite),
            limite: limite
        ) { x in
            guard !marche.masquee, !marche.plafond, marche.bordBarre == nil, !marche.missionControl else {
                return false
            }
            guard marche.sondes < sondesMax, horloge().timeIntervalSince(depart) < Self.dureeMax else {
                marche.plafond = true
                return false
            }
            marche.sondes += 1
            marche.dernierX = x
            marche.premierX = marche.premierX ?? x
            let sonde = accessibilite.sonder(CGPoint(x: x, y: y))
            marche.noter(sonde)
            if case .element = sonde, !marche.bordLu {
                // Ce qui est affiché au bord gauche de la barre de menus de cet écran : son fond.
                marche.bordLu = true
                switch accessibilite.sonder(CGPoint(x: cadre.minX + 4, y: y)) {
                case let .element(pid), let .menu(pid):
                    marche.fonds.insert(pid)
                case .missionControl:
                    marche.missionControl = true
                default:
                    if let repli = contexte.repli {
                        marche.fonds.insert(repli)
                    }
                }
            }
            let icone = Self.classer(sonde, x: x, contexte: contexte, marche: &marche)
            marche.precedente = icone
            if icone {
                marche.rienAuBord = marche.rienDeSuite
            }
            return icone
        }
        return (gauche, marche)
    }

    /// Bilan d'une marche, abscisses depuis le bord gauche de l'écran : `de 2552 à 1888, 41 sondes,
    /// fin bord trouvé ; fonds 503 ; vu i×40 e503`.
    private static func bilan(_ cadre: CGRect, limite: CGFloat, gauche: CGFloat?, marche: Marche) -> String {
        let fin = if marche.missionControl {
            "mission control"
        } else if marche.masquee {
            "masquée"
        } else if marche.bordBarre != nil {
            "barre touchée"
        } else if marche.plafond {
            "plafond"
        } else if let gauche, marche.vraieIcone {
            gauche < limite + 16 ? "milieu atteint" : "bord trouvé"
        } else {
            "aucune icône"
        }
        func local(_ x: CGFloat?) -> String {
            x.map { String(format: "%.0f", $0 - cadre.minX) } ?? "-"
        }
        let fonds = marche.fonds.isEmpty ? "aucun" : marche.fonds.sorted().map(String.init).joined(separator: ", ")
        let vu = marche.vu.map { $0.fois > 1 ? "\($0.code)×\($0.fois)" : $0.code }.joined(separator: " ")
        return "de \(local(marche.premierX)) à \(local(marche.dernierX)), \(marche.sondes) sondes, fin \(fin) ; "
            + "fonds \(fonds) ; vu \(vu.isEmpty ? "rien" : vu)"
    }

    /// Une sonde est-elle une icône ? Met à jour la marche (barre rencontrée, illisibles de suite).
    private static func classer(
        _ sonde: SondeBarreMenus,
        x: CGFloat,
        contexte: Contexte,
        marche: inout Marche
    ) -> Bool {
        if case .notrePanneau = sonde {
            // Après un trou : la fin des icônes. Collée à une icône (ou dès la première sonde) : elle
            // cache peut-être des icônes.
            if marche.precedente == false {
                return false
            }
            if let barre = contexte.barres?.first(where: { x >= $0.minX && x <= $0.maxX }) {
                marche.bordBarre = barre.minX
            } else {
                marche.masquee = true
                // Pendant un survol (`barres` à nil), la fenêtre est étendue : rien n'est supposé sous elle. Hors
                // survol aussi, elle peut l'être encore (disposition gardée après un clic, cadre retenu au retour de
                // la loupe) : seule la place au repos d'une barre qui recouvre les icônes dit où elles vont, à un
                // pas de sonde près (au-delà, elles ne seraient plus recouvertes et le survol ne dégagerait rien).
                let auRepos = contexte.recouvrante.flatMap { repos in
                    x >= repos.minX && x <= repos.maxX + 16 ? min(x, repos.maxX) : nil
                }
                marche.fenetreApresIcone = marche.precedente == true && contexte.barres != nil ? auRepos : nil
            }
            return false
        }
        if case .missionControl = sonde {
            marche.missionControl = true
            return false
        }
        if case .rien = sonde {
            marche.rienDeSuite += 1
            // Top Dock au premier plan (ses réglages) : sa barre d'app peut être illisible ; comptée sans
            // limite, la sonde courait jusqu'à la barre de pastilles et la faisait reculer, de quelques
            // sondes à chaque mesure. La borne de l'icône de Top Dock reste sûre.
            switch contexte.illisibles {
            case .jamais:
                return false
            case .bornees:
                return marche.rienDeSuite <= rienMax
            case .icones:
                return marche.vraieIcone || marche.rienDeSuite <= rienMax
            }
        }
        marche.rienDeSuite = 0
        if case let .menu(pid) = sonde {
            // Un menu d'app : son fond de barre n'est pas une icône non plus.
            marche.fonds.insert(pid)
        }
        let icone = MiseEnPage.estIcone(sonde, fonds: marche.fonds) ?? false
        if icone {
            marche.vraieIcone = true
        }
        return icone
    }
}

extension MesureIcones {
    /// Mesure écartée avant toute sonde : Mission Control ou App Exposé affiché (`MiseEnPage`). Rien
    /// n'est retenu ni oublié ; seul le bilan le dit.
    func ecarter(_ ecrans: [Ecran]) {
        for ecran in ecrans {
            bilans[ecran.identifiant] = "écartée (mission control affiché)"
        }
    }

    /// Encore des icônes en arrivant à la limite (fin des menus, ou milieu de l'écran) : leur bord est
    /// inconnu, toute la largeur est réservée et la barre se cache plutôt que de recouvrir des icônes. Les
    /// mesures suivantes repartent de la droite (`entieres`).
    private func reserverToute(_ largeur: CGFloat, identifiant: String) -> Bool {
        supposees.insert(identifiant)
        entieres.insert(identifiant)
        attente[identifiant] = nil
        guard debut[identifiant] != largeur else { return false }
        debut[identifiant] = largeur
        return true
    }

    /// Mesure arrêtée au plafond : ce qui est trouvé est un minimum (pris s'il dépasse la place connue,
    /// jamais une place gagnée), et la suivante reprend depuis là. Sans bord connu ni aucune icône dans
    /// les premières sondes depuis la droite, il n'y en a pas (elles sont alignées à droite).
    private func interrompue(
        _ cadre: CGRect,
        identifiant: String,
        gauche: CGFloat?,
        marche: Marche,
        borne: CGFloat?
    ) -> Bool {
        if let gauche, marche.vraieIcone {
            let largeur = cadre.maxX - gauche + Self.marge
            reprises[identifiant] = largeur
            incomplete = true
            let minimum = max(largeur, borne ?? 0)
            guard minimum > debut[identifiant] ?? 0 else { return false }
            return noter(largeur: minimum, ecran: identifiant)
        }
        if marche.depuisUnBord, let dernier = marche.dernierX, dernier < cadre.maxX - 8 {
            // Recherche vers la droite (icônes plus étroites) pas finie : elle reprend où elle s'est arrêtée.
            reprises[identifiant] = cadre.maxX - dernier + Self.marge
            incomplete = true
        } else if !completes.contains(identifiant) {
            // Démarrage : pas de conclusion sur une mesure interrompue (des points illisibles peuvent être
            // des icônes) ; la suivante part de la place connue et va au bout.
            incomplete = true
        }
        return noterBorne(borne, ecran: identifiant)
    }

    /// Sonde tombée sur notre fenêtre hors des barres données : rien de sûr, pas de place gagnée en attente (on ne
    /// sait pas où sont les icônes) ; la borne de l'icône de Top Dock, elle, reste sûre. Des icônes supposées sur
    /// toute la largeur, collées à la fenêtre (`fenetre`), le sont désormais jusqu'à elle : la place revient entre
    /// les menus et la barre, le survol des icônes peut couper la fenêtre et la mesure suivante voir leur vrai bord.
    private func masquee(_ cadre: CGRect, identifiant: String, fenetre: CGFloat?, borne: CGFloat?) -> Bool {
        masquees = true
        attente[identifiant] = nil
        if entieres.contains(identifiant), let fenetre {
            return supposerJusquA(fenetre, cadre: cadre, identifiant: identifiant, borne: borne ?? 0)
        }
        return noterBorne(borne, ecran: identifiant)
    }

    /// Des icônes touchent notre barre : on les suppose jusqu'à son bord gauche. La barre recule, et la
    /// mesure suivante voit le vrai bord. Jamais moins qu'avant, sauf des icônes supposées sur toute la largeur
    /// (`entieres`).
    private func supposerJusquA(_ bordBarre: CGFloat, cadre: CGRect, identifiant: String, borne: CGFloat) -> Bool {
        let supposee = max(cadre.maxX - bordBarre + Self.marge, borne)
        let actuelle = debut[identifiant] ?? 0
        guard supposee > actuelle || (entieres.contains(identifiant) && supposee < actuelle) else { return false }
        debut[identifiant] = supposee
        attente[identifiant] = nil
        supposees.insert(identifiant)
        entieres.remove(identifiant)
        return true
    }
}
