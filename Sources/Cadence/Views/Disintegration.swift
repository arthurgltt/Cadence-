import SwiftUI
import UIKit

/// Chorégraphie particulaire de Cadence (v12.1, retour des
/// particules dans le design galet, palette jaune/blanc) :
/// 1. Décomposition — la note se désintègre (Dust delete,
///    DesignBookmark Motion) et ses particules convergent vers
///    l'île de tri, juste au-dessus de la barre du bas, née du
///    bouton Capturer.
/// 2. Organisation — l'essaim vit dans l'île (voir Swarm.swift),
///    sans bloquer quoi que ce soit.
/// 3. Recomposition — l'essaim quitte l'île en flux et vient se
///    recomposer aux emplacements exacts des cartes, une à une,
///    qui se matérialisent reformulées. Si l'utilisateur est sur un
///    autre onglet, l'essaim attend dans l'île et la recomposition
///    se fait à l'arrivée sur le bon écran, sans perte.
/// Complétion et transitions d'onglets parlent la même langue de
/// points. Réduire les animations : fondu simple, aucune particule.
@MainActor
@Observable
final class DisintegrationCoordinator {
    struct Target: Equatable {
        var id: UUID
        var rect: CGRect
    }

    struct Event: Identifiable, Equatable {
        enum Kind: Equatable {
            case capture
            case recomposition([Target])
            /// Complétion : convergence sur l'icône Archive mesurée
            /// (la « corbeille » de l'utilisateur), jamais dans le vide.
            case completion(CGPoint)
            /// Suppression Thanos (v15) : la carte se consume
            /// dans un sens, le front d'effritement avance et
            /// la poussière est emportée latéralement.
            case thanos(fromRight: Bool)
            case trail(from: CGPoint, to: CGPoint)
        }
        let id = UUID()
        var text: String
        var sourceRect: CGRect
        var kind: Kind
        var startedAt = Date()

        var duration: TimeInterval {
            switch kind {
            case .capture: DisintegrationCoordinator.captureDuration
            case .completion(_): DisintegrationCoordinator.completionDuration
            case .thanos(_): DisintegrationCoordinator.thanosDuration
            case .trail: DisintegrationCoordinator.trailDuration
            case .recomposition(let targets):
                0.88 + Double(max(targets.count - 1, 0)) * 0.12
            }
        }
    }

    private(set) var event: Event?
    /// Cartes en cours de matérialisation (flou + fondu jusqu'à
    /// l'arrivée de leur flux de particules).
    private(set) var materializingIDs: Set<UUID> = []
    /// Recomposition en attente : l'essaim reste dans le nid tant que
    /// les cartes ne sont pas à l'écran.
    private(set) var hasPendingLanding = false
    /// Arrivées de complétion sur l'icône Archive : la barre du
    /// bas s'en sert pour faire réagir l'icône (rebond organique,
    /// éclat jaune) au moment exact où les particules l'atteignent.
    private(set) var archiveArrivalCount = 0

    /// Positions réelles des lignes à l'écran, mesurées par préférences.
    @ObservationIgnored var itemFrames: [UUID: CGRect] = [:]
    /// Positions des boutons d'onglets (traînée, repli Archive).
    @ObservationIgnored var tabFrames: [Int: CGRect] = [:]
    /// Centre du nid (icône de l'île du bas), tenu par SwarmOverlay.
    @ObservationIgnored private(set) var nestCenter: CGPoint = .zero
    @ObservationIgnored private var screenSize: CGSize = .zero

    private var cleanupTask: Task<Void, Never>?
    private var arrivalTask: Task<Void, Never>?
    private var landingTask: Task<Void, Never>?
    private var pendingIDs: [UUID] = []
    private var pendingHaptics = false

    nonisolated static let captureDuration: TimeInterval = 1.25
    /// v16 : la carte se consume en ~1 s, la poussière finit
    /// son voyage vers l'Archive ensuite, liste déjà refermée.
    nonisolated static let completionDuration: TimeInterval = 1.15
    nonisolated static let trailDuration: TimeInterval = 0.55
    /// v16 : front ~1 s, grains emportés jusqu'à ~1,55 s.
    nonisolated static let thanosDuration: TimeInterval = 1.05

    func updateNest(_ center: CGPoint, screenSize: CGSize) {
        nestCenter = center
        self.screenSize = screenSize
    }

    private var nest: CGPoint {
        // Repli géométrique (avant première mesure) : même formule
        // que l'île, inset bas estimé à 34 pt (iPhone à encoche).
        nestCenter == .zero
            ? DS.nestCenter(screenSize: screenSize, safeBottom: 34)
            : nestCenter
    }

    // MARK: - Décomposition vers le nid

    func beginCapture(
        text: String,
        sourceRect: CGRect,
        targetIDs: [UUID],
        haptics: Bool,
        reduceMotion: Bool
    ) {
        guard !reduceMotion, sourceRect.width > 10, sourceRect.height > 4 else { return }
        event = Event(text: text, sourceRect: sourceRect, kind: .capture)
        if haptics {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.7)
        }
        scheduleCleanup(for: event)
    }

    // MARK: - Recomposition nid → cartes

    /// Le modèle a fini (ou échoué : même chorégraphie, fragments
    /// nettoyés). Si les cartes sont à l'écran, l'essaim s'y
    /// recompose tout de suite ; sinon il attend dans l'île.
    func beginLanding(
        ids: [UUID],
        originTab: Int,
        selectedTab: Int,
        haptics: Bool,
        reduceMotion: Bool
    ) {
        guard !ids.isEmpty else { return }
        materializingIDs = Set(ids)
        pendingIDs = ids
        pendingHaptics = haptics
        if reduceMotion {
            if haptics {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
            landingTask?.cancel()
            landingTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(160))
                guard !Task.isCancelled, let self else { return }
                withAnimation(DS.Motion.fade) { self.materializingIDs = [] }
                self.pendingIDs = []
            }
            return
        }
        hasPendingLanding = true
        tryPendingLanding(selectedTab: selectedTab)
        // Filet de sécurité : si l'utilisateur ne revient pas sur le
        // bon écran, l'essaim se recompose vers l'Archive plutôt que
        // d'attendre indéfiniment dans l'île. Rien n'est perdu.
        landingTask?.cancel()
        landingTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(9))
            guard !Task.isCancelled, let self, self.hasPendingLanding else { return }
            self.recomposeToArchive()
        }
    }

    /// Appelé quand les positions des cartes ou l'onglet changent :
    /// dès que les cartes sont visibles, l'essaim part se recomposer.
    func tryPendingLanding(selectedTab: Int) {
        guard hasPendingLanding, !pendingIDs.isEmpty else { return }
        let targets = pendingIDs.compactMap { id -> Target? in
            guard let frame = itemFrames[id], isVisible(frame) else { return nil }
            return Target(id: id, rect: frame)
        }
        guard !targets.isEmpty else { return }
        startRecomposition(targets: targets, allIDs: pendingIDs)
    }

    private func isVisible(_ frame: CGRect) -> Bool {
        guard frame.width > 10, screenSize.height > 0 else { return false }
        return frame.minY > -20 && frame.minY < screenSize.height - 90
    }

    private func recomposeToArchive() {
        let archive = tabFrames[1] ?? CGRect(
            x: screenSize.width - 90, y: screenSize.height - 110,
            width: 60, height: 50
        )
        let targets = pendingIDs.map { Target(id: $0, rect: archive) }
        startRecomposition(targets: targets, allIDs: pendingIDs)
    }

    private func startRecomposition(targets: [Target], allIDs: [UUID]) {
        hasPendingLanding = false
        let ids = allIDs
        pendingIDs = []
        event = Event(
            text: "",
            sourceRect: CGRect(origin: nest, size: .zero),
            kind: .recomposition(targets)
        )
        scheduleCleanup(for: event)
        if pendingHaptics {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.6)
        }
        // Chaque carte se matérialise quand son flux arrive, dans
        // l'ordre ; haptique de succès à la dernière.
        landingTask?.cancel()
        landingTask = Task { [weak self] in
            for (index, target) in targets.enumerated() {
                let delay = index == 0
                    ? 0.72
                    : 0.12
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled, let self else { return }
                withAnimation(DS.Motion.standard) {
                    _ = self.materializingIDs.remove(target.id)
                }
            }
            guard let self else { return }
            withAnimation(DS.Motion.standard) {
                self.materializingIDs.subtract(ids)
            }
            if self.pendingHaptics {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
        }
    }

    // MARK: - Complétion et traînée d'onglet

    /// Une tâche cochée se désintègre et ses particules convergent
    /// précisément sur l'icône Archive de la barre du bas — la
    /// « corbeille » de l'utilisateur (constat v12.1 : elles partaient
    /// dans le vide, en bas à gauche, vers l'ancien nid de l'île).
    /// Cible = centre mesuré de l'icône (préférence), jamais une
    /// estimation ; repli géométrique seulement avant la première
    /// mesure. À l'arrivée, l'icône réagit et un haptique doux
    /// confirme le rangement.
    func beginCompletion(rect: CGRect, haptics: Bool, reduceMotion: Bool) {
        guard !reduceMotion, rect.width > 10, rect.height > 4 else { return }
        let target = archiveIconCenter
        event = Event(text: "", sourceRect: rect, kind: .completion(target))
        if haptics {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        scheduleCleanup(for: event)
        arrivalTask?.cancel()
        arrivalTask = Task { [weak self] in
            // v16 : les grains naissent au front (≤ 0,78 s) puis
            // voyagent 0,60–0,85 s : l'essentiel arrive vers 1,25 s.
            try? await Task.sleep(for: .milliseconds(880))
            guard !Task.isCancelled, let self else { return }
            self.archiveArrivalCount += 1
            if haptics {
                UIImpactFeedbackGenerator(style: .soft)
                    .impactOccurred(intensity: 0.8)
            }
        }
    }

    /// Centre exact de l'icône Archive, mesuré par préférence
    /// depuis la barre du bas. Repli avant première mesure :
    /// emplacement droit de la barre, mêmes constantes DS.
    private var archiveIconCenter: CGPoint {
        if let frame = tabFrames[1], frame.width > 4 {
            return CGPoint(x: frame.midX, y: frame.midY)
        }
        let width = screenSize.width
        let slot = max((width - DS.pageMargin * 2 - DS.Space.sm * 2 - DS.Space.xs * 2) / 3, 60)
        return CGPoint(
            x: width - DS.pageMargin - DS.Space.sm - slot / 2,
            y: screenSize.height - 34 - DS.bottomMargin - DS.tabBarHeight / 2 + 4
        )
    }

    /// Suppression Thanos : poussière émise au front qui
    /// consume la carte, emportée vers la droite et légèrement
    /// vers le haut, comme soufflée. La carte elle-même est
    /// masquée progressivement par la vue (même front, même
    /// durée) puis retirée de la liste, qui se referme.
    func beginThanos(
        rect: CGRect, fromRight: Bool, haptics: Bool, reduceMotion: Bool
    ) {
        guard !reduceMotion, rect.width > 10, rect.height > 4 else { return }
        event = Event(
            text: "", sourceRect: rect, kind: .thanos(fromRight: fromRight)
        )
        if haptics {
            UIImpactFeedbackGenerator(style: .medium)
                .impactOccurred(intensity: 0.8)
        }
        scheduleCleanup(for: event)
    }

    /// Traînée de points entre deux onglets.
    func beginTrail(fromTab: Int, toTab: Int, reduceMotion: Bool) {
        guard !reduceMotion, fromTab != toTab,
              let from = tabFrames[fromTab], let to = tabFrames[toTab]
        else { return }
        event = Event(
            text: "",
            sourceRect: from,
            kind: .trail(
                from: CGPoint(x: from.midX, y: from.midY),
                to: CGPoint(x: to.midX, y: to.midY)
            )
        )
        scheduleCleanup(for: event)
    }

    private func scheduleCleanup(for event: Event?) {
        guard let event else { return }
        cleanupTask?.cancel()
        cleanupTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(event.duration + 0.15))
            guard !Task.isCancelled, let self,
                  self.event?.id == event.id else { return }
            self.event = nil
        }
    }

    var nestPoint: CGPoint { nest }
}

/// Positions des lignes d'éléments, pour viser l'endroit exact.
struct ItemFramePreferenceKey: PreferenceKey {
    static var defaultValue: [UUID: CGRect] { [:] }
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

extension View {
    /// Mesure la position globale d'une ligne d'élément.
    func measureItemFrame(id: UUID?) -> some View {
        background(
            GeometryReader { geometry in
                Color.clear.preference(
                    key: ItemFramePreferenceKey.self,
                    value: id.map { [$0: geometry.frame(in: .global)] } ?? [:]
                )
            }
        )
    }

    /// État de matérialisation pendant l'arrivée des particules :
    /// la carte naît floue et basse, puis se pose nette à sa place
    /// (easeOutQuart via le ressort standard, aucun flou permanent).
    func materializing(_ active: Bool, reduceMotion: Bool) -> some View {
        self
            .opacity(active && !reduceMotion ? 0.12 : 1)
            .blur(radius: active && !reduceMotion ? 2.5 : 0)
            .scaleEffect(active && !reduceMotion ? 0.99 : 1, anchor: .leading)
            .offset(y: active && !reduceMotion ? 6 : 0)
    }
}

/// Surcouche plein écran des flux de particules : décomposition,
/// recomposition, complétion, traînée. Canvas unique, budget borné
/// (≤ 280 points, générés une fois par événement puis mis en
/// cache), Bézier + turbulence légère, jamais bloquante.
struct DisintegrationOverlay: View {
    @Environment(DisintegrationCoordinator.self) private var coordinator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    /// Particules de l'événement courant, générées UNE fois (v9).
    /// Avant, `makeParticles` régénérait jusqu'à 560 particules à
    /// chaque image : coût pur, contributeur aux saccades.
    @State private var cachedEventID: UUID?
    @State private var cachedParticles: [Particle] = []

    var body: some View {
        GeometryReader { _ in
            if let event = coordinator.event, !reduceMotion,
               scenePhase == .active {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                    let elapsed = timeline.date.timeIntervalSince(event.startedAt)
                    if elapsed <= event.duration + 0.1 {
                        ZStack(alignment: .topLeading) {
                            ghostText(event: event, elapsed: elapsed)
                            particleCanvas(event: event, elapsed: elapsed)
                        }
                    }
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: coordinator.event?.id) { _, newID in
            if let event = coordinator.event, event.id == newID {
                cachedEventID = event.id
                cachedParticles = makeParticles(event: event)
            } else {
                cachedEventID = nil
                cachedParticles = []
            }
        }
    }

    // MARK: Texte fantôme (décomposition uniquement)

    @ViewBuilder
    private func ghostText(
        event: DisintegrationCoordinator.Event, elapsed: TimeInterval
    ) -> some View {
        if case .capture = event.kind, elapsed < 0.62 {
            let progress = min(max(elapsed / 0.55, 0), 1)
            // Même police et même retrait que le champ de capture
            // v11 (title3 SF, surface relevée, padding 16) : le
            // fantôme se superpose au texte réel, puis s'efface.
            Text(event.text)
                .font(.system(.title3, design: .default))
                .foregroundStyle(DS.ink)
                .frame(
                    width: max(event.sourceRect.width - 32, 40),
                    height: max(event.sourceRect.height - 32, 24),
                    alignment: .topLeading
                )
                .opacity(1 - progress)
                .blur(radius: progress * 4)
                .tracking(progress * 3)
                .offset(
                    x: event.sourceRect.minX + 16 + progress * 14,
                    y: event.sourceRect.minY + 16 - progress * 8
                )
        }
    }

    // MARK: Particules

    private struct Particle {
        var start: CGPoint
        var control: CGPoint
        var end: CGPoint
        var delay: Double
        var travel: Double
        var size: CGFloat
        var shade: Double
        var phase: Double
        /// v16 dissolution : profondeur (taille, opacité, vent),
        /// rotation des éclats, teinte échantillonnée sur la carte
        /// (-1 = palette par phase des autres flux).
        var depth: Double = 1
        var spin: Double = 0
        var tintIndex: Int = -1
    }

    private func particleCanvas(
        event: DisintegrationCoordinator.Event, elapsed: TimeInterval
    ) -> some View {
        let particles = cachedEventID == event.id
            ? cachedParticles
            : makeParticles(event: event)
        return Canvas { context, _ in
            for particle in particles {
                let local = elapsed - particle.delay
                guard local > 0 else { continue }
                let t = min(max(local / particle.travel, 0), 1)
                let isThanos: Bool = if case .thanos = event.kind {
                    true
                } else {
                    false
                }
                // Courbes (Easings) : convergence en easeInOutCubic
                // (départ doux, arrivée absorbée par l'île) ;
                // recomposition en easeOutQuart (départ franc,
                // pose délicate sur la carte) ; dissolution v16 en
                // vent : départ franc, décélération longue, montée
                // qui s'accélère, tourbillon propre à chaque grain.
                let eased: Double = switch event.kind {
                case .recomposition(_): easeOutQuart(t)
                case .thanos(_): easeOutQuart(t)
                case .capture, .completion(_), .trail: easeInOutCubic(t)
                }
                var point: CGPoint
                if isThanos {
                    point = lerp(particle.start, particle.end, eased)
                    point.x += sin(t * 9 + particle.phase) * 7 * t
                    point.y += cos(t * 7 + particle.phase) * 4 * t
                        - 12 * t * t
                } else {
                    let a = lerp(particle.start, particle.control, eased)
                    let b = lerp(particle.control, particle.end, eased)
                    point = lerp(a, b, eased)
                    let turbulence = sin(eased * .pi) * 5
                    point.x += sin(elapsed * 7 + particle.phase) * turbulence
                    point.y += cos(elapsed * 6 + particle.phase) * turbulence * 0.6
                }
                let fadeOutStart = isThanos ? 0.58 : 0.90
                let opacity = min(local / 0.06, 1)
                    * (t > fadeOutStart
                        ? max(1 - (t - fadeOutStart) / (1 - fadeOutStart), 0)
                        : 1)
                    * (0.45 + 0.55 * particle.depth)
                let radius = particle.size
                    * (isThanos ? (1 - 0.68 * t) : (1 - 0.3 * eased))
                guard opacity > 0.01, radius > 0.18 else { continue }
                // Teintes v16 échantillonnées sur la carte (texte
                // blanc, métadonnées grises, contrôle jaune) ;
                // autres flux : ~45 % jaune, ~55 % blanc par phase.
                let tint: Color = switch particle.tintIndex {
                case 0: DS.ink
                case 1: DS.inkSecondary
                case 2: DS.accent
                case 3: DS.particleCream
                default: particle.phase < 2.83 ? DS.accent : DS.particleCream
                }
                if particle.spin != 0 {
                    // Éclat : petit rectangle allongé qui tourne en
                    // dérivant, comme un fragment de matière.
                    var ctx = context
                    ctx.translateBy(x: point.x, y: point.y)
                    ctx.rotate(by: .radians(particle.phase + particle.spin * t))
                    ctx.fill(
                        Path(CGRect(
                            x: -radius * 1.7, y: -radius * 0.55,
                            width: radius * 3.4, height: radius * 1.1
                        )),
                        with: .color(tint.opacity(opacity * particle.shade))
                    )
                } else {
                    context.fill(
                        Path(ellipseIn: CGRect(
                            x: point.x - radius, y: point.y - radius,
                            width: radius * 2, height: radius * 2
                        )),
                        with: .color(tint.opacity(opacity * particle.shade))
                    )
                }
            }
        }
    }

    /// Génération déterministe : mêmes particules à chaque image.
    private func makeParticles(
        event: DisintegrationCoordinator.Event
    ) -> [Particle] {
        var rng = SeededGenerator(
            seed: UInt64(bitPattern: Int64(event.id.hashValue)) | 1
        )
        let nest = coordinator.nestPoint

        func pointIn(_ rect: CGRect) -> CGPoint {
            CGPoint(
                x: rect.minX + rng.next() * max(rect.width, 1),
                y: rect.minY + rng.next() * max(rect.height, 1)
            )
        }
        func aroundNest(radius: Double) -> CGPoint {
            let angle = rng.next() * .pi * 2
            let r = radius * (0.25 + rng.next() * 0.95)
            return CGPoint(
                x: nest.x + cos(angle) * r,
                y: nest.y + sin(angle) * r * 0.86
            )
        }
        func control(from start: CGPoint, to end: CGPoint, lift: Double) -> CGPoint {
            // Arc léger au-dessus de la corde, quel que soit le sens
            // du voyage : vers l'île (bas) comme vers les cartes
            // (haut), le flux ne traverse jamais l'écran en ligne droite.
            CGPoint(
                x: (start.x + end.x) / 2 + (rng.next() - 0.5) * 90,
                y: (start.y + end.y) / 2 - lift - rng.next() * 50
            )
        }

        /// Teinte échantillonnée sur la carte v16 : le contrôle
        /// de tête donne du jaune, la bande du titre du blanc,
        /// les métadonnées du gris, le fond un mélange discret.
        /// 0 encre, 1 gris, 2 jaune, 3 crème.
        func cardTint(at point: CGPoint, in rect: CGRect, roll: Double) -> Int {
            let localX = point.x - rect.minX
            let localY = point.y - rect.minY
            if localX < 64 {
                return roll < 0.38 ? 2 : (roll < 0.72 ? 1 : 0)
            }
            if localY < 46 {
                return roll < 0.58 ? 0 : (roll < 0.82 ? 3 : 1)
            }
            if localY > rect.height - 34 {
                return roll < 0.52 ? 1 : (roll < 0.78 ? 0 : 3)
            }
            return roll < 0.36 ? 1 : (roll < 0.68 ? 0 : (roll < 0.86 ? 3 : 2))
        }

        switch event.kind {
        case .capture:
            // La note se défait de gauche à droite, tout converge
            // vers l'île du bas.
            let source = event.sourceRect
            let count = min(280, max(120, event.text.count * 8))
            return (0..<count).map { _ in
                let start = pointIn(source)
                let end = aroundNest(radius: 26)
                let wave = source.width > 0
                    ? (start.x - source.minX) / source.width : 0
                return Particle(
                    start: start,
                    control: control(from: start, to: end, lift: 24),
                    end: end,
                    delay: wave * 0.30 + rng.next() * 0.10,
                    travel: 0.72 + rng.next() * 0.24,
                    size: 0.8 + rng.next() * 1.6,
                    shade: 0.35 + rng.next() * 0.65,
                    phase: rng.next() * .pi * 2
                )
            }

        case .recomposition(let targets):
            // Un flux par carte, départs échelonnés depuis l'île,
            // arrivée aux emplacements exacts des cartes.
            let perCard = min(48, max(24, 240 / max(targets.count, 1)))
            return targets.enumerated().flatMap { index, target in
                (0..<perCard).map { _ in
                    let start = aroundNest(radius: 30)
                    let end = CGPoint(
                        x: target.rect.minX + 14
                            + rng.next() * max(target.rect.width - 28, 10),
                        y: target.rect.minY + 6
                            + rng.next() * max(target.rect.height - 12, 8)
                    )
                    return Particle(
                        start: start,
                        control: control(from: start, to: end, lift: 10),
                        end: end,
                        delay: Double(index) * 0.14 + rng.next() * 0.09,
                        travel: 0.68 + rng.next() * 0.16,
                        size: 0.8 + rng.next() * 1.5,
                        shade: 0.4 + rng.next() * 0.6,
                        phase: rng.next() * .pi * 2
                    )
                }
            }

        case .completion(let target):
            // v16 : la carte se consume de gauche à droite, les
            // grains naissent au front, aux couleurs de la carte,
            // puis convergent dans l'icône Archive (dispersion
            // d'arrivée resserrée, 7 pt : DANS l'icône, pas autour).
            let source = event.sourceRect
            return (0..<240).map { _ in
                let start = CGPoint(
                    x: source.minX + rng.next() * source.width,
                    y: source.minY + rng.next() * source.height
                )
                let angle = rng.next() * .pi * 2
                let r = 7 * (0.2 + rng.next() * 0.8)
                let end = CGPoint(
                    x: target.x + cos(angle) * r,
                    y: target.y + sin(angle) * r * 0.85
                )
                let depth = 0.35 + rng.next() * 0.65
                return Particle(
                    start: start,
                    control: control(from: start, to: end, lift: 40),
                    end: end,
                    delay: 0.10 + rng.next() * 0.22,
                    travel: 0.55 + rng.next() * 0.25,
                    size: (0.55 + rng.next() * 1.5) * depth,
                    shade: 0.4 + rng.next() * 0.6,
                    phase: rng.next() * .pi * 2,
                    depth: depth,
                    spin: rng.next() < 0.12
                        ? (rng.next() - 0.5) * 7 : 0,
                    tintIndex: cardTint(at: start, in: source, roll: rng.next())
                )
            }

        case .thanos:
            // Dissolution v16 : ~850 grains naissent quand le
            // front organique atteint leur colonne, aux couleurs
            // de la carte, puis le vent les emporte vers la
            // droite en les élevant ; tailles et profondeurs
            // variées, quelques éclats qui tournent. La matière
            // de la carte devient poussière, pas un effet posé
            // par-dessus.
            let source = event.sourceRect
            return (0..<380).map { _ in
                let start = CGPoint(
                    x: source.minX + rng.next() * source.width,
                    y: source.minY + rng.next() * source.height
                )
                let depth = 0.3 + rng.next() * 0.7
                let drift = (26 + rng.next() * 58) * (0.65 + 0.6 * depth)
                let end = CGPoint(
                    x: start.x + drift,
                    y: start.y - (6 + rng.next() * 34) * depth
                )
                return Particle(
                    start: start,
                    control: start,
                    end: end,
                    delay: rng.next() * 0.28,
                    travel: 0.45 + rng.next() * 0.35,
                    size: (0.45 + rng.next() * 1.5) * (0.55 + 0.65 * depth),
                    shade: 0.4 + rng.next() * 0.6,
                    phase: rng.next() * .pi * 2,
                    depth: depth,
                    spin: rng.next() < 0.15
                        ? (rng.next() - 0.5) * 9 : 0,
                    tintIndex: cardTint(at: start, in: source, roll: rng.next())
                )
            }

        case .trail(let from, let to):
            return (0..<28).map { index in
                let jitter = CGPoint(
                    x: (rng.next() - 0.5) * 22,
                    y: (rng.next() - 0.5) * 14
                )
                let start = CGPoint(x: from.x + jitter.x, y: from.y + jitter.y)
                let end = CGPoint(x: to.x + jitter.x * 0.4, y: to.y + jitter.y * 0.4)
                return Particle(
                    start: start,
                    control: CGPoint(
                        x: (start.x + end.x) / 2,
                        y: min(start.y, end.y) - 26 - rng.next() * 16
                    ),
                    end: end,
                    delay: Double(index) / 28 * 0.16 + rng.next() * 0.04,
                    travel: 0.40 + rng.next() * 0.10,
                    size: 0.7 + rng.next() * 1.2,
                    shade: 0.3 + rng.next() * 0.6,
                    phase: rng.next() * .pi * 2
                )
            }
        }
    }

    private func lerp(_ a: CGPoint, _ b: CGPoint, _ t: Double) -> CGPoint {
        CGPoint(
            x: a.x + (b.x - a.x) * t,
            y: a.y + (b.y - a.y) * t
        )
    }

    private func easeInOutCubic(_ t: Double) -> Double {
        t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }

    private func easeOutQuart(_ t: Double) -> Double {
        1 - pow(1 - t, 4)
    }

}

/// Générateur pseudo-aléatoire déterministe (xorshift), sans dépendance.
struct SeededGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }

    mutating func next() -> Double {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return Double(state % 1_000_000) / 1_000_000
    }
}
