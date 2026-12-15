import AppKit

/// Mesure de l'apparition du « + », coupée par défaut : activée par `--mesurer-plus` au lancement ou
/// par la notification distribuée `Diagnostic.mesurerPlus`. Active, elle relève à
/// chaque image de l'apparition (horloge d'images de la barre, 0,5 s au plus, puis arrêt) le cadre écran
/// de la fenêtre de la barre et les cadres affichés des pastilles, des logos, du « + » et du verre, en
/// coordonnées du haut. `--diagnostic` les donne en lignes `Apparition + …`. Rien ne tourne au repos,
/// ni pendant une apparition quand elle est coupée.
@MainActor
final class MesureApparitionPlus: NSObject {
    /// Une image : fenêtre de la barre et cadres affichés, en coordonnées du haut.
    struct Image {
        var fenetre: CGRect
        var cadres: CadresAffiches
    }

    /// Relevé d'une apparition sur un écran : l'image 0 juste avant, puis une par image affichée.
    struct Releve {
        let ecran: String
        /// Le « + » apparaît seul (pastilles inchangées), pas avec l'extension des logos coupés.
        let seul: Bool
        /// Rang de la pastille que le « + » suit : celles d'après (et leurs logos) glissent de sa place, elles ne
        /// comptent pas parmi les cadres qui ne doivent pas bouger. `nil` : aucune n'est exclue.
        var apres: Int?
        var images: [Image]
        var fini = false
    }

    /// Durée relevée après le début de l'apparition (le glissement dure 0,35 s).
    static let duree: CFTimeInterval = 0.5
    /// Images gardées au plus par relevé (0,5 s à 120 Hz, et de la marge).
    static let maxImages = 90

    /// Activée ou coupée, elle repart de zéro : aucun relevé d'avant ne peut passer pour celui d'un nouvel
    /// essai (le script lit le diagnostic avant de la couper).
    var active = false {
        didSet {
            arreter()
            releves.removeAll()
        }
    }

    /// Dernier relevé de chaque écran.
    private(set) var releves: [String: Releve] = [:]
    private var lien: CADisplayLink?
    private var lecture: (() -> Image?)?
    private var ecranEnCours: String?
    private var debut: CFTimeInterval = 0

    /// Avant l'apparition du « + » sur `ecran` : l'image 0, puis une image par image affichée par `vue`.
    /// Sans effet quand la mesure est coupée.
    func commencer(ecran: String, seul: Bool, apres: Int? = nil, vue: NSView, lire: @escaping () -> Image?) {
        guard active, let premiere = lire() else { return }
        arreter()
        releves[ecran] = Releve(ecran: ecran, seul: seul, apres: apres, images: [premiere])
        ecranEnCours = ecran
        lecture = lire
        debut = CACurrentMediaTime()
        let horloge = vue.displayLink(target: self, selector: #selector(imageAffichee(_:)))
        horloge.add(to: .main, forMode: .common)
        lien = horloge
    }

    @objc private func imageAffichee(_: CADisplayLink) {
        relever()
    }

    /// Une image de plus (horloge d'images, ou tests), jusqu'à `duree` ou `maxImages`.
    func relever(maintenant: CFTimeInterval = CACurrentMediaTime()) {
        guard let ecran = ecranEnCours, var releve = releves[ecran], let image = lecture?() else {
            arreter()
            return
        }
        releve.images.append(image)
        releves[ecran] = releve
        if maintenant - debut >= Self.duree || releve.images.count >= Self.maxImages {
            arreter()
        }
    }

    /// Fin du relevé en cours (horloge arrêtée).
    func arreter() {
        lien?.invalidate()
        lien = nil
        lecture = nil
        if let ecran = ecranEnCours {
            releves[ecran]?.fini = true
        }
        ecranEnCours = nil
    }

    /// La barre de `ecran` est retirée ou remplacée : son relevé en cours s'arrête (l'horloge tient à sa vue).
    func arreter(ecran: String) {
        if ecranEnCours == ecran {
            arreter()
        }
    }

    // MARK: - Lignes du diagnostic

    /// `Apparition + : mesure active | inactive`, puis pour chaque écran mesuré une ligne par image et la
    /// synthèse (format stable, lu mot à mot par des outils externes).
    func lignes() -> [String] {
        var lignes = ["Apparition + : mesure \(active ? "active" : "inactive")"]
        for ecran in releves.keys.sorted() {
            guard let releve = releves[ecran] else { continue }
            for (numero, image) in releve.images.enumerated() {
                lignes.append("Apparition + \(ecran) image \(numero) : \(Self.texte(image))")
            }
            lignes.append(Self.synthese(releve))
        }
        return lignes
    }

    /// « Apparition + <écran> : décalage max des cadres existants D pt (N images, + seul ; verre : bord
    /// gauche G pt, bord droit à R pt de la rangée, masque sur M images) » ; avec le repli, « repli : verre
    /// non mesuré » (son effet couvre toute la fenêtre).
    static func synthese(_ releve: Releve) -> String {
        let ecarts = ecartsMax(releve.images, apres: releve.apres)
        // Masque posé sur le fond, ou masque du conteneur posé, retiré ou remplacé depuis la première image.
        let conteneur = releve.images.first?.cadres.masqueConteneur
        let masques = releve.images.dropFirst().count { $0.cadres.masque || $0.cadres.masqueConteneur != conteneur }
        let genre = releve.seul ? "+ seul" : "avec l'extension des logos"
        let encours = releve.fini ? "" : ", en cours"
        let fond = releve.images.first?.cadres.repli == true
            ? "repli : verre non mesuré"
            : "verre : bord gauche " + String(format: "%.1f", ecarts.bordGaucheVerre) + " pt, bord droit à "
            + String(format: "%.1f", ecartBordDroit(releve.images)) + " pt de la rangée, masque sur \(masques) images"
        return "Apparition + \(releve.ecran) : décalage max des cadres existants "
            + String(format: "%.1f", ecarts.existants) + " pt (\(releve.images.count) images, \(genre)\(encours) ; "
            + "\(fond))"
    }

    /// Plus grand écart entre le bord droit du verre et celui qu'il doit avoir, un pixel en dedans de la rangée
    /// affichée (`CadresAffiches.retraitVerre`), au-delà du chemin parcouru par la rangée depuis l'image
    /// précédente (le verre est posé pour l'image qui vient : il peut avoir une image d'avance). Pur.
    nonisolated static func ecartBordDroit(_ images: [Image]) -> CGFloat {
        zip(images, images.dropFirst()).reduce(0) { pire, paire in
            let (avant, image) = paire
            let deplacement = abs(image.cadres.rangee.maxX - avant.cadres.rangee.maxX)
            let ecart = abs(image.cadres.verre.maxX - (image.cadres.rangee.maxX - image.cadres.retraitVerre))
            return max(pire, ecart - deplacement)
        }
    }

    /// Plus grand écart, sur toutes les images après la première, des cadres déjà là à l'image 0 :
    /// fenêtre (origine et hauteur : elle peut s'élargir vers la droite), pastilles et logos (cadre
    /// entier) ; et du bord gauche, du haut et de la hauteur du fond. Les pastilles après celle que le « + »
    /// suit (`apres`) et leurs logos glissent de sa place : ils ne comptent pas. Pur.
    nonisolated static func ecartsMax(
        _ images: [Image],
        apres: Int? = nil
    ) -> (existants: CGFloat, bordGaucheVerre: CGFloat) {
        guard let reference = images.first else { return (0, 0) }
        let gardees = reference.cadres.pastilles.filter { pastille in apres.map { pastille.rang <= $0 } ?? true }
        let pastilles = Dictionary(gardees.map { ($0.rang, $0.cadre) }) { premier, _ in premier }
        // Logos des pastilles qui glissent : à droite du bord gauche de la première d'entre elles.
        let limite = apres.flatMap { borne in reference.cadres.pastilles.first { $0.rang == borne + 1 }?.cadre.minX }
        let logosGardes = reference.cadres.logos.filter { logo in limite.map { logo.cadre.minX < $0 } ?? true }
        let logos = Dictionary(logosGardes.map { ($0.fenetre, $0.cadre) }) { premier, _ in premier }
        var existants: CGFloat = 0
        var verre: CGFloat = 0
        for image in images.dropFirst() {
            let fenetre = image.fenetre
            existants = max(
                existants,
                abs(fenetre.minX - reference.fenetre.minX),
                abs(fenetre.minY - reference.fenetre.minY),
                abs(fenetre.height - reference.fenetre.height)
            )
            for (rang, cadre) in image.cadres.pastilles {
                if let avant = pastilles[rang] {
                    existants = max(existants, ecart(cadre, avant))
                }
            }
            for (fenetre, cadre) in image.cadres.logos {
                if let avant = logos[fenetre] {
                    existants = max(existants, ecart(cadre, avant))
                }
            }
            let fond = image.cadres.verre
            let fondAvant = reference.cadres.verre
            verre = max(
                verre,
                abs(fond.minX - fondAvant.minX),
                abs(fond.minY - fondAvant.minY),
                abs(fond.height - fondAvant.height)
            )
        }
        return (existants, verre)
    }

    /// Plus grand écart entre les bords de deux cadres.
    nonisolated static func ecart(_ cadre: CGRect, _ autre: CGRect) -> CGFloat {
        max(
            abs(cadre.minX - autre.minX),
            abs(cadre.minY - autre.minY),
            abs(cadre.maxX - autre.maxX),
            abs(cadre.maxY - autre.maxY)
        )
    }

    private static func texte(_ image: Image) -> String {
        var parties = ["fenêtre \(texte(image.fenetre))"]
        parties += image.cadres.pastilles.map { "pastille \($0.rang + 1) \(texte($0.cadre))" }
        parties += image.cadres.logos.map { "logo \($0.fenetre) \(texte($0.cadre))" }
        if let plus = image.cadres.plus {
            parties.append("plus \(texte(plus)) o " + String(format: "%.2f", image.cadres.opacitePlus))
        }
        parties.append("verre \(texte(image.cadres.verre)) masque \(image.cadres.masque ? "oui" : "non")")
        return parties.joined(separator: " ; ")
    }

    private static func texte(_ cadre: CGRect) -> String {
        let valeurs = [cadre.minX, cadre.minY, cadre.width, cadre.height].map { String(format: "%.1f", $0) }
        return "x \(valeurs[0]) y \(valeurs[1]) l \(valeurs[2]) h \(valeurs[3])"
    }
}

extension CadresAffiches {
    /// Les mêmes cadres décalés de `origine` (repère de la vue vers les coordonnées du haut de l'écran).
    func decales(de origine: CGPoint) -> CadresAffiches {
        var cadres = self
        cadres.pastilles = pastilles.map { ($0.rang, $0.cadre.offsetBy(dx: origine.x, dy: origine.y)) }
        cadres.logos = logos.map { ($0.fenetre, $0.cadre.offsetBy(dx: origine.x, dy: origine.y)) }
        cadres.plus = plus?.offsetBy(dx: origine.x, dy: origine.y)
        cadres.verre = verre.offsetBy(dx: origine.x, dy: origine.y)
        cadres.rangee = rangee.offsetBy(dx: origine.x, dy: origine.y)
        return cadres
    }
}
