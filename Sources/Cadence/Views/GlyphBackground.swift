import SwiftUI

/// Arrière-plan Cadence v32 : un courant typographique abstrait,
/// sans illustration centrale. Quelques lignes et glyphes suivent
/// une marée lente — la matière de la capture, au repos.
///
/// Le mouvement reste sous le contenu, à faible contraste. La grille
/// est bornée, les glyphes sont mis en cache et le rendu s'arrête en
/// arrière-plan, en mode économie d'énergie, en chauffe ou avec
/// Réduire les animations.
struct GlyphBackground: View {
    var intensity: Double = 1
    var paused: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var cache = GlyphSpriteCache()

    private static let glyphs: [String] = ["·", ".", ":", "-", "=", "+", "*", "∙"]

    private var isStatic: Bool {
        reduceMotion || paused || scenePhase != .active
            || ProcessInfo.processInfo.isLowPowerModeEnabled
            || ProcessInfo.processInfo.thermalState == .serious
            || ProcessInfo.processInfo.thermalState == .critical
    }

    var body: some View {
        ZStack {
            DS.paper
            TimelineView(
                .animation(minimumInterval: 1 / 30, paused: isStatic)
            ) { timeline in
                Canvas { context, size in
                    let time = isStatic
                        ? 0
                        : timeline.date.timeIntervalSinceReferenceDate
                    draw(in: &context, size: size, time: time)
                }
            }
        }
        // Le fond reste lisible sous les grands titres comme dans les
        // listes : un voile neutre, sans carte ni rectangle opaque.
        .overlay {
            LinearGradient(
                stops: [
                    .init(color: DS.paper.opacity(0.82), location: 0),
                    .init(color: DS.paper.opacity(0.34), location: 0.34),
                    .init(color: DS.paper.opacity(0.10), location: 0.62),
                    .init(color: DS.paper.opacity(0.36), location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: colorScheme) { _, _ in cache.clear() }
    }

    private func draw(
        in context: inout GraphicsContext,
        size: CGSize,
        time: Double
    ) {
        guard size.width > 0, size.height > 0 else { return }
        drawRibbons(in: &context, size: size, time: time)
        drawGlyphs(in: &context, size: size, time: time)
    }

    /// Trois traits très fins donnent de la profondeur au courant sans
    /// dessiner une forme pleine derrière les cartes.
    private func drawRibbons(
        in context: inout GraphicsContext,
        size: CGSize,
        time: Double
    ) {
        for lane in -1...1 {
            var path = Path()
            let samples = 72
            for step in 0...samples {
                let u = Double(step) / Double(samples)
                let point = CGPoint(
                    x: CGFloat(u) * size.width,
                    y: currentY(u: u, lane: Double(lane), size: size, time: time)
                )
                if step == 0 {
                    path.move(to: point)
                } else {
                    path.addLine(to: point)
                }
            }
            let strength = lane == 0 ? 0.11 : 0.045
            context.stroke(
                path,
                with: .color(DS.ink.opacity(strength * intensity)),
                style: StrokeStyle(
                    lineWidth: lane == 0 ? 1.1 : 0.7,
                    lineCap: .round,
                    lineJoin: .round
                )
            )
        }
    }

    /// Les caractères coulent en trois bandes légères. Ils dérivent
    /// lentement, changent d'opacité en douceur et réutilisent des
    /// sprites résolus une fois pour chaque glyphe et niveau de teinte.
    private func drawGlyphs(
        in context: inout GraphicsContext,
        size: CGSize,
        time: Double
    ) {
        let count = 34
        let dark = colorScheme == .dark
        let flow = time * 0.008
        let paletteColors = (0..<4).map { palette in
            tint(u: (Double(palette) + 0.5) / 4, alpha: 0.15)
        }

        for laneIndex in 0..<3 {
            let lane = Double(laneIndex - 1)
            let laneStrength = laneIndex == 1 ? 1.0 : 0.36

            for index in 0..<count {
                let base = Double(index) / Double(count)
                let wrapped = (base + flow + Double(laneIndex) * 0.19)
                    .truncatingRemainder(dividingBy: 1)
                let u = wrapped < 0 ? wrapped + 1 : wrapped
                let shimmer = 0.5 + 0.5 * sin(time * 0.42 + Double(index) * 0.71)
                let envelope = pow(max(sin(.pi * u), 0), 0.42)
                let alpha = (0.075 + shimmer * 0.075)
                    * envelope * laneStrength * intensity
                let alphaLevel = min(
                    max(Int((alpha / 0.15 * 8).rounded()), 0), 8
                )
                guard alphaLevel > 0 else { continue }

                let glyphIndex = (index + laneIndex * 3) % Self.glyphs.count
                let character = Self.glyphs[glyphIndex]
                let point = CGPoint(
                    x: CGFloat(u) * size.width,
                    y: currentY(u: u, lane: lane, size: size, time: time)
                        + CGFloat(sin(time * 0.34 + Double(index) * 0.8)) * 1.3
                )
                let palette = min(Int(u * 4), 3)
                let colorCode = palette * 16 + alphaLevel
                    + (dark ? 10_000 : 0)
                let resolved = cache.resolve(
                    in: context,
                    character: character,
                    size: 9,
                    weight: .regular,
                    monospaced: true,
                    color: paletteColors[palette]
                        .opacity(Double(alphaLevel) / 8),
                    colorCode: colorCode
                )
                context.draw(resolved, at: point, anchor: .center)
            }
        }
    }

    private func currentY(
        u: Double,
        lane: Double,
        size: CGSize,
        time: Double
    ) -> CGFloat {
        let broad = sin(u * .pi * 2.2 - time * 0.24 + lane * 0.28)
        let ripple = sin(u * .pi * 5.1 + time * 0.16 + lane * 0.54)
        let center = 0.625 + lane * 0.028
            + broad * 0.036 + ripple * 0.012
        return size.height * CGFloat(center)
    }

    /// Teintes de brume désaturées, uniquement dans le fond. Le
    /// contenu et les contrôles gardent leur noir, blanc et gris.
    private func tint(u: Double, alpha: Double) -> Color {
        let dark = colorScheme == .dark
        let stops: [(Double, Double, Double)] = dark
            ? [(0.76, 0.67, 0.56), (0.63, 0.58, 0.70), (0.53, 0.66, 0.74)]
            : [(0.59, 0.49, 0.39), (0.47, 0.42, 0.58), (0.35, 0.49, 0.59)]
        let clamped = min(max(u, 0), 1) * 2
        let index = min(Int(clamped), 1)
        let fraction = clamped - Double(index)
        let a = stops[index]
        let b = stops[index + 1]
        return Color(
            red: a.0 + (b.0 - a.0) * fraction,
            green: a.1 + (b.1 - a.1) * fraction,
            blue: a.2 + (b.2 - a.2) * fraction
        ).opacity(alpha)
    }
}

/// Cache de glyphes résolus pour Canvas : le layout de texte est fait
/// une fois par caractère, taille, graisse et couleur quantifiée.
final class GlyphSpriteCache {
    private struct Key: Hashable {
        var scalar: UInt32
        var scalarCount: Int
        var size2: Int
        var weight: Int
        var monospaced: Bool
        var colorCode: Int
    }

    private var storage: [Key: GraphicsContext.ResolvedText] = [:]

    func clear() {
        storage.removeAll(keepingCapacity: true)
    }

    func resolve(
        in context: GraphicsContext,
        character: String,
        size: CGFloat,
        weight: Font.Weight,
        monospaced: Bool,
        color: Color,
        colorCode: Int
    ) -> GraphicsContext.ResolvedText {
        let key = Key(
            scalar: character.unicodeScalars.first?.value ?? 0,
            scalarCount: character.unicodeScalars.count,
            size2: Int(size * 2),
            weight: weight == .regular ? 0 : 1,
            monospaced: monospaced,
            colorCode: colorCode
        )
        if let cached = storage[key] {
            return cached
        }
        if storage.count > 320 {
            storage.removeAll(keepingCapacity: true)
        }
        let font: Font = monospaced
            ? .system(size: size, weight: weight, design: .monospaced)
            : .system(size: size, weight: weight)
        let resolved = context.resolve(
            Text(character).font(font).foregroundStyle(color)
        )
        storage[key] = resolved
        return resolved
    }
}
