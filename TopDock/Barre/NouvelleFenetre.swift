import Foundation

/// Moyen d'ouvrir une nouvelle fenêtre d'une app, et ce que le menu de Top Dock en dit.
struct MoyenNouvelleFenetre: Equatable, Sendable {
    enum Genre: Equatable, Sendable {
        /// Activer l'élément de menu.
        case menu
        /// Envoyer ⌘N à l'app (l'élément au raccourci ⌘N n'est pas une « nouvelle fenêtre » connue).
        case commandeN
    }

    /// Élément choisi, avec son titre (vérifié avant d'agir).
    let chemin: CheminMenu
    let genre: Genre
    /// « Nouvelle fenêtre » pour un titre connu ; sinon le vrai titre de l'élément (« Nouvelle note »).
    let libelle: String
}

/// Choix de l'élément de menu qui ouvre une nouvelle fenêtre (logique pure, testée directement).
///
/// La barre de menus est lue une seule fois ; ses menus dans l'ordre Fichier (rang 2, Shell pour
/// Terminal), menu de l'app (rang 1), menu suivant (rang 3), en `limite` au plus. Priorité :
/// 1. un titre connu, exact (« Nouvelle fenêtre », « New Window »…), dans l'un des trois menus ;
/// 2. un titre qui commence par un titre connu (« Nouvelle fenêtre Finder »), sauf fenêtre privée ;
/// un élément à sous-menu (Terminal : « Nouvelle fenêtre › profil ») vaut son premier élément actif ;
/// 3. une « Fenêtre » dans le sous-menu « Nouveau » (Xcode : « New › Window ») ;
/// 4. un élément actif au raccourci ⌘N et au titre non vide (« Nouveau » de TextEdit, « Nouvelle
///    note ») : ⌘N est envoyé, et le menu de Top Dock montre ce vrai titre.
/// Élément trouvé mais grisé, barre de menus illisible, ou rien : `nil` (élément grisé ; jamais de ⌘N
/// à l'aveugle).
enum ChoixNouvelleFenetre {
    static let ordreMenus = [2, 1, 3]
    static let libelle = String(localized: "Nouvelle fenêtre", comment: "Menu: open a new window of the app")
    static let titres = [
        "nouvelle fenêtre", "new window", "neues fenster", "nueva ventana", "nuova finestra", "nova janela",
        "nieuw venster",
    ]
    /// Sous-menus « Nouveau » et, dedans, les titres d'une fenêtre (Xcode : « New › Window »).
    static let titresNouveau = ["nouveau", "new", "neu", "nuevo", "nuovo", "novo", "nieuw"]
    static let titresFenetre = ["fenêtre", "window", "fenster", "ventana", "finestra", "janela", "venster"]
    /// Mots d'une fenêtre privée, qui n'est pas « une nouvelle fenêtre » de l'app.
    static let exclus = ["privé", "private", "incognito", "inprivate", "privat", "privada", "privata"]

    static func choisir(
        dans menus: MenusApps,
        pid: pid_t,
        limite: Duration = .milliseconds(100)
    ) -> MoyenNouvelleFenetre? {
        guard menus.autorise, let barre = menus.barre(pid: pid) else { return nil }
        let debut = ContinuousClock.now
        var commandeN: MoyenNouvelleFenetre?
        var commandeNGrisee = false
        var dansNouveau: MoyenNouvelleFenetre?
        for rang in ordreMenus {
            let elements = barre.elements(menu: rang)
            if let trouve = chercher(elements) {
                return resoudre(rang, trouve, elements[trouve], barre: barre)
            }
            if dansNouveau == nil {
                dansNouveau = fenetreDansNouveau(rang, elements, barre: barre)
            }
            if commandeN == nil, !commandeNGrisee,
               let index = elements.firstIndex(where: { $0.estCommandeN && !$0.titre.isEmpty })
            {
                let element = elements[index]
                if element.actif, !element.sousMenu {
                    let chemin = CheminMenu(menu: rang, elements: [index], titre: element.titre)
                    commandeN = MoyenNouvelleFenetre(chemin: chemin, genre: .commandeN, libelle: element.titre)
                } else {
                    commandeNGrisee = true
                }
            }
            guard ContinuousClock.now - debut < limite else { break }
        }
        return dansNouveau ?? commandeN
    }

    /// « Fenêtre » active dans le sous-menu « Nouveau » de ce menu (Xcode : « New › Window »).
    private static func fenetreDansNouveau(
        _ menu: Int,
        _ elements: [ElementMenuApp],
        barre: any BarreMenusApp
    ) -> MoyenNouvelleFenetre? {
        guard let rang = elements.firstIndex(where: { $0.sousMenu && titresNouveau.contains(normaliser($0.titre)) })
        else {
            return nil
        }
        let sous = barre.sousElements(menu: menu, elements: [rang])
        guard let index = sous.firstIndex(where: { titresFenetre.contains(normaliser($0.titre)) }),
              sous[index].actif, !sous[index].sousMenu
        else {
            return nil
        }
        return MoyenNouvelleFenetre(
            chemin: CheminMenu(menu: menu, elements: [rang, index], titre: sous[index].titre),
            genre: .menu,
            libelle: libelle
        )
    }

    /// Rang de l'élément « nouvelle fenêtre » d'un menu : titre exact d'abord, puis préfixe.
    static func chercher(_ elements: [ElementMenuApp]) -> Int? {
        let titres = elements.map { normaliser($0.titre) }
        if let exact = titres.firstIndex(where: { Self.titres.contains($0) }) {
            return exact
        }
        return titres.firstIndex { titre in
            Self.titres.contains { titre.hasPrefix($0 + " ") } && !exclus.contains { titre.contains($0) }
        }
    }

    /// Élément trouvé : lui-même s'il est actif, le premier élément actif de son sous-menu s'il en a un.
    private static func resoudre(
        _ menu: Int,
        _ rang: Int,
        _ element: ElementMenuApp,
        barre: any BarreMenusApp
    ) -> MoyenNouvelleFenetre? {
        guard element.actif else { return nil }
        guard element.sousMenu else {
            return MoyenNouvelleFenetre(
                chemin: CheminMenu(menu: menu, elements: [rang], titre: element.titre),
                genre: .menu,
                libelle: libelle
            )
        }
        let sous = barre.sousElements(menu: menu, elements: [rang])
        guard let index = sous.firstIndex(where: { $0.actif && !$0.sousMenu && !$0.titre.isEmpty }) else {
            return nil
        }
        return MoyenNouvelleFenetre(
            chemin: CheminMenu(menu: menu, elements: [rang, index], titre: sous[index].titre),
            genre: .menu,
            libelle: libelle
        )
    }

    /// Minuscules, sans points de suspension ni espaces insécables.
    static func normaliser(_ titre: String) -> String {
        var texte = titre.lowercased().replacingOccurrences(of: "\u{00A0}", with: " ")
        for fin in ["…", "..."] where texte.hasSuffix(fin) {
            texte.removeLast(fin.count)
        }
        return texte.trimmingCharacters(in: .whitespaces)
    }
}

extension MenusApps {
    /// Ouvre une nouvelle fenêtre de l'app. L'élément doit avoir encore son titre au même chemin ;
    /// sinon le choix est refait, et seul un élément au même libellé convient. Rien ne correspond :
    /// rien n'est fait (`nil`). Renvoie le moyen utilisé.
    @discardableResult
    func ouvrir(_ moyen: MoyenNouvelleFenetre, pid: pid_t) -> MoyenNouvelleFenetre? {
        var utilise = moyen
        if titre(menu: moyen.chemin.menu, elements: moyen.chemin.elements, pid: pid) != moyen.chemin.titre {
            guard let nouveau = ChoixNouvelleFenetre.choisir(dans: self, pid: pid), nouveau.libelle == moyen.libelle
            else {
                return nil
            }
            utilise = nouveau
        }
        switch utilise.genre {
        case .menu:
            activer(utilise.chemin, pid: pid)
        case .commandeN:
            envoyerCommandeN(pid: pid)
        }
        return utilise
    }
}
