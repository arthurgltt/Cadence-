import SwiftUI
import UIKit

/// Identité visuelle de Cadence v11 : monochrome radical, respiration.
/// Noir profond, blanc, échelle de gris. Aucune couleur d'accent ;
/// le rouge n'existe que pour l'action destructive confirmée.
/// Hiérarchie par la taille, le poids et le gris — pas par des cartes
/// partout, pas par des ornements. Un seul élément signature :
/// l'essaim de points, qui vit désormais dans l'île au-dessus de la
/// barre du bas (voir RootView / Swarm.swift).
///
/// Références de la refonte v11 :
/// - Laws of UX : proximité (les éléments liés se touchent, les
///   groupes respirent), Fitts (cibles ≥ 44 pt, capture au centre),
///   charge cognitive (un seul endroit par information, aucun
///   doublon d'en-tête), prégnance (une seule forme signature).
/// - Easings : ressorts à léger dépassement type easeOutBack pour
///   les naissances d'éléments, easeOutQuart pour les arrivées.
/// - tweakcn : tokens de contraste vérifiés dans les deux thèmes
///   (encre secondaire ≥ 4,5:1 sur le fond, tertiaire réservée aux
///   métadonnées non essentielles).
enum DS {
    // MARK: Palette (dynamique clair / sombre, pensée dans les deux sens)

    private static func dynamic(dark: UIColor, light: UIColor) -> Color {
        Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark ? dark : light
        })
    }

    private static func rgb(_ value: CGFloat) -> UIColor {
        UIColor(red: value, green: value, blue: value, alpha: 1)
    }

    /// Fond de page v12 : noir chaud en sombre (fini le grand vide
    /// noir pur des captures v11), blanc douce en clair.
    static let background = dynamic(
        dark: UIColor(red: 0.016, green: 0.016, blue: 0.016, alpha: 1),
        light: UIColor(red: 0.988, green: 0.988, blue: 0.984, alpha: 1)
    )
    /// Surface relevée d'un cran (cartes, champs).
    static let surface = dynamic(
        dark: UIColor(red: 0.075, green: 0.075, blue: 0.075, alpha: 1),
        light: .white
    )
    /// Surface secondaire (chips, fonds de contrôle).
    static let surfaceSecondary = dynamic(
        dark: UIColor(red: 0.125, green: 0.125, blue: 0.125, alpha: 1),
        light: UIColor(red: 0.941, green: 0.941, blue: 0.937, alpha: 1)
    )
    /// Accent signature v14 : jaune léger, dosé finement (tri,
    /// sélection, complétion, Touch Grid) — jamais criard, jamais
    /// en aplat massif. En clair, un doré profond lisible sur blanc.
    static let accent = dynamic(
        dark: UIColor(red: 1.0, green: 0.796, blue: 0.220, alpha: 1),
        light: UIColor(red: 0.639, green: 0.455, blue: 0.0, alpha: 1)
    )
    /// Voile d'accent pour fonds de sélection et d'état.
    static let accentSoft = dynamic(
        dark: UIColor(red: 1.0, green: 0.796, blue: 0.220, alpha: 0.15),
        light: UIColor(red: 1.0, green: 0.796, blue: 0.220, alpha: 0.20)
    )
    /// Blanc des particules v14 : noir, blanc, un peu de jaune.
    static let particleCream = dynamic(
        dark: UIColor(red: 0.980, green: 0.980, blue: 0.976, alpha: 1),
        light: UIColor(red: 0.075, green: 0.075, blue: 0.075, alpha: 1)
    )
    /// Encre principale.
    static let ink = dynamic(dark: .white, light: rgb(0.04))
    /// Encre secondaire (texte courant secondaire, ≥ 4,5:1).
    static let inkSecondary = dynamic(dark: rgb(0.66), light: rgb(0.38))
    /// Encre tertiaire (métadonnées, libellés discrets).
    static let inkTertiary = dynamic(dark: rgb(0.48), light: rgb(0.52))
    /// Séparateur hairline.
    static let hairline = dynamic(
        dark: UIColor(white: 1, alpha: 0.13),
        light: UIColor(white: 0, alpha: 0.10)
    )
    /// Action primaire : le jaune signature, encre noire dessus,
    /// dans les deux thèmes — le blob Capturer se reconnaît.
    static let primaryFill = dynamic(
        dark: UIColor(red: 1.0, green: 0.796, blue: 0.220, alpha: 1),
        light: UIColor(red: 1.0, green: 0.796, blue: 0.220, alpha: 1)
    )
    static let primaryLabel = dynamic(dark: .black, light: .black)
    /// Fond de la barre du bas et de l'île : presque opaque, net.
    /// Le verre translucide v8 rendait glyphes et libellés flous
    /// et illisibles (constat de l'utilisateur) ; ici, contraste d'abord,
    /// aucun flou, aucun glassEffect par-dessus le contenu.
    static let barFill = dynamic(
        dark: UIColor(red: 0.063, green: 0.063, blue: 0.063, alpha: 0.98),
        light: UIColor(white: 1, alpha: 0.98)
    )
    /// Fond des disques et pilules posés sur le fond de page.
    static let glassFill = dynamic(dark: rgb(0.11), light: .white)
    /// Piste des interrupteurs : en sombre, un gris moyen — la
    /// teinte encre (blanc) donnait d'énormes pilules blanches
    /// où le bouton blanc disparaissait (constat v8.1).
    static let toggleTint = dynamic(dark: rgb(0.38), light: rgb(0.12))

    // MARK: Mesures — une échelle régulière, rien d'arbitraire

    /// Marge de page horizontale, identique sur tous les écrans.
    static let pageMargin: CGFloat = 20
    /// Respiration entre sections.
    static let sectionSpacing: CGFloat = 32
    /// Échelle d'espacement (multiples de 4).
    enum Space {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }

    // MARK: Géométrie du bas d'écran (barre + île de tri)
    //
    // Un seul système, mesuré au point près : la barre, puis l'île
    // juste au-dessus, jamais derrière. L'essaim converge vers le
    // centre de l'icône de l'île ; SwarmOverlay recalcule ce point
    // avec ces mêmes constantes, donc les particules et l'interface
    // ne peuvent pas diverger.

    /// Hauteur de la barre du bas (plus légère qu'en v10).
    static let tabBarHeight: CGFloat = 64
    /// Hauteur de l'île toast « Organisé » (constante : morphing sans saut).
    static let islandHeight: CGFloat = 56
    /// Hauteur de l'île pendant le tri (titre + phase + ruban).
    /// Le nid de l'essaim se calcule sur cette hauteur : les
    /// particules vivent dans l'icône de l'île de tri, pas du toast.
    static let sortingIslandHeight: CGFloat = 56
    /// Largeur maximale de l'île (bornée par l'écran moins les marges).
    static let islandMaxWidth: CGFloat = 340
    /// Écart entre l'île et la barre.
    static let islandGap: CGFloat = 10
    /// Marge sous la barre, au-dessus de la zone sûre.
    static let bottomMargin: CGFloat = 10
    /// Centre de l'icône de l'île, depuis son bord gauche.
    static let islandIconCenterX: CGFloat = 29
    /// Réserve basse du contenu défilant : barre + respiration,
    /// pour que le dernier élément se dégage de la barre.
    /// v19 : l'île (éphémère) n'est plus réservée en permanence —
    /// sa hauteur créait une zone de défilement dans le vide en
    /// bas de l'Archive, constat de l'utilisateur entre deux notes.
    static let contentBottomInset: CGFloat =
        bottomMargin + tabBarHeight + Space.lg

    /// Largeur réelle de l'île pour une largeur d'écran donnée.
    static func islandWidth(screenWidth: CGFloat) -> CGFloat {
        min(islandMaxWidth, screenWidth - pageMargin * 2)
    }

    /// Centre du nid de l'essaim (icône de l'île), en coordonnées
    /// plein écran. `safeBottom` = inset bas de la zone sûre.
    static func nestCenter(screenSize: CGSize, safeBottom: CGFloat) -> CGPoint {
        CGPoint(
            x: screenSize.width / 2
                - islandWidth(screenWidth: screenSize.width) / 2
                + islandIconCenterX,
            y: screenSize.height - safeBottom
                - bottomMargin - tabBarHeight - islandGap - sortingIslandHeight / 2
        )
    }

    // MARK: Typographie
    //
    // SF pour tout le fonctionnel, New York (serif système) pour la
    // voix éditoriale — titres et brief — à taille humaine. Toutes
    // les tailles suivent Dynamic Type (styles sémantiques), sauf
    // l'onboarding où le titre reste un geste d'affiche borné.

    /// Titre d'écran (New York, suit Dynamic Type).
    static var screenTitle: Font {
        .system(.title, design: .serif).weight(.semibold)
    }

    /// Brief : voix éditoriale à taille de lecture, plus jamais énorme.
    static var brief: Font {
        .system(.callout, design: .serif)
    }

    /// Étiquette structurelle : petites capitales espacées, gris.
    /// Réservée à l'eyebrow d'en-tête et à l'onboarding.
    static var eyebrow: Font {
        .system(.caption2, design: .default).weight(.semibold).smallCaps()
    }

    /// Métadonnée (type, date, priorité) : caption SF normale,
    /// casse de phrase. Fini la mono capitales aux espacements
    /// bizarres (« TÂCHE · mer. 16 déc. », constat v10).
    static var meta: Font {
        .system(.caption, design: .default)
    }

    /// Grand titre d'affiche (onboarding uniquement), borné.
    static func display(_ size: CGFloat = 34) -> Font {
        .system(size: size, weight: .semibold, design: .serif)
    }

    // MARK: Motion — un seul système, partout
    //
    // Courbes (ressource Easings) : les éléments qui naissent
    // dépassent très légèrement puis se posent (easeOutBack doux,
    // ressort à rebond faible) ; les arrivées décélèrent fort
    // (easeOutQuart) ; rien ne rebondit décorativement, rien ne
    // tourne au repos (leçon v8/v9 : les saccades venaient des
    // animations permanentes et des flous).

    enum Motion {
        /// Entrées et changements d'état : vif, pose nette.
        static let standard = Animation.spring(duration: 0.45, bounce: 0.12)
        /// Gestes et réponses au doigt.
        static let responsive = Animation.spring(duration: 0.32, bounce: 0.15)
        /// Naissance de l'île depuis le bouton Capturer (Morph island).
        static let island = Animation.spring(duration: 0.52, bounce: 0.22)
        /// Apparitions en cascade.
        static let cascade = Animation.spring(duration: 0.55, bounce: 0.05)
        static let fade = Animation.easeInOut(duration: 0.18)
    }
}

extension View {
    /// Animation du système, neutralisée proprement si Réduire les animations.
    func cadenceAnimation<V: Equatable>(
        _ animation: Animation,
        value: V,
        reduceMotion: Bool
    ) -> some View {
        self.animation(reduceMotion ? DS.Motion.fade : animation, value: value)
    }

    /// Entrée en cascade discrète (fondu + montée de 10 pt), indexée.
    func cascadeIn(index: Int, appeared: Bool, reduceMotion: Bool) -> some View {
        self
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared || reduceMotion ? 0 : 10)
            .animation(
                reduceMotion ? DS.Motion.fade : DS.Motion.cascade.delay(Double(index) * 0.05),
                value: appeared
            )
    }
}

/// Micro-interaction de pression, partout la même : l'élément
/// s'enfonce très légèrement et répond au doigt sans délai.
struct CadencePressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(DS.Motion.responsive, value: configuration.isPressed)
    }
}

/// Étiquette de section (v11) : un titre net, rien d'autre.
/// Fini le point signature + filet qui courait jusqu'au bord —
/// redondant avec l'en-tête et bruyant à chaque section (constat
/// v10). La hiérarchie vient de la taille, du poids et de la
/// respiration au-dessus, comme dans les apps système.
struct SectionLabel: View {
    let text: String
    /// Icône de section optionnelle : même gabarit partout (13 pt,
    /// semibold, colonne de 20 pt alignée sur le texte).
    var symbol: String?

    var body: some View {
        HStack(spacing: DS.Space.sm) {
            Circle()
                .fill(DS.accent)
                .frame(width: 6, height: 6)
                .accessibilityHidden(true)
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DS.inkSecondary)
                    .frame(width: 20)
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(DS.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityAddTraits(.isHeader)
    }
}

/// L'orbe Cadence — anneaux concentriques, réservée aux moments
/// de voix et d'accueil (onboarding, dictée, états vides via
/// SwarmOrbView). Elle n'est plus l'indicateur de tri : en v11,
/// le tri vit dans l'île du bas, avec l'essaim pour icône.
/// Statique au repos, animée seulement en traitement ou en écoute.
struct CadenceOrb: View {
    enum Mode: Equatable {
        case idle
        case processing
        case listening(level: Double) // 0…1
    }

    var mode: Mode = .idle
    var size: CGFloat = 44
    /// Faux quand un symbole vit au centre.
    var showsCenterDot: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        if mode == .idle || reduceMotion || scenePhase != .active {
            rings(t: 0)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                rings(t: timeline.date.timeIntervalSinceReferenceDate)
            }
        }
    }

    private func rings(t: TimeInterval) -> some View {
        ZStack {
            ForEach(0..<3, id: \.self) { ring in
                Circle()
                    .strokeBorder(DS.ink.opacity(opacity(ring: ring, t: t)), lineWidth: 1)
                    .frame(
                        width: size * scale(ring: ring, t: t),
                        height: size * scale(ring: ring, t: t)
                    )
            }
            if showsCenterDot {
                Circle()
                    .fill(DS.ink)
                    .frame(width: size * dotScale(t: t), height: size * dotScale(t: t))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func breath(_ t: TimeInterval) -> Double {
        if reduceMotion { return 0 }
        switch mode {
        case .idle:
            return (sin(t * 1.6) + 1) / 2
        case .processing:
            return (sin(t * 5.2) + 1) / 2
        case .listening(let level):
            return min(max(level, 0), 1)
        }
    }

    private func scale(ring: Int, t: TimeInterval) -> CGFloat {
        let base: CGFloat = [0.42, 0.72, 1.0][ring]
        let amplitude: CGFloat = mode == .idle ? 0.03 : 0.10
        return base + CGFloat(breath(t)) * amplitude * CGFloat(ring + 1) / 3
    }

    private func opacity(ring: Int, t: TimeInterval) -> Double {
        let base = [0.85, 0.45, 0.22][ring]
        return base * (0.75 + 0.25 * breath(t))
    }

    private func dotScale(t: TimeInterval) -> CGFloat {
        0.13 + CGFloat(breath(t)) * (mode == .idle ? 0.02 : 0.07)
    }
}

/// En-tête d'écran (v11) : FIXE, hors de la zone défilante.
/// C'est la correction structurelle du défaut v10 (date cachée
/// sous l'heure de la barre de statut, éléments qui se chevauchent
/// au défilement) : l'en-tête vit dans la zone sûre, sur fond
/// opaque, et le contenu défile dessous sans jamais le toucher.
///
/// Composition, sans doublon : date en eyebrow discret, titre
/// serif à taille humaine, un seul bouton Réglages à droite
/// (cible 44 pt), un hairline de séparation. Fini le nid d'essaim
/// empilé sur Réglages, fini le filet à trois points redondant.
struct EditorialHeader: View {
    let eyebrow: String
    let title: String
    /// Faux sur l'écran Réglages lui-même.
    var showsSettingsButton: Bool = true

    @Environment(\.cadenceOpenSettings) private var openSettings

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: DS.Space.md) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(eyebrow)
                        .font(DS.eyebrow)
                        .tracking(1.4)
                        .foregroundStyle(DS.inkTertiary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(title)
                        .font(DS.screenTitle)
                        .foregroundStyle(DS.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                Spacer(minLength: 0)
                if showsSettingsButton, let openSettings {
                    Button(action: openSettings) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(DS.inkSecondary)
                            .frame(width: 38, height: 38)
                            .background(DS.surfaceSecondary, in: .circle)
                            .frame(width: 44, height: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(CadencePressStyle())
                    .accessibilityLabel("Réglages")
                }
            }
            .padding(.horizontal, DS.pageMargin)
            .padding(.top, DS.Space.sm)
            .padding(.bottom, DS.Space.md)
        }
        .background(DS.background)
    }
}

/// Séparateur hairline pleine largeur.
struct Hairline: View {
    var body: some View {
        Rectangle()
            .fill(DS.hairline)
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}

/// Vrai uniquement pour l'écran affiché : les écrans restent
/// montés, mais seul l'actif mesure ses lignes et répond à VoiceOver.
private struct CadenceScreenActiveKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var cadenceScreenActive: Bool {
        get { self[CadenceScreenActiveKey.self] }
        set { self[CadenceScreenActiveKey.self] = newValue }
    }
}

/// Ouverture des Réglages depuis l'en-tête (fournie par la vue racine).
private struct CadenceOpenSettingsKey: EnvironmentKey {
    static let defaultValue: (@MainActor () -> Void)? = nil
}

extension EnvironmentValues {
    var cadenceOpenSettings: (@MainActor () -> Void)? {
        get { self[CadenceOpenSettingsKey.self] }
        set { self[CadenceOpenSettingsKey.self] = newValue }
    }
}

/// Surface signature Cadence : fond presque opaque, filet net,
/// une seule ombre douce. Aucun flou, aucun glassEffect par-dessus
/// le contenu : ce qui est dedans reste net, et le compositeur
/// n'a presque rien à faire (leçon v8/v9).
struct CadenceGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    var tintOpacity: Double = 0.07
    var shadowRadius: CGFloat = 22

    func body(content: Content) -> some View {
        content
            .background {
                shape.fill(DS.glassFill)
            }
            .overlay {
                shape.strokeBorder(DS.ink.opacity(0.14), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .shadow(
                color: .black.opacity(0.22),
                radius: min(shadowRadius, 12), y: 5
            )
    }
}

extension View {
    /// Surface signature Cadence, dans la forme donnée.
    func cadenceGlass<S: InsettableShape>(
        in shape: S,
        tintOpacity: Double = 0.07,
        shadowRadius: CGFloat = 22
    ) -> some View {
        modifier(CadenceGlass(
            shape: shape,
            tintOpacity: tintOpacity,
            shadowRadius: shadowRadius
        ))
    }
}

/// Fondu de bord bas : la liste s'évanouit avant la barre du bas
/// au lieu de passer, illisible, derrière elle. Dégradé du fond
/// de page vers transparent, jamais interactif. (Le fondu haut
/// de la v8 a disparu : l'en-tête fixe opaque fait ce travail,
/// proprement, sans assombrir le contenu au repos.)
struct EdgeFade: View {
    enum Edge { case top, bottom }
    let edge: Edge
    var height: CGFloat = 72

    var body: some View {
        LinearGradient(
            stops: edge == .top
                ? [
                    .init(color: DS.background, location: 0),
                    .init(color: DS.background.opacity(0.96), location: 0.55),
                    .init(color: DS.background.opacity(0), location: 1),
                ]
                : [
                    .init(color: DS.background.opacity(0), location: 0),
                    .init(color: DS.background.opacity(0.85), location: 0.7),
                    .init(color: DS.background, location: 1),
                ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Formes organiques v12
//
// Direction de l'utilisateur : formes un peu organiques, animations
// légères, fini le carré et les grosses masses. Le système v12 :
// rayons continus généreux, coins légèrement asymétriques sur les
// cartes, un blob signature (bouton Capturer, état vide, tri),
// aucun essaim de points, aucun flou coûteux.

/// Blob signature : courbe fermée douce, jamais un cercle parfait.
/// `wobble` déforme légèrement le contour ; animé lentement et
/// seulement pendant le tri, statique au repos.
struct BlobShape: Shape {
    var wobble: CGFloat = 0.06
    var phase: CGFloat = 0

    var animatableData: CGFloat {
        get { phase }
        set { phase = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        var points: [CGPoint] = []
        let steps = 8
        for i in 0..<steps {
            let angle = CGFloat(i) / CGFloat(steps) * 2 * .pi
            let deform = 1 + wobble * sin(angle * 3 + phase)
                + wobble * 0.6 * cos(angle * 2 - phase * 0.7)
            points.append(CGPoint(
                x: center.x + cos(angle) * radius * deform,
                y: center.y + sin(angle) * radius * deform
            ))
        }
        var path = Path()
        // Courbes de Bézier entre points, contrôles tangentiels :
        // contour continu, sans angle, sans cassure.
        for i in 0..<steps {
            let current = points[i]
            let next = points[(i + 1) % steps]
            let previous = points[(i + steps - 1) % steps]
            let afterNext = points[(i + 2) % steps]
            if i == 0 { path.move(to: current) }
            let c1 = CGPoint(
                x: current.x + (next.x - previous.x) / 6,
                y: current.y + (next.y - previous.y) / 6
            )
            let c2 = CGPoint(
                x: next.x - (afterNext.x - current.x) / 6,
                y: next.y - (afterNext.y - current.y) / 6
            )
            path.addCurve(to: next, control1: c1, control2: c2)
        }
        path.closeSubpath()
        return path
    }
}

/// Carte douce v12 : surface relevée, coins continus asymétriques
/// (plus ouverts en haut à gauche), filet discret, ombre légère.
struct SoftCard: ViewModifier {
    var fill: Color = DS.surface

    func body(content: Content) -> some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: 26,
            bottomLeadingRadius: 18,
            bottomTrailingRadius: 26,
            topTrailingRadius: 18,
            style: .continuous
        )
        return content
            .background(shape.fill(fill))
            .overlay {
                shape.strokeBorder(DS.hairline, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
    }
}

extension View {
    func softCard(fill: Color = DS.surface) -> some View {
        modifier(SoftCard(fill: fill))
    }
}
