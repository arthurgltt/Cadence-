import SwiftUI

// MARK: - SwiftPieces, à la façon Cadence (v13, enrichi v16)
//
// swiftpieces.com a servi de référence : Touch Grid, Glass Action
// Menu, Glass Quick Add, Done Sinks, puis une recherche plus poussée
// (v16) : Swipe Action Row, Task Row et Undo Pill
// retenues et intégrées (bulles de swipe qui bourgeonnent,
// séquence de complétion, pilule Annuler à anneau). Écartées
// après exploration : Thought Orb / Thinking State (l'île de
// tri raconte déjà le travail), Silk (doublon Touch Grid),
// Voice Recorder (dictée déjà pourvue), Elastic Button (style
// de pression déjà maison), Date Strip / Reminder Pill /
// Outcome Screen / Filter Reflow / Pin to Top / Section Fold
// (sans usage réel ici, décoratif). Réimplémentation maison
// dans l'identité noir/blanc/jaune — principes repris, aucun
// code copié. SwiftPieces est gratuit sous MIT + Commons
// Clause ; l'inspiration est citée ici et dans le README,
// aucune pièce n'est embarquée telle quelle.

// MARK: Touch Grid jaune
//
// Grille de points discrets au repos ; sous le doigt ils
// gonflent, se réchauffent en jaune et s'écartent légèrement,
// ressort au relâcher, onde au tap. Un seul Canvas, redessiné
// uniquement pendant le toucher ou l'onde : zéro coût au repos.
// Le geste est simultané : défilement et touches des cartes ne
// sont jamais gênés.

struct TouchGridModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.scenePhase) private var scenePhase

    @State private var touch: CGPoint?
    @State private var touchStart: Date?
    @State private var ripple: (point: CGPoint, start: Date)?

    private var isAnimating: Bool {
        !reduceMotion && scenePhase == .active
            && (touch != nil || ripple != nil)
    }

    func body(content: Content) -> some View {
        ZStack {
            DS.background
            gridCanvas
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            content
        }
        .simultaneousGesture(touchGesture)
    }

    @ViewBuilder
    private var gridCanvas: some View {
        if isAnimating {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                Canvas { context, size in
                    draw(context: context, size: size, now: timeline.date)
                }
            }
        } else {
            // Au repos : un seul rendu statique, aucun TimelineView.
            Canvas { context, size in
                draw(context: context, size: size, now: Date())
            }
        }
    }

    private var touchGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                guard !reduceMotion else { return }
                if touchStart == nil { touchStart = Date() }
                touch = value.location
            }
            .onEnded { value in
                guard !reduceMotion else { return }
                let duration = touchStart.map { Date().timeIntervalSince($0) } ?? 1
                let moved = hypot(
                    value.translation.width, value.translation.height
                )
                if duration < 0.35, moved < 12 {
                    // Tap : une onde part du point touché.
                    ripple = (value.location, Date())
                    Task {
                        try? await Task.sleep(for: .milliseconds(950))
                        ripple = nil
                    }
                }
                touch = nil
                touchStart = nil
            }
    }

    private func draw(context: GraphicsContext, size: CGSize, now: Date) {
        let spacing: CGFloat = 28
        let baseAlpha = reduceTransparency ? 0.045 : 0.075
        var y = spacing / 2
        while y < size.height {
            var x = spacing / 2
            while x < size.width {
                var point = CGPoint(x: x, y: y)
                var radius: CGFloat = 1.1
                var color = DS.ink.opacity(baseAlpha)

                if let touch {
                    let distance = hypot(point.x - touch.x, point.y - touch.y)
                    let influence = exp(-pow(distance / 95, 2))
                    if influence > 0.01 {
                        radius += 2.5 * influence
                        color = DS.accent.opacity(0.10 + 0.55 * influence)
                        if distance > 1 {
                            point.x += (point.x - touch.x) / distance * 7 * influence
                            point.y += (point.y - touch.y) / distance * 7 * influence
                        }
                    }
                }
                if let ripple {
                    let age = now.timeIntervalSince(ripple.start)
                    if age < 0.9 {
                        let ringRadius = CGFloat(age) * 300
                        let distance = hypot(
                            point.x - ripple.point.x, point.y - ripple.point.y
                        )
                        let band = exp(-pow((distance - ringRadius) / 26, 2))
                        let fade = 1 - age / 0.9
                        if band > 0.02 {
                            radius += 1.9 * band * fade
                            color = DS.accent.opacity(
                                max(0.10, 0.5 * band * fade)
                            )
                        }
                    }
                }
                context.fill(
                    Path(ellipseIn: CGRect(
                        x: point.x - radius, y: point.y - radius,
                        width: radius * 2, height: radius * 2
                    )),
                    with: .color(color)
                )
                x += spacing
            }
            y += spacing
        }
    }
}

extension View {
    /// Fond Touch Grid jaune (SwiftPieces, réimplémenté) :
    /// points discrets, gonflement sous le doigt, onde au tap,
    /// zéro coût au repos, geste simultané non bloquant.
    func touchGridBackground() -> some View {
        modifier(TouchGridModifier())
    }
}

// MARK: Verre liquide Cadence
//
// Le verre des bulles de capture : Liquid Glass natif iOS 26,
// teinté jaune, jamais par-dessus du texte long. Réduire la
// transparence = surface solide nette, même géométrie.

struct CadenceLiquidGlass<S: Shape>: ViewModifier {
    let shape: S
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(DS.barFill, in: shape)
                .overlay {
                    shape.stroke(DS.ink.opacity(0.16), lineWidth: 1)
                        .allowsHitTesting(false)
                }
        } else {
            content
                .glassEffect(
                    .regular.tint(DS.accent.opacity(0.10)),
                    in: shape
                )
        }
    }
}

extension View {
    func cadenceLiquidGlass<S: Shape>(in shape: S) -> some View {
        modifier(CadenceLiquidGlass(shape: shape))
    }
}

// MARK: Timeline de phases du tri (inspirée Status Timeline)
//
// Trois points qui se cochent au fil des phases réelles
// Lecture → Découpage → Rangement, dans l'île de tri.

struct SortingPhaseTimeline: View {
    let phase: CaptureEngine.Phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let phases: [CaptureEngine.Phase] = [.lecture, .decoupage, .rangement]

    var body: some View {
        HStack(spacing: 5) {
            ForEach(Array(phases.enumerated()), id: \.offset) { index, step in
                let done = phase.rawValue > step.rawValue
                    || phase == .atterrissage
                let current = phase == step
                ZStack {
                    Circle()
                        .fill(done || current ? DS.accent : DS.ink.opacity(0.18))
                        .frame(width: current ? 7 : 5, height: current ? 7 : 5)
                    if done {
                        Image(systemName: "checkmark")
                            .font(.system(size: 4, weight: .black))
                            .foregroundStyle(DS.primaryLabel)
                    }
                }
                .frame(width: 8, height: 8)
                if index < phases.count - 1 {
                    Capsule()
                        .fill(done ? DS.accent : DS.ink.opacity(0.14))
                        .frame(width: 12, height: 2)
                }
            }
        }
        .animation(
            reduceMotion ? DS.Motion.fade : DS.Motion.responsive,
            value: phase
        )
        .accessibilityHidden(true)
    }
}

// MARK: Anneau Annuler qui se vide (Undo Pill, v16)
//
// La pilule Annuler porte son horloge : un anneau jaune se
// vide sur la durée exacte du toast, puis la pilule se résorbe
// et l'action tient. Annuler fait repousser la carte à sa
// place. Réduire les animations : l'anneau reste, c'est une
// horloge, pas un ornement.

struct UndoDrainRing: View {
    let createdAt: Date
    let duration: TimeInterval
    var size: CGFloat = 34

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let elapsed = timeline.date.timeIntervalSince(createdAt)
            let remaining = min(max(1 - elapsed / max(duration, 0.1), 0), 1)
            ZStack {
                Circle()
                    .stroke(DS.ink.opacity(0.14), lineWidth: 2.5)
                Circle()
                    .trim(from: 0, to: remaining)
                    .stroke(
                        DS.accent,
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: size, height: size)
        }
        .accessibilityHidden(true)
    }
}
