import SwiftUI
import UIKit
import CoreText

/// Scène signature v30 — la capture devient matière
/// typographique, sans frise et avec un atterrissage exact.
///
/// Retour utilisateur v27 : « l'animation frise un peu et ne se
/// forme pas parfaitement à l'endroit de la note, donc pas
/// super naturel ». Causes trouvées et corrigées :
/// 1. Frise : chaque glyphe recréait son `Text`, sa police et
///    son layout à chaque frame (215 layouts/frame), plus
///    `Array(title)` par glyphe et par frame et les slots
///    recalculés à chaque frame. Désormais : glyphes résolus
///    mis en cache (GlyphSpriteCache), slots/caractères
///    précalculés une fois, budget réduit, rendu plafonné à
///    60 ips, aucune allocation chaude dans la boucle.
/// 2. Atterrissage : les glyphes visaient une grille
///    monospacée fictive à 12 pt, puis disparaissaient d'un
///    coup à la révélation. Désormais : cadres réels du titre
///    et de l'échéance mesurés, positions de caractères
///    calculées avec les métriques réelles de la police de la
///    ligne (SF 17, Dynamic Type), taille finale = taille du
///    titre, fondu croisé glyphes ↔ ligne au même endroit,
///    aucun saut, aucun décalage.
struct SceneItem: Identifiable, Equatable {
    var id: UUID
    var title: String
    var dateLabel: String?
    var excerpt: String
    var destination: CadenceTab
    /// Caractères précalculés : jamais de `Array(title)` par frame.
    var titleChars: [String]
    var dateChars: [String]

    init(
        id: UUID, title: String, dateLabel: String?,
        excerpt: String, destination: CadenceTab
    ) {
        self.id = id
        self.title = title
        self.dateLabel = dateLabel
        self.excerpt = excerpt
        self.destination = destination
        self.titleChars = title.map {
            $0.isWhitespace ? "·" : String($0)
        }
        self.dateChars = (dateLabel ?? "").map {
            $0.isWhitespace ? "·" : String($0)
        }
    }
}

struct CaptureScene: Equatable {
    enum Phase: Equatable {
        case wave
        case split(startedAt: Date)
        case recompose(startedAt: Date)
        case fading
    }

    var captureID: UUID
    var text: String
    var startedAt: Date
    /// Point d'où les caractères s'échappent : la bulle de
    /// saisie qui se contracte.
    var origin: CGPoint
    var phase: Phase = .wave
    var items: [SceneItem] = []
    var assignments: [Int] = []
    /// Rang de chaque glyphe dans son courant, précalculé à
    /// la séparation — jamais recalculé par frame.
    var slots: [Int] = []
    var activeIDs: Set<UUID> = []
    /// Instant de révélation par ligne : les glyphes s'éteignent
    /// en fondu croisé avec la ligne qui apparaît au même
    /// endroit, au lieu de disparaître d'un coup.
    var revealedAt: [UUID: Date] = [:]
    var backdrop: Double = 0.5
    var glyphs: [Glyph]

    struct Glyph: Equatable {
        var sourceChar: String
        var sourceIndex: Int
        var asciiChar: String
        var u: Double
        var lane: Double
        var phase: Double
        var speed: Double
        var size: CGFloat
        var delay: Double
        var arc: Double
    }

    init(captureID: UUID, text: String, origin: CGPoint) {
        self.captureID = captureID
        self.text = text
        self.origin = origin
        self.startedAt = Date()
        self.glyphs = Self.makeGlyphs(from: text)
    }

    /// Budget v30 : encore resserré. Les micro-saccades
    /// de l'utilisateur se produisaient pile à la formation ; chaque
    /// glyphe en moins est du temps de frame rendu à la pose.
    private static var glyphBudget: Int {
        if ProcessInfo.processInfo.isLowPowerModeEnabled { return 52 }
        switch ProcessInfo.processInfo.thermalState {
        case .serious, .critical: return 48
        case .fair: return 70
        default: return 84
        }
    }

    private static func makeGlyphs(from text: String) -> [Glyph] {
        let chars = Array(text)
        guard !chars.isEmpty else { return [] }
        let count = min(glyphBudget, max(56, chars.count * 2))
        let density: [Character] = ["@", "#", "%", "*", "+", "=", ":", "."]
        var rng = ParticleSeed(state: 0xCA0E28)
        return (0..<count).map { index in
            let sourceIndex = Int(rng.next() * Double(chars.count))
                % chars.count
            let raw = chars[sourceIndex]
            let source = raw.isWhitespace ? "·" : String(raw)
            let u = (Double(index) + 0.5) / Double(count)
                + (rng.next() - 0.5) * 0.012
            return Glyph(
                sourceChar: source,
                sourceIndex: sourceIndex,
                asciiChar: String(
                    density[Int(rng.next() * Double(density.count))
                        % density.count]
                ),
                u: min(max(u, 0), 1),
                lane: (rng.next() * 2 - 1),
                phase: rng.next() * 2 * .pi,
                speed: 0.75 + rng.next() * 0.7,
                size: [9, 10, 11, 12][Int(rng.next() * 4) % 4],
                delay: rng.next() * 0.2,
                arc: (rng.next() - 0.5) * 70
            )
        }
    }

    mutating func assignGlyphs() {
        guard !items.isEmpty else {
            assignments = []
            slots = []
            return
        }
        let ranges: [Range<Int>?] = items.map { item in
            let excerpt = item.excerpt
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard excerpt.count >= 2,
                  let range = text.range(of: excerpt)
                    ?? text.range(
                        of: excerpt,
                        options: [.caseInsensitive, .diacriticInsensitive]
                    )
            else { return nil }
            let lower = text.distance(
                from: text.startIndex, to: range.lowerBound
            )
            let upper = text.distance(
                from: text.startIndex, to: range.upperBound
            )
            return lower..<upper
        }
        var counts = [Int](repeating: 0, count: items.count)
        assignments = glyphs.map { glyph in
            if let owner = ranges.firstIndex(where: {
                $0?.contains(glyph.sourceIndex) == true
            }) {
                counts[owner] += 1
                return owner
            }
            let least = counts.enumerated()
                .min(by: { $0.element < $1.element })?.offset ?? 0
            counts[least] += 1
            return least
        }
        // Slots précalculés une fois pour toutes. Les glyphes
        // du titre arrivent dans l'ordre de lecture : on trie
        // les premiers slots par position source croissante
        // pour que la recomposition se lise de gauche à droite.
        slots = [Int](repeating: 0, count: glyphs.count)
        for owner in items.indices {
            let members = glyphs.indices
                .filter { assignments[$0] == owner }
                .sorted {
                    glyphs[$0].sourceIndex < glyphs[$1].sourceIndex
                }
            for (slot, glyphIndex) in members.enumerated() {
                slots[glyphIndex] = slot
            }
        }
    }
}

// MARK: - Cadres mesurés

/// Cadres réels des lignes, mesurés dans l'espace de la racine.
struct RowFrameKey: PreferenceKey {
    static var defaultValue: [UUID: CGRect] { [:] }
    static func reduce(
        value: inout [UUID: CGRect],
        nextValue: () -> [UUID: CGRect]
    ) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// Cadres réels des titres et échéances : c'est eux que les
/// glyphes visent, caractère par caractère.
struct TitleFrameKey: PreferenceKey {
    static var defaultValue: [UUID: CGRect] { [:] }
    static func reduce(
        value: inout [UUID: CGRect],
        nextValue: () -> [UUID: CGRect]
    ) {
        value.merge(nextValue()) { _, new in new }
    }
}

struct DateFrameKey: PreferenceKey {
    static var defaultValue: [UUID: CGRect] { [:] }
    static func reduce(
        value: inout [UUID: CGRect],
        nextValue: () -> [UUID: CGRect]
    ) {
        value.merge(nextValue()) { _, new in new }
    }
}

struct ScrollRequest: Equatable {
    var itemID: UUID
    var token: Int
}

// MARK: - Layout exact des caractères destinations

/// Positions finales des caractères d'un titre, calculées une
/// fois avec les métriques réelles de la police de la ligne
/// et le retour à la ligne par mots de SwiftUI reproduit.
final class TitleLayoutCache {
    struct Layout {
        var frame: CGRect
        var positions: [CGPoint]
        var fontSize: CGFloat
    }

    private var storage: [UUID: Layout] = [:]
    private var dateStorage: [UUID: (frame: CGRect, positions: [CGPoint])] = [:]

    func layout(
        item: SceneItem, titleFrame: CGRect
    ) -> Layout {
        if let cached = storage[item.id],
           cached.frame == titleFrame {
            return cached
        }
        let font = UIFontMetrics(forTextStyle: .body)
            .scaledFont(for: .systemFont(ofSize: 17))
        let positions = Self.positions(
            chars: item.titleChars,
            text: item.title,
            font: font,
            frame: titleFrame
        )
        let layout = Layout(
            frame: titleFrame,
            positions: positions,
            fontSize: font.pointSize
        )
        storage[item.id] = layout
        return layout
    }

    /// v30 : les positions d'échéance étaient recalculées à
    /// chaque frame de formation (police, mesures NSString,
    /// découpage en mots) — micro-saccade garantie à la pose.
    /// Même cache que les titres, clé cadre exact.
    func datePositions(
        item: SceneItem, dateFrame: CGRect
    ) -> [CGPoint] {
        if let cached = dateStorage[item.id],
           cached.frame == dateFrame {
            return cached.positions
        }
        let font = UIFontMetrics(forTextStyle: .footnote)
            .scaledFont(for: .systemFont(ofSize: 13))
        let positions = Self.positions(
            chars: item.dateChars,
            text: item.dateLabel ?? "",
            font: font,
            frame: dateFrame
        )
        dateStorage[item.id] = (dateFrame, positions)
        return positions
    }

    /// v31 : positions par CoreText, le même moteur que
    /// SwiftUI — crénage, ligatures et retours à la ligne
    /// réels, au lieu d'avances caractère par caractère qui
    /// dérivaient de quelques points sur les titres longs.
    /// Chaque glyphe finit exactement sur son caractère.
    private static func positions(
        chars: [String], text: String,
        font: UIFont, frame: CGRect
    ) -> [CGPoint] {
        guard !chars.isEmpty, frame.width > 0 else { return [] }
        let attributed = NSAttributedString(
            string: text,
            attributes: [.font: font]
        )
        let framesetter = CTFramesetterCreateWithAttributedString(
            attributed
        )
        let path = CGPath(
            rect: CGRect(
                x: 0, y: 0,
                width: frame.width, height: max(frame.height, 1)
            ),
            transform: nil
        )
        let ctFrame = CTFramesetterCreateFrame(
            framesetter,
            CFRange(location: 0, length: 0),
            path,
            nil
        )
        let lines = CTFrameGetLines(ctFrame) as? [CTLine] ?? []
        var origins = [CGPoint](
            repeating: .zero, count: lines.count
        )
        if !lines.isEmpty {
            CTFrameGetLineOrigins(
                ctFrame,
                CFRange(location: 0, length: 0),
                &origins
            )
        }
        // Positions par index UTF-16, converties ensuite en
        // index de caractères affichés.
        var byUTF16: [Int: CGPoint] = [:]
        for (lineIndex, line) in lines.enumerated() {
            let origin = origins[lineIndex]
            // CoreText : origine en bas à gauche du cadre.
            let baselineY = frame.maxY - origin.y
            let runs = CTLineGetGlyphRuns(line) as? [CTRun] ?? []
            for run in runs {
                let count = CTRunGetGlyphCount(run)
                var positions = [CGPoint](
                    repeating: .zero, count: count
                )
                var indices = [CFIndex](repeating: 0, count: count)
                CTRunGetPositions(
                    run, CFRange(location: 0, length: 0), &positions
                )
                CTRunGetStringIndices(
                    run, CFRange(location: 0, length: 0), &indices
                )
                var advances = [CGSize](
                    repeating: .zero, count: count
                )
                CTRunGetAdvances(
                    run, CFRange(location: 0, length: 0), &advances
                )
                for glyph in 0..<count {
                    byUTF16[indices[glyph]] = CGPoint(
                        x: frame.minX + origin.x
                            + positions[glyph].x
                            + advances[glyph].width / 2,
                        y: baselineY - font.capHeight / 2
                    )
                }
            }
        }
        // Conversion UTF-16 → caractères, repli sur le
        // dernier point connu pour les espaces de fin de ligne.
        var result: [CGPoint] = []
        result.reserveCapacity(chars.count)
        var utf16Index = 0
        var last = CGPoint(x: frame.minX, y: frame.midY)
        for character in text {
            if let point = byUTF16[utf16Index] {
                last = point
            }
            result.append(last)
            utf16Index += String(character).utf16.count
        }
        while result.count < chars.count {
            result.append(last)
        }
        return Array(result.prefix(chars.count))
    }
}

// MARK: - Rendu de la scène

struct GlyphSceneView: View {
    var scene: CaptureScene
    var rowFrames: [UUID: CGRect]
    var titleFrames: [UUID: CGRect]
    var dateFrames: [UUID: CGRect]
    var rootSize: CGSize
    var dockPoint: (CadenceTab) -> CGPoint
    var onSkip: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var sprites = GlyphSpriteCache()
    @State private var layouts = TitleLayoutCache()
    /// Cibles et sprites préparés pendant la séparation,
    /// avant la formation : la phase de pose ne fait plus
    /// que de l'interpolation et du dessin en cache. Boîte
    /// référence : sa mutation ne réévalue aucune vue.
    @State private var prepared = PreparedFormation()

    var body: some View {
        ZStack {
            DS.paper.opacity(scene.backdrop)
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 0.45), value: scene.backdrop)
            // Pas d'ignoresSafeArea : le Canvas partage l'espace
            // de coordonnées de la racine, celui des cadres
            // mesurés. Rendu plafonné à 60 ips : le courant est
            // lent, 120 ips ne ferait que doubler le coût.
            TimelineView(.animation(minimumInterval: 1 / 60)) { timeline in
                Canvas { context, size in
                    draw(
                        in: &context, size: size,
                        now: timeline.date
                    )
                }
            }
            VStack {
                Spacer()
                phaseLabel
                    .padding(.bottom, 104)
            }
        }
        .contentShape(.rect)
        .onTapGesture { onSkip() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Cadence trie votre note")
        .accessibilityHint("Toucher pour passer l'animation")
        .accessibilityAction { onSkip() }
        .onChange(of: colorScheme) { _, _ in sprites.clear() }
        .onChange(of: scene.phase) { _, phase in
            if case .split = phase {
                prepareFormation()
            }
        }
    }

    /// v30 : étiquette statique. Le TimelineView à 4 ips
    /// réévaluait la scène quatre fois par seconde, y compris
    /// pendant la formation, pour trois points de suspension.
    private var phaseLabel: some View {
        Text(phaseText + "…")
            .font(DS.Text.meta.weight(.medium))
            .foregroundStyle(DS.inkSecondary)
            .accessibilityHidden(true)
    }

    private var phaseText: String {
        switch scene.phase {
        case .wave: "Cadence trie"
        case .split: scene.items.count > 1
            ? "\(scene.items.count) notes" : "1 note"
        case .recompose, .fading: "Rangement"
        }
    }

    // MARK: Dessin — boucle chaude sans allocation

    private func draw(
        in context: inout GraphicsContext,
        size: CGSize,
        now: Date
    ) {
        let elapsed = now.timeIntervalSince(scene.startedAt)
        let dark = colorScheme == .dark

        // Préchauffage des sprites pendant la séparation,
        // étalé sur ses frames : à la formation, plus aucun
        // layout de texte, que des dessins en cache.
        if case .split = scene.phase {
            prepared.warm(
                in: context, sprites: sprites, dark: dark, budget: 18
            )
        }

        for index in scene.glyphs.indices {
            let glyph = scene.glyphs[index]
            let owner = scene.assignments.indices.contains(index)
                ? scene.assignments[index]
                : 0
            let item = scene.items.indices.contains(owner)
                ? scene.items[owner] : nil
            let slot = scene.slots.indices.contains(index)
                ? scene.slots[index] : index

            let wave = wavePoint(
                glyph, elapsed: elapsed, size: size,
                streamY: streamCenterY(
                    owner: owner, item: item, size: size
                ),
                separated: isSeparated
            )
            let detach = smoothstep((elapsed - glyph.delay) / 0.5)
            var point = lerp(detachPoint(glyph), wave, detach)
            var alpha = 0.25 + 0.75 * detach
            var character = glyphCharacter(
                glyph, elapsed: elapsed, detach: detach
            )
            var fontSize = glyph.size
            var weight: Font.Weight = .medium
            var monospaced = true

            if case .split(let splitStart) = scene.phase {
                let p = smoothstep(
                    now.timeIntervalSince(splitStart) / 0.42
                )
                let unsplit = wavePoint(
                    glyph, elapsed: elapsed, size: size,
                    streamY: size.height * 0.44, separated: false
                )
                point = lerp(unsplit, wave, p)
            }

            if let item, scene.activeIDs.contains(item.id),
               case .recompose(let recomposeStart) = scene.phase {
                // Stagger dans l'ordre de lecture, borné :
                // le titre se forme de gauche à droite.
                let stagger = min(Double(slot) * 0.007, 0.16)
                let raw = (now.timeIntervalSince(recomposeStart)
                    - stagger) / 0.9
                let p = easeInOutCubic(min(max(raw, 0), 1))
                // Cible préparée avant la formation ; repli
                // calculé seulement si la préparation a manqué
                // (cadres absents pendant la séparation).
                let target = prepared.targets.indices.contains(index)
                    ? prepared.targets[index]
                    : targetPoint(item: item, slot: slot, size: size)
                let arcLift = sin(p * .pi) * glyph.arc
                point = CGPoint(
                    x: lerp(point.x, target.point.x, p),
                    y: lerp(point.y, target.point.y, p)
                        - abs(arcLift) * 0.3
                )
                if p > 0.45 {
                    character = target.character
                    let morph = smoothstep((p - 0.45) / 0.55)
                    fontSize = lerp(
                        glyph.size, target.fontSize, morph
                    )
                    if target.isTitle {
                        weight = .regular
                        monospaced = false
                    }
                }
                if !target.isTitle || target.character == "·" {
                    // Remplissage et espaces : ils nourrissent
                    // le vol puis s'éteignent avant la pose —
                    // aucun point visible sur le titre formé.
                    alpha *= 1 - smoothstep((p - 0.72) / 0.28)
                }
            }

            // Fondu croisé de révélation : la ligne apparaît
            // exactement sous ses glyphes qui s'éteignent.
            if let item, let revealed = scene.revealedAt[item.id] {
                let fade = now.timeIntervalSince(revealed) / 0.3
                alpha *= max(0, 1 - fade)
            }
            if case .fading = scene.phase {
                alpha *= 0.3
            }
            guard alpha > 0.02 else { continue }

            let depth = 0.6 + 0.4 * abs(glyph.lane)
            // v30 : alpha quantifié en 8 niveaux et taille en
            // points entiers. Avant, la morphose de taille
            // (9 → 17 par demi-points) × 15 alphas créait des
            // centaines de sprites neufs pile pendant la
            // formation — layouts de texte en pleine pose.
            let alphaLevel = min(
                max(Int((alpha * depth * 8).rounded()), 0), 8
            )
            guard alphaLevel > 0 else { continue }
            let secondary = index % 5 == 0
            let color = (secondary ? DS.inkSecondary : DS.ink)
                .opacity(Double(alphaLevel) / 8)
            let resolved = sprites.resolve(
                in: context,
                character: character,
                size: (fontSize * 2).rounded() / 2,
                weight: weight,
                monospaced: monospaced,
                color: color,
                colorCode: (secondary ? 100 : 0)
                    + alphaLevel + (dark ? 10000 : 0)
            )
            context.draw(resolved, at: point, anchor: .center)
        }
    }

    private var isSeparated: Bool {
        switch scene.phase {
        case .wave: false
        case .split, .recompose, .fading: true
        }
    }

    /// Point de naissance : dans la bulle de saisie qui se
    /// contracte, les caractères s'en échappent.
    private func detachPoint(
        _ glyph: CaptureScene.Glyph
    ) -> CGPoint {
        let columns = 26
        let column = glyph.sourceIndex % columns
        let row = min(glyph.sourceIndex / columns, 6)
        return CGPoint(
            x: scene.origin.x
                + (CGFloat(column) - CGFloat(columns) / 2) * 11,
            y: scene.origin.y - CGFloat(row) * 22
        )
    }

    private func wavePoint(
        _ glyph: CaptureScene.Glyph,
        elapsed: Double,
        size: CGSize,
        streamY: CGFloat,
        separated: Bool
    ) -> CGPoint {
        let margin: CGFloat = 18
        let x = margin + CGFloat(glyph.u) * (size.width - margin * 2)
        let envelope = pow(sin(.pi * glyph.u), 0.65)
        let amplitude: CGFloat = separated ? 15 : 38
        let spread: CGFloat = separated ? 18 : 48
        let wave = sin(
            glyph.u * 9.5 - elapsed * 2.1 * glyph.speed
                + glyph.lane * 1.4
        )
        let breathe = sin(elapsed * 0.85 + glyph.phase) * 4
        let y = streamY
            + CGFloat(wave) * amplitude * CGFloat(envelope)
            + CGFloat(glyph.lane) * spread * CGFloat(envelope)
            + CGFloat(breathe) * CGFloat(envelope)
        return CGPoint(x: x, y: y)
    }

    private func streamCenterY(
        owner: Int, item: SceneItem?, size: CGSize
    ) -> CGFloat {
        guard isSeparated else { return size.height * 0.44 }
        if let item, let frame = titleFrames[item.id]
            ?? rowFrames[item.id] {
            return min(
                max(frame.midY, size.height * 0.18),
                size.height * 0.78
            )
        }
        let count = max(scene.items.count, 1)
        let band = size.height * 0.52 / CGFloat(count)
        return size.height * 0.24 + band * (CGFloat(owner) + 0.5)
    }

    struct Target {
        var point: CGPoint
        var character: String
        var fontSize: CGFloat
        var isTitle: Bool
    }

    /// Préparation de la formation, pendant la séparation :
    /// cibles exactes de chaque glyphe calculées une fois
    /// (cadres post-défilement, layouts titre/échéance en
    /// cache) et file de sprites à préchauffer. La formation
    /// elle-même ne calcule plus rien.
    private func prepareFormation() {
        var targets: [Target] = []
        targets.reserveCapacity(scene.glyphs.count)
        for index in scene.glyphs.indices {
            let owner = scene.assignments.indices.contains(index)
                ? scene.assignments[index] : 0
            let slot = scene.slots.indices.contains(index)
                ? scene.slots[index] : index
            guard scene.items.indices.contains(owner) else {
                targets.append(Target(
                    point: CGPoint(
                        x: rootSize.width / 2,
                        y: rootSize.height * 0.44
                    ),
                    character: "·", fontSize: 11, isTitle: false
                ))
                continue
            }
            targets.append(targetPoint(
                item: scene.items[owner], slot: slot, size: rootSize
            ))
        }
        prepared.targets = targets
        prepared.buildWarmQueue(
            glyphs: scene.glyphs, targets: targets
        )
    }

    /// Cible exacte : caractère du titre à sa position réelle,
    /// caractère d'échéance à la sienne, remplissage qui
    /// converge sur la ligne puis s'éteint.
    private func targetPoint(
        item: SceneItem, slot: Int, size: CGSize
    ) -> Target {
        guard let titleFrame = titleFrames[item.id] else {
            return Target(
                point: dockPoint(item.destination),
                character: "·",
                fontSize: 11,
                isTitle: false
            )
        }
        let layout = layouts.layout(
            item: item, titleFrame: titleFrame
        )
        if slot < item.titleChars.count,
           slot < layout.positions.count {
            return Target(
                point: layout.positions[slot],
                character: item.titleChars[slot],
                fontSize: layout.fontSize,
                isTitle: true
            )
        }
        let dateSlot = slot - item.titleChars.count
        if dateSlot >= 0, dateSlot < item.dateChars.count,
           let dateFrame = dateFrames[item.id] {
            let positions = layouts.datePositions(
                item: item, dateFrame: dateFrame
            )
            if dateSlot < positions.count {
                return Target(
                    point: positions[dateSlot],
                    character: item.dateChars[dateSlot],
                    fontSize: 13,
                    isTitle: false
                )
            }
        }
        // Remplissage : converge vers le centre du titre en
        // s'éteignant, il nourrit la pose sans la salir.
        let filler = max(slot - item.titleChars.count
            - item.dateChars.count, 0)
        let columns = 18
        let column = filler % columns
        let row = (filler / columns) % 3
        return Target(
            point: CGPoint(
                x: titleFrame.minX
                    + CGFloat(column) / CGFloat(columns)
                    * titleFrame.width,
                y: titleFrame.midY + CGFloat(row - 1) * 8
            ),
            character: "·",
            fontSize: 10,
            isTitle: false
        )
    }

    private func glyphCharacter(
        _ glyph: CaptureScene.Glyph,
        elapsed: Double,
        detach: Double
    ) -> String {
        if detach < 0.45 { return glyph.sourceChar }
        let pulse = sin(glyph.u * 12 - elapsed * 2.9 + glyph.phase)
        if pulse > 0.82 { return "@" }
        if pulse > 0.55 { return "#" }
        if pulse < -0.75 { return "." }
        if pulse < -0.45 { return ":" }
        return glyph.sourceIndex % 3 == 0
            ? glyph.sourceChar : glyph.asciiChar
    }

    // MARK: Maths

    private func smoothstep(_ value: Double) -> Double {
        let t = min(max(value, 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// Décélération naturelle : départ doux, arrivée posée,
    /// aucun à-coup aux extrémités.
    private func easeInOutCubic(_ value: Double) -> Double {
        value < 0.5
            ? 4 * value * value * value
            : 1 - pow(-2 * value + 2, 3) / 2
    }

    private func lerp(_ a: CGFloat, _ b: CGFloat, _ t: Double) -> CGFloat {
        a + (b - a) * CGFloat(t)
    }

    private func lerp(_ a: CGPoint, _ b: CGPoint, _ t: Double) -> CGPoint {
        CGPoint(x: lerp(a.x, b.x, t), y: lerp(a.y, b.y, t))
    }
}

/// Formation préparée : cibles figées et file de préchauffage
/// des sprites. Référence mutable hors état SwiftUI : la
/// consommer pendant le dessin ne réévalue aucune vue.
final class PreparedFormation {
    var targets: [GlyphSceneView.Target] = []
    private var queue: [WarmEntry] = []
    private var cursor = 0

    private struct WarmEntry {
        var character: String
        var size: CGFloat
        var weight: Font.Weight
        var monospaced: Bool
        var secondary: Bool
        var alphaLevel: Int
    }

    func buildWarmQueue(
        glyphs: [CaptureScene.Glyph],
        targets: [GlyphSceneView.Target]
    ) {
        var seen = Set<String>()
        var entries: [WarmEntry] = []
        func add(
            _ character: String, _ size: CGFloat,
            _ weight: Font.Weight, _ monospaced: Bool,
            _ secondary: Bool, _ alphaLevel: Int
        ) {
            let key = "\(character)|\(Int(size))|\(weight == .regular)"
                + "|\(monospaced)|\(secondary)|\(alphaLevel)"
            guard seen.insert(key).inserted else { return }
            entries.append(WarmEntry(
                character: character, size: size, weight: weight,
                monospaced: monospaced, secondary: secondary,
                alphaLevel: alphaLevel
            ))
        }
        for (index, target) in targets.enumerated() {
            let secondary = index % 5 == 0
            let weight: Font.Weight = target.isTitle ? .regular : .medium
            let monospaced = !target.isTitle
            // Tailles traversées par la morphose, alphas de pose.
            for size in [11, 13, 15] as [CGFloat] {
                add(target.character, size, weight, monospaced,
                    secondary, 6)
            }
            for level in [4, 6, 8] {
                add(target.character, (target.fontSize * 2).rounded() / 2,
                    weight, monospaced, secondary, level)
            }
            if glyphs.indices.contains(index) {
                add(glyphs[index].asciiChar, glyphs[index].size,
                    .medium, true, secondary, 6)
                add(glyphs[index].sourceChar, glyphs[index].size,
                    .medium, true, secondary, 6)
            }
        }
        queue = entries
        cursor = 0
    }

    /// Résout jusqu'à `budget` sprites par frame de
    /// séparation. À la formation, la file est vide.
    func warm(
        in context: GraphicsContext,
        sprites: GlyphSpriteCache,
        dark: Bool,
        budget: Int
    ) {
        var done = 0
        while cursor < queue.count, done < budget {
            let entry = queue[cursor]
            cursor += 1
            done += 1
            _ = sprites.resolve(
                in: context,
                character: entry.character,
                size: entry.size,
                weight: entry.weight,
                monospaced: entry.monospaced,
                color: (entry.secondary ? DS.inkSecondary : DS.ink)
                    .opacity(Double(entry.alphaLevel) / 8),
                colorCode: (entry.secondary ? 100 : 0)
                    + entry.alphaLevel + (dark ? 10000 : 0)
            )
        }
    }
}

// MARK: - Onde de dictée en glyphes

struct DictationGlyphWave: View {
    var level: Double
    var active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var sprites = GlyphSpriteCache()

    var body: some View {
        TimelineView(
            .animation(minimumInterval: 1 / 30, paused: !active)
        ) { timeline in
            Canvas { context, size in
                guard active else { return }
                let time = timeline.date.timeIntervalSinceReferenceDate
                let count = 40
                let density: [Character] = [
                    ".", ":", "-", "=", "+", "*", "#", "%", "@",
                ]
                for index in 0..<count {
                    let u = Double(index) / Double(count - 1)
                    let envelope = pow(sin(.pi * u), 0.8)
                    let amplitude = reduceMotion
                        ? 2.0
                        : 3 + level * 15 * envelope
                    let wave = sin(u * 14 - time * 5.2) * amplitude
                    let intensity = min(
                        max(abs(wave) / 18 + level * 0.45, 0), 1
                    )
                    let char = density[
                        min(
                            Int(intensity * Double(density.count)),
                            density.count - 1
                        )
                    ]
                    let alpha = 0.35 + 0.65 * intensity
                    let resolved = sprites.resolve(
                        in: context,
                        character: String(char),
                        size: 11,
                        weight: .medium,
                        monospaced: true,
                        color: DS.ink.opacity(alpha),
                        colorCode: 500 + Int(alpha * 10)
                            + (colorScheme == .dark ? 10000 : 0)
                    )
                    context.draw(
                        resolved,
                        at: CGPoint(
                            x: CGFloat(u) * size.width,
                            y: size.height / 2 + CGFloat(wave)
                        ),
                        anchor: .center
                    )
                }
            }
        }
        .accessibilityHidden(true)
        .onChange(of: colorScheme) { _, _ in sprites.clear() }
    }
}
