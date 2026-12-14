import SwiftUI
import UIKit
///
/// Tous les tokens vivent ici, en un seul endroit. Les vues ne
/// définissent aucune couleur, aucune marge, aucune courbe propre.
///
/// Système visuel v25 — minimalisme monochrome radical.
/// Aucune couleur : noir #0A0A0A, blanc #FAFAFA, gris dérivés de
/// l'encre. SF uniquement, hiérarchie par poids et espace
/// (Things, Drafts), contenu héros et navigation discrète
/// (HIG iOS 26), monochrome fonctionnel (Nothing), less but
/// better (Rams). Chaque élément justifie sa présence ou
/// disparaît. La signature reste dans le mouvement : particules
/// fines blanc/gris, sons et haptiques discrets.
enum DS {
    // MARK: Palette — blanc, gris, noir, rien d'autre

    private static func dynamic(dark: UIColor, light: UIColor) -> Color {
        Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark ? dark : light
        })
    }

    private static func hex(_ value: UInt32) -> UIColor {
        UIColor(
            red: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
    }

    /// Fond : noir #0A0A0A en sombre, blanc #FFFFFF en clair.
    static let paper = dynamic(dark: hex(0x0A0A0A), light: hex(0xFFFFFF))
    /// Surface relevée (dock) : gris neutre, toujours lisible.
    static let surface = dynamic(dark: hex(0x1C1C1E), light: hex(0xF2F2F2))
    /// Encre : blanc #FAFAFA en sombre, noir #0A0A0A en clair.
    static let ink = dynamic(dark: hex(0xFAFAFA), light: hex(0x0A0A0A))
    /// Gris secondaire, dérivé de l'encre — jamais une teinte.
    static var inkSecondary: Color { ink.opacity(0.55) }
    /// Gris tertiaire : annotations, icônes inactives.
    static var inkTertiary: Color { ink.opacity(0.35) }
    /// « Accent » monochrome : l'encre elle-même. L'état actif,
    /// l'action principale et les échéances se disent en plein,
    /// pas en couleur.
    static var accent: Color { ink }
    static var accentText: Color { ink }
    /// Encre inversée, sur aplat d'encre (Capturer, case cochée,
    /// toast) : le fond.
    static var onAccent: Color { paper }
    /// Surlignage du passage source : gris d'encre à 14 %.
    static var highlight: Color { ink.opacity(0.14) }
    /// Filet fin, 10 % d'encre.
    static var hairline: Color { ink.opacity(0.10) }
    /// Toggle activé : gris moyen neutre, pouce blanc visible
    /// dans les deux modes.
    static let toggleTint = dynamic(dark: hex(0x636366), light: hex(0x8E8E93))

    // MARK: Mesures — marges 20, grille 8

    /// Marge de page horizontale, identique partout.
    static let margin: CGFloat = 20
    enum Space {
        static let xs: CGFloat = 8
        static let sm: CGFloat = 16
        static let md: CGFloat = 24
        static let lg: CGFloat = 32
        static let xl: CGFloat = 40
    }

    // MARK: Typographie — SF uniquement
    //
    // Titre de lieu 28 semibold, lignes 17 regular, échéance et
    // date 13 gris, labels 11–12. Hiérarchie par poids et
    // espace, jamais par décoration. Dynamic Type partout.

    enum Text {
        /// Titre du lieu (28 semibold).
        static var placeTitle: Font { .system(.title).weight(.semibold) }
        /// Titre de feuille (Capturer, Réglages).
        static var sheetTitle: Font { .system(.title3).weight(.semibold) }
        /// Interface courante (SF 15).
        static var interface: Font { .subheadline }
        /// Métadonnées, échéances, sections (SF 13).
        static var meta: Font { .footnote }
        /// Titre d'une note dans la liste (SF 17 regular).
        static var rowTitle: Font { .body }
        /// Titre dans le détail (SF 22 semibold).
        static var detailTitle: Font { .system(.title2).weight(.semibold) }
        /// Texte source dans le détail (SF 15).
        static var source: Font { .subheadline }
    }

    // MARK: Motion — un seul système
    //
    // Ressorts courts et calmes, aucun rebond décoratif, rien ne
    // bouge au repos. Le tri a ses courbes dans WriteView.

    enum Motion {
        /// Changement de lieu, pose d'une ligne.
        static let page = Animation.snappy(duration: 0.38)
        /// Réponse au doigt, déploiement d'un champ.
        static let responsive = Animation.snappy(duration: 0.32)
        /// Remplacement d'icône et micro-morphes du dock.
        static let icon = Animation.spring(
            response: 0.34, dampingFraction: 0.78
        )
        /// Apparition / disparition simple, et repli Reduce Motion.
        static let fade = Animation.easeInOut(duration: 0.18)
        /// Coche dessinée au trait.
        static let check = Animation.snappy(duration: 0.28)
        /// Pose d'une ligne recomposée : léger overshoot, jamais
        /// de rebond décoratif (v27).
        static let land = Animation.spring(
            response: 0.42, dampingFraction: 0.74
        )
        /// Bourgeonnement du menu capture, arc liquide.
        static let bud = Animation.spring(
            response: 0.4, dampingFraction: 0.7
        )
    }
}

extension View {
    /// Animation du système, neutralisée proprement si
    /// « Réduire les animations » est actif.
    func cadenceAnimation<V: Equatable>(
        _ animation: Animation,
        value: V,
        reduceMotion: Bool
    ) -> some View {
        self.animation(reduceMotion ? DS.Motion.fade : animation, value: value)
    }
}

/// Micro-interaction de pression, partout la même : l'élément
/// s'enfonce très légèrement et répond au doigt sans délai.
struct CadencePressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.84 : 1)
            .animation(
                reduceMotion ? DS.Motion.fade
                    : .spring(response: 0.30, dampingFraction: 0.78),
                value: configuration.isPressed
            )
    }
}

/// Filet horizontal à 10 %, pleine largeur de son conteneur.
struct Hairline: View {
    var body: some View {
        Rectangle()
            .fill(DS.hairline)
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}
