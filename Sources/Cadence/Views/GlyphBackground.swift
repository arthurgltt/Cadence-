import SwiftUI

/// Arrière-plan signature v31 — une baleine en caractères,
/// animée, adaptée du modèle « 09 · Whale Breach » d'ASCII
/// Lab (sapozhkov/ascii-lab-public), code et modèles sous
/// licence MIT, © 2026 Aleksandr Sapozhkov. Le profil axial
/// de la baleine à bosse (stations, demi-profondeurs) vient
/// de leur `whale_scene/model.py` ; le rendu 2D, les teintes
/// et l'océan sont adaptés à Cadence. Aucune image de
/// prévisualisation copiée. Attribution complète au README.
///
/// Retour v30 : koï « assez moche et pas animé », demande de
/// bibliothèque ou « prends directement la baleine ». La
/// baleine nage donc pour de vrai : courbure de la colonne,
/// roulis lent, queue et longue nageoire pectorale de
/// baleine à bosse, caractères dont la densité respire,
/// océan discret en bas. Entière dans l'écran, jamais
/// coupée aux bords. Teintes désaturées bleu-gris / violet
/// fumé / sable — seul endroit coloré, interface
/// noir/blanc/gris.
///
/// Stabilité : rendu Canvas à 12 ips, comme le terminal
/// d'ASCII Lab — grille bornée (~1 100 points), glyphes en
/// cache, aucun layout par frame. Pause pendant scène,
/// bulle, détail, arrière-plan ; statique en Reduce Motion,
/// économie d'énergie et chauffe.
struct GlyphBackground: View {
    var intensity: Double = 1
    var paused: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var cache = GlyphSpriteCache()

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
                .animation(minimumInterval: 1 / 12, paused: isStatic)
            ) { timeline in
                Canvas { context, size in
                    let time = isStatic
                        ? 2.4
                        : timeline.date.timeIntervalSinceReferenceDate
                    draw(in: &context, size: size, time: time)
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: colorScheme) { _, _ in cache.clear() }
    }

    // MARK: Modèle baleine (adapté d'ASCII Lab, MIT)
    //
    // Profil axial de leur modèle : (x en mètres depuis la
    // queue, demi-profondeur). u : 0 queue → 1 tête,
    // v : 0 haut → 1 bas, dans la boîte du motif.

    private static let profile: [(Double, Double)] = [
        (-6.05, 0.04), (-5.6, 0.25), (-5.1, 0.39),
        (-4.3, 0.57), (-3.45, 0.76), (-2.6, 0.95),
        (-1.5, 1.15), (-0.1, 1.26), (1.2, 1.23),
        (2.35, 1.08), (3.3, 0.91), (4.2, 0.76),
        (4.9, 0.56), (5.4, 0.36), (5.65, 0.045),
    ]

    private func halfDepth(u: Double) -> Double {
        let x = -6.05 + u * 11.7
        let profile = Self.profile
        for index in 0..<(profile.count - 1) {
            let a = profile[index]
            let b = profile[index + 1]
            if x >= a.0, x <= b.0 {
                return a.1 + (b.1 - a.1) * (x - a.0) / (b.0 - a.0)
            }
        }
        return 0
    }

    private func spine(u: Double, bend: Double) -> Double {
        0.46 - 0.10 * u + 0.05 * sin(u * 2.2)
            + bend * sin(.pi * u) * (1 - u)
    }

    /// Densité du motif au point local (u, v), 0 hors forme.
    /// `bend` : courbure de nage ; `finSwing` : battement de
    /// la pectorale ; `flukeSwing` : battement de la queue.
    private func density(
        u: Double, v: Double,
        bend: Double, finSwing: Double, flukeSwing: Double
    ) -> Double {
        let vc = spine(u: u, bend: bend)
        let half = halfDepth(u: u) / 11.7 * 2.05
        var d = 0.0

        // Corps : gradient intérieur, contour renforcé,
        // plis de gorge sous le ventre avant.
        if u > 0.06, u <= 1 {
            let r = abs(v - vc) / max(half, 0.0001)
            if r < 1 {
                d = max(d, 0.30 + 0.30 * (1 - r))
                if r > 0.85 { d = max(d, 0.95) }
                if v > vc, sin(u * 90) > 0.55, r < 0.8 {
                    d = max(d, 0.55)
                }
            }
        }

        // Queue : deux lobes qui s'écartent et battent,
        // encoche centrale — la signature baleine.
        if u < 0.20 {
            let t = (0.20 - u) / 0.20
            for side in [-1.0, 1.0] {
                let center = vc + side * 0.20 * t
                    + flukeSwing * t
                let lobeHalf = 0.02
                    + 0.075 * sin(.pi * min(t * 1.2, 1))
                let r = abs(v - center) / lobeHalf
                if r < 1 { d = max(d, 0.92 - 0.35 * r) }
            }
            if u < 0.07,
               abs(v - vc - flukeSwing * 0.5)
                   < 0.10 * (0.07 - u) / 0.07 + 0.015 {
                d = 0
            }
        }

        // Longue nageoire pectorale de baleine à bosse,
        // bande effilée qui balaie vers le bas-arrière et
        // bat lentement.
        let ax = 0.75
        let ay = vc + 0.10
        let bx = 0.50 + finSwing
        let by = 0.98
        let dx = bx - ax
        let dy = by - ay
        let length2 = dx * dx + dy * dy
        let t = min(max(((u - ax) * dx + (v - ay) * dy) / length2, 0), 1)
        let px = ax + t * dx
        let py = ay + t * dy
        let finDistance = hypot((u - px) * 1.6, v - py)
        let finWidth = 0.055 * (1 - t * 0.75)
        if finDistance < finWidth {
            d = max(d, 0.9 - 0.4 * finDistance / finWidth)
        }

        // Petite nageoire dorsale près de la queue.
        if u > 0.16, u < 0.30 {
            let top = vc - half
            let height = 0.07 * sin(.pi * (u - 0.16) / 0.14)
            if v > top - height, v < top + 0.01 {
                d = max(d, 0.75)
            }
        }

        // Œil : trou net cerclé de glyphes denses.
        let eyeU = 0.90
        let eyeV = spine(u: eyeU, bend: bend) - 0.01
        let eyeDistance = hypot((u - eyeU) * 1.4, v - eyeV)
        if eyeDistance < 0.028 {
            d = 0
        } else if eyeDistance < 0.05 {
            d = max(d, 1)
        }

        // Ligne de bouche.
        if u > 0.86, abs(v - (vc + 0.055)) < 0.012 {
            d = min(d, 0.25)
        }

        return d
    }

    /// Teinte désaturée le long de la baleine : sable à la
    /// queue, violet fumé au corps, bleu-gris à la tête.
    private func tint(u: Double, alpha: Double) -> Color {
        let dark = colorScheme == .dark
        let stops: [(Double, Double, Double)] = dark
            ? [(0.78, 0.68, 0.52), (0.58, 0.50, 0.72), (0.45, 0.58, 0.72)]
            : [(0.62, 0.50, 0.34), (0.44, 0.36, 0.60), (0.30, 0.44, 0.62)]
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

    private func draw(
        in context: inout GraphicsContext,
        size: CGSize,
        time: Double
    ) {
        guard size.width > 0, size.height > 0 else { return }
        // Nage lente et visible : courbure, roulis (dérive
        // horizontale), tangage (dérive verticale), battements.
        let bend = 0.045 * sin(time * 0.9)
        let finSwing = 0.03 * sin(time * 0.9 - 0.7)
        let flukeSwing = 0.05 * sin(time * 0.9 + 0.9)
        let driftX = CGFloat(9 * sin(time * 0.16))
        let bobY = CGFloat(6 * sin(time * 0.42))
        // Boîte entière dans l'écran : marges latérales
        // réelles, jamais coupée aux bords comme le koï v30.
        let box = CGRect(
            x: size.width * 0.04 + driftX,
            y: size.height * 0.44 + bobY,
            width: size.width * 0.92,
            height: size.height * 0.42
        )
        let step: CGFloat = 9
        let columns = Int(box.width / step) + 1
        let rows = Int(box.height / step) + 1
        let glyphs: [Character] = [".", ":", "-", "=", "+", "*", "#", "%", "@"]
        let dark = colorScheme == .dark
        let baseAlpha = (dark ? 0.58 : 0.5) * intensity

        for row in 0..<rows {
            let v = Double(row) / Double(max(rows - 1, 1))
            let y = box.minY + CGFloat(row) * step
            let screenV = Double(y / size.height)
            let presence = 0.5
                + 0.5 * min(max((screenV - 0.45) / 0.17, 0), 1)
            for column in 0..<columns {
                let u = Double(column) / Double(max(columns - 1, 1))
                let jitter = Self.hash(column: column, row: row)
                var d = density(
                    u: u + jitter * 0.004,
                    v: v + jitter * 0.003,
                    bend: bend,
                    finSwing: finSwing,
                    flukeSwing: flukeSwing
                )
                // Respiration des caractères : la densité
                // ondule le long du corps, les glyphes
                // changent pendant la nage.
                if d > 0.15 {
                    d += 0.07 * sin(u * 14 - time * 1.7 + v * 5)
                }
                guard d > 0.15 else { continue }
                let level = min(max((d - 0.15) / 0.85, 0), 1)
                let glyphIndex = min(
                    Int(level * Double(glyphs.count)),
                    glyphs.count - 1
                )
                let alpha = baseAlpha * presence
                    * (0.35 + 0.65 * level)
                let point = CGPoint(
                    x: box.minX + CGFloat(column) * step
                        + CGFloat(jitter) * 3,
                    y: y + CGFloat(jitter) * 2
                )
                let resolved = cache.resolve(
                    in: context,
                    character: String(glyphs[glyphIndex]),
                    size: 9.5,
                    weight: .medium,
                    monospaced: true,
                    color: tint(u: u, alpha: alpha),
                    colorCode: Int(u * 16) * 32 + Int(alpha * 20)
                        + (dark ? 10000 : 0)
                )
                context.draw(resolved, at: point, anchor: .center)
            }
        }

        drawOcean(in: &context, size: size, time: time)
    }

    /// Océan discret : trois rangées de glyphes d'écume qui
    /// ondulent sous la baleine, très atténuées.
    private func drawOcean(
        in context: inout GraphicsContext,
        size: CGSize,
        time: Double
    ) {
        let dark = colorScheme == .dark
        let step: CGFloat = 13
        let columns = Int(size.width / step)
        for band in 0..<3 {
            let baseY = size.height * (0.885 + 0.028 * CGFloat(band))
            for column in 0..<columns {
                let u = Double(column) / Double(max(columns - 1, 1))
                let wave = sin(u * 16 + time * 0.8 + Double(band) * 1.7)
                    + 0.5 * sin(u * 7 - time * 0.5)
                guard wave > 0.55 else { continue }
                let alpha = (dark ? 0.20 : 0.17) * intensity
                    * (wave - 0.55) / 0.95
                let resolved = cache.resolve(
                    in: context,
                    character: wave > 1.05 ? "~" : "-",
                    size: 9.5,
                    weight: .medium,
                    monospaced: true,
                    color: tint(u: u, alpha: alpha),
                    colorCode: 4000 + Int(u * 16) * 32
                        + Int(alpha * 20) + (dark ? 10000 : 0)
                )
                context.draw(
                    resolved,
                    at: CGPoint(
                        x: CGFloat(column) * step + step / 2,
                        y: baseY + CGFloat(wave) * 3
                    ),
                    anchor: .center
                )
            }
        }
    }

    private static func hash(column: Int, row: Int) -> Double {
        var value = UInt64(column &* 374761393 &+ row &* 668265263)
        value = (value ^ (value >> 13)) &* 1274126177
        return Double((value >> 8) & 0xFFFF) / 65535 - 0.5
    }
}

/// Cache de glyphes résolus pour Canvas : le layout de texte
/// est fait une fois par (caractère, taille, graisse, couleur
/// quantifiée), puis redessiné tel quel. C'est le correctif
/// principal de la frise v27, où chaque glyphe recréait son
/// `Text` et son layout à chaque frame.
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
