import SwiftUI

/// Particules Cadence v25 — la signature, en monochrome.
/// Désintégration, orbite discrète autour d'un point de tri
/// minuscule, vol vers l'onglet destination, grains de
/// suppression. Blanc et gris fins uniquement, aucun décor :
/// le mouvement dit où va chaque note, rien d'autre ne bouge
/// au repos.

/// Graine déterministe partagée : les mêmes trajectoires à
/// chaque rejeu, aucun hasard qui casse la chorégraphie.
struct ParticleSeed {
    var state: UInt64
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 33) / Double(UInt32.max)
    }
}

/// Vol de particules d'un point à un autre, en courbe douce :
/// capture désintégrée vers l'onglet destination, complétion
/// vers Notes. Une horloge locale pilote chaque image sans
/// réévaluer toute la racine pour faire avancer le vol.
struct ParticleFlight: View {
    var from: CGPoint
    var to: CGPoint
    var startedAt: Date
    var duration: TimeInterval = 0.92
    var count: Int = 34
    var seed: UInt64 = 7
    @Environment(\.colorScheme) private var colorScheme
    @State private var sprites = GlyphSpriteCache()

    private static let glyphs: [Character] = Array(".:-=+*#%@")

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60)) { timeline in
            let progress = min(
                max(timeline.date.timeIntervalSince(startedAt) / duration, 0),
                1
            )
            Canvas { context, _ in
                var rng = ParticleSeed(state: seed)
                let dark = colorScheme == .dark
                for index in 0..<count {
                    let delay = rng.next() * 0.35
                    let spreadX = (rng.next() - 0.5) * 90
                    let spreadY = (rng.next() - 0.5) * 70
                    let arc = (rng.next() - 0.5) * 160
                    let local = min(max((progress - delay) / (1 - delay), 0), 1)
                    guard local > 0, local < 1 else { continue }
                    let eased = 1 - pow(1 - local, 3)
                    let start = CGPoint(
                        x: from.x + spreadX, y: from.y + spreadY
                    )
                    let control = CGPoint(
                        x: (start.x + to.x) / 2 + arc,
                        y: min(start.y, to.y) - 60 - abs(arc) * 0.4
                    )
                    let point = quadBezier(start, control, to, eased)
                    let alpha = sin(local * .pi)
                        * (0.7 + 0.3 * sin(local * 22 + Double(index)))
                    let alphaLevel = min(max(Int((alpha * 4).rounded()), 0), 4)
                    guard alphaLevel > 0 else { continue }
                    // Glyphes, pas des points : même matière que la
                    // scène de capture. Le cache évite de relancer
                    // le layout de texte à chaque image.
                    let glyph = Self.glyphs[
                        min(
                            Int(local * Double(Self.glyphs.count)),
                            Self.glyphs.count - 1
                        )
                    ]
                    let size = 8.5 + CGFloat(index % 3) * 1.5
                    let resolved = sprites.resolve(
                        in: context,
                        character: String(glyph),
                        size: size,
                        weight: .medium,
                        monospaced: true,
                        color: (index % 4 == 0 ? DS.inkSecondary : DS.ink)
                            .opacity(Double(alphaLevel) / 4),
                        colorCode: (index % 4 == 0 ? 100 : 0)
                            + alphaLevel + (dark ? 10_000 : 0)
                    )
                    context.draw(resolved, at: point, anchor: .center)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: colorScheme) { _, _ in sprites.clear() }
    }

    private func quadBezier(
        _ a: CGPoint, _ c: CGPoint, _ b: CGPoint, _ t: Double
    ) -> CGPoint {
        let u = 1 - t
        return CGPoint(
            x: u * u * a.x + 2 * u * t * c.x + t * t * b.x,
            y: u * u * a.y + 2 * u * t * c.y + t * t * b.y
        )
    }
}

/// Essaim en orbite autour du point de tri pendant le tri : les
/// particules tournent, se resserrent, sans texte ni blocage.
struct OrbitParticles: View {
    var center: CGPoint
    var radius: CGFloat = 54
    var active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !active)) { timeline in
            Canvas { context, _ in
                guard active, !reduceMotion else { return }
                let time = timeline.date.timeIntervalSinceReferenceDate
                var rng = ParticleSeed(state: 42)
                var points: [CGPoint] = []
                for index in 0..<34 {
                    let baseAngle = rng.next() * 2 * .pi
                    let speed = 0.7 + rng.next() * 0.9
                    let wobble = 0.78 + rng.next() * 0.4
                    let size = 0.8 + rng.next() * 1.4
                    let angle = baseAngle + time * speed
                    let r = radius * wobble
                        * (1 + 0.10 * sin(time * 1.7 + Double(index)))
                    let point = CGPoint(
                        x: center.x + cos(angle) * r,
                        y: center.y + sin(angle) * r * 0.42
                    )
                    points.append(point)
                    let depth = 0.45 + 0.55 * (sin(angle) * 0.5 + 0.5)
                        * (0.75 + 0.25 * sin(time * 5 + Double(index) * 1.7))
                    let color = index % 4 == 0 ? DS.inkSecondary : DS.ink
                    context.fill(
                        Path(ellipseIn: CGRect(
                            x: point.x - size, y: point.y - size,
                            width: size * 2, height: size * 2
                        )),
                        with: .color(color.opacity(0.75 * depth))
                    )
                }
                // Liens métaball : les grains proches se relient
                // d'un filet, l'essaim paraît vivant, pas épars.
                for i in points.indices {
                    for j in points.indices where j > i {
                        let dx = points[i].x - points[j].x
                        let dy = points[i].y - points[j].y
                        let distance = sqrt(dx * dx + dy * dy)
                        guard distance < 34 else { continue }
                        var link = Path()
                        link.move(to: points[i])
                        link.addLine(to: points[j])
                        context.stroke(
                            link,
                            with: .color(DS.ink.opacity(0.10 * (1 - distance / 34))),
                            lineWidth: 0.7
                        )
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Dissolution d'une ligne supprimée : la matière se consume
/// en grains qui montent et s'éteignent, synchronisés avec le
/// fondu de la ligne. `progress` 0 → 1 piloté par le parent.
struct DissolveGrains: View {
    var progress: Double
    /// Titre de la ligne : ses caractères se consument (v27,
    /// Paper Shredder en glyphes plutôt qu'en grains).
    var title: String = ""
    var seed: UInt64 = 99

    var body: some View {
        Canvas { context, size in
            guard progress > 0 else { return }
            var rng = ParticleSeed(state: seed)
            for index in 0..<72 {
                let x = rng.next() * size.width
                let y = rng.next() * size.height
                let driftX = (rng.next() - 0.5) * 46
                let rise = 26 + rng.next() * 54
                let delay = (x / max(size.width, 1)) * 0.45
                let local = min(max((progress - delay) / 0.55, 0), 1)
                guard local > 0, local < 1 else { continue }
                let point = CGPoint(
                    x: x + driftX * local,
                    y: y - rise * local * local
                )
                let color = index % 4 == 0 ? DS.inkSecondary : DS.ink
                let letters = Array(title.filter { !$0.isWhitespace })
                let density = Array("@#%*+=-:.")
                let character: String
                if local < 0.4, !letters.isEmpty {
                    character = String(letters[index % letters.count])
                } else {
                    character = String(
                        density[
                            min(
                                Int(local * Double(density.count)),
                                density.count - 1
                            )
                        ]
                    )
                }
                context.draw(
                    Text(character)
                        .font(.system(
                            size: 13 - local * 5, weight: .medium,
                            design: .monospaced
                        ))
                        .foregroundStyle(
                            color.opacity((1 - local) * 0.95)
                        ),
                    at: point,
                    anchor: .center
                )
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
