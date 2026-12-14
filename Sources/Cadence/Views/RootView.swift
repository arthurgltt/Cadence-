import CadenceShared
import SwiftUI
import UIKit

/// Racine v32 — même geste de capture v28, courant typographique
/// abstrait au repos et transitions d'interface plus souples.
/// GlyphBackground reste le seul endroit coloré. Un tap sur +
/// ouvre la bulle de saisie née du bouton
/// par morphing liquide, curseur actif. Appui long : les
/// modes bourgeonnent. À l'envoi, la bulle se contracte, les
/// caractères s'en échappent vers le courant de glyphes
/// monochromes, puis recomposition exacte, caractère par
/// caractère, sur les titres mesurés.
struct RootView: View {
    @Environment(AppStore.self) private var store
    @Environment(ModelManager.self) private var modelManager
    @Environment(CaptureEngine.self) private var engine
    @Environment(CadenceRuntime.self) private var runtime
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.scenePhase) private var scenePhase

    @State private var tab: CadenceTab = .day
    @State private var captureMenuOpen = false
    @Namespace private var dockNamespace
    @State private var showSettings = false
    @State private var captureOpen = false
    @State private var suppressCaptureTap = false
    @State private var writeRequest: WriteRequest?
    @State private var requestToken = 0
    @State private var detailOpen = false
    @State private var flights: [Flight] = []
    @State private var pulsedTabs: Set<CadenceTab> = []
    @State private var rootSize: CGSize = .zero
    @State private var scene: CaptureScene?
    @State private var sceneTask: Task<Void, Never>?
    @State private var rowFrames: [UUID: CGRect] = [:]
    @State private var titleFrames: [UUID: CGRect] = [:]
    @State private var dateFrames: [UUID: CGRect] = [:]
    @State private var hiddenIDs: Set<UUID> = []
    @State private var revealingIDs: Set<UUID> = []
    @State private var scrollRequest: ScrollRequest?
    @State private var scrollToken = 0

    private struct Flight: Identifiable {
        var id = UUID()
        var target: CadenceTab
        var seed: UInt64
        var startedAt: Date
    }

    var body: some View {
        // v29 : la pile de navigation enveloppe tout l'écran.
        // Avant, elle ne couvrait que la zone centrale et son
        // fond opaque système dessinait l'immense rectangle
        // noir vu par l'utilisateur entre l'en-tête et le dock, le
        // courant de caractères ne survivant qu'en bandes.
        NavigationStack {
        GeometryReader { geometry in
            ZStack {
                Color.clear
                    .onGeometryChange(for: CGSize.self) { $0.size } action: {
                        rootSize = $0
                    }
                GlyphBackground(
                    intensity: scene != nil ? 0.45
                        : (captureOpen ? 0.65 : 1),
                    paused: scenePhase != .active || scene != nil || captureOpen || detailOpen
                )
                VStack(spacing: 0) {
                    header
                    NotesView(
                        tab: tab,
                        detailOpen: $detailOpen,
                        onCompleted: { fly(to: [.notes]) },
                        hiddenIDs: hiddenIDs,
                        revealingIDs: revealingIDs,
                        scrollRequest: scrollRequest,
                        collectFrames: collectingFrames,
                        sceneActive: scene != nil
                    )
                    .id(tab)
                    .transition(
                        .opacity.combined(
                            with: .offset(
                                x: reduceMotion ? 0
                                    : (tab == .notes ? 26 : -26)
                            )
                        )
                    )
                }
                .padding(.bottom, detailOpen ? 0 : 86)

                if let scene {
                    GlyphSceneView(
                        scene: scene,
                        rowFrames: rowFrames,
                        titleFrames: titleFrames,
                        dateFrames: dateFrames,
                        rootSize: geometry.size,
                        dockPoint: { dockPoint(for: $0, in: geometry.size) },
                        onSkip: { skipScene() }
                    )
                    .transition(.opacity)
                    .zIndex(2)
                }

                if !detailOpen, !captureOpen {
                    VStack {
                        Spacer()
                        dock
                            .disabled(scene != nil)
                    }
                    .zIndex(3)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                if captureMenuOpen {
                    DS.ink.opacity(0.08)
                        .ignoresSafeArea()
                        .onTapGesture { closeCaptureMenu() }
                        .transition(.opacity)
                    VStack {
                        Spacer()
                        captureMenu
                    }
                    .padding(.bottom, 96)
                }

                if captureOpen {
                    DS.ink.opacity(0.10)
                        .ignoresSafeArea()
                        .onTapGesture { closeCapture() }
                        .transition(.opacity)
                        .zIndex(4)
                    VStack {
                        Spacer()
                        WriteView(
                            request: writeRequest,
                            onCaptureStarted: { text, captureID in
                                startScene(
                                    text: text, captureID: captureID
                                )
                            },
                            onClose: { closeCapture() }
                        )
                        .padding(.horizontal, 12)
                        // v29 : la zone sûre SwiftUI remonte déjà
                        // au-dessus du clavier. Ajouter sa hauteur
                        // une seconde fois (v28) collait la bulle
                        // en haut de l'écran. 10 pt suffisent.
                        .padding(.bottom, 10)
                    }
                    .zIndex(5)
                    .transition(
                        .scale(
                            scale: reduceMotion ? 1 : 0.55,
                            anchor: .bottom
                        )
                        .combined(with: .opacity)
                        .combined(
                            with: .offset(
                                y: reduceMotion ? 0 : 46
                            )
                        )
                    )
                }

                ForEach(flights) { flight in
                    ParticleFlight(
                        from: CGPoint(
                            x: geometry.size.width / 2,
                            y: geometry.size.height * 0.42
                        ),
                        to: dockPoint(for: flight.target, in: geometry.size),
                        startedAt: flight.startedAt,
                        seed: flight.seed
                    )
                }
                .ignoresSafeArea()
            }
            .overlay(alignment: .bottom) { toast }
            .coordinateSpace(name: "cadenceRoot")
            // v30 : cadres gelés dès la formation. Pendant la
            // pose, aucune mise à jour de préférence ne
            // réévalue la racine ni la liste — c'était une
            // source directe des micro-saccades à l'atterrissage.
            // Les cadres vides (collecte coupée) sont ignorés :
            // le dernier instantané mesuré fait foi.
            .onPreferenceChange(RowFrameKey.self) { frames in
                guard collectingFrames, !frames.isEmpty else { return }
                if frames != rowFrames { rowFrames = frames }
            }
            .onPreferenceChange(TitleFrameKey.self) { frames in
                guard collectingFrames, !frames.isEmpty else { return }
                if frames != titleFrames { titleFrames = frames }
            }
            .onPreferenceChange(DateFrameKey.self) { frames in
                guard collectingFrames, !frames.isEmpty else { return }
                if frames != dateFrames { dateFrames = frames }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        }
        .animation(
            reduceMotion ? DS.Motion.fade : DS.Motion.responsive,
            value: store.toast
        )
        .animation(DS.Motion.fade, value: detailOpen)
        .tint(DS.ink)
        .preferredColorScheme(colorScheme)
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .alert("Cadence", isPresented: errorBinding) {
            Button("OK", role: .cancel) { store.errorMessage = nil }
        } message: {
            Text(store.errorMessage ?? "")
        }
        .task(id: modelManager.state) {
            AppleModelService.prewarm()
            guard modelManager.hasUsableModel else { return }
            await LlamaEngine.shared.warmup(
                modelPath: modelManager.activeModelURL.path,
                prefix: AIService.extractionPrefix
            )
        }
        .onChange(of: tab) { _, newTab in
            engine.currentTab = newTab.rawValue
            Haptics.navigate(enabled: store.hapticsEnabled)
            SoundService.shared.play(.navigate, enabled: store.soundsEnabled)
        }
        .onChange(of: store.toast) { _, toast in
            guard let toast else { return }
            UIAccessibility.post(
                notification: .announcement,
                argument: toast.message
            )
        }
        .onChange(of: store.ambienceEnabled) { _, enabled in
            SoundService.shared.setAmbience(enabled)
        }
        .onAppear {
            consumePendingDestination()
            SoundService.shared.setAmbience(store.ambienceEnabled)
        }
        .onChange(of: runtime.pendingDestination) { _, _ in
            consumePendingDestination()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                store.applyPendingWidgetActions()
                store.publishWidgetSnapshot(force: true)
                consumePendingDestination()
                SoundService.shared.setAmbience(store.ambienceEnabled)
            case .background:
                SoundService.shared.stopAll()
            default:
                break
            }
        }
        .onOpenURL { url in
            guard let link = CadenceShared.DeepLink(url: url) else { return }
            switch link {
            case .write, .capture, .captureWrite:
                openCapture(mode: .write)
            case .captureDictate:
                openCapture(mode: .dictate)
            case .capturePhoto:
                openCapture(mode: .photo)
            case .today:
                go(.day)
            case .notes, .library:
                go(.notes)
            }
        }
    }

    // MARK: - En-tête

    private var header: some View {
        HStack(alignment: .top, spacing: DS.Space.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(tab.title)
                    .font(DS.Text.placeTitle)
                    .foregroundStyle(DS.ink)
                    .contentTransition(.opacity)
                if !headerSubtitle.isEmpty {
                    Text(headerSubtitle)
                        .font(DS.Text.meta)
                        .foregroundStyle(DS.inkSecondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(DS.inkSecondary)
                    .rotationEffect(.degrees(showSettings && !reduceMotion ? 30 : 0))
                    .animation(
                        reduceMotion ? DS.Motion.fade : DS.Motion.icon,
                        value: showSettings
                    )
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(CadencePressStyle())
            .accessibilityLabel("Réglages")
        }
        .padding(.horizontal, DS.margin)
        .frame(minHeight: 68, alignment: .topLeading)
        .padding(.top, DS.Space.xs)
        .animation(DS.Motion.fade, value: tab)
    }

    private var headerSubtitle: String {
        let today = Date().formatted(
            .dateTime.weekday(.wide).day().month(.wide)
                .locale(Locale(identifier: "fr_FR"))
        )
        let active = store.data.items.filter { $0.status == .accepted }
        switch tab {
        case .day:
            return today
        case .notes:
            let count = active.filter { $0.date == nil }.count
            return count == 0 ? "" : "\(count) note\(count > 1 ? "s" : "")"
        }
    }

    // MARK: - Dock

    private var dock: some View {
        HStack(alignment: .center, spacing: 4) {
            dockTab(.day)
            captureButton
            dockTab(.notes)
        }
        .padding(6)
        .background {
            if !reduceTransparency {
                Capsule().fill(.ultraThinMaterial)
            }
        }
        .background(
            DS.surface.opacity(reduceTransparency ? 1 : 0.55),
            in: .capsule
        )
        .overlay {
            Capsule().strokeBorder(DS.hairline, lineWidth: 0.8)
        }
        .shadow(color: .black.opacity(0.16), radius: 16, y: 6)
        .frame(maxWidth: 308)
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
        .animation(
            reduceMotion ? DS.Motion.fade
                : .spring(response: 0.42, dampingFraction: 0.78),
            value: tab
        )
    }

    private func dockTab(_ target: CadenceTab) -> some View {
        let active = tab == target
        let pulsed = pulsedTabs.contains(target)
        return Button {
            closeCaptureMenu()
            guard tab != target else { return }
            withAnimation(
                reduceMotion ? DS.Motion.fade
                    : .spring(response: 0.42, dampingFraction: 0.78)
            ) {
                tab = target
            }
        } label: {
            VStack(spacing: 2) {
                Image(systemName: active ? target.activeSymbol : target.symbol)
                    .font(.system(size: 18, weight: active ? .semibold : .regular))
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce.byLayer, value: pulsed && !reduceMotion)
                    .offset(y: active && !reduceMotion ? -1.5 : 0)
                    .frame(height: 22)
                Text(target.title)
                    .font(.system(.caption2, weight: active ? .semibold : .regular))
                    .lineLimit(1)
            }
            .foregroundStyle(active ? DS.paper : DS.inkSecondary)
            .scaleEffect(pulsed && !reduceMotion ? 1.08 : 1)
            .frame(width: 82, height: 54)
            .background {
                if active {
                    Capsule()
                        .fill(DS.ink)
                        .matchedGeometryEffect(
                            id: "dock-indicator", in: dockNamespace
                        )
                }
            }
            .contentShape(.capsule)
        }
        .buttonStyle(CadencePressStyle())
        .accessibilityLabel(target.title)
        .accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
        .animation(
            .spring(response: 0.42, dampingFraction: 0.72),
            value: pulsed
        )
    }

    /// Capturer central v28 : un tap ouvre directement la
    /// bulle Écrire, curseur actif, zéro friction. L'appui
    /// long fait bourgeonner les modes (Glass Quick Add).
    private var captureButton: some View {
        Button {
            if suppressCaptureTap {
                suppressCaptureTap = false
                return
            }
            if captureMenuOpen {
                closeCaptureMenu()
                return
            }
            openCapture(mode: .write)
        } label: {
            Circle()
                .fill(DS.ink)
                .frame(width: 52, height: 52)
                .overlay {
                    Image(systemName: captureMenuOpen ? "xmark" : "plus")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(DS.paper)
                        .contentTransition(.symbolEffect(.replace))
                }
                .scaleEffect(captureMenuOpen && !reduceMotion ? 0.97 : 1)
                .contentShape(.circle)
        }
        .animation(
            reduceMotion ? DS.Motion.fade : DS.Motion.icon,
            value: captureMenuOpen
        )
        .buttonStyle(CadencePressStyle())
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.45)
                .onEnded { _ in
                    suppressCaptureTap = true
                    Haptics.navigate(enabled: store.hapticsEnabled)
                    SoundService.shared.play(
                        .navigate, enabled: store.soundsEnabled
                    )
                    withAnimation(
                        reduceMotion ? DS.Motion.fade
                            : .spring(
                                response: 0.38, dampingFraction: 0.72
                            )
                    ) {
                        captureMenuOpen = true
                    }
                }
        )
        .accessibilityLabel(captureMenuOpen ? "Fermer la capture" : "Capturer")
        .accessibilityHint("Toucher pour écrire, appui long pour dicter, photographier ou scanner")
        .accessibilityActions {
            Button("Écrire") { openCapture(mode: .write) }
            Button("Dicter") { openCapture(mode: .dictate) }
            Button("Photo") { openCapture(mode: .photo) }
            Button("Scanner") { openCapture(mode: .scan) }
        }
    }

    private var captureMenu: some View {
        HStack(spacing: 10) {
            // Arc liquide (Bottom Arc Tab) : les bulles du centre
            // naissent plus haut, le bourgeonnement dessine une
            // courbe, pas une rangée.
            captureBubble("Écrire", symbol: "square.and.pencil", mode: .write, delay: 0)
                .offset(y: reduceMotion ? 0 : 10)
            captureBubble("Dicter", symbol: "mic", mode: .dictate, delay: 0.04)
            captureBubble("Photo", symbol: "camera", mode: .photo, delay: 0.08)
            captureBubble("Scanner", symbol: "doc.viewfinder", mode: .scan, delay: 0.12)
                .offset(y: reduceMotion ? 0 : 10)
        }
        .transition(
            .scale(scale: reduceMotion ? 1 : 0.6, anchor: .bottom)
                .combined(with: .opacity)
                .combined(with: .offset(y: reduceMotion ? 0 : 18))
        )
    }

    private func captureBubble(
        _ title: String, symbol: String, mode: CaptureMode, delay: Double
    ) -> some View {
        Button {
            captureMenuOpen = false
            openCapture(mode: mode)
        } label: {
            VStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .medium))
                    .symbolEffect(
                        .bounce, value: captureMenuOpen && !reduceMotion
                    )
                    .frame(height: 22)
                Text(title)
                    .font(.system(.caption2, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(DS.ink)
            .frame(width: 68, height: 64)
            .background {
                if !reduceTransparency {
                    RoundedRectangle(cornerRadius: 20).fill(.ultraThinMaterial)
                }
            }
            .background(
                DS.surface.opacity(reduceTransparency ? 1 : 0.6),
                in: .rect(cornerRadius: 20)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 20)
                    .strokeBorder(DS.hairline, lineWidth: 0.8)
            }
            .shadow(color: .black.opacity(0.14), radius: 12, y: 4)
            .contentShape(.rect(cornerRadius: 20))
        }
        .buttonStyle(CadencePressStyle())
        .accessibilityLabel(title)
        .transition(
            .scale(scale: reduceMotion ? 1 : 0.5, anchor: .bottom)
                .combined(with: .opacity)
        )
        .animation(
            reduceMotion ? DS.Motion.fade
                : .spring(response: 0.4, dampingFraction: 0.7).delay(delay),
            value: captureMenuOpen
        )
    }

    private func closeCaptureMenu() {
        guard captureMenuOpen else { return }
        withAnimation(reduceMotion ? DS.Motion.fade : DS.Motion.responsive) {
            captureMenuOpen = false
        }
    }

    /// Centre approximatif d'un onglet dans le dock, pour
    /// l'atterrissage des particules.
    private func dockPoint(for target: CadenceTab, in size: CGSize) -> CGPoint {
        let dockWidth = min(size.width - 40, 308)
        let originX = (size.width - dockWidth) / 2
        let offset: CGFloat = target == .day ? 47 : dockWidth - 47
        return CGPoint(x: originX + offset, y: size.height - 44)
    }

    /// Vol de particules vers les onglets destinations, pulse
    /// à l'atterrissage, haptique et son synchronisés.
    private func fly(to tabs: [CadenceTab]) {
        guard !reduceMotion else {
            pulse(tabs)
            return
        }
        let startedAt = Date()
        let newFlights = tabs.enumerated().map { index, target in
            Flight(
                target: target,
                seed: UInt64(1000 + index * 17 + tabs.count),
                startedAt: startedAt
            )
        }
        flights.append(contentsOf: newFlights)
        Task {
            try? await Task.sleep(for: .milliseconds(960))
            Haptics.land(enabled: store.hapticsEnabled)
            SoundService.shared.play(.land, enabled: store.soundsEnabled)
            pulse(tabs)
            flights.removeAll { flight in
                newFlights.contains { $0.id == flight.id }
            }
        }
    }

    private func pulse(_ tabs: [CadenceTab]) {
        pulsedTabs.formUnion(tabs)
        Task {
            try? await Task.sleep(for: .milliseconds(520))
            pulsedTabs.subtract(tabs)
        }
    }

    // MARK: - Scène de glyphes (v27)

    /// Destination d'une note déposée : datée ou à valider →
    /// Jour, sans date → Notes.
    private func destination(for item: ActionItem) -> CadenceTab {
        if item.status == .pending { return .day }
        return item.date != nil ? .day : .notes
    }

    /// Collecte des cadres seulement avant la formation
    /// (courant + séparation). Dès la recomposition, tout est
    /// figé : cibles préparées, préférences ignorées, liste
    /// sans animation d'items.
    private var collectingFrames: Bool {
        guard let scene else { return false }
        switch scene.phase {
        case .wave, .split: return true
        case .recompose, .fading: return false
        }
    }

    private func startScene(text: String, captureID: UUID) {
        sceneTask?.cancel()
        // v29 : aucune ligne ne reste masquée d'une scène
        // précédente annulée, et un chien de garde borne la
        // scène à 12 s quoi qu'il arrive — jamais d'écran
        // bloqué, jamais d'état vide faux.
        hiddenIDs = []
        revealingIDs = []
        Task {
            try? await Task.sleep(for: .seconds(12))
            if scene?.captureID == captureID { skipScene() }
        }
        UIAccessibility.post(
            notification: .announcement,
            argument: "Cadence trie votre note."
        )
        if reduceMotion {
            // Fondu propre : pas de glyphes, on attend le dépôt,
            // on navigue, les lignes apparaissent en fondu.
            sceneTask = Task { await runReducedScene(captureID: captureID) }
            return
        }
        let origin = CGPoint(
            x: rootSize.width / 2,
            y: max(rootSize.height * 0.74, 320)
        )
        withAnimation(DS.Motion.fade) {
            scene = CaptureScene(
                captureID: captureID, text: text, origin: origin
            )
        }
        Haptics.orbit(enabled: store.hapticsEnabled)
        SoundService.shared.play(.orbit, enabled: store.soundsEnabled)
        sceneTask = Task { await runScene(captureID: captureID) }
    }

    /// Toucher la scène la passe : le tri continue en
    /// arrière-plan, les lignes se révèlent, le toast suit.
    private func skipScene() {
        sceneTask?.cancel()
        sceneTask = nil
        withAnimation(DS.Motion.fade) {
            scene = nil
            hiddenIDs = []
        }
    }

    private func runReducedScene(captureID: UUID) async {
        let items = await waitForDeposit(captureID: captureID)
        guard !Task.isCancelled, let first = items.first else { return }
        hiddenIDs = Set(items.map(\.id))
        go(destination(for: first))
        try? await Task.sleep(for: .milliseconds(350))
        withAnimation(DS.Motion.fade) {
            hiddenIDs = []
            revealingIDs = Set(items.map(\.id))
        }
        Haptics.land(enabled: store.hapticsEnabled)
        SoundService.shared.play(.land, enabled: store.soundsEnabled)
        try? await Task.sleep(for: .milliseconds(600))
        revealingIDs = []
    }

    /// Attend le dépôt réel (signal du moteur), borné : jamais
    /// de scène éternelle, même en cas de bug du tri.
    private func waitForDeposit(captureID: UUID) async -> [ActionItem] {
        let deadline = ContinuousClock.now + .seconds(9.5)
        while engine.landingCaptureID != captureID,
              ContinuousClock.now < deadline,
              !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(50))
        }
        let ids = engine.landingCaptureID == captureID
            ? engine.landingIDs : []
        let byID = Dictionary(
            uniqueKeysWithValues: store.data.items.map { ($0.id, $0) }
        )
        var items = ids.compactMap { byID[$0] }
        if items.isEmpty {
            items = store.data.items.filter {
                $0.captureID == captureID && $0.status != .organizing
            }
        }
        return items
    }

    private func runScene(captureID: UUID) async {
        let started = ContinuousClock.now
        let deposited = await waitForDeposit(captureID: captureID)
        // Le courant se lit au moins 1,25 s : détachement et
        // ondulation ne sont pas un flash.
        let minimum: Duration = .milliseconds(1250)
        let elapsed = ContinuousClock.now - started
        if elapsed < minimum {
            try? await Task.sleep(for: minimum - elapsed)
        }
        guard !Task.isCancelled, scene?.captureID == captureID else {
            return
        }
        guard !deposited.isEmpty else {
            withAnimation(DS.Motion.fade) { scene = nil }
            return
        }

        let sceneItems = deposited.map { item in
            SceneItem(
                id: item.id,
                title: item.title,
                dateLabel: item.date.map {
                    DeadlineLabel.text(date: $0, hasTime: item.hasTime)
                },
                excerpt: item.sourceExcerpt,
                destination: destination(for: item)
            )
        }
        hiddenIDs = Set(sceneItems.map(\.id))
        scene?.items = sceneItems
        scene?.assignGlyphs()

        // Groupes par onglet, onglet courant d'abord.
        var groups: [(tab: CadenceTab, items: [SceneItem])] = []
        for target in [tab, tab == .day ? .notes : .day] {
            let group = sceneItems.filter { $0.destination == target }
            if !group.isEmpty { groups.append((target, group)) }
        }

        for group in groups {
            guard !Task.isCancelled, scene?.captureID == captureID
            else { hiddenIDs = []; return }
            if tab != group.tab {
                go(group.tab)
                try? await Task.sleep(for: .milliseconds(420))
            }
            var remaining = group.items
            var guardLoops = 0
            while !remaining.isEmpty, guardLoops < 6 {
                guardLoops += 1
                guard !Task.isCancelled,
                      scene?.captureID == captureID else {
                    hiddenIDs = []
                    return
                }
                // v30 : défilement et mesure d'abord, séparation
                // ensuite. Pendant la séparation, la scène
                // prépare cibles exactes et sprites ; la
                // formation qui suit ne calcule plus rien.
                scrollToken += 1
                scrollRequest = ScrollRequest(
                    itemID: remaining[0].id, token: scrollToken
                )
                try? await Task.sleep(for: .milliseconds(480))
                let viewport = CGRect(
                    x: 0, y: 0,
                    width: rootSize.width, height: rootSize.height
                ).insetBy(dx: 0, dy: 60)
                var visible = remaining.filter { item in
                    guard let frame = rowFrames[item.id] else {
                        return false
                    }
                    return frame.intersects(viewport)
                }
                if visible.isEmpty {
                    // Hors écran malgré le défilement : dépôt sur
                    // l'onglet, révélation à l'arrivée, jamais faux.
                    visible = remaining
                }
                // Séparation des courants vers leurs lignes,
                // voile déjà à sa valeur de formation : aucun
                // changement d'arrière-plan pendant la pose.
                scene?.phase = .split(startedAt: Date())
                scene?.backdrop = 0.08
                Haptics.orbit(enabled: store.hapticsEnabled)
                SoundService.shared.play(.orbit, enabled: store.soundsEnabled)
                try? await Task.sleep(for: .milliseconds(460))
                guard !Task.isCancelled,
                      scene?.captureID == captureID else {
                    hiddenIDs = []
                    return
                }
                await recompose(visible, tab: group.tab)
                remaining.removeAll { item in
                    visible.contains { $0.id == item.id }
                }
            }
        }

        guard !Task.isCancelled, scene?.captureID == captureID else {
            return
        }
        scene?.phase = .fading
        scene?.backdrop = 0
        try? await Task.sleep(for: .milliseconds(320))
        withAnimation(DS.Motion.fade) { scene = nil }
        hiddenIDs = []
        sceneTask = nil
    }

    /// Vol + recomposition d'un sous-groupe visible, révélation
    /// des lignes en synchronie avec l'arrivée des glyphes.
    private func recompose(
        _ items: [SceneItem], tab target: CadenceTab
    ) async {
        scene?.activeIDs = Set(items.map(\.id))
        scene?.phase = .recompose(startedAt: Date())
        // Voile inchangé depuis la séparation : la formation
        // ne déclenche aucune animation d'arrière-plan.
        // Vol 0,9 s + stagger borné : on révèle quand les
        // glyphes du titre sont posés, fondu croisé de 0,3 s.
        try? await Task.sleep(for: .milliseconds(980))
        guard !Task.isCancelled else { return }
        let revealedNow = Date()
        for item in items {
            scene?.revealedAt[item.id] = revealedNow
        }
        withAnimation(.easeInOut(duration: 0.3)) {
            hiddenIDs.subtract(items.map(\.id))
            revealingIDs.formUnion(items.map(\.id))
        }
        Haptics.land(enabled: store.hapticsEnabled)
        SoundService.shared.play(.land, enabled: store.soundsEnabled)
        try? await Task.sleep(for: .milliseconds(360))
        revealingIDs.subtract(items.map(\.id))
        // Pulse du dock après le fondu croisé, pas pendant :
        // la pose ne partage sa frame avec rien.
        pulse([target])
    }

    // MARK: - Toast Annuler (6 s)

    @ViewBuilder
    private var toast: some View {
        if let toast = store.toast {
            HStack(spacing: DS.Space.sm) {
                TimelineView(.animation(minimumInterval: 1 / 10)) { timeline in
                    let elapsed = timeline.date.timeIntervalSince(toast.createdAt)
                    let fraction = max(0, 1 - elapsed / max(toast.duration, 0.1))
                    ZStack {
                        Circle()
                            .stroke(DS.paper.opacity(0.25), lineWidth: 2)
                        Circle()
                            .trim(from: 0, to: fraction)
                            .stroke(
                                DS.paper,
                                style: StrokeStyle(lineWidth: 2, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-90))
                    }
                    .frame(width: 16, height: 16)
                }
                .accessibilityHidden(true)
                Text(toastTitle(toast.message))
                    .font(DS.Text.interface.weight(.medium))
                    .foregroundStyle(DS.paper)
                    .lineLimit(1)
                Rectangle()
                    .fill(DS.paper.opacity(0.25))
                    .frame(width: 1, height: 20)
                    .accessibilityHidden(true)
                Button("Annuler") {
                    withAnimation(reduceMotion ? DS.Motion.fade : DS.Motion.page) {
                        switch toast.action {
                        case .completion: store.undoCompletion(toast)
                        case .deletion: store.undoDeletion(toast)
                        case .capture: store.undoCapture(toast)
                        case .postpone: store.undoPostpone(toast)
                        }
                    }
                    Haptics.navigate(enabled: store.hapticsEnabled)
                }
                .font(DS.Text.interface.weight(.semibold))
                .foregroundStyle(DS.paper)
                .underline()
                .frame(minHeight: 44)
                .contentShape(.rect)
                .accessibilityHint("Annule la dernière action")
            }
            .padding(.leading, DS.Space.sm)
            .padding(.trailing, DS.Space.xs)
            .background(DS.ink, in: .capsule)
            .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
            .padding(.horizontal, DS.margin)
            .padding(.bottom, detailOpen ? DS.Space.sm : 92)
            .transition(
                .opacity.combined(
                    with: .offset(y: reduceMotion ? 0 : 16)
                ).combined(
                    with: .scale(
                        scale: reduceMotion ? 1 : 0.92, anchor: .bottom
                    )
                )
            )
            .accessibilityElement(children: .contain)
        }
    }

    private func toastTitle(_ message: String) -> String {
        let suffix = " · Annuler"
        return message.hasSuffix(suffix)
            ? String(message.dropLast(suffix.count))
            : message
    }

    // MARK: - Destinations extérieures

    private func consumePendingDestination() {
        if runtime.pendingDestination == nil,
           let defaults = CadenceShared.sharedDefaults,
           defaults.string(forKey: CadenceShared.pendingDestinationKey) == "capture" {
            defaults.removeObject(forKey: CadenceShared.pendingDestinationKey)
            runtime.pendingDestination = .capture(nil)
        }
        guard let destination = runtime.pendingDestination else { return }
        runtime.pendingDestination = nil
        switch destination {
        case .today:
            go(.day)
        case .library:
            go(.notes)
        case .capture(let mode):
            openCapture(mode: mode ?? .write)
        }
    }

    private func openCapture(mode: CaptureMode) {
        requestToken += 1
        writeRequest = WriteRequest(mode: mode, token: requestToken)
        captureMenuOpen = false
        Haptics.navigate(enabled: store.hapticsEnabled)
        SoundService.shared.play(.navigate, enabled: store.soundsEnabled)
        withAnimation(
            reduceMotion ? DS.Motion.fade
                : .spring(response: 0.46, dampingFraction: 0.78)
        ) {
            captureOpen = true
        }
    }

    private func closeCapture() {
        withAnimation(
            reduceMotion ? DS.Motion.fade
                : .spring(response: 0.42, dampingFraction: 0.82)
        ) {
            captureOpen = false
        }
    }

    private func go(_ target: CadenceTab) {
        withAnimation(reduceMotion ? DS.Motion.fade : DS.Motion.page) {
            tab = target
        }
    }

    private var colorScheme: ColorScheme? {
        switch store.appearance {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )
    }
}
