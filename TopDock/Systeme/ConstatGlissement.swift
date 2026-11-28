import AppKit

/// Ce que l'écoute a vu du dernier glissement, pour `--diagnostic` (« Glissement (écoute) : … »).
struct ConstatGlissement: Sendable, Equatable {
    /// Point de l'appui (coordonnées du haut) et numéro de la fenêtre sous la souris donné par macOS
    /// (0 : aucun).
    var appui: CGPoint
    var numeroMacOS: Int
    /// La fenêtre tenue a été lue (au premier glissement).
    var lue = false
    var tenue: CadreFenetre?
    /// Pourquoi aucune fenêtre n'est tenue.
    var refus: String?
    /// Dernier cadre relu sur une barre, tant que la fenêtre n'a pas été vue bouger.
    var dernierCadre: CGRect?
    var bougee = false
    /// Glissements vus depuis l'appui (publiés avec la prochaine étape notable).
    var glissements = 0
    var derniereEtape: EvenementGlissement?
    var relache = false

    static func texte(_ cadre: CGRect) -> String {
        String(format: "x %.1f y %.1f l %.1f h %.1f", cadre.minX, cadre.minY, cadre.width, cadre.height)
    }

    var description: String {
        var parties =
            [String(format: "appui x %.1f y %.1f", appui.x, appui.y) + " (fenêtre \(numeroMacOS) selon macOS)"]
        if !lue {
            parties.append("fenêtre tenue pas encore lue")
        } else if let tenue {
            parties.append("fenêtre tenue \(tenue.numero) (\(Self.texte(tenue.cadre)))")
        } else {
            parties.append("aucune fenêtre tenue (\(refus ?? "?"))")
        }
        parties.append("\(glissements) glissements")
        if bougee {
            parties.append("vue bouger")
        } else if let dernierCadre {
            parties.append("pas vue bouger (dernier cadre \(Self.texte(dernierCadre)))")
        } else if tenue != nil {
            parties.append("pas relue sur une barre")
        }
        switch derniereEtape {
        case let .dedans(point):
            parties.append(String(format: "dernière étape : sur une barre en x %.1f y %.1f", point.x, point.y))
        case .dehors:
            parties.append("dernière étape : ressortie de la barre")
        case .fin:
            parties.append("dernière étape : fin")
        case nil:
            parties.append("aucune étape rendue à la barre")
        }
        parties.append(relache ? "relâché" : "bouton enfoncé")
        return parties.joined(separator: ", ")
    }
}

/// Lecture des fenêtres par CGWindowList.
struct LecteurCGWindowList: LecteurFenetres {
    func lireTenue(numero: Int, en point: CGPoint) -> (CadreFenetre?, refus: String?) {
        let notrePid = ProcessInfo.processInfo.processIdentifier
        let fenetre = Self.fenetreSousLAppui(
            decrite: numero > 0 ? Self.decrire(numero) : nil,
            affichees: { Self.affichees() },
            en: point,
            ecrans: { Self.cadresEcrans() },
            notrePid: notrePid
        )
        return Self.tenue(fenetre, numero: numero, notrePid: notrePid)
    }

    /// Fenêtre sous l'appui : celle que macOS donne, sinon (aucun numéro : constaté avec des
    /// événements simulés ; ou le curseur d'un enregistrement de l'écran) la liste lue par `affichees`.
    /// Pur, aux deux lectures près.
    nonisolated static func fenetreSousLAppui(
        decrite: FenetreVisible?,
        affichees: () -> [FenetreVisible],
        en point: CGPoint,
        ecrans: () -> [CGRect],
        notrePid: pid_t
    ) -> FenetreVisible? {
        if let decrite, !decrite.estCurseur {
            return decrite
        }
        return sousLAppui(affichees(), en: point, ecrans: ecrans(), notrePid: notrePid)
    }

    func cadre(de numero: Int) -> CGRect? {
        Self.decrire(numero)?.cadre
    }

    /// Fenêtre sous l'appui quand macOS n'en donne pas (de la plus en avant à la plus en arrière) : la
    /// première non transparente qui contient le point, en sautant les surcouches d'un autre processus,
    /// de couche autre que 0, qui couvrent tout un écran (le Centre de notifications reste parfois en
    /// surcouche transparente sur tout l'écran, et les clics la traversent : constaté,
    /// fenêtre de couche 21 de 2560 × 1440 prise pour la fenêtre tenue), et le curseur d'un
    /// enregistrement de l'écran. Pur.
    nonisolated static func sousLAppui(
        _ fenetres: [FenetreVisible],
        en point: CGPoint,
        ecrans: [CGRect],
        notrePid: pid_t
    ) -> FenetreVisible? {
        fenetres.first { fenetre in
            guard SuiviGlissement.contient(fenetre.cadre, point), fenetre.alpha > 0, !fenetre.estCurseur else {
                return false
            }
            let surcouche = fenetre.pid != notrePid && fenetre.couche != 0
                && ecrans.contains { fenetre.cadre.contains($0) }
            return !surcouche
        }
    }

    /// Fenêtre tenue, ou motif du refus, d'après la seule fenêtre lue sous l'appui. Pur.
    nonisolated static func tenue(
        _ fenetre: FenetreVisible?,
        numero: Int,
        notrePid: pid_t
    ) -> (CadreFenetre?, refus: String?) {
        guard let fenetre, estFenetreDApp(fenetre, notrePid: notrePid) else {
            return (nil, motif(fenetre, numero: numero, notrePid: notrePid))
        }
        return (CadreFenetre(numero: fenetre.numero, cadre: fenetre.cadre), nil)
    }

    /// Pourquoi la fenêtre sous l'appui n'est pas tenue. Pur.
    nonisolated static func motif(_ fenetre: FenetreVisible?, numero: Int, notrePid: pid_t) -> String {
        guard let fenetre else {
            return numero > 0 ? "fenêtre \(numero) sans description" : "macOS n'a donné aucune fenêtre, aucune au point"
        }
        if fenetre.pid == notrePid {
            return "fenêtre \(fenetre.numero) de Top Dock"
        }
        return "fenêtre \(fenetre.numero) : \(fenetre.texte), pas une fenêtre d'app"
    }

    /// Fenêtre d'app d'une autre app : couche 0 (ni barre de menus, ni Dock, ni bureau du Finder).
    nonisolated static func estFenetreDApp(_ fenetre: FenetreVisible, notrePid: pid_t) -> Bool {
        fenetre.couche == 0 && fenetre.pid != notrePid
    }

    private static func decrire(_ numero: Int) -> FenetreVisible? {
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

    /// Bornes des écrans actifs, en coordonnées du haut (comme `kCGWindowBounds`).
    private static func cadresEcrans() -> [CGRect] {
        var nombre: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &nombre)
        var ecrans = [CGDirectDisplayID](repeating: 0, count: Int(nombre))
        CGGetActiveDisplayList(nombre, &ecrans, &nombre)
        return ecrans.prefix(Int(nombre)).map(CGDisplayBounds)
    }

    private static func affichees() -> [FenetreVisible] {
        let infos = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        return infos.compactMap(FenetreVisible.init)
    }
}

extension GlissementsCGEventTap {
    /// Fenêtre tenue au dernier glissement (lue au premier glissement), `nil` si aucune.
    var fenetreTenue: CGWindowID? {
        etat?.dernierGlissement?.tenue.flatMap { CGWindowID(exactly: $0.numero) }
    }
}
