import SwiftUI

/// L'essaim Cadence (v12.1, palette jaune/blanc du design galet) :
/// pendant l'organisation, les particules
/// vivent dans l'île au-dessus de la barre du bas — née du bouton
/// Capturer, là où le doigt vient d'agir (proximité, Laws of UX),
/// plus jamais coincées en haut à droite sur les Réglages.
///
/// La note se décompose en particules qui convergent vers l'île,
/// s'y agitent en sous-essaims (un par fragment), se calment en
/// orbites, puis repartent en flux se recomposer aux emplacements
/// exacts des cartes (Disintegration.swift). L'île annonce ensuite
/// « Organisé » avec Annuler, puis disparaît : un seul système,
/// façon Morph island + Loading to success (DesignBookmark Motion,
/// inspiration transposée en SwiftUI, aucun code copié).
///
/// Physique : boids allégé et déterministe — cohésion vers le centre
/// du sous-essaim, alignement orbital (tous tournent dans le même
/// sens), séparation par bruit déphasé par particule. Rendu Canvas
/// en un seul passage, budget borné (≤ 140 points), pause en
/// arrière-plan et en Réduire les animations, RIEN au repos.
struct SwarmOverlay: View {
    @Environment(DisintegrationCoordinator.self) private var coordinator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Onglet affiché (conservé pour la coordination des atterrissages).
    let selectedTab: Int
    /// Faux quand l'app est en arrière-plan : on ne rend plus rien.
    var sceneActive: Bool = true

    var body: some View {
        // On lit les vrais insets AVANT d'étendre la surcouche, puis
        // la scène est décalée pour travailler en coordonnées plein
        // écran (celles des cadres mesurés par préférences). Le nid
        // est calculé avec les constantes DS de l'île : particules
        // et interface partagent la même géométrie, au point près.
        GeometryReader { geometry in
            let safeTop = geometry.safeAreaInsets.top
            let fullSize = CGSize(
                width: geometry.size.width,
                height: geometry.size.height
                    + geometry.safeAreaInsets.top
                    + geometry.safeAreaInsets.bottom
            )
            let nest = DS.nestCenter(
                screenSize: fullSize,
                safeBottom: geometry.safeAreaInsets.bottom
            )
            swarmCanvas(nest: nest)
                .frame(width: fullSize.width, height: fullSize.height)
                .offset(y: -safeTop)
                .onAppear { coordinator.updateNest(nest, screenSize: fullSize) }
                .onChange(of: nest) { _, newValue in
                    coordinator.updateNest(newValue, screenSize: fullSize)
                }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: - Rendu de l'essaim

    @ViewBuilder
    private func swarmCanvas(nest: CGPoint) -> some View {
        // v18 : réflexion du tri simplifiée (demande de l'utilisateur,
        // « bof »). Plus d'essaim dans l'île : elle reste calme
        // et lisible. Les particules de capture et de
        // recomposition, elles, sont conservées. Cette vue ne
        // sert plus qu'à mesurer le nid.
        Color.clear.frame(width: 1, height: 1).position(nest)
    }

}

/// Icône de l'île de tri (v11) : une grappe de points — l'essaim
/// au repos, lisible en une seconde, sans l'effet « viseur » des
/// anneaux concentriques de l'ancienne orbe. Pendant le tri,
/// l'essaim animé de SwarmOverlay vit exactement par-dessus.
/// Statique, aucun coût d'animation ; c'est aussi l'état affiché
/// en Réduire les animations.
struct SwarmClusterIcon: View {
    var size: CGFloat = 24

    // Grappe déterministe : un point central, un anneau intérieur,
    // un anneau extérieur clairsemé — la signature Cadence en miniature.
    private static let dots: [(x: Double, y: Double, r: Double, o: Double)] = [
        (0.50, 0.50, 0.085, 1.00),
        (0.50, 0.26, 0.065, 0.85),
        (0.71, 0.38, 0.060, 0.75),
        (0.68, 0.65, 0.065, 0.80),
        (0.42, 0.72, 0.055, 0.70),
        (0.29, 0.44, 0.060, 0.75),
        (0.50, 0.06, 0.045, 0.45),
        (0.90, 0.30, 0.040, 0.40),
        (0.86, 0.78, 0.045, 0.42),
        (0.18, 0.82, 0.040, 0.38),
        (0.10, 0.22, 0.042, 0.40),
    ]

    var body: some View {
        Canvas { context, canvasSize in
            for (index, dot) in Self.dots.enumerated() {
                let radius = dot.r * canvasSize.width
                let rect = CGRect(
                    x: dot.x * canvasSize.width - radius,
                    y: dot.y * canvasSize.height - radius,
                    width: radius * 2,
                    height: radius * 2
                )
                // Jaune au cœur, blanc en périphérie : la grappe
                // parle la palette galet.
                let tint = index < 4 ? DS.accent : DS.particleCream
                context.fill(
                    Path(ellipseIn: rect),
                    with: .color(tint.opacity(dot.o))
                )
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Orbe entourée de sa poussière orbitale : états vides, onboarding,
/// dictée. Même langage de points que l'essaim principal, à petite
/// échelle. En écoute, l'essaim s'écarte et s'accélère avec la voix.
/// Statique au repos, animée seulement en écoute ou traitement.
struct SwarmOrbView: View {
    var mode: CadenceOrb.Mode = .idle
    var size: CGFloat = 56

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            dust
            CadenceOrb(mode: mode, size: size)
        }
        .frame(width: size * 1.9, height: size * 1.9)
        .accessibilityHidden(true)
    }

    private var level: Double {
        if case .listening(let level) = mode { return min(max(level, 0), 1) }
        return 0
    }

    private var dust: some View {
        Group {
            if mode == .idle || reduceMotion || scenePhase != .active {
                Canvas { context, size in
                    drawDust(context: context, size: size, t: 0)
                }
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    let t = timeline.date.timeIntervalSinceReferenceDate
                    Canvas { context, size in
                        drawDust(context: context, size: size, t: t)
                    }
                }
            }
        }
    }

    private func drawDust(
        context: GraphicsContext, size: CGSize, t: TimeInterval
    ) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        var rng = SeededGenerator(seed: 0x0B1E_55A1)
        let speedBoost = mode == .idle ? 1.0 : 2.2 + level * 3.2
        for _ in 0..<20 {
            let seedAngle = rng.next() * .pi * 2
            let seedRadius = 0.58 + rng.next() * 0.42
            let seedSpeed = (0.14 + rng.next() * 0.24) * speedBoost
            let dotSize = 0.6 + rng.next() * 1.0
            let phase = rng.next() * .pi * 2
            let angle = seedAngle + t * seedSpeed
            let radius = size.width / 1.9 * seedRadius
                * (1 + CGFloat(level) * 0.35)
                + sin(t * 1.8 + phase) * 2.0
            let point = CGPoint(
                x: center.x + cos(angle) * radius,
                y: center.y + sin(angle) * radius * 0.86
            )
            let opacity = (0.14 + 0.30 * (0.5 + 0.5 * sin(t * 2.0 + phase)))
                * (mode == .idle ? 0.8 : 1.25)
            let rect = CGRect(
                x: point.x - dotSize, y: point.y - dotSize,
                width: dotSize * 2, height: dotSize * 2
            )
            let tint = phase < 2.83 ? DS.accent : DS.particleCream
            context.fill(
                Path(ellipseIn: rect),
                with: .color(tint.opacity(min(opacity, 0.9)))
            )
        }
    }
}

/// Positions des boutons de la barre d'onglets, pour la traînée de
/// particules entre onglets et le repli de recomposition.
struct TabFramePreferenceKey: PreferenceKey {
    static var defaultValue: [Int: CGRect] { [:] }
    static func reduce(
        value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]
    ) {
        value.merge(nextValue()) { _, new in new }
    }
}

extension View {
    func measureTabFrame(_ tab: Int) -> some View {
        background(
            GeometryReader { geometry in
                Color.clear.preference(
                    key: TabFramePreferenceKey.self,
                    value: [tab: geometry.frame(in: .global)]
                )
            }
        )
    }
}
