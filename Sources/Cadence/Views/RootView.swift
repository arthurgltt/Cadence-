import CadenceShared
import SwiftUI
import UIKit

/// Racine v11 : une app logique, sans doublons, organisée en essaim.
/// - Une seule entrée de capture : le bouton central de la barre
///   du bas, intégré à la navigation, identique partout.
/// - Aujourd'hui = la journée. Archive = l'historique cherchable.
///   Réglages = les réglages. Un seul endroit par information.
/// - Le tri vit dans une île morphing juste au-dessus de la barre
///   (Morph island, DesignBookmark Motion) : elle naît du bouton
///   Capturer, accueille l'essaim pendant l'organisation, annonce
///   « Organisé » avec Annuler (Loading to success), puis se
///   résorbe. Toast et indicateur de tri = un seul système, un
///   seul endroit, jamais derrière la barre, jamais en haut à
///   droite sur les Réglages.
struct RootView: View {
    @Environment(AppStore.self) private var store
    @Environment(ModelManager.self) private var modelManager
    @Environment(CaptureEngine.self) private var engine
    @Environment(CadenceRuntime.self) private var runtime
    @Environment(DisintegrationCoordinator.self) private var disintegration
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    @State private var selectedTab = 0
    @State private var showCapture = false
    @State private var captureMode: CaptureMode = .write
    /// Menu de capture en verre liquide (Glass Action Menu) :
    /// maintenir le blob, les actions bourgeonnent en arc,
    /// glisser et relâcher pour déclencher. Un tap simple
    /// ouvre Écrire : le geste le plus rapide reste l'écriture.
    @State private var captureMenuOpen = false
    @State private var captureMenuHighlight: CaptureMode?
    @State private var capturePressStart: Date?
    /// Réaction de l'icône Archive quand les particules d'une
    /// complétion l'atteignent : rebond organique + éclat jaune.
    @State private var archivePulse = false
    @Namespace private var tabNamespace

    var body: some View {
        Group {
            // Le moteur local n'est pas une condition d'entrée : sans
            // lui, le moteur Apple et le repli prennent le relais ;
            // un échec réseau ne bloque jamais l'app.
            if store.data.hasCompletedOnboarding {
                mainInterface
            } else {
                OnboardingView()
            }
        }
        .tint(DS.ink)
        .preferredColorScheme(colorScheme)
        .alert("Cadence", isPresented: errorBinding) {
            Button("OK", role: .cancel) { store.errorMessage = nil }
        } message: {
            Text(store.errorMessage ?? "")
        }
        .task(id: modelManager.state) {
            // Préchargement : modèle résident + préfixe système en cache KV,
            // pour que la première capture ne paie ni chargement ni prefill.
            // Moteur Apple : préchauffage, le premier appel froid
            // est le plus lent.
            AppleModelService.prewarm()
            guard modelManager.hasUsableModel else { return }
            await LlamaEngine.shared.warmup(
                modelPath: modelManager.activeModelURL.path,
                prefix: AIService.extractionPrefix
            )
        }
        .onChange(of: selectedTab) { oldTab, tab in
            engine.currentTab = tab
            // Traînée de points entre onglets, même langue que l'essaim.
            disintegration.beginTrail(
                fromTab: oldTab, toTab: tab, reduceMotion: reduceMotion
            )
            // Arrivée sur le bon écran : l'essaim en attente dans
            // l'île part se recomposer sur ses cartes.
            disintegration.tryPendingLanding(selectedTab: tab)
        }
        .onChange(of: engine.landingToken) { _, _ in
            // Recomposition : l'essaim quitte l'île vers les cartes,
            // ou attend dans l'île si elles ne sont pas à l'écran.
            disintegration.beginLanding(
                ids: engine.landingIDs,
                originTab: engine.landingOriginTab,
                selectedTab: selectedTab,
                haptics: store.hapticsEnabled,
                reduceMotion: reduceMotion
            )
            announce("Organisé. \(engine.landingIDs.count) "
                + (engine.landingIDs.count > 1 ? "cartes rangées." : "carte rangée."))
        }
        .onChange(of: disintegration.archiveArrivalCount) { _, count in
            // Arrivée des particules de complétion dans la
            // « corbeille » : l'icône Archive rebondit, couvercle
            // soulevé en esprit, éclat jaune bref, puis se repose.
            guard count > 0, !reduceMotion else { return }
            withAnimation(.spring(duration: 0.34, bounce: 0.55)) {
                archivePulse = true
            }
            Task {
                try? await Task.sleep(for: .milliseconds(340))
                withAnimation(.spring(duration: 0.42, bounce: 0.30)) {
                    archivePulse = false
                }
            }
        }
        .onChange(of: engine.primarySession?.phase) { _, phase in
            // VoiceOver : les phases sont annoncées.
            guard let phase, phase != .atterrissage else { return }
            announce("Cadence organise votre capture. Phase : \(phase.label).")
        }
        // v19 : destinations extérieures — intent d'ouverture
        // (Siri/Raccourcis), liens du widget, contrôle du Centre
        // de l'iPhone. Consommées dès l'apparition et à chaque
        // retour au premier plan, lancement à froid compris.
        .onAppear { consumePendingDestination() }
        .onChange(of: runtime.pendingDestination) { _, _ in
            consumePendingDestination()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            // v20 : tâches terminées depuis le widget appliquées,
            // instantané republié — le widget reflète la vérité
            // dès le retour dans l'app.
            store.applyPendingWidgetActions()
            store.publishWidgetSnapshot(force: true)
            consumePendingDestination()
        }
        .onOpenURL { url in
            guard let link = CadenceShared.DeepLink(url: url) else { return }
            switch link {
            case .today: runtime.request(.today)
            case .archive: runtime.request(.archive)
            case .capture: runtime.request(.capture(nil))
            case .captureWrite: runtime.request(.capture(.write))
            case .captureDictate: runtime.request(.capture(.dictate))
            case .capturePhoto: runtime.request(.capture(.photo))
            }
        }
    }

    private func consumePendingDestination() {
        // Le contrôle du Centre de l'iPhone passe par l'App
        // Group résolu (v20 : identifiant réécrit par
        // SideStore), faute de processus commun avec l'app.
        if runtime.pendingDestination == nil,
           let defaults = CadenceShared.sharedDefaults,
           defaults.string(forKey: "cadence.pendingDestination") == "capture" {
            defaults.removeObject(forKey: "cadence.pendingDestination")
            runtime.pendingDestination = .capture(nil)
        }
        guard store.data.hasCompletedOnboarding,
              let destination = runtime.pendingDestination
        else { return }
        runtime.pendingDestination = nil
        switch destination {
        case .today:
            withAnimation(reduceMotion ? DS.Motion.fade : DS.Motion.standard) {
                selectedTab = 0
            }
        case .archive:
            withAnimation(reduceMotion ? DS.Motion.fade : DS.Motion.standard) {
                selectedTab = 1
            }
        case .capture(let mode):
            triggerCapture(mode ?? .write)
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

    private var mainInterface: some View {
        ZStack {
            // Les écrans restent montés (état et défilement préservés),
            // un seul est visible et accessible à la fois. Chaque écran
            // porte son en-tête fixe : rien ne passe sous la barre de
            // statut, ni au repos ni au défilement.
            tabScreen(0) { NavigationStack { TodayView() } }
            tabScreen(1) { NavigationStack { ArchiveView() } }
            tabScreen(2) { NavigationStack { SettingsView() } }
        }
        .background(DS.background)
        .overlay(alignment: .bottom) {
            // Fondu inférieur : la liste s'évanouit avant l'île et
            // la barre, plus de texte sale derrière elles.
            EdgeFade(edge: .bottom, height: 96)
                .ignoresSafeArea(edges: .bottom)
        }
        // v12.1 : les particules signature reviennent (demande
        // de l'utilisateur), dans le design galet v12 intact — désintégration
        // de la note, essaim dans l'île pendant le tri, recomposition
        // aux emplacements exacts, complétion en particules. Palette
        // jaune/blanc, budgets stricts, rien au repos, jamais
        // bloquant (allowsHitTesting false dans les surcouches).
        .onPreferenceChange(ItemFramePreferenceKey.self) { frames in
            disintegration.itemFrames = frames
            disintegration.tryPendingLanding(selectedTab: selectedTab)
        }
        .onPreferenceChange(TabFramePreferenceKey.self) { frames in
            disintegration.tabFrames = frames
        }
        .overlay(alignment: .bottom) {
            // Le bas d'écran est UNE pile mesurée : île, écart,
            // barre, marge. Le toast ne peut plus jamais passer
            // derrière la barre (défaut v10) : il est dans l'île,
            // au-dessus, par construction.
            VStack(spacing: DS.islandGap) {
                island
                tabBar
            }
            .padding(.horizontal, DS.pageMargin)
            .padding(.bottom, DS.bottomMargin)
        }
        // Surcouches particulaires au-dessus de tout (île comprise :
        // l'essaim vit dans son icône, les flux convergent vers elle),
        // jamais interactives. Au repos, elles ne rendent rien.
        .overlay {
            DisintegrationOverlay()
        }
        .overlay {
            SwarmOverlay(
                selectedTab: selectedTab,
                sceneActive: scenePhase == .active
            )
        }
        .cadenceAnimation(DS.Motion.standard, value: selectedTab, reduceMotion: reduceMotion)
        .cadenceAnimation(DS.Motion.island, value: islandState, reduceMotion: reduceMotion)
        .overlay {
            captureBuddingMenu
        }
        .sheet(isPresented: $showCapture) {
            CaptureView(mode: captureMode)
        }
    }

    @ViewBuilder
    private func tabScreen<Content: View>(
        _ tab: Int,
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .environment(\.cadenceScreenActive, selectedTab == tab)
            .environment(\.cadenceOpenSettings) {
                withAnimation(reduceMotion ? DS.Motion.fade : DS.Motion.standard) {
                    selectedTab = 2
                }
            }
            .opacity(selectedTab == tab ? 1 : 0)
            .allowsHitTesting(selectedTab == tab)
            .accessibilityHidden(selectedTab != tab)
            .zIndex(selectedTab == tab ? 1 : 0)
    }

    // MARK: - L'île de tri (Morph island + Loading to success)

    /// État de l'île : absente au repos, elle trie, puis elle
    /// annonce le résultat avec annulation, puis disparaît.
    /// Le toast a priorité sur le tri suivant : l'annulation d'une
    /// capture organisée ne doit jamais être masquée ; l'essaim,
    /// lui, continue de vivre dans l'icône pendant ce temps.
    private enum IslandState: Equatable {
        case hidden
        case sorting
        case done(AppStore.Toast)
    }

    private var islandState: IslandState {
        if let toast = store.toast {
            return .done(toast)
        }
        if engine.isProcessing || disintegration.hasPendingLanding {
            return .sorting
        }
        return .hidden
    }

    /// L'île naît du bouton Capturer (échelle + montée, ressort à
    /// léger dépassement), accueille l'essaim, se transforme en
    /// annonce « Organisé · Annuler », puis se résorbe vers la
    /// barre. Hauteur et largeur constantes entre tri et annonce :
    /// le morphing est un fondu de contenu, aucun saut de géométrie,
    /// aucun chevauchement avec le contenu ni avec la barre.
    @ViewBuilder
    private var island: some View {
        switch islandState {
        case .hidden:
            // Emplacement réservé à hauteur nulle : la barre ne
            // bouge jamais quand l'île naît ou se résorbe.
            Color.clear.frame(height: 0)
        case .sorting:
            // v18 : réflexion simplifiée — une île calme, un
            // symbole, le titre, la phase. Plus de blob qui
            // respire, plus de ruban, plus d'essaim confus.
            islandCapsule(height: DS.sortingIslandHeight) {
                HStack(spacing: DS.Space.md) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(DS.primaryLabel)
                        .frame(width: 34, height: 34)
                        .background(DS.primaryFill, in: .circle)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Cadence trie votre note")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(DS.ink)
                            .lineLimit(1)
                        Text(sortingSubtitle)
                            .font(.caption2)
                            .foregroundStyle(DS.inkSecondary)
                            .lineLimit(1)
                            .contentTransition(.opacity)
                    }
                    Spacer(minLength: 0)
                    ProgressView()
                        .controlSize(.small)
                        .tint(DS.inkSecondary)
                        .accessibilityHidden(true)
                }
            }
            .allowsHitTesting(false)
            .cadenceAnimation(
                DS.Motion.fade,
                value: engine.primarySession?.phase,
                reduceMotion: reduceMotion
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(sortingAccessibilityLabel)
            .transition(islandTransition)
        case .done(let toast):
            islandCapsule {
                HStack(spacing: DS.Space.md) {
                    // Pilule Annuler (Undo Pill, v16) : l'anneau
                    // jaune se vide sur la durée exacte du toast ;
                    // à zéro, la pilule se résorbe et l'action tient.
                    ZStack {
                        UndoDrainRing(
                            createdAt: toast.createdAt,
                            duration: toast.duration
                        )
                        Image(systemName: toastSymbol(toast.action))
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(DS.primaryLabel)
                            .frame(width: 26, height: 26)
                            .background(DS.primaryFill, in: .circle)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .frame(width: 34, height: 34)
                    .accessibilityHidden(true)
                    Text(toast.message)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(DS.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer(minLength: 0)
                    Button("Annuler") {
                        withAnimation(reduceMotion ? DS.Motion.fade : .spring(duration: 0.45, bounce: 0.05)) {
                            switch toast.action {
                            case .completion: store.undoCompletion(toast)
                            case .deletion: store.undoDeletion(toast)
                            case .capture: store.undoCapture(toast)
                            case .postpone: store.undoPostpone(toast)
                            }
                        }
                        if store.hapticsEnabled {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        }
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(DS.ink)
                    .padding(.horizontal, DS.Space.md)
                    .frame(height: 44)
                    .background(DS.surfaceSecondary, in: .capsule)
                    .buttonStyle(CadencePressStyle())
                    .accessibilityHint("Annule la dernière action")
                }
            }
            .accessibilityElement(children: .contain)
            .transition(islandTransition)
        }
    }

    private func toastSymbol(_ action: AppStore.Toast.Action) -> String {
        switch action {
        case .deletion: "trash"
        case .postpone: "clock.arrow.circlepath"
        case .completion, .capture: "checkmark"
        }
    }

    private var islandTransition: AnyTransition {
        // Naissance depuis le bouton Capturer, juste en dessous :
        // montée courte + échelle, jamais de glissement latéral.
        .opacity.combined(with: .offset(y: reduceMotion ? 0 : 14))
            .combined(with: .scale(scale: reduceMotion ? 1 : 0.92, anchor: .bottom))
    }

    private var sortingAccessibilityLabel: String {
        guard let session = engine.primarySession else {
            return "Cadence a organisé votre capture."
        }
        return "Cadence organise votre capture. Phase : \(session.phase.label). "
            + "\(session.fragments.count) fragments."
    }

    private var sortingSubtitle: String {
        guard let session = engine.primarySession else {
            return "Organisation en cours…"
        }
        let count = session.fragments.count
        let fragments = count > 1 ? "\(count) fragments" : "1 fragment"
        return "\(session.phase.label) · \(fragments)"
    }

    private func islandCapsule<Content: View>(
        height: CGFloat = DS.islandHeight,
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .padding(.leading, DS.Space.md)
            .padding(.trailing, DS.Space.sm)
            .frame(maxWidth: DS.islandMaxWidth)
            .frame(height: height)
            .cadenceLiquidGlass(in: .capsule)
            .shadow(color: .black.opacity(0.30), radius: 14, y: 6)
            .frame(maxWidth: .infinity)
    }

    // MARK: - Barre du bas (Bottom bar + Tab pill)

    /// Barre plus légère qu'en v10 (56 pt), nette et reconnaissable :
    /// fond presque opaque, filet hairline, constellation de points
    /// statique derrière les éléments — jamais par-dessus, aucun
    /// verre, aucun flou, aucune animation permanente. Symétrie
    /// parfaite : Aujourd'hui, Capturer au centre exact, Archive.
    /// La pilule de l'onglet actif glisse d'un onglet à l'autre
    /// (Tab pill) ; l'icône passe en plein.
    private var tabBar: some View {
        // v18, barre entièrement repensée (demande de l'utilisateur :
        // plus professionnelle). Une capsule de verre net,
        // géométrie précise : deux onglets symétriques, pilule
        // de sélection pleine encre qui glisse, Capturer en
        // cercle parfait jaune au centre exact. Aucun blob
        // approximatif, aucun libellé bancal.
        HStack(alignment: .center, spacing: 6) {
            tabButton(tab: 0, label: "Aujourd'hui", symbol: "sun.max", selectedSymbol: "sun.max.fill")
            captureButton
            tabButton(
                tab: 1, label: "Archive", symbol: "archivebox",
                selectedSymbol: "archivebox.fill",
                badge: store.validationMode ? store.pendingItems.count : 0
            )
        }
        .padding(6)
        .frame(height: DS.tabBarHeight)
        .cadenceLiquidGlass(in: .capsule)
        .overlay {
            Capsule()
                .strokeBorder(DS.ink.opacity(0.10), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.22), radius: 18, y: 8)
    }

    /// Icônes SF Symbols, même gabarit partout : 19 pt medium,
    /// pleines quand l'onglet est actif, contours sinon. Un jeu
    /// libre (Lucide/Phosphor/Solar) n'aurait pas battu cette
    /// cohérence native ; SF Symbols assumés (ressource Icônes).
    private func tabButton(
        tab: Int, label: String, symbol: String,
        selectedSymbol: String, badge: Int = 0
    ) -> some View {
        let selected = selectedTab == tab
        return Button {
            guard selectedTab != tab else { return }
            withAnimation(reduceMotion ? DS.Motion.fade : DS.Motion.standard) {
                selectedTab = tab
            }
            if store.hapticsEnabled {
                UISelectionFeedbackGenerator().selectionChanged()
            }
        } label: {
            VStack(spacing: 2) {
                ZStack {
                    // Éclat jaune à l'arrivée des particules de
                    // complétion : un halo bref derrière l'icône
                    // Archive, rien au repos.
                    if tab == 1 {
                        Circle()
                            .fill(DS.accent.opacity(archivePulse ? 0.38 : 0))
                            .frame(width: 34, height: 34)
                            .scaleEffect(archivePulse ? 1.25 : 0.6)
                    }
                    Image(systemName: selected ? selectedSymbol : symbol)
                        .font(.system(size: 19, weight: .medium))
                        .contentTransition(.symbolEffect(.replace))
                        .symbolEffect(
                            .bounce,
                            value: tab == 1 ? disintegration.archiveArrivalCount : 0
                        )
                        // Mesure de l'ICÔNE seule, au pixel : c'est
                        // elle la cible des particules de complétion
                        // et des traînées, pas tout le bouton.
                        .measureTabFrame(tab)
                }
                .frame(height: 23)
                .scaleEffect(iconScale(tab: tab, selected: selected))
                .rotationEffect(.degrees(tab == 1 && archivePulse ? -7 : 0))
                .offset(y: tab == 1 && archivePulse ? -2 : 0)
                Text(label)
                    .font(.caption2.weight(selected ? .semibold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(selected ? DS.background : DS.inkSecondary)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background {
                if selected {
                    Capsule()
                        .fill(DS.ink)
                        .matchedGeometryEffect(id: "tabPill", in: tabNamespace)
                }
            }
            .overlay(alignment: .topTrailing) {
                if badge > 0 {
                    Text("\(badge)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(DS.primaryLabel)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(DS.primaryFill, in: .capsule)
                        .offset(x: -12, y: 2)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(CadencePressStyle())
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityValue(badge > 0 ? "\(badge) à valider" : "")
    }

    /// Échelle d'icône d'onglet : l'actif respire un peu plus
    /// grand, Archive gonfle à l'arrivée des particules.
    private func iconScale(tab: Int, selected: Bool) -> CGFloat {
        if tab == 1 && archivePulse { return 1.22 }
        return selected ? 1.07 : 1
    }

    /// L'unique entrée de capture, au centre exact de la barre :
    /// disque plein net, + dessiné au cœur, rien d'autre — l'action
    /// se lit en une seconde, sans libellé redondant (VoiceOver la
    /// nomme). C'est de ce bouton que naît l'île de tri. Le moteur
    /// Apple est préchauffé dès le toucher, avant même l'ouverture
    /// de la feuille.
    private var captureButton: some View {
        ZStack {
            Circle()
                .fill(DS.primaryFill)
                .frame(width: 52, height: 52)
                .overlay {
                    Circle()
                        .strokeBorder(.black.opacity(0.08), lineWidth: 1)
                }
                .shadow(color: DS.accent.opacity(0.35), radius: 10, y: 4)
                .scaleEffect(captureMenuOpen && !reduceMotion ? 1.08 : 1)
            Image(systemName: captureMenuHighlight?.symbol ?? "plus")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(DS.primaryLabel)
                .contentTransition(.symbolEffect(.replace))
                .rotationEffect(.degrees(
                    captureMenuOpen && captureMenuHighlight == nil && !reduceMotion ? 45 : 0
                ))
        }
        .frame(width: 64, height: 52)
        .contentShape(.rect)
        .gesture(captureGesture)
        .cadenceAnimation(DS.Motion.responsive, value: captureMenuOpen, reduceMotion: reduceMotion)
        .cadenceAnimation(DS.Motion.responsive, value: captureMenuHighlight, reduceMotion: reduceMotion)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Nouvelle capture")
        .accessibilityHint("Touchez pour écrire. Maintenez et glissez pour dicter, photographier ou scanner.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { triggerCapture(.write) }
        .accessibilityAction(named: "Dicter") { triggerCapture(.dictate) }
        .accessibilityAction(named: "Photo") { triggerCapture(.photo) }
        .accessibilityAction(named: "Scanner") { triggerCapture(.scan) }
    }

    /// Tap = Écrire, tout de suite. Maintenir = les actions
    /// bourgeonnent en arc de verre liquide ; glisser sur une
    /// bulle et relâcher déclenche, relâcher dans le vide annule.
    private var captureGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if capturePressStart == nil {
                    capturePressStart = Date()
                    AppleModelService.prewarm()
                }
                let held = capturePressStart.map {
                    Date().timeIntervalSince($0)
                } ?? 0
                if !captureMenuOpen, held > 0.26 || hypot(
                    value.translation.width, value.translation.height
                ) > 26 {
                    withAnimation(reduceMotion ? DS.Motion.fade : .spring(duration: 0.45, bounce: 0.05)) {
                        captureMenuOpen = true
                    }
                    if store.hapticsEnabled {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                }
                if captureMenuOpen {
                    let highlight = nearestCaptureMode(to: value.translation)
                    if highlight != captureMenuHighlight {
                        captureMenuHighlight = highlight
                        if highlight != nil, store.hapticsEnabled {
                            UISelectionFeedbackGenerator().selectionChanged()
                        }
                    }
                }
            }
            .onEnded { _ in
                let wasOpen = captureMenuOpen
                let chosen = captureMenuHighlight
                withAnimation(reduceMotion ? DS.Motion.fade : DS.Motion.responsive) {
                    captureMenuOpen = false
                    captureMenuHighlight = nil
                }
                capturePressStart = nil
                if wasOpen {
                    if let chosen { triggerCapture(chosen) }
                } else {
                    triggerCapture(.write)
                }
            }
    }

    private func triggerCapture(_ mode: CaptureMode) {
        AppleModelService.prewarm()
        captureMode = mode
        showCapture = true
        if store.hapticsEnabled {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
    }

    /// Positions des bulles en arc au-dessus du blob, Écrire au
    /// plus près du centre : le geste le plus rapide.
    private func captureBubbleOffset(_ mode: CaptureMode) -> CGSize {
        switch mode {
        case .dictate: CGSize(width: -94, height: -54)
        case .write: CGSize(width: -32, height: -98)
        case .photo: CGSize(width: 32, height: -98)
        case .scan: CGSize(width: 94, height: -54)
        }
    }

    private func nearestCaptureMode(to translation: CGSize) -> CaptureMode? {
        var best: (CaptureMode, CGFloat)?
        for mode in CaptureMode.allCases {
            let offset = captureBubbleOffset(mode)
            let distance = hypot(
                translation.width - offset.width,
                translation.height - offset.height
            )
            if distance < 64, best == nil || distance < best!.1 {
                best = (mode, distance)
            }
        }
        return best?.0
    }

    /// Panneau long-press v14, repensé d'après Glass Action Menu
    /// et Glass Mode Bar (SwiftPieces, réimplémenté) : voile de
    /// fond qui assombrit proprement, quatre bulles de verre
    /// proportionnées qui bourgeonnent en arc sans cônes, la
    /// bulle visée se cerne de jaune et grandit, le + devient ×.
    /// Jamais interactives au doigt : c'est le glisser depuis le
    /// blob qui choisit, relâcher dans le vide annule.
    @ViewBuilder
    private var captureBuddingMenu: some View {
        if captureMenuOpen {
            GeometryReader { geometry in
                let anchor = CGPoint(
                    x: geometry.size.width / 2,
                    y: geometry.size.height
                        - geometry.safeAreaInsets.bottom
                        - DS.bottomMargin - DS.tabBarHeight / 2
                )
                ZStack {
                    Color.black.opacity(0.55)
                        .ignoresSafeArea()
                    // Indice discret, au-dessus de l'arc.
                    Text(captureMenuHighlight?.label ?? "Glissez, puis relâchez")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, DS.Space.md)
                        .frame(height: 30)
                        .background(.black.opacity(0.45), in: .capsule)
                        .overlay {
                            Capsule().strokeBorder(
                                .white.opacity(0.18), lineWidth: 1
                            )
                        }
                        .position(x: anchor.x, y: anchor.y - 168)
                        .contentTransition(.opacity)
                        .animation(DS.Motion.fade, value: captureMenuHighlight)
                    ForEach(Array(CaptureMode.allCases.enumerated()), id: \.element.id) { index, mode in
                        let offset = captureBubbleOffset(mode)
                        let highlighted = captureMenuHighlight == mode
                        VStack(spacing: 2) {
                            Image(systemName: mode.symbol)
                                .font(.system(size: 18, weight: .medium))
                            Text(mode.label)
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(highlighted ? DS.primaryLabel : DS.ink)
                        .frame(width: 60, height: 60)
                        .background {
                            if highlighted {
                                Circle().fill(DS.primaryFill)
                            }
                        }
                        .cadenceLiquidGlass(in: .circle)
                        .overlay {
                            Circle().strokeBorder(
                                highlighted ? DS.accent : .white.opacity(0.14),
                                lineWidth: highlighted ? 2 : 1
                            )
                            .allowsHitTesting(false)
                        }
                        .shadow(color: .black.opacity(0.35), radius: 12, y: 5)
                        .scaleEffect(highlighted && !reduceMotion ? 1.16 : 1)
                        .position(
                            x: anchor.x + offset.width,
                            y: anchor.y + offset.height
                        )
                        .transition(
                            .scale(scale: 0.35, anchor: .bottom)
                                .combined(with: .opacity)
                                .combined(with: .offset(y: reduceMotion ? 0 : 18))
                        )
                        .animation(
                            reduceMotion ? DS.Motion.fade
                                : DS.Motion.island.delay(Double(index) * 0.04),
                            value: captureMenuOpen
                        )
                        .animation(DS.Motion.responsive, value: highlighted)
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .transition(.opacity)
        }
    }

    private func announce(_ message: String) {
        UIAccessibility.post(notification: .announcement, argument: message)
    }
}

/// Icône du tri v12 : blob organique qui respire lentement,
/// jaune douce, une étincelle au centre. On comprend en une
/// seconde que Cadence travaille — fini l'essaim de points
/// illisible au milieu de l'écran (constat v11).
struct SortingBlobIcon: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if reduceMotion || scenePhase != .active {
                blob(phase: 0.8)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    blob(phase: CGFloat(
                        timeline.date.timeIntervalSinceReferenceDate * 1.4
                    ))
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func blob(phase: CGFloat) -> some View {
        ZStack {
            BlobShape(wobble: 0.09, phase: phase)
                .fill(DS.accentSoft)
            BlobShape(wobble: 0.07, phase: phase + 1.6)
                .fill(DS.accent.opacity(0.55))
                .scaleEffect(0.68)
            Image(systemName: "sparkles")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DS.primaryLabel)
        }
    }
}

/// Ruban de progression du tri : une vague liquide indéterminée
/// qui traverse l'île, légère, sans pourcentage inventé.
struct SortingRibbon: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(DS.ink.opacity(0.10))
                if reduceMotion || scenePhase != .active {
                    Capsule().fill(DS.accent)
                        .frame(width: width * 0.45)
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                        let t = timeline.date.timeIntervalSinceReferenceDate
                        let cycle = CGFloat(t.truncatingRemainder(dividingBy: 1.6) / 1.6)
                        Capsule().fill(DS.accent)
                            .frame(width: width * 0.38)
                            .offset(x: (width * 1.38) * cycle - width * 0.38)
                    }
                }
            }
            .clipShape(.capsule)
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

/// Col liquide entre le blob Capturer et une bulle du menu :
/// large à la base, il s'amincit et casse près de la bulle.
struct LiquidNeck: Shape {
    let from: CGPoint
    let to: CGPoint

    func path(in rect: CGRect) -> Path {
        let dx = to.x - from.x
        let dy = to.y - from.y
        let length = max(hypot(dx, dy), 1)
        let perp = CGPoint(x: -dy / length, y: dx / length)
        let baseHalf: CGFloat = 13
        let tipHalf: CGFloat = 3.5
        var path = Path()
        path.move(to: CGPoint(
            x: from.x + perp.x * baseHalf, y: from.y + perp.y * baseHalf
        ))
        path.addQuadCurve(
            to: CGPoint(x: to.x + perp.x * tipHalf, y: to.y + perp.y * tipHalf),
            control: CGPoint(
                x: from.x + dx * 0.45 + perp.x * 6,
                y: from.y + dy * 0.45 + perp.y * 6
            )
        )
        path.addLine(to: CGPoint(
            x: to.x - perp.x * tipHalf, y: to.y - perp.y * tipHalf
        ))
        path.addQuadCurve(
            to: CGPoint(
                x: from.x - perp.x * baseHalf, y: from.y - perp.y * baseHalf
            ),
            control: CGPoint(
                x: from.x + dx * 0.45 - perp.x * 6,
                y: from.y + dy * 0.45 - perp.y * 6
            )
        )
        path.closeSubpath()
        return path
    }
}
