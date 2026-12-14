import SwiftUI

/// Aujourd'hui (v11) : uniquement la journée — en-tête fixe,
/// brief à taille humaine, éléments du jour et à venir proche.
/// La capture vit dans le bouton central de la barre du bas, et
/// l'historique complet dans l'Archive : aucun doublon.
/// Pendant le tri, rien ne s'ajoute ici : l'île du bas raconte
/// le travail, le brief se met à jour à l'arrivée des cartes.
struct TodayView: View {
    @Environment(AppStore.self) private var store
    @Environment(ModelManager.self) private var modelManager
    @Environment(DisintegrationCoordinator.self) private var disintegration
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    @State private var selectedItem: ActionItem?
    @State private var appeared = false
    @State private var appleStatus = AppleModelService.status
    @State private var sinkingIDs: Set<UUID> = []

    var body: some View {
        VStack(spacing: 0) {
            EditorialHeader(eyebrow: eyebrowDate, title: greeting)

            ScrollView {
                VStack(alignment: .leading, spacing: DS.sectionSpacing) {
                    // v12.3 : le moteur Apple intégré suffit. Aucune
                    // bannière de téléchargement quand il est prêt,
                    // même si le secours local n'a jamais été pris.
                    if !appleStatus.isAvailable, !modelManager.isReady {
                        modelUpdateBanner
                            .cascadeIn(index: 1, appeared: appeared, reduceMotion: reduceMotion)
                    }

                    briefSection
                        .cascadeIn(index: 1, appeared: appeared, reduceMotion: reduceMotion)

                    if !todaySectionItems.isEmpty {
                        section(title: "Aujourd'hui", items: todaySectionItems)
                            .cascadeIn(index: 2, appeared: appeared, reduceMotion: reduceMotion)
                    }
                    if !upcomingSectionItems.isEmpty {
                        section(title: "À venir", items: upcomingSectionItems)
                            .cascadeIn(index: 3, appeared: appeared, reduceMotion: reduceMotion)
                    }
                    if todaySectionItems.isEmpty, upcomingSectionItems.isEmpty {
                        EmptyState(
                            title: "Journée dégagée.",
                            message: "Touchez le bouton central pour décharger ce qui vous passe par la tête."
                        )
                        .cascadeIn(index: 2, appeared: appeared, reduceMotion: reduceMotion)
                    }
                }
                .padding(.horizontal, DS.pageMargin)
                .padding(.top, DS.Space.xl)
                .padding(.bottom, DS.Space.xl)
            }
            .safeAreaInset(edge: .bottom) {
                Color.clear.frame(height: DS.contentBottomInset)
            }
            .scrollIndicators(.hidden)
            // v19 : pas de défilement dans le vide quand le
            // contenu tient à l'écran (constat Archive).
            .scrollBounceBehavior(.basedOnSize, axes: .vertical)
        }
        .touchGridBackground()
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $selectedItem) { item in
            ItemEditorView(item: item)
        }
        .onAppear {
            appeared = true
            appleStatus = AppleModelService.status
            if appleStatus.isAvailable { AppleModelService.prewarm() }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            appleStatus = AppleModelService.status
            if appleStatus.isAvailable { AppleModelService.prewarm() }
        }
    }

    private var eyebrowDate: String {
        Date()
            .formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "fr_FR")))
            .uppercased()
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Bonjour."
        case 12..<18: return "Bon après-midi."
        default: return "Bonsoir."
        }
    }

    /// Brief court, déterministe, toujours cohérent avec l'écran,
    /// en serif à taille de lecture (callout). Plus d'étiquette
    /// « Brief », plus de poussière de points décorative : le
    /// texte seul, qui se met à jour en fondu quand les cartes
    /// arrivent. Pendant le tri, le brief ne parle pas du tri —
    /// l'île du bas s'en charge, sans doublon.
    private var briefSection: some View {
        Text(store.brief)
            .font(DS.brief)
            .foregroundStyle(DS.ink)
            .lineSpacing(4)
            .fixedSize(horizontal: false, vertical: true)
            // v18 : plus d'identité changeante ni de transition
            // qui superpose l'ancien et le nouveau brief en fondu
            // (vidéo v17). Le texte se remplace en place.
            .contentTransition(.opacity)
            .cadenceAnimation(DS.Motion.standard, value: store.brief, reduceMotion: reduceMotion)
            .accessibilityLabel("Brief. \(store.brief)")
    }

    private func section(title: String, items: [ActionItem]) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            SectionLabel(text: title)
            ItemList(
                items: items,
                sinkingIDs: sinkingIDs,
                showsDoneSection: false,
                onToggleDone: { toggleDone($0) },
                onSelect: { selectedItem = $0 },
                onDelete: { store.deleteItemWithUndo($0) },
                onSnooze: { store.postponeItemWithUndo($0) }
            )
        }
    }

    private var isDownloadingModel: Bool {
        if case .downloading = modelManager.state { return true }
        return false
    }

    /// Secours local proposé seulement quand le moteur Apple
    /// intégré est indisponible (v12.3) : la bannière explique
    /// pourquoi, Cadence reste utilisable sans téléchargement,
    /// et le modèle local est présenté comme optionnel.
    /// v12.1 : bannière compacte et aérée — le texte prend toute la
    /// largeur (fini la colonne étroite et la césure « Télécharge-
    /// ment » de la capture du 14 décembre), le bouton vit sur sa
    /// propre ligne, proportionné.
    private var modelUpdateBanner: some View {
        VStack(alignment: .leading, spacing: DS.Space.md) {
            HStack(alignment: .center, spacing: DS.Space.md) {
                ZStack {
                    Circle().fill(DS.surfaceSecondary)
                    if isDownloadingModel {
                        CadenceOrb(mode: .processing, size: 22)
                    } else {
                        Image(systemName: "cpu")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(DS.accent)
                    }
                }
                .frame(width: 38, height: 38)
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(modelBannerTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DS.ink)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(modelUpdateSubtitle)
                        .font(.footnote)
                        .foregroundStyle(DS.inkSecondary)
                        .lineLimit(4)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentTransition(.numericText())
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !isDownloadingModel {
                HStack {
                    Spacer(minLength: 0)
                    Button(modelBannerButton) {
                        modelManager.startDownload()
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(DS.primaryLabel)
                    .padding(.horizontal, DS.Space.lg)
                    .frame(height: 40)
                    .background(DS.primaryFill, in: .capsule)
                    .buttonStyle(CadencePressStyle())
                }
            }
        }
        .padding(DS.Space.lg)
        .softCard()
    }

    private var modelUpdateSubtitle: String {
        if case .downloading(let progress, _) = modelManager.state {
            return "\(Int(progress * 100)) % · Cadence reste utilisable sans attendre."
        }
        return "\(appleStatus.explanation) Secours optionnel : \(ModelSpec.expectedSizeText), ensuite tout reste hors ligne."
    }

    private var modelBannerTitle: String {
        switch modelManager.state {
        case .downloading:
            "Téléchargement du secours local…"
        case .updateAvailable:
            "Secours local plus rapide disponible"
        case .missing, .paused, .failed:
            appleStatus.title
        case .ready:
            ""
        }
    }

    private var modelBannerButton: String {
        switch modelManager.state {
        case .updateAvailable: "Mettre à jour le secours"
        case .failed: "Réessayer le secours"
        case .paused: "Reprendre le secours"
        default: "Télécharger le secours"
        }
    }

    /// v14 : Aujourd'hui ne montre que les actives. Une note
    /// cochée disparaît vers l'Archive (particules + sortie),
    /// fini les sections « Terminé » qui s'accumulent ici.
    private var todaySectionItems: [ActionItem] { store.todayItems }
    private var upcomingSectionItems: [ActionItem] { store.upcomingSoonItems }

    /// Complétion + particules, une chorégraphie : la carte se
    /// barre en douceur à sa place, la poussière part dans
    /// l'Archive, puis la carte coule sous la ligne « Terminé »
    /// pendant que les autres remontent.
    private func toggleDone(_ item: ActionItem) {
        if item.status == .done {
            withAnimation(reduceMotion ? DS.Motion.fade : DS.Motion.standard) {
                store.setStatus(.accepted, for: item)
            }
            return
        }
        guard !sinkingIDs.contains(item.id) else { return }
        sinkingIDs.insert(item.id)
        if let frame = disintegration.itemFrames[item.id] {
            disintegration.beginCompletion(
                rect: frame,
                haptics: store.hapticsEnabled,
                reduceMotion: reduceMotion
            )
        }
        if store.hapticsEnabled {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        Task {
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 760))
            withAnimation(reduceMotion ? DS.Motion.fade : DS.Motion.standard) {
                store.setStatus(.done, for: item)
            }
            sinkingIDs.remove(item.id)
            store.showCompletionToast(for: item)
        }
    }
}
